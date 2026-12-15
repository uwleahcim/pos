"""Migration 12 (`prices_ahead.name`: what prices kept for a day are called) on the databases it meets: a
hub's at the step before, with prices waiting, running and ended in it; one from before the migrations
(every step in one start); and one that has the column already and no record of the step, which is what the
suite's own tests leave when they make room (docs/migrations.md, "Tests"). And the menu's store on a database
the step has not reached (a standby whose primary has not been updated yet), and on one that takes no writes.
What a name is for is in tests/menu/test_prices_ahead_name.py."""

from __future__ import annotations

from datetime import date
from typing import Any

import pytest

from pos import migrations
from pos.menu import ahead
from pos.menu.defs import ReadOnlyError
from pos.menu.service import load_definitions
from pos.menu.store import MenuStore
from pos.migrations import MIGRATIONS, m012_prices_ahead_name

from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

ELEVEN = MIGRATIONS[:11]
"""The steps before this one: the hub as the update before left it."""

TWELVE = MIGRATIONS[:12]
"""The steps up to this one: what this file is about, whatever comes after it."""

TABLE = "prices_ahead"
COLUMN = (TABLE, "name")

EVE = date(2026, 12, 31)
LAST = date(2027, 1, 1)
AFTER = date(2027, 1, 2)
NAME = "New Year's Eve"
QUART = {"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}
PINT = {**QUART, "id": "GTC:pint", "names": {"en": "Pint"}}

KEPT = """
INSERT INTO prices_ahead (starts_on, saved_by, prices) VALUES
    ('2027-02-01', 'Mike (s3)', '[{"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}]'),
    ('2027-03-01', NULL, '[{"kind": "option", "id": "rice:brown", "price": "1.50", "names": {"en": "Brown rice"}}]');
INSERT INTO prices_ahead (starts_on, saved_by, prices, ends_on) VALUES
    ('2026-12-31', 'Mike (s3)', '[{"kind": "size", "id": "GTC:pint", "price": "15.00", "names": {"en": "Pint"}}]',
     '2027-01-01');
UPDATE prices_ahead SET started_at = now(), started_save = 7 WHERE starts_on = '2026-12-31';
INSERT INTO prices_ahead (starts_on, saved_by, prices, back_of, back_from)
    SELECT '2027-01-02', saved_by, '[{"kind": "size", "id": "GTC:pint", "price": "13.95", "names": {"en": "Pint"}}]',
           id, starts_on FROM prices_ahead WHERE starts_on = '2026-12-31';
UPDATE prices_ahead SET back_at = now(), back_by = 'Holly (s4)' WHERE starts_on = '2027-03-01';
UPDATE prices_ahead SET changes = '[{"by": "Mike (s3)"}]' WHERE starts_on = '2027-02-01';
"""
"""What the build before wrote: a set that waits and was changed once, one that was taken back, a stretch
that runs, and the prices that come back after it."""


def anything(waiting: Any) -> None:
    """Nothing held against the sets that wait: these tests are about the column, not the rules."""


def with_the_menu(store: MenuStore) -> MenuStore:
    """The restaurant's example menu in the store, so that a start has a price to change and one to put back
    (the quart of General Tso's is 24.95 on it)."""
    store.save(load_definitions("restaurant"), actor="import")
    return store


def without(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The rows as they were before the step: without its column."""
    return [{key: value for key, value in row.items() if key != "name"} for row in rows]


def names(scratch: Scratch) -> list[tuple[str, str | None]]:
    """Every set by the day it starts, with its name, in the order they were kept."""
    return [(str(row[0]), row[1]) for row in scratch.run(f"SELECT starts_on, name FROM {TABLE} ORDER BY id")]


def test_it_is_the_twelfth_step():
    step = MIGRATIONS[11]
    assert (step.version, step.name, step.change) == (12, "prices ahead name", m012_prices_ahead_name.SQL)


def test_a_hub_at_the_step_before_gains_the_column_and_keeps_every_row(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives, with prices in it that
    wait, run, come back and were taken back."""
    migrations.migrate(hub_before.url, ELEVEN)
    hub_before.run(KEPT)
    rows, shape = hub_before.everything(), hub_before.shape()
    sets = hub_before.records(TABLE)
    assert len(sets) == 4 and COLUMN not in shape["columns"]

    outcome = migrations.migrate(hub_before.url, TWELVE)

    assert outcome.applied == (12,) and outcome.version == 12 and outcome.made == frozenset()
    assert hub_before.written()[-1] == (12, "prices ahead name")
    # one column, which may be empty and has no value of its own to start from
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert {key: (value[0], value[2], value[3]) for key, value in added.items()} == {COLUMN: ("text", "YES", None)}
    same_shape({**after, "columns": {k: v for k, v in after["columns"].items() if k != COLUMN}}, shape)
    # every set is the set it was, and none has a name: no row was rewritten
    now = hub_before.records(TABLE)
    assert sorted(without(now), key=repr) == sorted(sets, key=repr) and [row["name"] for row in now] == [None] * 4
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table != TABLE}
    assert others == {table: found for table, found in rows.items() if table != TABLE}


def test_run_again_it_is_not_applied_again_and_a_name_stays(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, TWELVE)
    hub_before.run(KEPT)
    hub_before.run("UPDATE prices_ahead SET name = 'New Year''s Eve' WHERE starts_on = '2026-12-31'")
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, TWELVE)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, TWELVE)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12), 12)
    assert COLUMN in hub_before.shape()["columns"] and hub_before.records(TABLE) == []


def test_a_database_that_has_the_column_and_no_record_of_the_step_takes_it_and_keeps_the_names(scratch: Scratch):
    """The suite's tests make room by dropping a store's tables with `schema_migrations`: every step then
    runs again on a database whose other tables are as they were. The step must stand that, and must leave
    every name alone."""
    store = with_the_menu(MenuStore(scratch.url))
    try:
        kept = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST, name=NAME)
        plain = store.ahead_keep(date(2027, 2, 1), "Mike (s3)", [PINT], check=anything)
        assert store.ahead_start(EVE, None, ahead.applied) == kept
    finally:
        store.close()
    assert (kept.name, plain.name) == (NAME, None)
    sets = scratch.records(TABLE)
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, TWELVE)
    assert outcome.applied == (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12) and outcome.made == frozenset()
    assert scratch.records(TABLE) == sets
    assert names(scratch) == [("2026-12-31", NAME), ("2027-02-01", None), ("2027-01-02", NAME)]


def test_a_new_database_has_the_column_from_the_start(scratch: Scratch):
    migrations.migrate(scratch.url)
    assert COLUMN in scratch.shape()["columns"]


def test_what_the_build_before_keeps_has_no_name_and_can_be_given_one(scratch: Scratch):
    """After `hubctl rollback` the build before writes to the database of this one, and knows of no such
    column: what it keeps has no name. This build reads it so, starts and ends it as it would have been,
    and names it when asked."""
    migrations.migrate(scratch.url, TWELVE)
    scratch.run(KEPT)  # INSERTs that name no such column, as the build before makes them
    store = with_the_menu(MenuStore(scratch.url))
    try:
        back, waits = store.ahead_waiting()
        assert (back.day, back.back_from, back.name) == (AFTER, EVE, None)
        assert (waits.day, waits.name) == (date(2027, 2, 1), None)
        (running,) = store.ahead_ran(date(2027, 1, 2), 12)
        assert (running.day, running.last, running.name) == (EVE, LAST, None)
        assert store.ahead_names() == {}
        assert store.ahead_name(back.id, NAME) is True
        assert [(one.id, one.name) for one in store.ahead_waiting()] == [(back.id, NAME), (waits.id, None)]
        assert [one.name for one in store.ahead_ran(date(2027, 1, 2), 12)] == [NAME]
        assert store.ahead_names() == {7: NAME}
    finally:
        store.close()


def test_a_name_is_written_with_the_set_and_none_where_none_is_kept(scratch: Scratch):
    store = MenuStore(scratch.url)
    try:
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST, name=NAME)
        short = store.ahead_keep(date(2027, 2, 1), "Mike (s3)", [PINT], check=anything, name="Winter")
        plain = store.ahead_keep(date(2027, 3, 1), "Mike (s3)", [QUART], check=anything)
        assert (held.name, held.last, short.name, short.last, plain.name) == (NAME, LAST, "Winter", None, None)
        assert store.ahead_waiting() == [held, short, plain]
    finally:
        store.close()
    assert names(scratch) == [("2026-12-31", NAME), ("2027-02-01", "Winter"), ("2027-03-01", None)]


def test_the_prices_that_come_back_are_written_under_the_name_of_the_stretch(scratch: Scratch):
    store = with_the_menu(MenuStore(scratch.url))
    try:
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST, name=NAME)
        plain = store.ahead_keep(EVE, "Mike (s3)", [PINT], check=anything, last=LAST)
        assert store.ahead_start(EVE, None, ahead.applied) == held
        assert store.ahead_start(EVE, None, ahead.applied) == plain
        first, second = store.ahead_waiting()
    finally:
        store.close()
    assert (first.back_from, first.name, second.back_from, second.name) == (EVE, NAME, EVE, None)
    assert names(scratch) == [("2026-12-31", NAME), ("2026-12-31", None), ("2027-01-02", NAME), ("2027-01-02", None)]


def test_naming_names_a_stretch_and_what_comes_back_after_it_and_no_other_set(scratch: Scratch):
    store = with_the_menu(MenuStore(scratch.url))
    try:
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST)
        other = store.ahead_keep(EVE, "Mike (s3)", [PINT], check=anything, last=LAST)
        waits = store.ahead_keep(date(2027, 2, 1), "Mike (s3)", [QUART], check=anything)
        assert store.ahead_start(EVE, None, ahead.applied) == held
        assert store.ahead_start(EVE, None, ahead.applied) == other
        back, other_back, _ = store.ahead_waiting()
        before = without(scratch.records(TABLE))
        # from the stretch
        assert store.ahead_name(held.id, NAME) is True
        assert names(scratch) == [
            ("2026-12-31", NAME),
            ("2026-12-31", None),
            ("2027-02-01", None),
            ("2027-01-02", NAME),
            ("2027-01-02", None),
        ]
        # from the prices that come back after the other one
        assert store.ahead_name(other_back.id, "Second") is True
        assert [called for _, called in names(scratch)] == [NAME, "Second", None, NAME, "Second"]
        # a set that neither ends anything nor is ended is named alone, and a name is taken away alone
        assert store.ahead_name(waits.id, "Winter") is True and store.ahead_name(back.id, None) is True
        assert [called for _, called in names(scratch)] == [None, "Second", "Winter", None, "Second"]
        # no day, no price and no change of any set is another for all of that
        assert without(scratch.records(TABLE)) == before
        # one that was taken back is no set any more, and one that never was is none
        assert store.ahead_back(waits.id, "Mike (s3)") == "back"
        assert store.ahead_name(waits.id, "Spring") is False and store.ahead_name(waits.id + 1000, "x") is False
        assert [called for _, called in names(scratch)] == [None, "Second", "Winter", None, "Second"]
    finally:
        store.close()


def test_a_menu_the_step_has_not_reached_is_read_with_no_name_anywhere(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads `prices_ahead` without the
    column for a moment (here it is taken away under a running store to stand for that moment). What waits
    is read as it is, with no name, a set with no name is kept as ever, and no question fails."""
    store = with_the_menu(MenuStore(scratch.url))
    try:
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST, name=NAME)
        scratch.run(f"ALTER TABLE {TABLE} DROP COLUMN name")
        (waits,) = store.ahead_waiting()
        assert (waits.id, waits.name, waits.last) == (held.id, None, LAST)
        assert store.ahead_names() == {} and store.ahead_name(held.id, NAME) is False
        plain = store.ahead_keep(date(2027, 2, 1), "Mike (s3)", [PINT], check=anything)
        assert plain.name is None
        # a stretch starts, and the prices that come back are kept, with no column to name them in
        assert store.ahead_start(EVE, None, ahead.applied) == waits
        back, _ = store.ahead_waiting()
        assert (back.back_from, back.name) == (EVE, None)
        # the step arrives: the next name is kept, for the stretch and what comes back after it
        scratch.run(m012_prices_ahead_name.SQL)
        assert store.ahead_name(held.id, NAME) is True
        assert [(one.id, one.name) for one in store.ahead_waiting()] == [(back.id, NAME), (plain.id, None)]
    finally:
        store.close()


def test_the_saves_of_named_prices_are_told_with_the_name(scratch: Scratch):
    store = with_the_menu(MenuStore(scratch.url))
    try:
        assert store.ahead_names() == {}
        held = store.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST, name=NAME)
        plain = store.ahead_keep(EVE, "Mike (s3)", [PINT], check=anything)
        assert store.ahead_names() == {}  # they wait: no save was their start yet
        assert store.ahead_start(EVE, None, ahead.applied) == held
        assert store.ahead_start(EVE, None, ahead.applied) == plain
        starts = store.ahead_starts()
        (first,) = [save for save, kept_at in starts.items() if kept_at == held.saved_at]
        assert store.ahead_names() == {first: NAME}  # the start of the stretch; the plain start has no name
        (back,) = store.ahead_waiting()
        assert store.ahead_start(AFTER, None, ahead.applied) == back
        told = store.ahead_names()
        assert sorted(told.values()) == [NAME, NAME] and set(told) == set(store.ahead_backs()) | {first}
    finally:
        store.close()


def test_a_database_that_takes_no_writes_reads_a_name_and_names_nothing(scratch: Scratch):
    """A standby hub reads what its primary holds, and is refused what would be a write: the hub in charge
    names prices."""
    writer = with_the_menu(MenuStore(scratch.url))
    try:
        held = writer.ahead_keep(EVE, "Mike (s3)", [QUART], check=anything, last=LAST, name=NAME)
    finally:
        writer.close()
    before = scratch.records(TABLE)
    standby = MenuStore(scratch.read_only)
    try:
        (waits,) = standby.ahead_waiting()
        assert (waits.id, waits.name) == (held.id, NAME)
        with pytest.raises(ReadOnlyError):
            standby.ahead_name(held.id, "NYE")
        with pytest.raises(ReadOnlyError):
            standby.ahead_name(held.id, None)
        with pytest.raises(ReadOnlyError):
            standby.ahead_keep(date(2027, 2, 1), "Mike (s3)", [PINT], check=anything, name="Winter")
    finally:
        standby.close()
    assert scratch.records(TABLE) == before
