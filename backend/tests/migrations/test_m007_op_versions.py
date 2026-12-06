"""Migration 7 (`ops.v`, the version of an operation's shape) on the databases it meets: a hub's at the step
before, with a restaurant's order log in it; one that has the column already and no record of the step,
which is what the suite's own tests leave when they make room (docs/migrations.md, "Tests"); and a new one.
And the store that reads the log on a database the step has not reached: a standby whose primary has not
been updated yet (`PgOpStore._has_versions`)."""

from __future__ import annotations

from dataclasses import replace

import pytest

from pos import migrations
from pos.migrations import MIGRATIONS, m007_op_versions
from pos.sync.oplog import OP_VERSION, NewerOpError
from pos.sync.pgstore import PgOpStore

from ..conftest import T0, make_op
from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

SIX = MIGRATIONS[:6]
"""The steps before this one: the hub as the update before left it."""

SEVEN = MIGRATIONS[:7]
"""The steps up to this one: what this file is about, whatever comes after it."""

COLUMN = ("ops", "v")


def test_it_is_the_seventh_step():
    step = MIGRATIONS[6]
    assert (step.version, step.name, step.change) == (7, "op versions", m007_op_versions.SQL)


def test_a_hub_at_the_step_before_gains_the_column_and_every_operation_it_has_is_of_version_one(
    hub_before: Scratch,  # noqa: F811
):
    """What `hubctl update` does to a restaurant's order log on the day this arrives."""
    migrations.migrate(hub_before.url, SIX)
    rows, shape = hub_before.everything(), hub_before.shape()
    ops = hub_before.records("ops")
    assert len(ops) >= 4 and COLUMN not in shape["columns"]  # the test has something to lose
    outcome = migrations.migrate(hub_before.url, SEVEN)
    assert outcome.applied == (7,) and outcome.version == 7 and outcome.made == frozenset()
    assert hub_before.written()[-1] == (7, "op versions")
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert list(added) == [COLUMN]
    data_type, _udt, nullable, default, *_ = added[COLUMN]
    assert (data_type, nullable, default) == ("smallint", "NO", "1")
    same_shape({**after, "columns": {k: v for k, v in after["columns"].items() if k != COLUMN}}, shape)
    # every operation is the operation it was, and of version 1
    now = hub_before.records("ops")
    assert [{k: v for k, v in row.items() if k != "v"} for row in now] == ops
    assert {row["v"] for row in now} == {1}
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table != "ops"}
    assert others == {table: found for table, found in rows.items() if table != "ops"}


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, SEVEN)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, SEVEN)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_database_that_has_the_column_and_no_record_of_the_step_takes_it(scratch: Scratch):
    migrations.migrate(scratch.url, SEVEN)
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, SEVEN)
    assert outcome.applied == (1, 2, 3, 4, 5, 6, 7) and outcome.made == frozenset()
    assert COLUMN in scratch.shape()["columns"]


def test_the_store_writes_each_operation_with_its_version_and_reads_it_back(scratch: Scratch):
    store = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
    try:
        store.append([make_op("create", at=0, table=4), make_op("set_field", at=1, guests=2)])
        assert [op.v for op in store.for_order("o1")] == [1, 1] == [op.v for op in store.since(0)]
        assert [row["v"] for row in scratch.records("ops")] == [1, 1]
        with pytest.raises(NewerOpError):
            store.append([make_op("set_field", at=2, guests=3), replace(make_op("close", at=3), v=OP_VERSION + 1)])
        assert store.cursor == 2  # all of a batch or none of it
        with pytest.raises(ValueError):
            store.append([replace(make_op("close", at=4), v=0)])
        # a row another hub wrote with a version: read as it stands
        scratch.run("UPDATE ops SET v = 1 WHERE seq = 2")
        assert store.view("o1").fields["guests"] == 2
    finally:
        store.close()


def test_a_log_the_step_has_not_reached_is_read_and_written_as_version_one(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads a log with no `v` until the
    primary is updated too. Every operation there is of version 1. (A promoted one takes the step with its
    first write, docs/migrations.md; here the column is taken away under a running store to stand for the
    moments before.)"""
    store = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
    try:
        scratch.run("ALTER TABLE ops DROP COLUMN v")
        store._versioned, store._looked = False, float("-inf")  # a store that started on such a database
        store.append([make_op("create", at=0, table=4), make_op("add_line", at=1, line_id="L1", item="Rolls")])
        assert [op.v for op in store.for_order("o1")] == [1, 1] == [op.v for op in store.since(0)]
        assert store.view("o1").fields["table"] == 4 and store.entry("o1") is not None
        # the primary is updated: the column arrives, and is found at the next look
        scratch.run(m007_op_versions.SQL)
        store._looked = float("-inf")
        store.append([make_op("set_field", at=2, guests=2)])
        assert [op.v for op in store.for_order("o1")] == [1, 1, 1] and store._versioned
        assert [row["v"] for row in scratch.records("ops")] == [1, 1, 1]
    finally:
        store.close()
