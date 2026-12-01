"""The stores and the migrations: who brings the tables now that no store makes its own.

A store takes its hold on the database with `pos.db.pool`, and that hold brings the database up to date. So
a store made by itself (a test, a `hubctl` command) finds its tables as the whole hub does; a store made on a
database that takes no writes starts all the same and makes nothing; and the two things that used to hang on
a store having made its table just now still happen (the kitchen's held tickets, below)."""

from __future__ import annotations

import importlib
import re
from pathlib import Path
from typing import Any

import pytest

from pos import db, migrations
from pos.migrations import MIGRATIONS

from ..conftest import T0, make_op
from .conftest import BEFORE, STANDBY, Scratch, a_hub_on, needs_database, the_build_before, until

pytestmark = needs_database

STORES = {
    "PgOpStore": "pos.sync.pgstore",
    "MenuStore": "pos.menu.store",
    "PgAsked": "pos.addresses",
    "PgInbox": "pos.online.inbox",
    "PgKeyStore": "pos.keys",
    "PgSettingStore": "pos.settings",
    "PgRecordingStore": "pos.phones.recordings",
    "PgBookStore": "pos.reservations",
    "PgGuestTags": "pos.guest_tags",
    "PgPointChanges": "pos.point_changes",
    "PgStaffStore": "pos.identity.staff_list",
    "PgFaceStore": "pos.identity.faces",
    "PgTagStore": "pos.identity.tags",
    "PgPreferenceStore": "pos.identity.preferences",
    "PgWasteStore": "pos.waste",
    "PgTextStore": "pos.texts",
    "PgWaitStore": "pos.waitlist",
    "PgPushDevices": "pos.push.devices",
    "PgCustomerNotes": "pos.customers",
    "PgCheckGuests": "pos.check_guests",
    "PgNoteStore": "pos.notes",
    "PgHeldTickets": "pos.printing.held",
    "PgClockStore": "pos.timeclock",
    "PgPrintLog": "pos.printing.log",
}
"""Every store the hub keeps in PostgreSQL, and the module it lives in."""

SOURCE = Path(migrations.__file__).parent.parent

TABLES = set(re.findall(r"^CREATE TABLE (\w+) \(", BEFORE, re.MULTILINE))


def made(name: str, url: str) -> Any:
    """The store of that name, by itself, on the database at `url`."""
    return getattr(importlib.import_module(STORES[name]), name)(url)


def test_these_are_all_the_stores_there_are():
    """A store that is added takes its hold the same way, and is added to the list above with it."""
    holders = {
        ".".join(path.relative_to(SOURCE.parent).with_suffix("").parts)
        for path in SOURCE.rglob("*.py")
        if "db.pool(" in path.read_text() and path.name != "db.py"
    }
    assert holders == set(STORES.values())
    assert len(STORES) == 24


@pytest.mark.parametrize("name", sorted(STORES))
def test_a_store_made_by_itself_on_an_empty_database_finds_every_table_there(scratch: Scratch, name: str):
    store = made(name, scratch.url)
    try:
        assert scratch.written() == [(step.version, step.name) for step in MIGRATIONS]
        assert TABLES <= scratch.tables()
    finally:
        store.close()
    assert scratch.url not in db._pools  # and it let go of the database as it closed


@pytest.mark.parametrize("name", sorted(STORES))
def test_a_store_starts_on_a_database_that_takes_no_writes_and_makes_nothing_there(scratch: Scratch, name: str):
    """A hub of this build on a database from before the migrations that it may only read (a standby whose
    primary has not been updated yet): every store starts, nothing is made, nothing is written down."""
    scratch.run(BEFORE)
    shape = scratch.shape()
    store = made(name, scratch.read_only)
    try:
        assert migrations.version(scratch.url) == 0
    finally:
        store.close()
    assert scratch.written() == [] and scratch.tables() == TABLES
    assert scratch.shape() == shape


def test_two_stores_of_one_hub_bring_the_tables_once_and_the_second_is_told_nothing_new(scratch: Scratch, caplog):
    caplog.set_level("INFO", logger="pos")
    first = made("PgSettingStore", scratch.url)
    second = made("PgCustomerNotes", scratch.url)
    try:
        applied = [record.getMessage() for record in caplog.records if "applied migration" in record.getMessage()]
        assert len(applied) == len(MIGRATIONS) and applied[0].startswith("database schema: applied migration 001")
        said = [record.getMessage() for record in caplog.records if record.name == "pos.db"]
        assert said == [f"database schema: version {MIGRATIONS[-1].version} ({len(MIGRATIONS)} applied just now)"]
    finally:
        first.close()
        second.close()
    caplog.clear()
    again = made("PgSettingStore", scratch.url)  # the hub after a restart
    try:
        assert [record.getMessage() for record in caplog.records if record.name.startswith("pos.")] == [
            f"database schema: version {MIGRATIONS[-1].version}"
        ]
    finally:
        again.close()


def test_a_hub_that_is_given_a_migration_that_fails_does_not_start(scratch: Scratch, monkeypatch):
    """`hubctl update` waits for the hub to answer and goes back to the version before when it does not: a
    hub that came up on a database it could not bring along would be the worse outcome."""
    from pos.migrations import Failed, Migration

    broken = (*MIGRATIONS, Migration(len(MIGRATIONS) + 1, "one that fails", "SELECT 1 / 0"))
    monkeypatch.setattr(migrations, "MIGRATIONS", broken)
    with pytest.raises(Failed, match="one that fails"), a_hub_on(scratch, monkeypatch):
        pass
    assert scratch.url not in db._pools  # and it holds nothing of the database
    assert scratch.written() == [(step.version, step.name) for step in MIGRATIONS]  # the steps before it stay


# What used to hang on a store having made its table this moment


def test_the_kitchen_s_held_tickets_know_the_start_that_made_their_list(scratch: Scratch):
    """The start that brings `held_ticket` is the one that must work out what waits from the orders
    (`PrintService.adopt`): the list was made empty, and the log knows better. Every start after it reads
    the list."""
    from pos.printing.held import PgHeldTickets
    from pos.settings import PgSettingStore

    other = PgSettingStore(scratch.url)  # whichever store of the hub comes first brings the tables
    first = PgHeldTickets(scratch.url)
    second = PgHeldTickets(scratch.url)  # another worker's, or asked again
    try:
        assert first.fresh and not second.fresh
    finally:
        for store in (other, first, second):
            store.close()
    later = PgHeldTickets(scratch.url)  # the hub after a restart
    try:
        assert not later.fresh
    finally:
        later.close()


@pytest.mark.parametrize(("had_the_list", "fresh"), [(False, True), (True, False)], ids=["without it", "with it"])
def test_a_hub_from_before_the_migrations_adopts_its_held_tickets_only_if_it_had_no_list(
    scratch: Scratch, had_the_list: bool, fresh: bool
):
    from pos.printing.held import PgHeldTickets

    scratch.run(BEFORE)
    if not had_the_list:
        scratch.run("DROP TABLE held_ticket")
    held = PgHeldTickets(scratch.url)
    try:
        assert held.fresh is fresh
    finally:
        held.close()


def test_the_order_log_says_which_version_its_database_is_at(scratch: Scratch):
    from pos.sync.oplog import OpStore
    from pos.sync.pgstore import PgOpStore

    store = PgOpStore(scratch.url)
    try:
        assert store.schema == MIGRATIONS[-1].version
    finally:
        store.close()
    assert not hasattr(OpStore(), "schema")  # a hub without a database has no version to tell


# A real standby (a second PostgreSQL that follows the test database; no runner of the checks has one)


@pytest.mark.skipif(not STANDBY, reason="set POS_TEST_STANDBY_URL to a streaming standby of the test database")
def test_a_hub_on_a_standby_starts_reads_and_gets_its_tables_from_the_primary(scratch: Scratch, monkeypatch):
    """Two hubs of this build on a database from before the migrations: the standby's hub starts first and
    reads what is there, makes nothing (it could not); the primary's hub brings the database up to date, and
    the standby has the step as soon as it has followed."""
    import psycopg

    from pos.sync.pgstore import PgOpStore

    assert STANDBY is not None
    following = Scratch(scratch.name, STANDBY)
    scratch.run(BEFORE)
    with the_build_before(monkeypatch):
        orders = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
        try:
            orders.append([make_op("create", "t1", table=3)])
        finally:
            orders.close()

    def followed(what: str, wanted: Any) -> bool:
        try:
            with psycopg.connect(following.url) as conn:
                return conn.execute(what).fetchone()[0] == wanted
        except psycopg.errors.UndefinedTable:
            return False  # the table itself is still on its way

    assert until(lambda: followed("SELECT count(*) FROM ops", 1))
    with a_hub_on(following, monkeypatch) as standby:
        health = standby.get("/health").json()
        assert (health["role"], health["schema"]) == ("replica", 0)
        assert standby.get("/orders/t1").json()["fields"] == {"table": 3}
        outcome = migrations.migrate(following.url)
        assert outcome.skipped == "standby" and outcome.waiting == tuple(step.version for step in MIGRATIONS)
        assert scratch.written() == []

        with a_hub_on(scratch, monkeypatch) as primary:
            assert primary.get("/health").json()["schema"] == MIGRATIONS[-1].version
            assert until(lambda: followed("SELECT count(*) FROM schema_migrations", len(MIGRATIONS)))
            assert standby.get("/health").json()["schema"] == MIGRATIONS[-1].version
            assert migrations.migrate(following.url).current
            assert standby.get("/orders/t1").json()["fields"] == {"table": 3}
