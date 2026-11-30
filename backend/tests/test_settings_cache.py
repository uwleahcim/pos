"""Audit of 2026-11-29, 4.2: a setting is read from the database once in a while, not every time somebody
wants it. The floor map alone asked for `ticket_skips` once for every dish the kitchen had marked, each a
call to the database, and so did every other screen every two seconds. A setting saved on this hub is in
force here at once; one saved on the location's other hub within a moment."""

from __future__ import annotations

import os
import threading
import uuid
from contextlib import contextmanager
from typing import Any

import pytest
from psycopg import errors

from pos.settings import FRESH_SECONDS, PgSettingStore, ReadOnlyError

from .conftest import T0
from .printing.test_other_stations import CHICKEN, kitchen
from .printing.test_screen import mark, send

DSN = os.environ.get("POS_TEST_DATABASE_URL")


class Answer:
    def __init__(self, rows: list[tuple[Any, ...]]) -> None:
        self.rows = rows

    def fetchone(self) -> tuple[Any, ...] | None:
        return self.rows[0] if self.rows else None


class Database:
    """Stands in for the pool and the database behind it: one table of settings, and it counts the reads."""

    def __init__(self) -> None:
        self.rows: dict[str, dict[str, Any]] = {}
        self.reads: list[str] = []
        self.standby = False
        self.while_reading = lambda key: None

    @contextmanager
    def connection(self, timeout: float | None = None):
        yield self

    def execute(self, sql: str, args: tuple[Any, ...] = ()) -> Answer:
        sql = " ".join(sql.split())
        if "pg_is_in_recovery" in sql:
            return Answer([(self.standby,)])
        if sql.startswith("SELECT data FROM setting"):
            self.reads.append(args[0])
            found = [(dict(self.rows[args[0]]),)] if args[0] in self.rows else []
            self.while_reading(args[0])  # what happens elsewhere before the answer is back
            return Answer(found)
        if sql.startswith("INSERT INTO setting"):
            if self.standby:
                raise errors.ReadOnlySqlTransaction("cannot execute INSERT in a read-only transaction")
            self.rows[args[0]] = dict(args[1].obj)
            return Answer([(dict(self.rows[args[0]]),)])
        return Answer([])


def store(clock: list[float] | None = None) -> tuple[PgSettingStore, Database]:
    database = Database()
    at = clock if clock is not None else [1000.0]
    return PgSettingStore(database, clock=lambda: at[0]), database  # type: ignore[arg-type]


SKIPS = {"screens": [{"device": "bar1", "stations": ["bar"]}]}


def test_a_setting_read_many_times_is_asked_of_the_database_once():
    settings, database = store()
    database.rows["ticket_skips"] = SKIPS
    for _ in range(150):
        assert settings.get("ticket_skips") == SKIPS
    assert database.reads == ["ticket_skips"]


def test_a_setting_nobody_ever_saved_is_remembered_too():
    settings, database = store()
    for _ in range(20):
        assert settings.get("ticket_skips") == {"screens": []}  # the default
    assert database.reads == ["ticket_skips"]


def test_each_setting_is_remembered_by_itself():
    settings, database = store()
    database.rows["ticket_skips"] = SKIPS
    assert settings.get("ticket_skips") == SKIPS and settings.get("desk_phones")["links"] == []
    assert settings.get("ticket_skips") == SKIPS and settings.get("desk_phones")["links"] == []
    assert database.reads == ["ticket_skips", "desk_phones"]


def test_what_is_saved_here_is_in_force_here_at_once_and_is_not_asked_for_again():
    settings, database = store()
    assert settings.get("ticket_skips") == {"screens": []}
    assert settings.put("ticket_skips", SKIPS) == SKIPS
    assert settings.get("ticket_skips") == SKIPS
    assert database.reads == ["ticket_skips"] and database.rows["ticket_skips"] == SKIPS


def test_what_the_other_hub_saved_is_in_force_here_within_a_moment():
    clock = [1000.0]
    settings, database = store(clock)
    assert settings.get("ticket_skips") == {"screens": []}
    database.rows["ticket_skips"] = SKIPS  # saved through the other hub
    clock[0] += FRESH_SECONDS - 0.1
    assert settings.get("ticket_skips") == {"screens": []}
    clock[0] += 0.2
    assert settings.get("ticket_skips") == SKIPS
    assert database.reads == ["ticket_skips", "ticket_skips"]
    assert FRESH_SECONDS <= 5  # a moment, not a while: a manager's change is on every screen about as fast as before


def test_whoever_changes_what_they_were_handed_changes_nobody_elses():
    settings, database = store()
    database.rows["ticket_skips"] = SKIPS
    mine = settings.get("ticket_skips")
    mine["screens"].append({"device": "t9", "stations": ["wok"]})
    mine["screens"][0]["stations"].append("sushi")
    assert settings.get("ticket_skips") == SKIPS
    saved = settings.put("ticket_skips", SKIPS)
    saved["screens"].clear()
    assert settings.get("ticket_skips") == SKIPS


def test_a_save_the_database_refused_leaves_what_is_read_as_it_was():
    settings, database = store()
    database.rows["ticket_skips"] = SKIPS
    assert settings.get("ticket_skips") == SKIPS
    database.standby = True
    with pytest.raises(ReadOnlyError):
        settings.put("ticket_skips", {"screens": []})
    assert settings.get("ticket_skips") == SKIPS


def test_a_read_that_was_under_way_while_a_save_came_in_does_not_bring_the_old_setting_back():
    """One thread asks the database, another saves before the answer is back: the answer is the old setting,
    and it must not be remembered over the new one."""
    settings, database = store()
    database.rows["ticket_skips"] = {"screens": []}

    def saved_meanwhile(key: str) -> None:
        database.while_reading = lambda key: None
        settings.put("ticket_skips", SKIPS)

    database.while_reading = saved_meanwhile
    settings.get("ticket_skips")  # old or new, either is right for the one who asked first
    assert settings.get("ticket_skips") == SKIPS


def test_twenty_screens_asking_at_once_get_the_same_answer():
    settings, database = store()
    database.rows["ticket_skips"] = SKIPS
    answers: list[dict[str, Any]] = []
    together = threading.Barrier(20)

    def ask() -> None:
        together.wait(10)
        for _ in range(50):
            answers.append(settings.get("ticket_skips"))

    threads = [threading.Thread(target=ask) for _ in range(20)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(30)
    assert len(answers) == 1000 and all(answer == SKIPS for answer in answers)
    assert len(database.reads) <= 20  # each thread at the most once, and never again after that


def test_the_floor_map_asks_for_the_screens_settings_once_however_many_dishes_are_ready():
    """`GET /floor` asked for `ticket_skips` once for every dish the kitchen had marked made."""
    settings, database = store()
    c = kitchen("wok", settings=settings)
    for n in range(1, 13):
        send(c, f"o{n}", *([CHICKEN] * 5), table=str(n), order_type="dine_in")
        mark(c, f"o{n}", "wok", *(f"L0-{d}" for d in range(1, 6)), at=60)
    database.reads.clear()
    settings.forget()  # as when the moment is over: the next one to ask reads the database
    status = c.get("/floor").json()["status"]
    assert sum(check.get("ready", 0) for checks in status.values() for check in checks) == 60
    assert all(check.get("ready_ms") == T0 + 60 for checks in status.values() for check in checks)
    assert database.reads.count("ticket_skips") == 1


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_on_postgresql_two_hubs_of_one_database_agree_within_a_moment():
    key = f"test-{uuid.uuid4().hex[:8]}"
    clock = [1000.0]
    here, there = PgSettingStore(DSN, clock=lambda: clock[0]), PgSettingStore(DSN, clock=lambda: clock[0])
    try:
        assert here.get(key) == {} and there.get(key) == {}
        assert here.put(key, {"on": True}) == {"on": True}
        assert here.get(key) == {"on": True}  # at once, where it was saved
        assert there.get(key) == {}  # the other hub still has its own for a moment
        clock[0] += FRESH_SECONDS + 0.1
        assert there.get(key) == {"on": True}
    finally:
        with here._pool.connection() as conn:
            conn.execute("DELETE FROM setting WHERE key = %s", (key,))
        here.close()
        there.close()
