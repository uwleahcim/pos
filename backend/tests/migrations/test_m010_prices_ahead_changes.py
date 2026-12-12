"""Migration 10 (`prices_ahead.changes`, what was changed in new prices while they waited for their day) on
the databases it meets: a hub's at the step before, with prices waiting in it; one from before the
migrations (every step in one start); and one that has the column already and no record of the step, which
is what the suite's own tests leave when they make room (docs/migrations.md, "Tests"). And the menu's store
on a database the step has not reached (a standby whose primary has not been updated yet), and on one that
takes no writes. What the column is for is in tests/menu/test_prices_ahead_api.py."""

from __future__ import annotations

from datetime import date
from typing import Any

import pytest

from pos import migrations
from pos.menu.ahead import Kept
from pos.menu.defs import ReadOnlyError
from pos.menu.store import MenuStore
from pos.migrations import MIGRATIONS, m010_prices_ahead_changes

from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

NINE = MIGRATIONS[:9]
"""The steps before this one: the hub as the update before left it."""

TEN = MIGRATIONS[:10]
"""The steps up to this one: what this file is about, whatever comes after it."""

TABLE = "prices_ahead"
COLUMN = (TABLE, "changes")

NEW_YEAR = date(2027, 1, 1)
QUART = {"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}

WAITING = """
INSERT INTO prices_ahead (starts_on, saved_by, prices) VALUES
    ('2027-01-01', 'Mike (s3)', '[{"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}]'),
    ('2027-02-01', NULL, '[{"kind": "option", "id": "rice:brown", "price": "1.50", "names": {"en": "Brown rice"}}]');
UPDATE prices_ahead SET back_at = now(), back_by = 'Holly (s4)' WHERE starts_on = '2027-02-01';
"""
"""What the build before wrote: a set that waits, and one that was taken back."""


def anything(waiting: Any) -> None:
    """Nothing held against the sets that wait: these tests are about the column, not the rules."""


def to_february(kept: Kept) -> tuple[date, list[dict[str, Any]], dict[str, Any] | None]:
    """A change that moves a set to February 1 and leaves its prices."""
    return date(2027, 2, 1), [dict(row) for row in kept.prices], {"day": {"was": "2027-01-01", "now": "2027-02-01"}}


def test_it_is_the_tenth_step():
    step = MIGRATIONS[9]
    assert (step.version, step.name, step.change) == (10, "prices ahead changes", m010_prices_ahead_changes.SQL)


def test_a_hub_at_the_step_before_gains_the_column_and_keeps_every_row(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives, with prices waiting."""
    migrations.migrate(hub_before.url, NINE)
    hub_before.run(WAITING)
    rows, shape = hub_before.everything(), hub_before.shape()
    sets = hub_before.records(TABLE)
    assert len(sets) == 2 and COLUMN not in shape["columns"]  # the test has something to lose

    outcome = migrations.migrate(hub_before.url, TEN)

    assert outcome.applied == (10,) and outcome.version == 10 and outcome.made == frozenset()
    assert hub_before.written()[-1] == (10, "prices ahead changes")
    # the one column: a list that is never empty of meaning, [] until somebody changes the set
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert list(added) == [COLUMN]
    data_type, _udt, nullable, default, *_ = added[COLUMN]
    assert (data_type, nullable, default) == ("jsonb", "NO", "'[]'::jsonb")
    same_shape({**after, "columns": {k: v for k, v in after["columns"].items() if k != COLUMN}}, shape)
    # every set is the set it was, waiting or taken back, and says that nobody changed it
    now = hub_before.records(TABLE)
    assert [{k: v for k, v in row.items() if k != "changes"} for row in now] == sets
    assert [row["changes"] for row in now] == [[], []]
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table != TABLE}
    assert others == {table: found for table, found in rows.items() if table != TABLE}


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, TEN)
    hub_before.run(WAITING)
    hub_before.run("""UPDATE prices_ahead SET changes = '[{"by": "Mike (s3)"}]' WHERE starts_on = '2027-01-01'""")
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, TEN)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, TEN)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4, 5, 6, 7, 8, 9, 10), 10)
    assert COLUMN in hub_before.shape()["columns"] and hub_before.records(TABLE) == []


def test_a_database_that_has_the_column_and_no_record_of_the_step_takes_it_and_keeps_the_changes(scratch: Scratch):
    """The suite's tests make room by dropping a store's tables with `schema_migrations`: every step then
    runs again on a database whose other tables are as they were. The step must stand that, and must leave
    what is written of a change alone."""
    store = MenuStore(scratch.url)
    try:
        kept = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        changed = store.ahead_change(kept.id, "Holly (s4)", to_february)
    finally:
        store.close()
    assert isinstance(changed, Kept) and len(changed.changes) == 1
    sets = scratch.records(TABLE)
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, TEN)
    assert outcome.applied == (1, 2, 3, 4, 5, 6, 7, 8, 9, 10) and outcome.made == frozenset()
    assert scratch.records(TABLE) == sets and len(sets[0]["changes"]) == 1


def test_a_new_database_has_the_column_from_the_start(scratch: Scratch):
    migrations.migrate(scratch.url)
    assert COLUMN in scratch.shape()["columns"]


def test_what_the_build_before_keeps_says_that_nobody_changed_it(scratch: Scratch):
    """After `hubctl rollback` the build before writes to the database of this one, and knows of no such
    column: what it keeps takes the empty list by itself, and this build reads it as a set like any other."""
    migrations.migrate(scratch.url, TEN)
    scratch.run(WAITING)  # an INSERT that names no `changes`, as the build before makes it
    store = MenuStore(scratch.url)
    try:
        (waits,) = store.ahead_waiting()
    finally:
        store.close()
    assert (waits.day, waits.saved_by, waits.changes) == (NEW_YEAR, "Mike (s3)", ())
    assert [row["changes"] for row in scratch.records(TABLE)] == [[], []]


def test_a_change_is_written_after_those_before_it_with_who_and_when(scratch: Scratch):
    store = MenuStore(scratch.url)
    try:
        kept = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        first = store.ahead_change(kept.id, "Holly (s4)", to_february)
        second = store.ahead_change(kept.id, None, lambda one: (NEW_YEAR, [QUART], {"day": {"now": "2027-01-01"}}))
        nothing = store.ahead_change(kept.id, "Mike (s3)", lambda one: (one.day, [dict(r) for r in one.prices], None))
    finally:
        store.close()
    assert isinstance(first, Kept) and isinstance(second, Kept) and nothing == second
    assert (first.day, second.day, second.saved_by, second.saved_at) == (
        date(2027, 2, 1),
        NEW_YEAR,
        "Mike (s3)",
        kept.saved_at,
    )
    (row,) = scratch.records(TABLE)
    assert row["changes"] == list(second.changes) and [entry["by"] for entry in row["changes"]] == ["Holly (s4)", None]
    assert [sorted(entry) for entry in row["changes"]] == [["at", "by", "day"], ["at", "by", "day"]]
    assert row["changes"][0]["at"] <= row["changes"][1]["at"] and row["changes"][0]["at"].startswith("20")
    assert row["changes"][0]["day"] == {"was": "2027-01-01", "now": "2027-02-01"}


def test_a_menu_the_step_has_not_reached_is_read_with_nothing_changed(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads `prices_ahead` without the
    column for a moment (here the column is taken away under a running store to stand for that moment).
    What waits is read as it is, with no change to it, and no question fails."""
    store = MenuStore(scratch.url)
    try:
        kept = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        assert store.ahead_start(NEW_YEAR, None, lambda defs, prices: defs) is not None  # (a start of no save)
        waits = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        scratch.run(f"ALTER TABLE {TABLE} DROP COLUMN changes")
        assert store.ahead_waiting() == [waits] and waits.changes == ()
        assert store.ahead_changed() == {} and store.ahead_due(NEW_YEAR) is True
        # the step arrives: a change is written at the next one asked for
        scratch.run(m010_prices_ahead_changes.SQL)
        changed = store.ahead_change(waits.id, "Holly (s4)", to_february)
        assert isinstance(changed, Kept) and [entry["by"] for entry in changed.changes] == ["Holly (s4)"]
        assert kept.id != waits.id
    finally:
        store.close()


def test_the_saves_that_were_the_start_of_changed_prices_are_told_with_their_last_change(scratch: Scratch):
    store = MenuStore(scratch.url)
    try:
        assert store.ahead_changed() == {}
        kept = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        store.ahead_change(kept.id, "Holly (s4)", to_february)
        store.ahead_change(kept.id, "Mike (s3)", lambda one: (NEW_YEAR, [QUART], {"day": {"now": "2027-01-01"}}))
        plain = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        assert store.ahead_changed() == {}  # they wait: no save is the start of them yet
        scratch.run(f"UPDATE {TABLE} SET started_at = now(), started_save = id + 100")
        told = store.ahead_changed()
    finally:
        store.close()
    assert list(told) == [kept.id + 100] and plain.id + 100 not in told
    assert (told[kept.id + 100]["by"], told[kept.id + 100]["day"]) == ("Mike (s3)", {"now": "2027-01-01"})


def test_a_database_that_takes_no_writes_reads_what_was_changed_and_changes_nothing(scratch: Scratch):
    """A standby hub reads what its primary holds, and is refused what would be a write: the hub in charge
    changes a set."""
    writer = MenuStore(scratch.url)
    try:
        kept = writer.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        writer.ahead_change(kept.id, "Holly (s4)", to_february)
    finally:
        writer.close()
    before = scratch.records(TABLE)
    standby = MenuStore(scratch.read_only)
    try:
        (waits,) = standby.ahead_waiting()
        assert (waits.day, [entry["by"] for entry in waits.changes]) == (date(2027, 2, 1), ["Holly (s4)"])
        with pytest.raises(ReadOnlyError):
            standby.ahead_change(kept.id, "Mike (s3)", to_february)
    finally:
        standby.close()
    assert scratch.records(TABLE) == before
