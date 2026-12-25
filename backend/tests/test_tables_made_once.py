"""Audit of 2026-11-29, 4.2: the online orders' inbox and the texts ask the database whether it can be
written before every round, every few seconds, and each time they made their tables again (`CREATE TABLE IF
NOT EXISTS` and the rest): a lock on the catalog and a write-ahead record for nothing, thousands of times a
day. The tables are made once, when the database can first be written.

Since the migrations (audit 7.2, docs/migrations.md) no store makes a table at all: the database is brought
up to date where the hub takes its hold on it (`pos.db.pool`). These two make sure of it once, the first
time they find the database writable (which is later than the start where the database was a standby then,
and has been promoted since), and remember it only when it is so."""

from __future__ import annotations

from contextlib import contextmanager
from typing import Any

import pytest

from pos import migrations
from pos.online.inbox import PgInbox
from pos.texts_pg import PgTextStore


class Answer:
    def __init__(self, rows: list[tuple[Any, ...]]) -> None:
        self.rows = rows

    def fetchone(self) -> tuple[Any, ...] | None:
        return self.rows[0] if self.rows else None

    def fetchall(self) -> list[tuple[Any, ...]]:
        return self.rows


class Database:
    """Stands in for the pool and the database behind it: remembers what it was told to do."""

    def __init__(self, *, standby: bool = False) -> None:
        self.standby = standby
        self.told: list[str] = []

    @contextmanager
    def connection(self, timeout: float | None = None):
        yield self

    def execute(self, sql: Any, args: Any = ()) -> Answer:
        said = " ".join(str(sql).split())
        self.told.append(said)
        if said.startswith("SELECT NOT pg_is_in_recovery()"):
            # the texts' other way of asking (`PgTextStore._true_up`): whether it takes writes, said as yes
            return Answer([(not self.standby,)])
        if "pg_is_in_recovery" in said:
            return Answer([(self.standby,)])
        if "FROM text_thread" in said:
            return Answer([])  # no conversation is behind its texts: there are none
        return Answer([(1,)])

    def made(self) -> int:
        """How many times it was told to make or change a table: a store never does."""
        return sum(1 for said in self.told if said.startswith(("CREATE", "ALTER")))


class Migrating:
    """Stands in for `pos.migrations.migrate`: counts the times a store asked for the database to be brought
    up to date, fails as often as it is told to, and can find a database that takes no writes after all."""

    def __init__(self) -> None:
        self.asked = 0
        self.fails = 0
        self.refused = False

    def __call__(self, pool: Any, steps: Any = None) -> migrations.Outcome:
        self.asked += 1
        if self.fails:
            self.fails -= 1
            raise OSError("the database went away")
        if self.refused:
            return migrations.Outcome(0, 1, waiting=(1,), skipped="read_only")
        return migrations.Outcome(1, 1, applied=(1,))


@pytest.fixture
def migrating(monkeypatch):
    stand_in = Migrating()
    monkeypatch.setattr(migrations, "migrate", stand_in)
    return stand_in


STORES = pytest.mark.parametrize("kind", [PgInbox, PgTextStore], ids=["online orders", "texts"])


@STORES
def test_asked_whether_it_can_be_written_a_store_makes_no_table_and_is_sure_of_its_tables_once(kind, migrating):
    database = Database()
    store = kind(database)
    told = len(database.told)
    for _ in range(50):
        assert store.writable() is True
    # once, at the first look: that the hold on the database did bring its tables; never again after
    assert database.made() == 0 and migrating.asked == 1
    assert len(database.told) == told + 50  # one question each time: whether this database takes writes


@STORES
def test_a_database_that_refused_its_steps_at_the_start_is_not_taken_for_ready(kind, migrating):
    """No standby by its own word, and the hold on it could apply nothing: it is set to refuse writes, or
    it is a pool that was handed in and nobody brought up to date, or it was a standby until the moment
    after the hold was taken. "Not a standby" was read as "its tables are there", and remembered: the store
    said it could be written from then on, and never asked for the tables again."""
    database = Database()  # standby=False
    migrating.refused = True  # the migrations were refused
    store = kind(database)
    assert store.writable() is False and store.writable() is False
    assert migrating.asked == 2  # asked each time, for as long as it is not so
    migrating.refused = False
    assert store.writable() is True and store.writable() is True
    assert migrating.asked == 3 and database.made() == 0


@STORES
def test_a_standby_promoted_while_the_hub_runs_is_brought_up_to_date_then_and_once(kind, migrating):
    database = Database(standby=True)
    store = kind(database)
    assert store.writable() is False and store.writable() is False
    assert migrating.asked == 0  # a standby is written by its primary alone
    database.standby = False  # promoted: this hub takes the orders and the texts now
    assert store.writable() is True
    assert migrating.asked == 1
    for _ in range(10):
        assert store.writable() is True
    assert migrating.asked == 1 and database.made() == 0


@STORES
def test_a_database_that_could_not_be_brought_up_to_date_is_tried_again_the_next_time(kind, migrating):
    database = Database(standby=True)
    store = kind(database)
    database.standby = False
    migrating.fails = 1
    assert store.writable() is False  # nothing can be written down yet
    assert store.writable() is True
    assert migrating.asked == 2
    assert store.writable() is True and migrating.asked == 2


@STORES
def test_a_database_that_takes_no_writes_after_all_cannot_be_written_and_is_asked_again(kind, migrating):
    database = Database(standby=True)
    store = kind(database)
    database.standby = False
    migrating.refused = True  # no standby by its own word, and set to refuse writes
    assert store.writable() is False and store.writable() is False
    migrating.refused = False
    assert store.writable() is True and store.writable() is True
    assert migrating.asked == 3


@STORES
def test_a_database_that_went_back_to_standby_cannot_be_written(kind, migrating):
    database = Database()
    store = kind(database)
    assert store.writable() is True
    database.standby = True
    assert store.writable() is False
    database.standby = False
    assert store.writable() is True and migrating.asked == 1  # its tables are still there: not asked again
