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

A database that restarts, or is away for a while (docs/hub-reliability.md, "The database"; audit of
2026-12-24, part 2, finding 1). PostgreSQL hangs up on every connection when it restarts, and the pool does
not know until it hands one out. So each connection is asked whether it is still there as it is handed out
(`there` in `_open`): one empty question, a tenth of a millisecond. One that is gone takes the others at
rest with it, for the pool by itself takes one dead connection away at a time and waits a second, then two,
before it hands the same caller the next. A call waits `WAIT` seconds for a connection, not the pool's thirty, and is
told then (`psycopg_pool.PoolTimeout`, which `pos.api.database` answers 503 `no_database`). The pool gives a
try for a new connection up after `AGAIN` seconds, where it went on for five minutes with a wait that
doubled between its tries: whoever asks next starts a new try at once, so the hub answers again within
about a second of the database being back, however long it was away. Only the start is patient: the first
hold on a database waits `FIRST` seconds for one that is not there yet.
"""

from __future__ import annotations

import logging
import os
import threading
import time
from collections.abc import Iterator
from contextlib import contextmanager
from contextvars import ContextVar
from typing import Any

from psycopg import Connection, Error
from psycopg.rows import tuple_row
from psycopg_pool import ConnectionPool, PoolTimeout

from . import migrations

log = logging.getLogger(__name__)

LEAST = 2
MOST = 16
"""How many connections the hub keeps open at rest, and how many it opens at the most."""

WAIT = 3.0
"""How many seconds a call waits for a connection when there is none to be had (the database is away, or
every connection is taken), unless the store that asks says its own. Then it is told. The app gives a call
fifteen seconds; a restart of PostgreSQL that is over within this long is not seen by anybody."""

AGAIN = 2.0
"""For how many seconds the pool goes on trying to open one connection that failed: at once, about a second
later, and at the end of this. Less than `WAIT`, so that the last try comes while the call that set it off
still waits; and short, because nothing starts a new try while an old one sleeps."""

FIRST = 30.0
"""How many seconds the first hold on a database waits for one that is not there yet: a hub that starts
with its database, or just before it."""

_ticks = time.monotonic  # a clock that only counts, for the wait at the start (a test hands in its own)
_asked = ConnectionPool.check_connection  # the pool's own question of a connection: one empty statement


class Closed(RuntimeError):
    """A store was asked for something after it was closed."""


_lock = threading.Lock()
_pools: dict[str, tuple[Any, int]] = {}  # database -> its pool, and how many stores hold it
_made: dict[str, set[str]] = {}  # database -> the tables this process's migrations made in it, not yet claimed
_collecting: ContextVar[list[Pool] | None] = ContextVar("pos_db_collecting", default=None)


def _open(source: str) -> Any:
    """The pool of the database at `source`, open."""

    def there(conn: Connection[Any]) -> None:
        """Asks a connection, as it is handed out, whether PostgreSQL is still at its other end. When it is
        not, the others at rest are asked too, each replaced that does not answer, before the pool is told
        about this one (by raising on): the caller's next try is then a connection opened just now."""
        try:
            _asked(conn)
        except Error:
            shared.check()
            raise

    shared = ConnectionPool(
        source,
        min_size=LEAST,
        max_size=most(),
        open=True,
        name="pos",
        kwargs={"row_factory": tuple_row},
        check=there,
        timeout=WAIT,
        reconnect_timeout=AGAIN,
    )
    return shared


def _up_to_date(shared: Any, *, first: bool) -> migrations.Outcome:
    """`pos.migrations.migrate`, which is also the first question a hub asks of its database. The hold that
    opens the pool waits `FIRST` seconds in all for a database that is not there yet, asking again each
    time no connection came within `WAIT`; a store that comes later is told at once, like any call."""
    until = _ticks() + FIRST
    waited = False
    while True:
        try:
            return migrations.migrate(shared)
        except PoolTimeout:
            if not first or _ticks() >= until:
                raise
            if not waited:
                log.warning("database: it does not answer yet; the hub waits up to %d seconds for it", FIRST)
                waited = True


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
                shared = _open(source)
                _pools[source] = (shared, 1)
            else:
                shared = open_one[0]
                _pools[source] = (shared, open_one[1] + 1)
        held = Pool(shared, dsn=source, row_factory=row_factory, timeout=timeout)
        try:
            # outside the lock: it may wait for another program that is at the same thing
            outcome = _up_to_date(shared, first=first)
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
