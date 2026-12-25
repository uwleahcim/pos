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
from pos.sync.oplog import OpStore

from ..conftest import T0, make_op
from .conftest import BEFORE, STANDBY, Scratch, a_hub_on, has_followed, needs_database, the_build_before, until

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
    "PgTextStore": "pos.texts_pg",
    "PgWaitStore": "pos.waitlist",
    "PgPushDevices": "pos.push.devices",
    "PgCustomerNotes": "pos.customers",
    "PgCustomersBefore": "pos.customers_before",
    "PgGuestDetails": "pos.guest_details",
    "PgCheckGuests": "pos.check_guests",
    "PgNoteStore": "pos.notes",
    "PgHeldTickets": "pos.printing.held",
    "PgClockStore": "pos.timeclock",
    "PgPrintLog": "pos.printing.log",
    "PgJobStore": "pos.printing.jobs",
    "PgPhotoStore": "pos.identity.photos",
    "PgEnrolledScreens": "pos.identity.screens",
    "PgOrderNumbers": "pos.orders.numbers",
}
"""Every store the hub keeps in PostgreSQL, and the module it lives in."""

MORE = {
    # what a store is made with beside its database: the photos' folder (in the test's own folder, which
    # goes with the test), the order log the numbers look through
    "PgPhotoStore": lambda tmp: (tmp / "photos",),
    "PgOrderNumbers": lambda tmp: (OpStore(),),
}

SOURCE = Path(migrations.__file__).parent.parent

TABLES = set(re.findall(r"^CREATE TABLE (\w+) \(", BEFORE, re.MULTILINE))


def made(name: str, url: str, tmp: Path | None = None) -> Any:
    """The store of that name, by itself, on the database at `url`. `tmp`: the test's own folder, for a
    store that keeps files."""
    more = MORE[name](tmp) if name in MORE else ()
    return getattr(importlib.import_module(STORES[name]), name)(url, *more)


def test_these_are_all_the_stores_there_are():
    """A store that is added takes its hold the same way, and is added to the list above with it."""
    holders = {
        ".".join(path.relative_to(SOURCE.parent).with_suffix("").parts)
        for path in SOURCE.rglob("*.py")
        if "db.pool(" in path.read_text() and path.name != "db.py"
    }
    assert holders == set(STORES.values())
    assert len(STORES) == 30


@pytest.mark.parametrize("name", sorted(STORES))
def test_a_store_made_by_itself_on_an_empty_database_finds_every_table_there(
    scratch: Scratch, tmp_path: Path, name: str
):
    store = made(name, scratch.url, tmp_path)
    try:
        assert scratch.written() == [(step.version, step.name) for step in MIGRATIONS]
        assert TABLES <= scratch.tables()
    finally:
        store.close()
    assert scratch.url not in db._pools  # and it let go of the database as it closed


@pytest.mark.parametrize("name", sorted(STORES))
def test_a_store_starts_on_a_database_that_takes_no_writes_and_makes_nothing_there(
    scratch: Scratch, tmp_path: Path, name: str
):
    """A hub of this build on a database from before the migrations that it may only read (a standby whose
    primary has not been updated yet): every store starts, nothing is made, nothing is written down."""
    scratch.run(BEFORE)
    shape = scratch.shape()
    store = made(name, scratch.read_only, tmp_path)
    try:
        assert migrations.version(scratch.url) == 0
    finally:
        store.close()
    assert scratch.written() == [] and scratch.tables() == TABLES
    assert scratch.shape() == shape


@pytest.mark.parametrize("name", ["PgInbox", "PgTextStore"])
def test_the_inbox_and_the_texts_cannot_be_written_where_the_steps_were_refused(scratch: Scratch, name: str):
    """These two are asked "can you be written?" every few seconds, and answer from memory once they are
    sure of their tables. A database that is no standby and refused its steps is not one to be sure of."""
    scratch.run(BEFORE)
    store = made(name, scratch.read_only)
    try:
        assert store.writable() is False and store.writable() is False
    finally:
        store.close()
    assert scratch.written() == []
    store = made(name, scratch.url)  # and where the steps went in, it can
    try:
        assert store.writable() is True and store.writable() is True
    finally:
        store.close()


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


# A write to a table the database lacks, on a hub that may not write


def _guest(store: Any) -> None:
    from pos.check_guests import CheckGuest

    store.put(CheckGuest("reservation", "r1", "t1", "7815550101", "Ana", T0))


def _who_pays(store: Any) -> None:
    store.pay("reservation", "r1", True, by="Mike")


def _tag(store: Any) -> None:
    store.put("7815550101", ["VIP"], by="Mike", at_ms=T0, name="Ana")


def _name(store: Any) -> None:
    store.rename("7815550101", "Ana Novak")


def _points(store: Any) -> None:
    from pos.point_changes import PointChange

    store.put(PointChange("c1", "7815550101", 5, "birthday", "Mike", "s3", T0))


def _detail(store: Any) -> None:
    store.put("7815550101", {"name": "Ana Novak", "email": ""}, by="Mike", at_ms=T0)


LACKING = {
    # what is written: (the store, what an older primary's database lacks, the write)
    "a guest of a check, no table": ("PgCheckGuests", "DROP TABLE check_guest", _guest),
    "who pays, no column": (
        "PgCheckGuests",
        "ALTER TABLE check_guest DROP COLUMN pays, DROP COLUMN pays_by",
        _who_pays,
    ),
    "a guest's tags, no table": ("PgGuestTags", "DROP TABLE guest_tag", _tag),
    "a guest's tags, no name column": ("PgGuestTags", "ALTER TABLE guest_tag DROP COLUMN name", _tag),
    "a guest's name, no name column": ("PgGuestTags", "ALTER TABLE guest_tag DROP COLUMN name", _name),
    "points by hand, no table": ("PgPointChanges", "DROP TABLE point_change", _points),
    # (no database from before the migrations has this table: there is nothing to take away)
    "a guest's name typed by hand, no table": ("PgGuestDetails", "SELECT 1", _detail),
}

DOORS = [
    "refuses writes",
    pytest.param(
        "a real standby",
        marks=pytest.mark.skipif(not STANDBY, reason="set POS_TEST_STANDBY_URL to a streaming standby"),
    ),
]


@pytest.mark.parametrize("door", DOORS)
@pytest.mark.parametrize("what", sorted(LACKING))
def test_a_write_to_a_table_the_database_lacks_on_a_hub_that_may_not_write_says_so(
    scratch: Scratch, what: str, door: str
):
    """The standby hub of a primary that has not been updated: its database has no such table (or not the
    column), and takes no writes. A screen that tries it must be told that this hub is the standby (503,
    try the other one), as every other write there is. When these stores made their own tables, the
    attempt to make one was refused by the database and that was the answer; now that the migrations make
    them, being told "nothing was applied here" has to be heard, or the write is simply tried again and
    comes back as "no such table": a fault of the hub (500) where there is none."""
    name, older, write = LACKING[what]
    scratch.run(BEFORE)
    scratch.run(older)
    if door == "a real standby":
        assert STANDBY is not None
        following = Scratch(scratch.name, STANDBY)
        assert has_followed(following)
        url = following.url
    else:
        url = scratch.read_only
    shape = scratch.shape()
    store = made(name, url)
    try:
        refused = importlib.import_module(STORES[name]).ReadOnlyError
        for _ in range(2):  # and the same the next time: nothing was remembered wrongly
            with pytest.raises(refused, match="standby"):
                write(store)
    finally:
        store.close()
    assert scratch.written() == [] and scratch.shape() == shape  # and nothing was made or changed


@pytest.mark.parametrize("what", sorted(LACKING))
def test_the_same_write_on_a_hub_that_took_over_brings_the_database_up_to_date_first(
    scratch: Scratch, what: str, monkeypatch
):
    """The other half, as before: the standby was promoted while its hub ran. The first write finds no
    table, the database is brought up to date, and the write is made."""
    name, older, write = LACKING[what]
    scratch.run(BEFORE)
    scratch.run(older)
    with the_build_before(monkeypatch):  # it started as a standby: nothing was applied then
        store = made(name, scratch.url)
    try:
        assert scratch.written() == []
        write(store)
        assert scratch.written() == [(step.version, step.name) for step in MIGRATIONS]
        assert TABLES <= scratch.tables()
    finally:
        store.close()


def test_the_order_log_starts_on_a_database_that_is_up_to_date_and_takes_no_writes(scratch: Scratch):
    """No standby by its own word, at the newest step, set to refuse writes, and its index of the orders
    behind the log (a copy of a hub's database opened to look into, taken between the step and the
    indexing). The store tried to level the index, was refused, and did not start. It starts, says that
    the index is not its to keep, and refuses an order as a standby does."""
    from pos.sync.pgstore import PgOpStore, ReadOnlyError

    writer = PgOpStore(scratch.url, physical=lambda: T0 + 1_000)
    try:
        writer.append([make_op("create", "t1", table=3), make_op("create", "t2", table=4)])
    finally:
        writer.close()
    scratch.run("UPDATE orders SET version = 0 WHERE order_id = 't1'; DELETE FROM orders WHERE order_id = 't2'")
    index = scratch.rows("orders")

    store = PgOpStore(scratch.read_only, physical=lambda: T0 + 2_000)  # (this raised)
    try:
        assert store.role == "primary" and store.schema == MIGRATIONS[-1].version
        assert store._indexed is False and store._ensure_index() is False
        assert len(store.for_order("t1")) == 1 and store.cursor == 2  # the log itself is read as ever
        with pytest.raises(ReadOnlyError):
            store.append([make_op("create", "t3", table=5)])
    finally:
        store.close()
    assert scratch.rows("orders") == index and scratch.run("SELECT count(*) FROM ops") == [(2,)]
    # and through a door that takes writes, the next hub levels the index
    again = PgOpStore(scratch.url, physical=lambda: T0 + 3_000)
    try:
        assert again._indexed and sorted(entry.order_id for entry in again.index()) == ["t1", "t2"]
    finally:
        again.close()


def test_a_pool_opened_in_place_of_one_closed_behind_the_hub_s_back_claims_none_of_its_tables(scratch: Scratch):
    """`Pool.began(table)` tells a store that the table was made just now, by this pool's own migration. A
    pool that was closed from outside (not by its stores letting go) left that note behind, and the pool
    opened in its place handed it on: a store was told its table was new when it was not."""
    first = db.pool(scratch.url)  # which made every table: nobody has asked `began` yet
    first._shared.close()  # closed behind the stores' backs
    second = db.pool(scratch.url)
    try:
        assert second._shared is not first._shared
        assert second.began("held_ticket") is False and second.began("orders") is False
    finally:
        second.close()
        first.close()
    assert scratch.url not in db._pools and scratch.url not in db._made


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
