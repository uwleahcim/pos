"""Migration 11 (`prices_ahead.ends_on`, `back_of`, `back_from`: prices kept for a stretch of days) on the
databases it meets: a hub's at the step before, with prices waiting in it; one from before the migrations
(every step in one start); and one that has the columns already and no record of the step, which is what the
suite's own tests leave when they make room (docs/migrations.md, "Tests"). And the menu's store on a database
the step has not reached (a standby whose primary has not been updated yet), and on one that takes no writes.
What the columns are for is in tests/menu/test_prices_ahead_last_day.py."""

from __future__ import annotations

from datetime import date
from typing import Any

import pytest

from pos import migrations
from pos.menu import ahead
from pos.menu.ahead import Kept
from pos.menu.defs import ReadOnlyError
from pos.menu.service import load_definitions
from pos.menu.store import MenuStore
from pos.migrations import MIGRATIONS, m011_prices_ahead_last_day

from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

TEN = MIGRATIONS[:10]
"""The steps before this one: the hub as the update before left it."""

ELEVEN = MIGRATIONS[:11]
"""The steps up to this one: what this file is about, whatever comes after it."""

TABLE = "prices_ahead"
COLUMNS = [(TABLE, "ends_on"), (TABLE, "back_of"), (TABLE, "back_from")]

EVE = date(2026, 12, 31)
LAST = date(2027, 1, 1)
AFTER = date(2027, 1, 2)
QUART = {"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}

WAITING = """
INSERT INTO prices_ahead (starts_on, saved_by, prices) VALUES
    ('2027-01-01', 'Mike (s3)', '[{"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}]'),
    ('2027-02-01', NULL, '[{"kind": "option", "id": "rice:brown", "price": "1.50", "names": {"en": "Brown rice"}}]');
UPDATE prices_ahead SET back_at = now(), back_by = 'Holly (s4)' WHERE starts_on = '2027-02-01';
UPDATE prices_ahead SET changes = '[{"by": "Mike (s3)"}]' WHERE starts_on = '2027-01-01';
"""
"""What the build before wrote: a set that waits and was changed once, and one that was taken back."""


def anything(waiting: Any) -> None:
    """Nothing held against the sets that wait: these tests are about the columns, not the rules."""


def with_the_menu(store: MenuStore) -> MenuStore:
    """The restaurant's example menu in the store, so that a start has a price to change and one to put back
    (the quart of General Tso's is 24.95 on it)."""
    store.save(load_definitions("restaurant"), actor="import")
    return store


def as_it_is(defs: Any, prices: Any) -> Any:
    """A start that puts nothing on the menu: these tests are about the rows of `prices_ahead`."""
    return defs


def without(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The rows as they were before the step: without its columns."""
    return [{key: value for key, value in row.items() if (TABLE, key) not in COLUMNS} for row in rows]


def test_it_is_the_eleventh_step():
    step = MIGRATIONS[10]
    assert (step.version, step.name, step.change) == (11, "prices ahead last day", m011_prices_ahead_last_day.SQL)


def test_a_hub_at_the_step_before_gains_the_columns_and_keeps_every_row(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives, with prices waiting."""
    migrations.migrate(hub_before.url, TEN)
    hub_before.run(WAITING)
    rows, shape = hub_before.everything(), hub_before.shape()
    sets = hub_before.records(TABLE)
    assert len(sets) == 2 and not [column for column in COLUMNS if column in shape["columns"]]

    outcome = migrations.migrate(hub_before.url, ELEVEN)

    assert outcome.applied == (11,) and outcome.version == 11 and outcome.made == frozenset()
    assert hub_before.written()[-1] == (11, "prices ahead last day")
    # the three columns, each of which may be empty and has no value of its own to start from
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert sorted(added) == sorted(COLUMNS)
    assert {key: (value[0], value[2], value[3]) for key, value in added.items()} == {
        (TABLE, "ends_on"): ("date", "YES", None),
        (TABLE, "back_of"): ("bigint", "YES", None),
        (TABLE, "back_from"): ("date", "YES", None),
    }
    same_shape({**after, "columns": {k: v for k, v in after["columns"].items() if k not in COLUMNS}}, shape)
    # every set is the set it was, waiting or taken back, changed or not, and none has a last day
    now = hub_before.records(TABLE)
    assert without(now) == sets
    assert [(row["ends_on"], row["back_of"], row["back_from"]) for row in now] == [(None, None, None)] * 2
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table != TABLE}
    assert others == {table: found for table, found in rows.items() if table != TABLE}


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, ELEVEN)
    hub_before.run(WAITING)
    hub_before.run("UPDATE prices_ahead SET ends_on = '2027-01-03' WHERE starts_on = '2027-01-01'")
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, ELEVEN)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, ELEVEN)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11), 11)
    assert not [column for column in COLUMNS if column not in hub_before.shape()["columns"]]
    assert hub_before.records(TABLE) == []


def test_a_database_that_has_the_columns_and_no_record_of_the_step_takes_it_and_keeps_what_they_hold(scratch: Scratch):
    """The suite's tests make room by dropping a store's tables with `schema_migrations`: every step then
    runs again on a database whose other tables are as they were. The step must stand that, and must leave
    a last day and the prices that come back alone."""
    store = with_the_menu(MenuStore(scratch.url))
    try:
        kept = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
        assert store.ahead_start(EVE, None, ahead.applied) == kept
        (back,) = store.ahead_waiting()
    finally:
        store.close()
    assert (kept.last, back.back_from, back.day) == (LAST, EVE, AFTER)
    sets = scratch.records(TABLE)
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, ELEVEN)
    assert outcome.applied == (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11) and outcome.made == frozenset()
    assert scratch.records(TABLE) == sets
    assert [(row["ends_on"], row["back_of"], row["back_from"]) for row in sets] == [
        ("2027-01-01", None, None),
        (None, kept.id, "2026-12-31"),
    ]
    assert [(row["starts_on"], row["prices"][0]["price"]) for row in sets] == [
        ("2026-12-31", "27.45"),
        ("2027-01-02", "24.95"),
    ]


def test_a_new_database_has_the_columns_from_the_start(scratch: Scratch):
    migrations.migrate(scratch.url)
    assert not [column for column in COLUMNS if column not in scratch.shape()["columns"]]


def test_what_the_build_before_keeps_has_no_last_day(scratch: Scratch):
    """After `hubctl rollback` the build before writes to the database of this one, and knows of no such
    columns: what it keeps has none of the three, and this build reads it as a set that stays."""
    migrations.migrate(scratch.url, ELEVEN)
    scratch.run(WAITING)  # an INSERT that names none of them, as the build before makes it
    store = MenuStore(scratch.url)
    try:
        (waits,) = store.ahead_waiting()
        assert (waits.day, waits.saved_by, waits.last, waits.back_from) == (date(2027, 1, 1), "Mike (s3)", None, None)
        assert store.ahead_start(date(2027, 1, 1), None, ahead.applied) == waits
        assert store.ahead_waiting() == [] and store.ahead_backs() == {}  # it started, and nothing comes back
    finally:
        store.close()
    assert len(scratch.records(TABLE)) == 2


def test_a_last_day_is_written_with_the_set_and_none_where_none_is_kept(scratch: Scratch):
    store = MenuStore(scratch.url)
    try:
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
        stays = store.ahead_keep(date(2027, 2, 1), "Mike (s3)", [QUART], check=anything)
        assert (held.last, held.back_from, stays.last, stays.back_from) == (LAST, None, None, None)
        assert store.ahead_waiting() == [held, stays]
    finally:
        store.close()
    assert [(row["ends_on"], row["back_of"], row["back_from"]) for row in scratch.records(TABLE)] == [
        ("2027-01-01", None, None),
        (None, None, None),
    ]


def test_a_change_writes_the_last_day_it_names_and_leaves_the_one_it_does_not(scratch: Scratch):
    def to(last: str | None) -> Any:
        def change(kept: Kept) -> tuple[date, list[dict[str, Any]], dict[str, Any] | None]:
            was = kept.last.isoformat() if kept.last is not None else None
            return kept.day, [dict(row) for row in kept.prices], {"last": {"was": was, "now": last}}

        return change

    def moved(kept: Kept) -> tuple[date, list[dict[str, Any]], dict[str, Any] | None]:
        return (
            date(2026, 12, 30),
            [dict(row) for row in kept.prices],
            {"day": {"was": "2026-12-31", "now": "2026-12-30"}},
        )

    store = MenuStore(scratch.url)
    try:
        kept = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything)
        given = store.ahead_change(kept.id, "Holly (s4)", to("2027-01-01"))
        assert isinstance(given, Kept) and given.last == LAST
        assert scratch.records(TABLE)[0]["ends_on"] == "2027-01-01"
        other = store.ahead_change(kept.id, "Holly (s4)", moved)  # a change that names no last day
        assert isinstance(other, Kept) and (other.day, other.last) == (date(2026, 12, 30), LAST)
        assert scratch.records(TABLE)[0]["ends_on"] == "2027-01-01"
        dropped = store.ahead_change(kept.id, "Mike (s3)", to(None))
        assert isinstance(dropped, Kept) and dropped.last is None
    finally:
        store.close()
    (row,) = scratch.records(TABLE)
    assert row["ends_on"] is None and [sorted(entry) for entry in row["changes"]] == [
        ["at", "by", "last"],
        ["at", "by", "day"],
        ["at", "by", "last"],
    ]


def test_a_menu_the_step_has_not_reached_is_read_with_no_last_day_anywhere(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads `prices_ahead` without the
    columns for a moment (here they are taken away under a running store to stand for that moment). What
    waits is read as it is, as sets that stay, and no question fails."""
    store = MenuStore(scratch.url)
    try:
        waits = store.ahead_keep(date(2027, 2, 1), "Mike (s3)", [QUART], check=anything)
        scratch.run(f"UPDATE {TABLE} SET started_at = now(), started_save = 7 WHERE id = {waits.id}")
        still = store.ahead_keep(date(2027, 3, 1), "Mike (s3)", [QUART], check=anything)
        scratch.run(f"ALTER TABLE {TABLE} DROP COLUMN ends_on, DROP COLUMN back_of, DROP COLUMN back_from")
        assert store.ahead_waiting() == [still] and (still.last, still.back_from) == (None, None)
        assert store.ahead_backs() == {} and store.ahead_starts() == {7: waits.saved_at}
        assert store.ahead_due(date(2027, 3, 1)) is True
        # the step arrives: a last day is kept with the next set
        scratch.run(m011_prices_ahead_last_day.SQL)
        assert store.ahead_back(still.id, "Mike (s3)") == "back"
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
        assert store.ahead_waiting() == [held] and held.last == LAST
    finally:
        store.close()


def test_the_saves_that_put_prices_back_are_told_with_the_day_their_stretch_began(scratch: Scratch):
    store = with_the_menu(MenuStore(scratch.url))
    try:
        assert store.ahead_backs() == {}
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
        plain = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything)
        assert store.ahead_start(EVE, None, ahead.applied) == held
        assert store.ahead_start(EVE, None, ahead.applied) == plain  # (it changes nothing now: a start of no save)
        (back,) = store.ahead_waiting()
        assert store.ahead_backs() == {}  # it waits: no save is the end of the stretch yet
        scratch.run(f"UPDATE {TABLE} SET started_at = now(), started_save = id + 100 WHERE id = {back.id}")
        told = store.ahead_backs()
    finally:
        store.close()
    assert told == {back.id + 100: EVE}


def test_a_database_that_takes_no_writes_reads_a_last_day_and_what_comes_back_and_starts_nothing(scratch: Scratch):
    """A standby hub reads what its primary holds, and is refused what would be a write: the hub in charge
    starts a stretch, and keeps its end."""
    writer = with_the_menu(MenuStore(scratch.url))
    try:
        started = writer.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
        assert writer.ahead_start(EVE, None, ahead.applied) == started
        held = writer.ahead_keep(
            date(2027, 2, 13), "Mike (s3)", [{**QUART, "id": "GTC:pint"}], check=anything, last=LAST
        )
    finally:
        writer.close()
    before = scratch.records(TABLE)
    standby = MenuStore(scratch.read_only)
    try:
        back, waits = standby.ahead_waiting()
        assert (back.day, back.back_from, back.last) == (AFTER, EVE, None)
        assert (waits.id, waits.last, waits.back_from) == (held.id, LAST, None)
        with pytest.raises(ReadOnlyError):
            standby.ahead_start(date(2027, 2, 13), None, as_it_is)
        with pytest.raises(ReadOnlyError):
            standby.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
    finally:
        standby.close()
    assert scratch.records(TABLE) == before
