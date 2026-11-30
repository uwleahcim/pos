"""Audit of 2026-11-29, 4.2: the online orders' inbox and the texts ask the database whether it can be
written before every round, every few seconds, and each time they made their tables again (`CREATE TABLE IF
NOT EXISTS` and the rest): a lock on the catalog and a write-ahead record for nothing, thousands of times a
day. The tables are made once, when the database can first be written."""

from __future__ import annotations

from contextlib import contextmanager
from typing import Any

import pytest

from pos.online.inbox import PgInbox
from pos.texts import PgTextStore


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
        self.fails = 0  # how many times making a table fails before it works

    @contextmanager
    def connection(self, timeout: float | None = None):
        yield self

    def execute(self, sql: Any, args: Any = ()) -> Answer:
        said = " ".join(str(sql).split())
        self.told.append(said)
        if "pg_is_in_recovery" in said:
            return Answer([(self.standby,)])
        if said.startswith(("CREATE", "ALTER")) and self.fails:
            self.fails -= 1
            raise OSError("the database went away")
        return Answer([(1,)])

    def made(self) -> int:
        """How many times it was told to make or change a table."""
        return sum(1 for said in self.told if said.startswith(("CREATE", "ALTER")))


STORES = pytest.mark.parametrize("kind", [PgInbox, PgTextStore], ids=["online orders", "texts"])


@STORES
def test_asked_whether_it_can_be_written_a_store_does_not_make_its_tables_again(kind):
    database = Database()
    store = kind(database)
    at_start = database.made()
    assert at_start >= 1
    told = len(database.told)
    for _ in range(50):
        assert store.writable() is True
    assert database.made() == at_start
    assert len(database.told) == told + 50  # one question each time: whether this database takes writes


@STORES
def test_a_standby_promoted_while_the_hub_runs_gets_its_tables_then_and_once(kind):
    database = Database(standby=True)
    store = kind(database)
    assert database.made() == 0
    assert store.writable() is False and store.writable() is False
    assert database.made() == 0  # a standby is written by its primary alone
    database.standby = False  # promoted: this hub takes the orders and the texts now
    assert store.writable() is True
    made = database.made()
    assert made >= 1
    for _ in range(10):
        assert store.writable() is True
    assert database.made() == made


@STORES
def test_tables_that_could_not_be_made_are_tried_again_the_next_time(kind):
    database = Database(standby=True)
    store = kind(database)
    database.standby = False
    database.fails = 1
    assert store.writable() is False  # nothing can be written down yet
    assert store.writable() is True
    made = database.made()
    assert store.writable() is True and database.made() == made


@STORES
def test_a_database_that_went_back_to_standby_cannot_be_written(kind):
    database = Database()
    store = kind(database)
    assert store.writable() is True
    database.standby = True
    assert store.writable() is False
    database.standby = False
    made = database.made()
    assert store.writable() is True and database.made() == made  # its tables are still there
