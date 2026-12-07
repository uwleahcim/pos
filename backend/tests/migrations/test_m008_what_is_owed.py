"""Migration 8 (`ops_owed`, what the hub still owes for a batch of the order log) on the databases it meets:
a hub's at the step before, with a restaurant's rows in it; one that has the table already and no record of
the step, which is what the suite's own tests leave when they make room (docs/migrations.md, "Tests"); and
a new one. And the order log on a database the step has not reached: a standby whose primary has not been
updated yet, promoted (`PgOpStore._has_owed`). What the table is for is in tests/test_owed.py."""

from __future__ import annotations

from pos import migrations
from pos.migrations import MIGRATIONS, m008_what_is_owed
from pos.sync.pgstore import PgOpStore

from ..conftest import T0, make_op
from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

SEVEN = MIGRATIONS[:7]
"""The steps before this one: the hub as the update before left it."""

EIGHT = MIGRATIONS[:8]
"""The steps up to this one: what this file is about, whatever comes after it."""

TABLE = "ops_owed"

COLUMNS = {
    "batch": ("text", "NO", None),
    "op_ids": ("jsonb", "NO", None),
    "orders": ("jsonb", "NO", None),
    "parts": ("jsonb", "NO", None),
    "at_ms": ("bigint", "NO", None),
    "tries": ("integer", "NO", "0"),
    "tried_ms": ("bigint", "YES", None),
}


def test_it_is_the_eighth_step():
    step = MIGRATIONS[7]
    assert (step.version, step.name, step.change) == (8, "what is owed", m008_what_is_owed.SQL)


def test_a_hub_at_the_step_before_gains_the_table_and_loses_nothing(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    migrations.migrate(hub_before.url, SEVEN)
    rows, shape = hub_before.everything(), hub_before.shape()
    assert TABLE not in hub_before.tables() and len(hub_before.records("ops")) >= 4  # something to lose
    outcome = migrations.migrate(hub_before.url, EIGHT)
    assert outcome.applied == (8,) and outcome.version == 8 and outcome.made == frozenset({TABLE})
    assert hub_before.written()[-1] == (8, "what is owed")
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert {key: (value[0], value[2], value[3]) for key, value in added.items()} == {
        (TABLE, name): kind for name, kind in COLUMNS.items()
    }
    assert {key: value for key, value in after["constraints"].items() if key not in shape["constraints"]} == {
        (TABLE, "ops_owed_pkey"): "PRIMARY KEY (batch)"
    }
    others = {part: {k: v for k, v in after[part].items() if k[0] != TABLE} for part in ("columns", "constraints")}
    others["indexes"] = {k: v for k, v in after["indexes"].items() if TABLE not in str(k) + str(v)}
    same_shape({**after, **others}, shape)
    assert hub_before.tables() == set(rows) | {TABLE, "schema_migrations"}
    # nothing is owed for what the log had before, and no row of any other table moved
    now = hub_before.everything()
    assert now.pop(TABLE) == [] and now == rows


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, EIGHT)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, EIGHT)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_database_that_has_the_table_and_no_record_of_the_step_takes_it_and_keeps_its_rows(scratch: Scratch):
    store = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
    try:
        store.append([make_op("create", at=0, table=4)], owes=("tickets",))
    finally:
        store.close()
    kept = scratch.records(TABLE)
    assert len(kept) == 1
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, EIGHT)
    assert outcome.applied == (1, 2, 3, 4, 5, 6, 7, 8) and outcome.made == frozenset()
    assert scratch.records(TABLE) == kept


def test_a_log_the_step_has_not_reached_takes_its_operations_and_writes_nothing_down(scratch: Scratch):
    """A standby follows its primary's tables: updated first and then promoted, its hub stores steps on a
    database with no `ops_owed` for a moment (the step arrives with its first write, docs/migrations.md;
    here the table is taken away under a running store to stand for that moment). Orders are taken as
    before the step: what follows a batch is done by the call that stored it, and nothing says it is owed."""
    store = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
    try:
        scratch.run(f"DROP TABLE {TABLE}")
        store._owing, store._looked_owed = False, float("-inf")  # a store that started on such a database
        accepted = store.append([make_op("create", at=0, table=4)], owes=("tickets",))
        assert [op.kind for op in accepted] == ["create"] and store.cursor == 1
        assert store.owed() == [] and store.take_up(accepted[0].op_id, 0) is None
        store.settled(accepted[0].op_id)  # and striking out what was never written down is nothing
        # the step arrives: found at the next look, and the next batch is written down
        scratch.run(m008_what_is_owed.SQL)
        store._looked_owed = float("-inf")
        later = store.append([make_op("set_field", at=1, guests=2)], owes=("tickets",))
        assert [owed.batch for owed in store.owed()] == [later[0].op_id] and store._owing
    finally:
        store.close()


def test_a_database_that_takes_no_writes_takes_nothing_up_and_leaves_what_is_owed_to_the_hub_in_charge(
    scratch: Scratch, caplog
):
    """A standby hub looks too, every few seconds, and finds what its primary still has in hand. It reads it
    and leaves it: taking a batch up is a write, which a standby is refused."""
    writer = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
    try:
        (op,) = writer.append([make_op("create", at=0, table=4)], owes=("tickets",))
    finally:
        writer.close()
    standby = PgOpStore(scratch.read_only, physical=lambda: T0 + 60_000)
    try:
        assert [(owed.batch, owed.parts, owed.tries) for owed in standby.owed(10_000)] == [(op.op_id, ("tickets",), 0)]
        assert standby.take_up(op.op_id, 0) is None
        with caplog.at_level("WARNING", logger="pos.sync.pgstore"):
            standby.settled(op.op_id)  # refused, said, and no failure of whoever asked
        assert "could not be struck out (ReadOnlySqlTransaction)" in caplog.text
    finally:
        standby.close()
    assert [(row["batch"], row["tries"], row["tried_ms"]) for row in scratch.records(TABLE)] == [(op.op_id, 0, None)]
