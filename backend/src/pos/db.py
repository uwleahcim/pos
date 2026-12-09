"""The hub's one way into PostgreSQL.

Every store that keeps something in the database (the order log, the menu, settings, the print log, and
some twenty more) works through the same pool of connections: one pool for each database a process talks
to, opened by the first store that asks and closed when the last one lets go. Each store used to open a
pool of its own, which was two dozen pools, each with a connection held open and threads to mind it.

A store asks with `pool(dsn)` and gets a `Pool`: its own hold on the shared pool. It takes connections from
it as from psycopg's (`with held.connection() as conn`), and `close()` gives the hold up; the shared pool
closes with the last hold. What a store needs of its connections that the others do not, it says when it
asks: rows by name (`row_factory`), or how long it is willing to wait for a connection (`timeout`).

`POS_DB_POOL` sets how many connections the pool may open (`MOST` unless set). PostgreSQL allows a hundred
in all; a hub's own calls are over in a few milliseconds, and a call that finds every connection taken waits
its turn.

Taking a hold is also where the database gets its tables: `pool(dsn)` brings the database up to the newest
migration this build knows before it hands the hold out (`pos.migrations`). On a database that is already
there that is one question; on a standby nothing is changed. No store makes or alters a table itself.
"""

from __future__ import annotations

import logging
import os
import threading
from collections.abc import Iterator
from contextlib import contextmanager
from contextvars import ContextVar
from typing import Any

from psycopg import Connection
from psycopg.rows import tuple_row
from psycopg_pool import ConnectionPool

from . import migrations

log = logging.getLogger(__name__)

LEAST = 2
MOST = 16
"""How many connections the hub keeps open at rest, and how many it opens at the most."""


class Closed(RuntimeError):
    """A store was asked for something after it was closed."""


_lock = threading.Lock()
_pools: dict[str, tuple[Any, int]] = {}  # database -> its pool, and how many stores hold it
_made: dict[str, set[str]] = {}  # database -> the tables this process's migrations made in it, not yet claimed
_collecting: ContextVar[list[Pool] | None] = ContextVar("pos_db_collecting", default=None)


def most() -> int:
    """`POS_DB_POOL`, when it is a number that makes sense; `MOST` otherwise."""
    try:
        return max(LEAST, int(os.environ.get("POS_DB_POOL", "")))
    except ValueError:
        return MOST


class Pool:
    """One store's hold on the pool of its database."""

    def __init__(self, shared: Any, *, dsn: str | None, row_factory: Any = None, timeout: float | None = None) -> None:
        self._shared = shared
        self._dsn = dsn  # None for a pool somebody handed in: theirs, and theirs to close
        self._row_factory = row_factory
        self._timeout = timeout
        self._closed = False

    @property
    def closed(self) -> bool:
        return self._closed

    @contextmanager
    def connection(self, timeout: float | None = None) -> Iterator[Connection[Any]]:
        """A connection for as long as the block runs, as psycopg's pool gives one: committed at its end,
        rolled back if it raised. `timeout` is how long to wait for one when they are all taken (the
        store's own, unless given; psycopg's thirty seconds unless the store said)."""
        if self._closed:
            raise Closed("the store was closed")
        with self._shared.connection(timeout if timeout is not None else self._timeout) as conn:
            if self._row_factory is None:
                yield conn
                return
            was = conn.row_factory
            conn.row_factory = self._row_factory
            try:
                yield conn
            finally:
                conn.row_factory = was  # the next store to get this connection reads rows its own way

    def began(self, table: str) -> bool:
        """Whether `table` was made just now: by a migration this process applied through this database's
        pool. Said once, to the first store that asks: the one that begins a list knows that it cannot hold
        what happened before there was one (`PgHeldTickets.fresh`). Never for a pool that was handed in."""
        if self._dsn is None:
            return False
        with _lock:
            made = _made.get(self._dsn)
            if not made or table not in made:
                return False
            made.discard(table)
            return True

    def close(self) -> None:
        """Gives up the hold. The pool itself closes when no store holds it any more. Twice is once."""
        with _lock:
            if self._closed:
                return
            self._closed = True
            if self._dsn is None:
                return
            held = _pools.get(self._dsn)
            if held is None or held[0] is not self._shared:
                return
            if held[1] > 1:
                _pools[self._dsn] = (held[0], held[1] - 1)
                return
            del _pools[self._dsn]
            _made.pop(self._dsn, None)
        self._shared.close()


def pool(source: str | Any, *, row_factory: Any = None, timeout: float | None = None) -> Pool:
    """A hold on the pool of the database at `source` (its URL), opening the pool if nobody holds it yet. A
    pool handed in instead of a URL is used as it is, and left open when the hold is given up.

    The database at a URL is brought up to the newest migration first (`pos.migrations.migrate`): one
    question of a database that is there already, nothing on a standby. A migration that fails is raised
    (`migrations.Failed`) and the hold is not taken. A pool handed in is its owner's to prepare."""
    if not isinstance(source, str):
        held = Pool(source, dsn=None, row_factory=row_factory, timeout=timeout)
    else:
        with _lock:
            known = _pools.get(source)
            open_one = None if known is None or getattr(known[0], "closed", False) else known
            first = open_one is None
            if open_one is None:
                # what a pool before this one made (one that was closed from outside, not by its stores
                # letting go) is not this one's to tell a store about: `began`
                _made.pop(source, None)
                shared = ConnectionPool(
                    source,
                    min_size=LEAST,
                    max_size=most(),
                    open=True,
                    name="pos",
                    kwargs={"row_factory": tuple_row},
                )
                _pools[source] = (shared, 1)
            else:
                shared = open_one[0]
                _pools[source] = (shared, open_one[1] + 1)
        held = Pool(shared, dsn=source, row_factory=row_factory, timeout=timeout)
        try:
            # outside the lock: it may wait for another program that is at the same thing
            outcome = migrations.migrate(shared)
        except BaseException:
            held.close()
            raise
        if outcome.made:
            with _lock:
                _made.setdefault(source, set()).update(outcome.made)
        if first or outcome.applied:
            log.info("database schema: %s", outcome)
    collecting = _collecting.get()
    if collecting is not None:
        collecting.append(held)
    return held


def whole(value: Any) -> int | None:
    """A column that may hold nothing, as a whole number: nothing stays nothing."""
    return None if value is None else int(value)


@contextmanager
def collecting() -> Iterator[list[Pool]]:
    """Every hold taken inside the block, in the order taken: for whoever builds a hub's stores and has to
    close them again when the hub stops."""
    held: list[Pool] = []
    token = _collecting.set(held)
    try:
        yield held
    finally:
        _collecting.reset(token)


def open_pools() -> int:
    """How many databases this process holds a pool for."""
    with _lock:
        return len(_pools)


def holds() -> int:
    """How many stores hold a pool, over all of them."""
    with _lock:
        return sum(users for _, users in _pools.values())
