"""Review of PR #234: the count of what the map services were asked. The count is what keeps the hub inside
what a service gives for nothing in a month, and both of a location's hubs count in the same rows. An asking
that is not made after all is given back (a negative number): given back to a count that never had it (the
database was away when it was counted, and is back), the count went below nothing, and the other hub read
that as room it does not have. And what the database last said was kept in a dictionary that every thread
of the address list read and wrote with nothing held."""

from __future__ import annotations

import threading
from typing import Any

from pos.addresses import Asked, PgAsked

from . import both

DSN = both.DSN
postgres = both.only("postgres")
MONTH = "2026-11"

kept_in = both.versions("map_asked")


def counts() -> Any:
    """One hub's count, of the version whose turn it is."""
    return both.store(Asked, PgAsked)


def test_a_count_never_goes_below_nothing():
    asked = counts()
    assert asked.add("google", MONTH, -3) == 0 and asked.of(MONTH) == {"google": 0}
    assert asked.add("google", MONTH, 2) == 2  # and what is asked next counts from nothing, not from -3
    assert asked.add("google", MONTH, -1) == 1  # an asking given back is still given back
    assert asked.add("google", MONTH, -5) == 0


def test_two_hubs_count_as_one(kept_in):
    asked = counts()
    other = counts() if kept_in == both.POSTGRES else asked  # in memory the two are one process, and one count
    assert asked.add("google", MONTH, 2) == 2 and other.add("google", MONTH, 1) == 3
    assert asked.add("azure", "2026-12", 4) == 4
    assert asked.of(MONTH) == other.of(MONTH) == {"google": 3}
    assert other.add("google", MONTH, -5) == 0 and asked.of(MONTH) == {"google": 0}
    assert asked.of("2026-12") == {"azure": 4} and asked.of("2027-01") == {}


def rows() -> list[tuple[str, int]]:
    import psycopg

    with psycopg.connect(DSN) as conn:
        return conn.execute(
            "SELECT service, asked FROM map_asked WHERE month = %s ORDER BY service", (MONTH,)
        ).fetchall()


@postgres
def test_a_count_in_the_database_never_goes_below_nothing():
    asked = counts()
    assert asked.add("google", MONTH, -3) == 0 and rows() == [("google", 0)]  # no row yet: none below nothing
    assert asked.add("google", MONTH, 2) == 2
    assert asked.add("google", MONTH, -1) == 1 and rows() == [("google", 1)]  # given back: still given back
    assert asked.add("google", MONTH, -5) == 0 and rows() == [("google", 0)]
    assert asked.of(MONTH) == {"google": 0}


class Away:
    """A database that does not answer."""

    def connection(self) -> Any:
        raise OSError("the database went away")

    def close(self) -> None:
        return None


@postgres
def test_an_asking_given_back_to_a_database_that_never_counted_it_leaves_no_room_that_is_not_there():
    asked, other = counts(), counts()
    pool, asked._pool = asked._pool, Away()
    try:
        assert asked.add("google", MONTH, 1) == 1  # counted in this hub's memory: the database was away
    finally:
        asked._pool = pool
    asked.add("google", MONTH, -1)  # the database is back, and the asking is not made after all
    assert rows() == [("google", 0)]
    assert other.of(MONTH) == {"google": 0}  # the other hub: nothing asked, and not one to the good
    assert asked.of(MONTH)["google"] >= 0


class Watched(dict):
    """A dictionary that writes down every look at it and every change made with the lock not held."""

    def __init__(self, lock: threading.Lock) -> None:
        super().__init__()
        self.lock = lock
        self.bare: list[str] = []

    def _seen(self, what: str) -> None:
        if not self.lock.locked():
            self.bare.append(what)

    def get(self, *args: Any) -> Any:
        self._seen("get")
        return super().get(*args)

    def items(self) -> Any:
        self._seen("items")
        return super().items()

    def __getitem__(self, key: Any) -> Any:
        self._seen("read")
        return super().__getitem__(key)

    def __setitem__(self, key: Any, value: Any) -> None:
        self._seen("write")
        super().__setitem__(key, value)


@postgres
def test_what_the_database_last_said_is_read_and_written_under_the_lock():
    asked = counts()
    stored = asked._stored = Watched(asked._lock)
    assert asked.add("google", MONTH, 2) == 2 and asked.add("azure", MONTH, 1) == 1
    assert asked.of(MONTH) == {"google": 2, "azure": 1}
    pool, asked._pool = asked._pool, Away()
    try:  # and when the database does not answer: what it last said is what there is
        assert asked.add("google", MONTH, 1) == 3
        assert asked.of(MONTH) == {"google": 3, "azure": 1}
    finally:
        asked._pool = pool
    assert dict(stored) == {("google", MONTH): 2, ("azure", MONTH): 1}
    assert stored.bare == []
