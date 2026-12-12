"""Migration 9 (`prices_ahead`, the new prices a manager saved for a day that has not come) on the databases
it meets: a hub's at the step before, with a restaurant's rows in it; one from before the migrations (every
step in one start); a new one; and one that has the table already and no record of the step, which is what
the suite's own tests leave when they make room (docs/migrations.md, "Tests"). And the menu's store on a
database the step has not reached: a standby whose primary has not been updated yet. What the table is for
is in tests/menu/test_prices_ahead_api.py."""

from __future__ import annotations

from datetime import date
from typing import Any

import pytest

from pos import migrations
from pos.menu.ahead import Kept
from pos.menu.defs import ReadOnlyError
from pos.menu.store import MenuStore
from pos.migrations import MIGRATIONS, m009_prices_ahead

from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

EIGHT = MIGRATIONS[:8]
"""The steps before this one: the hub as the update before left it."""

NINE = MIGRATIONS[:9]
"""The steps up to this one: what this file is about, whatever comes after it."""

TABLE = "prices_ahead"

COLUMNS = {
    "id": ("bigint", "NO", None),
    "starts_on": ("date", "NO", None),
    "saved_at": ("timestamp with time zone", "NO", "now()"),
    "saved_by": ("text", "YES", None),
    "prices": ("jsonb", "NO", None),
    "started_at": ("timestamp with time zone", "YES", None),
    "started_save": ("bigint", "YES", None),
    "back_at": ("timestamp with time zone", "YES", None),
    "back_by": ("text", "YES", None),
}

NEW_YEAR = date(2027, 1, 1)
QUART = {"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}}


def anything(waiting: Any) -> None:
    """Nothing held against the sets that wait: these tests are about the table, not the rules."""


def test_it_is_the_ninth_step():
    step = MIGRATIONS[8]
    assert (step.version, step.name, step.change) == (9, "prices ahead", m009_prices_ahead.SQL)


def test_a_hub_at_the_step_before_gains_the_table_and_loses_nothing(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    migrations.migrate(hub_before.url, EIGHT)
    rows, shape = hub_before.everything(), hub_before.shape()
    assert TABLE not in hub_before.tables() and len(hub_before.records("item")) >= 1  # something to lose
    outcome = migrations.migrate(hub_before.url, NINE)
    assert outcome.applied == (9,) and outcome.version == 9 and outcome.made == frozenset({TABLE})
    assert hub_before.written()[-1] == (9, "prices ahead")
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert {key: (value[0], value[2], value[3]) for key, value in added.items()} == {
        (TABLE, name): kind for name, kind in COLUMNS.items()
    }
    assert {key: value for key, value in after["constraints"].items() if key not in shape["constraints"]} == {
        (TABLE, "prices_ahead_pkey"): "PRIMARY KEY (id)"
    }
    assert {name for name in after["indexes"] if name not in shape["indexes"]} == {
        "prices_ahead_pkey",
        "prices_ahead_waiting",
    }
    # the index is of the sets that wait only: the ones a hub looks for at every look for news
    waiting = after["indexes"]["prices_ahead_waiting"]
    assert "(starts_on, id)" in waiting and "started_at IS NULL" in waiting and "back_at IS NULL" in waiting
    others = {part: {k: v for k, v in after[part].items() if k[0] != TABLE} for part in ("columns", "constraints")}
    others["indexes"] = {k: v for k, v in after["indexes"].items() if TABLE not in str(k) + str(v)}
    same_shape({**after, **others}, shape)
    assert hub_before.tables() == set(rows) | {TABLE, "schema_migrations"}
    # no prices wait on the day the step arrives, and no row of any other table moved: not one price
    now = hub_before.everything()
    assert now.pop(TABLE) == [] and now == rows


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, NINE)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, NINE)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, NINE)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4, 5, 6, 7, 8, 9), 9)
    assert TABLE in hub_before.tables() and hub_before.records(TABLE) == []


def test_a_set_is_numbered_by_the_database_and_dated_by_it(scratch: Scratch):
    store = MenuStore(scratch.url)
    try:
        first = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        second = store.ahead_keep(NEW_YEAR, None, [QUART], check=anything)
    finally:
        store.close()
    assert isinstance(first, Kept) and (first.day, first.saved_by, list(first.prices)) == (
        NEW_YEAR,
        "Mike (s3)",
        [QUART],
    )
    assert second.id > first.id and second.saved_by is None and second.saved_at >= first.saved_at
    kept = scratch.records(TABLE)
    assert [(row["id"], row["started_at"], row["started_save"], row["back_at"]) for row in kept] == [
        (first.id, None, None, None),
        (second.id, None, None, None),
    ]


def test_a_database_that_has_the_table_and_no_record_of_the_step_takes_it_and_keeps_its_rows(scratch: Scratch):
    store = MenuStore(scratch.url)
    try:
        store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
    finally:
        store.close()
    kept = scratch.records(TABLE)
    assert len(kept) == 1
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, NINE)
    assert outcome.applied == (1, 2, 3, 4, 5, 6, 7, 8, 9) and outcome.made == frozenset()
    assert scratch.records(TABLE) == kept


def test_a_menu_the_step_has_not_reached_is_read_and_sold_from_with_nothing_waiting(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads the menu on a database with no
    `prices_ahead` for a moment (here the table is taken away under a running store to stand for that
    moment). Nothing waits there and nothing is due, and neither question fails."""
    store = MenuStore(scratch.url)
    try:
        scratch.run(f"DROP TABLE {TABLE}")
        assert store.ahead_waiting() == [] and store.ahead_due(NEW_YEAR) is False and store.ahead_starts() == {}
        # the step arrives: the table is found at the next question
        scratch.run(m009_prices_ahead.SQL)
        kept = store.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
        assert [one.id for one in store.ahead_waiting()] == [kept.id] and store.ahead_due(NEW_YEAR) is True
        assert store.ahead_due(date(2026, 12, 31)) is False
    finally:
        store.close()


def test_a_database_that_takes_no_writes_reads_what_waits_and_keeps_nothing(scratch: Scratch):
    """A standby hub reads what its primary holds, and is refused what would be a write: the hub in charge
    keeps, starts and takes back."""
    writer = MenuStore(scratch.url)
    try:
        kept = writer.ahead_keep(NEW_YEAR, "Mike (s3)", [QUART], check=anything)
    finally:
        writer.close()
    standby = MenuStore(scratch.read_only)
    try:
        assert [one.id for one in standby.ahead_waiting()] == [kept.id] and standby.ahead_due(NEW_YEAR) is True
        with pytest.raises(ReadOnlyError):
            standby.ahead_keep(NEW_YEAR, "Holly (s4)", [QUART], check=anything)
        with pytest.raises(ReadOnlyError):
            standby.ahead_back(kept.id, "Holly (s4)")
    finally:
        standby.close()
    assert [(row["id"], row["back_at"]) for row in scratch.records(TABLE)] == [(kept.id, None)]
