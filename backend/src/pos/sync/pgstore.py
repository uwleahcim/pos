"""The operation log in PostgreSQL: the same store as `OpStore`, surviving restarts.

One table, `ops`, holds every operation in arrival order. `seq` is dense (1, 2, 3, ...) so the cursor a
peer keeps is simply the last `seq` it has seen, exactly as with the in-memory store. Appends take a
short advisory lock so two API workers cannot hand out the same `seq`.

A second table, `orders`, is the index of the log: one row per order with where it stands, when it was
opened and last changed, and how far its history goes. It is written in the same transaction as the
operations, so it is never behind them, and a standby gets it with the rest of the database. The screens ask
for the open orders every two seconds: with the index that is one small query and no replay while nothing
changed, where reading the log itself meant replaying every order ever taken (0.2 s after one day of
service, 8 s after a month, measured 2026-11-12). A database written before the index existed is indexed
when the hub starts.

A write that is held up (docs/hub-reliability.md, "A write that is held up"; shift test of 2026-12-25,
faults, finding 1). Something holds up one write for a while: a second program at the database, a session
somebody left open, a disk that stalls. The write waited for as long as it took, with a connection of the
pool in its hand, and every write the screens sent meanwhile waited behind it with another, until none was
left for a read: the hub answered nothing, `/health` included, while its database answered reads the whole
time. So the log is written by one write of this hub at a time (`Turn`), a write waits `db.WAIT` seconds
and no longer, and one that is given up is told so (`StuckError`), with nothing of it in the log.
"""

from __future__ import annotations

import logging
import threading
import time
from collections.abc import Callable, Iterable, Iterator, Sequence
from contextlib import contextmanager
from typing import Any

from psycopg import OperationalError, errors
from psycopg.types.json import Jsonb

from .. import db, migrations
from .hlc import HLC
from .oplog import (
    KINDS,
    MAX_DRIFT_MS,
    OP_VERSION,
    Carries,
    ClockDriftError,
    NewerOpError,
    Op,
    OrderEntry,
    OrderState,
    Owed,
    ahead,
    numbers_of,
    owed_for,
    replay,
)
from .views import Views

log = logging.getLogger(__name__)

_UNINDEXED = """
SELECT o.order_id
FROM (SELECT order_id, MAX(seq) AS seq FROM ops GROUP BY order_id) o
LEFT JOIN orders r ON r.order_id = o.order_id
WHERE r.order_id IS NULL OR r.version <> o.seq
ORDER BY o.order_id
"""

_INDEX = """
INSERT INTO orders (order_id, status, first_ms, last_ms, version, tip, phone, promised_ms)
VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
ON CONFLICT (order_id) DO UPDATE SET status = EXCLUDED.status, first_ms = EXCLUDED.first_ms,
    last_ms = EXCLUDED.last_ms, version = EXCLUDED.version, tip = EXCLUDED.tip, phone = EXCLUDED.phone,
    promised_ms = EXCLUDED.promised_ms
"""

_ENTRY = "order_id, status, first_ms, last_ms, version, tip, phone, promised_ms"

_NUMBERS = """
SELECT phone, COUNT(*), MAX(first_ms)
FROM orders
WHERE phone <> '' AND status <> 'void' AND first_ms IS NOT NULL
GROUP BY phone
"""
"""What `numbers_of` says of the orders, counted by the database."""

_APPEND_LOCK = 7_031  # advisory lock key: one appender at a time on this database

_COLUMNS = "op_id, order_id, hlc_wall, hlc_counter, hlc_node, device, kind, data"
"""An operation's columns since migration 1. Its version (`v`, migration 7) is asked for beside them where
the database has the column (`PgOpStore._columns`)."""

_LOOK_AGAIN = 30.0
"""Seconds between two looks for the column `v`, or for the table `ops_owed`, on a database that did not
have it: a standby whose primary has not been updated yet gets it from there, in its own time."""

_OWED = "batch, op_ids, orders, parts, at_ms, tries"


def _row_to_owed(row: tuple[Any, ...]) -> Owed:
    batch, op_ids, orders, parts, at_ms, tries = row
    return Owed(str(batch), tuple(op_ids), tuple(orders), tuple(parts), int(at_ms), int(tries))


def _row_to_op(row: tuple[Any, ...]) -> Op:
    op_id, order_id, wall, counter, node, device, kind, data, v = row
    return Op(op_id=op_id, order_id=order_id, hlc=HLC(wall, counter, node), device=device, kind=kind, data=data, v=v)


class ReadOnlyError(RuntimeError):
    """This database is a standby: it serves reads, and writes go to the primary (or wait for a promotion)."""


class StuckError(OperationalError):
    """The log did not take a write in time, and nothing of the write is in it: whoever sent it sends it
    again (the API answers 503 `not_written`, and a screen asks again every three seconds). One of
    psycopg's `OperationalError`s, like a database that is away: what a loop or a route already does about
    a database that did not answer, it does about this."""


class Turn:
    """Whose turn it is to write the log, of the writes of this hub, and whether the log takes writes at all.

    The writers' lock in the database lets one write in at a time, whichever program it is from. The
    writes of one hub used to wait for it there, each with a connection of the pool in its hand: on a busy
    evening half the pool stood waiting, and behind a write that was held up, all of it, with nothing left
    for a read. They wait here now, for their turn (`taken`), and ask for a connection when they have it.
    Nothing is slower for it: the database took one at a time anyway.

    - **A write waits `db.WAIT` seconds**, for its turn here and in the database for a lock somebody else
      holds (`lock_timeout`, which the store sets for the write's own transaction). Then it is given up:
      `StuckError`. Whoever waited behind it is given up with it.
    - **While the log is stuck, one write at a time tries** and every other is told at once, without a wait:
      one connection and one thread are at the lock, however many screens send. The one that tries is one
      that comes and finds nobody at it.
    - **`admit` is the same question asked first**, by a call that holds something for its step while it
      is stored (a counted dish, a fire, a table: `pos.api.ops`). Behind a write that is stuck, or that has
      been at it for longer than `db.WAIT` (held up where no `lock_timeout` reaches, a disk that stalls
      under its commit), the call is told before it holds anything, and before it takes a number of the
      day. A wait for one of those holds never runs out, so the calls behind a write that does not come
      back would otherwise pile up there until the hub had no thread left to answer a read with.
    - **The first write the database answers ends it**: one that goes through, and also one the database
      refused for a reason of its own (a standby): it answered. A write the database did not answer (no
      connection in time, a connection that broke: psycopg's other `OperationalError`s) says nothing
      about the log either way. It goes on to its caller as it came, and the next write tries.

    It is said in the log once when it begins and once when it is over, with how long the log took nothing.
    What is read here without a lock (`stuck`, `_since`) is one value written in one step: a write that
    reads it a moment late waits once more, or tries once more, and is told the same."""

    def __init__(self, ticks: Callable[[], float] = time.monotonic) -> None:
        self._ticks = ticks
        self._lock = threading.Lock()  # held by the write that is at the log
        self._since: float | None = None  # when that write got its turn; None while nobody has it
        self._noting = threading.Lock()  # for `_stuck` alone: it is said once that the log is stuck
        self._stuck: float | None = None  # since when the log has taken nothing, while that is so

    @property
    def stuck(self) -> bool:
        """Whether the last write that tried was given up for the wait, or the one at it is over its time."""
        return self._stuck is not None

    def admit(self) -> None:
        """Raises `StuckError` where a write that came now would only wait behind one that is held up."""
        if not self._lock.locked():
            return  # nobody is at the log: this one tries
        since = self._since  # (None for the instant between a write getting its turn and noting when)
        if self._stuck is not None or (since is not None and self._ticks() - since >= db.WAIT):
            raise self._found(since, "the write before it has not come back")

    @contextmanager
    def taken(self) -> Iterator[None]:
        """This write's turn at the log, for as long as the block runs. `StuckError` where it does not get
        one in time, and for a block the database gave up for the wait (`LockNotAvailable`)."""
        if not self._lock.acquire(blocking=False):
            self.admit()  # behind a write that is stuck there is nothing to wait for
            # somebody is at it, and not for long yet: wait for the turn, as long as a write waits
            since = self._since
            if not self._lock.acquire(timeout=db.WAIT):
                raise self._found(since, "its turn did not come")
            if self._stuck is not None:
                # the write it waited behind was given up meanwhile: so is this one, and whoever comes
                # next and finds nobody at the log tries
                self._lock.release()
                raise self._found(since, "the write before it was given up")
        self._since = since = self._ticks()
        answered = True  # the database took this write, or refused it for a reason of its own
        try:
            yield
        except errors.LockNotAvailable as err:
            answered = False
            raise self._found(since, "the database gave it no lock") from err
        except OperationalError:
            answered = False  # no connection in time, a connection that broke: not a word about the log
            raise
        finally:
            self._since = None
            over = self._over() if answered else None
            self._lock.release()
            if over is not None:
                log.warning("order log: writes go through again, %.0f seconds after the first was held up", over)

    def _found(self, since: float | None, why: str) -> StuckError:
        """The log takes no write just now. Said in the log the first time, with how long the write that
        is held up has been at it (it began at `since`)."""
        now = self._ticks()
        with self._noting:
            first = self._stuck is None
            if first:
                self._stuck = now if since is None else since
        if first:
            log.warning(
                "order log: a write was given up after %.0f seconds (%s). Writes are answered 503 "
                "not_written until one goes through, and the screens send them again; this holds up no read.",
                0.0 if since is None else now - since,
                why,
            )
        return StuckError(f"the order log takes no write just now: {why}")

    def _over(self) -> float | None:
        """The database answered a write: whatever held the log up has let go. For how many seconds the
        log took nothing, when it was stuck; None when it was not."""
        with self._noting:
            since, self._stuck = self._stuck, None
        return None if since is None else self._ticks() - since


class PgOpStore:
    """Same calls as `OpStore`; the API does not know which one it holds."""

    def __init__(self, dsn: str, physical: Callable[[], int] | None = None) -> None:
        self._pool = db.pool(dsn)
        self._physical = physical or (lambda: int(time.time() * 1000))
        self._views = Views()
        self._indexed = False  # the orders table is there and level with the log
        self._versioned = False  # the log has the column `v` (migration 7)
        self._looked = float("-inf")  # when it was last looked for, by the monotonic clock
        self._owing = False  # the database has the table `ops_owed` (migration 8)
        self._looked_owed = float("-inf")  # when that was last looked for
        self._turn = Turn()  # one write of this hub at the log at a time, and none behind one that is stuck
        self._newest = 0  # the wall-clock part of the newest stamp the log was seen to hold (`_newest_stored`)
        self._newest_to = 0  # how far into the log that was read: the cursor then
        self._newest_lock = threading.Lock()  # the two move together
        if self.role == "primary":
            self._ensure_index()

    @property
    def role(self) -> str:
        """'primary' when this database accepts writes, 'replica' while it streams from another."""
        with self._pool.connection() as conn:
            row = conn.execute("SELECT pg_is_in_recovery()").fetchone()
        return "replica" if row and row[0] else "primary"

    @property
    def schema(self) -> int:
        """The newest migration this database has (`pos.migrations`); 0 for one that has none yet."""
        return migrations.version(self._pool)

    def close(self) -> None:
        self._pool.close()

    def _has_versions(self, conn: Any = None) -> bool:
        """Whether the log keeps each operation's version (the column `v`, migration 7). A standby whose
        primary has not been updated yet has no such column, and no operation that would need one: every
        operation in a log without it is of version 1. Once the column is seen it is there for good; until
        then it is looked for again every `_LOOK_AGAIN` seconds."""
        if self._versioned or time.monotonic() - self._looked < _LOOK_AGAIN:
            return self._versioned
        asked = (
            "SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() "
            "AND table_name = 'ops' AND column_name = 'v'"
        )
        if conn is not None:  # on the connection the caller holds: the pool is not asked for a second one
            found = conn.execute(asked).fetchone()
        else:
            with self._pool.connection() as own:
                found = own.execute(asked).fetchone()
        self._versioned, self._looked = found is not None, time.monotonic()
        return self._versioned

    def _has_owed(self, conn: Any) -> bool:
        """Whether the database has the table of what is still owed for a batch (`ops_owed`, migration 8). A
        database promoted before that step reached it has none: nothing is written down there, and what
        follows a batch is done by the call that stored it or not at all, as it was before the step. Looked
        for as the column `v` is (`_has_versions`), on the connection the caller holds."""
        if self._owing or time.monotonic() - self._looked_owed < _LOOK_AGAIN:
            return self._owing
        found = conn.execute("SELECT to_regclass(current_schema() || '.ops_owed')").fetchone()
        self._owing, self._looked_owed = bool(found and found[0] is not None), time.monotonic()
        return self._owing

    def _columns(self, conn: Any = None) -> str:
        """What a read of the log asks for: an operation's columns and its version, 1 where the log keeps none."""
        return f"{_COLUMNS}, v" if self._has_versions(conn) else f"{_COLUMNS}, 1"

    @property
    def cursor(self) -> int:
        with self._pool.connection() as conn:
            row = conn.execute("SELECT COALESCE(MAX(seq), 0) FROM ops").fetchone()
        return int(row[0]) if row else 0

    def now_ms(self) -> int:
        """The store's wall clock, the one operations are checked against."""
        return self._physical()

    def __contains__(self, op_id: str) -> bool:
        with self._pool.connection() as conn:
            return conn.execute("SELECT 1 FROM ops WHERE op_id = %s", (op_id,)).fetchone() is not None

    def __len__(self) -> int:
        return self.cursor

    def admit(self) -> None:
        """Raises `StuckError` where a write that came now would only wait behind one that is held up
        (`Turn.admit`): asked first by a call that holds something for its step while it is stored."""
        self._turn.admit()

    def append(
        self, ops: Iterable[Op], owes: Sequence[str] = (), number: Callable[[Op, Any], Op] | None = None
    ) -> list[Op]:
        """Store new operations; duplicates are ignored. Returns the ones that were new. What the caller
        `owes` for them is written down in the same transaction (`Owed`): there is no moment at which the
        log has the batch and nothing says what is still to follow it.

        The write has its turn before it asks for a connection, and waits `db.WAIT` seconds for a lock in
        the database (`Turn`): `StuckError` for one that is given up, with nothing of it stored.

        `number` gives an operation what only a stored one may take (a to-go order's number of the day,
        `pos.api.ops.number_orders`): asked about each operation that is new, in the same transaction and
        on its connection, so what it takes there is taken if the operation is stored and not otherwise.
        What it hands back is what is stored and returned."""
        now = self._physical()
        batch = list(ops)
        for op in batch:
            wall = op.hlc.wall_ms
            # the log is asked only about a stamp the clock alone would refuse
            if wall > now + MAX_DRIFT_MS and ahead(wall, now, self._newest_stored(wall)):
                raise ClockDriftError(op, now)
            if op.kind not in KINDS:
                raise ValueError(f"unknown op kind {op.kind!r}")
            if op.v < 1:
                raise ValueError(f"op {op.op_id}: no version {op.v!r}")
            if op.v > OP_VERSION:
                raise NewerOpError(op)
        accepted: list[Op] = []
        try:
            if not self._indexed:
                self._ensure_index()  # a standby promoted since this hub started: the index is its to keep now
            with self._turn.taken(), self._pool.connection() as conn, conn.transaction():
                # for this transaction alone: the connection goes back to the pool without it
                conn.execute("SELECT set_config('lock_timeout', %s, true)", (f"{max(1, int(db.WAIT * 1000))}ms",))
                self._insert(conn, batch, accepted, number)
                if accepted and owes and self._has_owed(conn):
                    owed = owed_for(accepted, owes, now)
                    conn.execute(
                        f"INSERT INTO ops_owed ({_OWED}) VALUES (%s, %s, %s, %s, %s, 0) ON CONFLICT (batch) DO NOTHING",
                        (owed.batch, Jsonb(list(owed.op_ids)), Jsonb(list(owed.orders)), Jsonb(list(owed.parts)), now),
                    )
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("standby database") from err
        return accepted

    def _newest_stored(self, wall_ms: int) -> int:
        """The wall-clock part of the newest stamp the log holds, as far as it takes to say whether it holds
        one as late as `wall_ms` (`ahead`): what was seen before says yes without asking. Before it says
        no, what arrived since is read, since another hub on this database stores stamps too: the whole
        log once after a start (0.3 s for a year of orders, measured 2026-12-25), and from then on only
        its new end, by the cursor. Nothing is read for a stamp within the clock's five minutes: `append`
        does not ask."""
        if wall_ms <= self._newest:
            return self._newest
        read_to = self._newest_to
        with self._pool.connection() as conn:
            row = conn.execute("SELECT MAX(hlc_wall), MAX(seq) FROM ops WHERE seq > %s", (read_to,)).fetchone()
        with self._newest_lock:
            # two calls may read at once: the one that read further is kept, and it began no later
            if row is not None and row[1] is not None and int(row[1]) > self._newest_to:
                self._newest, self._newest_to = max(self._newest, int(row[0])), int(row[1])
            return self._newest

    def settled(self, batch: str) -> None:
        """What was owed for a batch is done: it is struck out. Nothing for one that is not written down.
        A database that cannot be written right now leaves it written down, and that is said in the log: the
        batch is taken up again later, and what was done for it already is not done twice (`Owed`)."""
        try:
            with self._pool.connection() as conn:
                conn.execute("DELETE FROM ops_owed WHERE batch = %s", (batch,))
        except errors.UndefinedTable:
            return  # a database the step has not reached: nothing was written down
        except (errors.ReadOnlySqlTransaction, errors.OperationalError) as err:
            log.warning("what was owed for a batch is done and could not be struck out (%s)", type(err).__name__)

    def owed(self, older_ms: int = 0) -> list[Owed]:
        """The batches something is still owed for, stored at least `older_ms` ago, oldest first."""
        before = self._physical() - older_ms
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    f"SELECT {_OWED} FROM ops_owed WHERE at_ms <= %s ORDER BY at_ms, batch", (before,)
                ).fetchall()
        except errors.UndefinedTable:
            return []  # a database the step has not reached
        return [_row_to_owed(row) for row in rows]

    def take_up(self, batch: str, idle_ms: int) -> Owed | None:
        """Takes a batch up to do what is owed for it: counted as one more try, and nobody else's for
        `idle_ms`. None when it is settled, or was taken up less than `idle_ms` ago (by another look, here
        or on another program), and on a standby, which takes nothing up: the hub in charge does."""
        now = self._physical()
        try:
            with self._pool.connection() as conn:
                row = conn.execute(
                    f"UPDATE ops_owed SET tries = tries + 1, tried_ms = %s WHERE batch = %s "
                    f"AND (tried_ms IS NULL OR tried_ms <= %s) RETURNING {_OWED}",
                    (now, batch, now - idle_ms),
                ).fetchone()
        except (errors.UndefinedTable, errors.ReadOnlySqlTransaction):
            return None
        return None if row is None else _row_to_owed(row)

    def _insert(
        self, conn: Any, batch: list[Op], accepted: list[Op], number: Callable[[Op, Any], Op] | None = None
    ) -> None:
        conn.execute("SELECT pg_advisory_xact_lock(%s)", (_APPEND_LOCK,))
        if number is not None:
            # Asked with the lock held, so nobody stores one of these in between: an operation the log
            # holds already (the same call arriving twice) is not asked about, and takes nothing.
            ids = [op.op_id for op in batch]
            held = {row[0] for row in conn.execute("SELECT op_id FROM ops WHERE op_id = ANY(%s)", (ids,))}
            asked: list[Op] = []
            for op in batch:
                if op.op_id not in held:
                    held.add(op.op_id)
                    op = number(op, conn)
                asked.append(op)
            batch = asked
        row = conn.execute("SELECT COALESCE(MAX(seq), 0) FROM ops").fetchone()
        seq = int(row[0]) if row else 0
        # a log without the column `v` (a database promoted before its migration reached it) holds
        # operations of version 1 alone, and `append` let nothing newer through
        versioned = self._has_versions(conn)
        if not versioned and any(op.v != 1 for op in batch):
            self._looked = float("-inf")  # look now, whenever it was last looked for
            if not self._has_versions(conn):
                raise RuntimeError("the log has no column for an operation's version: migration 7 is missing")
            versioned = True
        columns, marks = (f"{_COLUMNS}, v", 10) if versioned else (_COLUMNS, 9)
        sql = (
            f"INSERT INTO ops (seq, {columns}) VALUES ({', '.join(['%s'] * marks)}) "
            "ON CONFLICT (op_id) DO NOTHING RETURNING seq"
        )
        for op in batch:
            seq += 1
            values = (seq, op.op_id, op.order_id, op.hlc.wall_ms, op.hlc.counter, op.hlc.node, op.device, op.kind)
            inserted = conn.execute(sql, (*values, Jsonb(op.data), op.v)[:marks]).fetchone()
            if inserted is None:
                seq -= 1  # a duplicate: keep `seq` dense
                continue
            accepted.append(op)
        self._index_orders(conn, sorted({op.order_id for op in accepted}))

    def since(self, cursor: int, limit: int | None = None) -> list[Op]:
        sql = f"SELECT {self._columns()} FROM ops WHERE seq > %s ORDER BY seq"
        params: tuple[Any, ...] = (cursor,)
        if limit is not None:
            sql += " LIMIT %s"
            params += (limit,)
        with self._pool.connection() as conn:
            return [_row_to_op(row) for row in conn.execute(sql, params)]

    def arrivals(self, cursor: int, limit: int = 2000) -> list[tuple[int, str]]:
        """Where each operation after `cursor` landed and whose it is, oldest first: `(cursor, order id)`.
        What the change feed tells the screens: one read of the primary key's tail, whoever wrote it (this
        process, another worker, or the primary this standby follows)."""
        sql = "SELECT seq, order_id FROM ops WHERE seq > %s ORDER BY seq LIMIT %s"
        with self._pool.connection() as conn:
            return [(int(seq), order_id) for seq, order_id in conn.execute(sql, (cursor, limit))]

    def for_order(self, order_id: str) -> list[Op]:
        columns = self._columns()
        with self._pool.connection() as conn:
            rows = conn.execute(f"SELECT {columns} FROM ops WHERE order_id = %s ORDER BY seq", (order_id,))
            return [_row_to_op(row) for row in rows]

    def order_ids(self) -> list[str]:
        with self._pool.connection() as conn:
            return [row[0] for row in conn.execute("SELECT DISTINCT order_id FROM ops ORDER BY order_id")]

    def state(self, order_id: str) -> OrderState:
        """The order, replayed now: the caller's own copy, to change as it likes (`view` for a shared one)."""
        return replay(self.for_order(order_id), order_id)

    def op_ids(self) -> frozenset[str]:
        with self._pool.connection() as conn:
            return frozenset(row[0] for row in conn.execute("SELECT op_id FROM ops"))

    # The index of the log -----------------------------------------------------------------------------------

    def entry(self, order_id: str) -> OrderEntry | None:
        """The index's row for one order, or None for an order the log has never heard of."""
        try:
            with self._pool.connection() as conn:
                row = conn.execute(f"SELECT {_ENTRY} FROM orders WHERE order_id = %s", (order_id,)).fetchone()
        except (errors.UndefinedTable, errors.UndefinedColumn):
            if self._ensure_index():
                return self.entry(order_id)
            return next(iter(self._scan([order_id])), None)
        return None if row is None else OrderEntry(*row)

    def index(
        self,
        *,
        status: str | None = None,
        opened_since: int | None = None,
        active_since: int | None = None,
        phone: str | None = None,
        promised: tuple[int, int] | None = None,
        opened_until: int | None = None,
    ) -> list[OrderEntry]:
        """The orders that stand at `status`, were opened at or after `opened_since` and before
        `opened_until`, last changed at or after `active_since` (wall-clock ms), carry the number `phone`
        (digits, see `phone_digits`) and are promised for a time from `promised[0]` up to, not at,
        `promised[1]`, whichever of the six are given, by order id."""
        where: list[str] = []
        params: list[Any] = []
        for clause, value in (
            ("status = %s", status),
            ("first_ms >= %s", opened_since),
            ("first_ms < %s", opened_until),
            ("last_ms >= %s", active_since),
            ("phone = %s", phone),
            ("promised_ms >= %s", None if promised is None else promised[0]),
            ("promised_ms < %s", None if promised is None else promised[1]),
        ):
            if value is not None:
                where.append(clause)
                params.append(value)
        sql = f"SELECT {_ENTRY} FROM orders" + (" WHERE " + " AND ".join(where) if where else "") + " ORDER BY order_id"
        try:
            with self._pool.connection() as conn:
                found = [OrderEntry(*row) for row in conn.execute(sql, params)]
            if status == "open" and len(where) == 1:
                self._views.still_open({entry.order_id for entry in found})  # every open order: no other is
            return found
        except (errors.UndefinedTable, errors.UndefinedColumn):
            if self._ensure_index():
                return self.index(
                    status=status,
                    opened_since=opened_since,
                    active_since=active_since,
                    phone=phone,
                    promised=promised,
                    opened_until=opened_until,
                )
            return [
                e for e in self._scan() if e.picked(status, opened_since, active_since, phone, promised, opened_until)
            ]

    def with_phone(self, since_ms: int | None = None) -> list[OrderEntry]:
        """Every order that carries a customer's number, however old, by order id: what a list of the
        customers is read from (the index of the numbers answers it without the other orders). With
        `since_ms`, only the ones opened at or after that moment (wall-clock ms): what a list of the year's
        addresses is read from. The database makes the cut, so the hub is handed no row of the years before."""
        cut, params = ("", ()) if since_ms is None else (" AND first_ms >= %s", (since_ms,))
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(f"SELECT {_ENTRY} FROM orders WHERE phone <> ''{cut} ORDER BY order_id", params)
                return [OrderEntry(*row) for row in rows]
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return [entry for entry in self.index(opened_since=since_ms) if entry.phone]

    def numbers(self) -> list[Carries]:
        """What the orders say of each customer's number, however old, by number (`Carries`, and the rule
        in `numbers_of`): what a list of numbers is read from. The database counts, so the hub is handed
        one line for each number and no order."""
        try:
            with self._pool.connection() as conn:
                said = [Carries(phone, int(orders), int(last_ms)) for phone, orders, last_ms in conn.execute(_NUMBERS)]
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return numbers_of(self.with_phone())
        # put in order here and not by the database, whose alphabet need not be the one in memory's
        return sorted(said, key=lambda one: one.phone)

    def entries(self, order_ids: Iterable[str]) -> list[OrderEntry]:
        """The index's rows for these orders, by order id (in one query); one the log has never heard of
        is left out."""
        wanted = sorted(set(order_ids))
        if not wanted:
            return []
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    f"SELECT {_ENTRY} FROM orders WHERE order_id = ANY(%s) ORDER BY order_id", (wanted,)
                )
                return [OrderEntry(*row) for row in rows]
        except (errors.UndefinedTable, errors.UndefinedColumn):
            if self._ensure_index():
                return self.entries(wanted)
            return self._scan(wanted)

    def views(self, entries: Sequence[OrderEntry], *, keep: bool = True) -> list[OrderState]:
        """The orders of these index rows, in the same order, each replayed only if it changed since it was
        last read (the changed ones in one query). Shared: read them, never change them. With `keep` false
        what had to be replayed is not kept: for whoever reads months of orders through once, which would
        push out the ones the screens ask for."""
        found = {entry.order_id: self._views.get(entry) for entry in entries}
        missing = [order_id for order_id, state in found.items() if state is None]
        if missing:
            with self._pool.connection() as conn:
                for state, version, tip in self._replayed(conn, missing):
                    if keep:
                        self._views.put(state.order_id, version, tip, state)
                    found[state.order_id] = state
        return [found[entry.order_id] or OrderState(order_id=entry.order_id) for entry in entries]

    def view(self, order_id: str) -> OrderState | None:
        """One order as it stands, replayed only if it changed since it was last read; None for an order the
        log has never heard of. Shared: read it, never change it."""
        entry = self.entry(order_id)
        return None if entry is None else self.views([entry])[0]

    def _replayed(self, conn: Any, order_ids: Sequence[str]) -> list[tuple[OrderState, int, str]]:
        """These orders replayed from the log as this connection sees it, each with the cursor and the id of
        its newest arrival."""
        ops: dict[str, list[Op]] = {}
        newest: dict[str, tuple[int, str]] = {}
        columns = self._columns(conn)
        rows = conn.execute(f"SELECT seq, {columns} FROM ops WHERE order_id = ANY(%s) ORDER BY seq", (list(order_ids),))
        for seq, *row in rows:
            op = _row_to_op(tuple(row))
            ops.setdefault(op.order_id, []).append(op)
            newest[op.order_id] = (int(seq), op.op_id)
        return [(replay(order_ops, order_id), *newest[order_id]) for order_id, order_ops in ops.items()]

    def _index_orders(self, conn: Any, order_ids: Sequence[str]) -> None:
        """Rewrites the index rows of these orders from the log, inside the caller's transaction."""
        if not order_ids:
            return
        rows = [
            (*_entry_row(OrderEntry.of(state, version, tip)),)
            for state, version, tip in self._replayed(conn, order_ids)
        ]
        with conn.cursor() as cur:
            cur.executemany(_INDEX, rows)

    def _ensure_index(self) -> bool:
        """Brings the index level with the log, when this database takes writes: a hub updated from a build
        without the index, a database restored from a backup of one, or a standby that was promoted (which
        gets its tables here, where its primary had not been updated: `pos.migrations`). False on a standby
        whose primary has no index yet, and on a database that takes no writes: reads there fall back to
        the log.

        An index from a build that did not keep each order's phone number, or the time it is promised for,
        was given the columns by the migration, which marked every row as behind the log (version 0): every
        order is indexed again, once. Both are in the log, not in the old rows."""
        if self.role != "primary":
            return False
        if not migrations.migrate(self._pool).current:
            return False
        with self._pool.connection() as conn:
            try:
                with conn.transaction():
                    conn.execute(f"SELECT {_ENTRY} FROM orders LIMIT 0")
            except (errors.UndefinedTable, errors.UndefinedColumn) as err:
                # the migrations are written down and the index is not as they leave it: somebody changed
                # the table by hand. Said, and read around (the log itself answers), not tried for ever.
                log.error("orders index: the table is not as the migrations made it (%s); reading the log", err)
                return False
            try:
                with conn.transaction():
                    # one at a time: two programs that start on one database at the same moment (the hub and
                    # a `hubctl` command) would both index the same orders
                    conn.execute("SELECT pg_advisory_xact_lock(%s)", (_APPEND_LOCK,))
                    behind = [row[0] for row in conn.execute(_UNINDEXED)]
                    for at in range(0, len(behind), 200):
                        self._index_orders(conn, behind[at : at + 200])
            except errors.ReadOnlySqlTransaction:
                # no standby by its own word and at the newest step, and it takes no writes all the same:
                # the index is not this hub's to keep. The store starts, and an order is refused as a
                # standby refuses it.
                return False
        if behind:
            log.info("orders index: %d orders indexed from the log", len(behind))
        self._indexed = True
        return True

    def _scan(self, order_ids: Sequence[str] | None = None) -> list[OrderEntry]:
        """The index worked out from the log itself, as before there was one: only for a standby whose primary
        has not been updated yet."""
        with self._pool.connection() as conn:
            if order_ids is None:
                order_ids = [row[0] for row in conn.execute("SELECT DISTINCT order_id FROM ops ORDER BY order_id")]
            out: list[OrderEntry] = []
            for at in range(0, len(order_ids), 200):
                for state, version, tip in self._replayed(conn, order_ids[at : at + 200]):
                    self._views.put(state.order_id, version, tip, state)
                    out.append(OrderEntry.of(state, version, tip))
        return sorted(out, key=lambda e: e.order_id)


def _entry_row(entry: OrderEntry) -> tuple[Any, ...]:
    return (
        entry.order_id,
        entry.status,
        entry.first_ms,
        entry.last_ms,
        entry.version,
        entry.tip,
        entry.phone,
        entry.promised_ms,
    )
