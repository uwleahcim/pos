"""Counter-mode order numbers (architecture section 12): 1, 2, 3 ... through the day, given by the backend
when a takeout order's `create` arrives, so the number is on the ticket, on the list, in the ready text and
called at the shelf. A terminal never numbers an order itself: two terminals would pick the same one.

The backend looks through the day's orders once per day for the highest number already given (a restart,
or a standby hub promoted, picks up where the day was), then counts in memory. Only the hub in charge of the
database keeps that look: a standby is asked for a number too (a screen that tries it gets as far as the
number before its order is refused), and what it counted then is not where the day stands when it is
promoted hours later. A hub that is refused a write counts again as well (`forget`).

A day is the location's day of
service (`pos.localtime.service_day`: 4 in the morning to 4 the next, by `POS_TIMEZONE`, not the hub's or the
cloud's clock), like the day's sales: an order taken at half past midnight gets the number after the evening's
last, and the numbers start again at 4. Hubs share one database, so they share the count; the cloud counts on
its own until the hub and cloud logs sync (phase 2), so a day could see a number twice across the two while a
location runs on the cloud.

On a hub with a database the count itself is in it (`PgOrderNumbers`, the table `order_number`): the last
number of each day of service, taken one at a time by whoever asks, so two programs on one database, a hub
that starts again and the hub that takes over all count on from the same number.

**Numbers that are somebody else's** (`after`). A hub that takes the old DOS POS's orders keeps their own
numbers on them (docs/old-pos-orders.md), and the old POS gives 1 to 900. So such a hub is told to give no
number at or under 900: its own orders of the day start at 901, and no number is out twice.

**Numbers that are nobody's.** The look through the day's orders believes only what a hub could have
written: a whole number up to `MOST`. A screen's word for an order's number is dropped at the door
(`pos.api.ops.number_orders`), but a log may hold a step from before that, and holds it for good: with a
number on it past what the database counts to, no to-go order of that day was taken after the hub's next
start (the audit of 2026-12-24; docs/counter-mode.md, "A screen never says the number").
"""

from __future__ import annotations

import os
import threading
from collections.abc import Callable, Sequence
from datetime import date
from typing import Any, Protocol

from .. import db, localtime, migrations
from ..sync.oplog import OrderEntry, OrderState
from ..sync.pgstore import ReadOnlyError

MOST = 99_999
"""The highest number on an order that counts when a day's orders are looked through (`_highest`): no day
of a restaurant comes to it, the old POS stops at 900, and it is far under what the column of the day's
last number holds (an INTEGER). A number past it is nobody's count: a hub never gave it."""


class _Store(Protocol):
    def index(self, *, opened_since: int | None = None, opened_until: int | None = None) -> list[OrderEntry]: ...
    def views(self, entries: Sequence[OrderEntry]) -> list[OrderState]: ...
    def now_ms(self) -> int: ...


class OrderNumbers:
    """`now_ms` is the clock the day is told by (milliseconds since the epoch): the store's own, the one its
    operations are checked against, unless another is given. `after` gives the number a day's count starts
    after (0 unless said): it is asked when a day is first counted."""

    def __init__(
        self, store: _Store, *, now_ms: Callable[[], int] | None = None, after: Callable[[], int] | None = None
    ) -> None:
        self._store = store
        self._now_ms = now_ms if now_ms is not None else store.now_ms
        self._after = after if after is not None else (lambda: 0)
        self._day: date | None = None
        self._last = 0
        self._lock = threading.Lock()

    def next(self) -> int:
        with self._lock:
            day = localtime.service_day_of(self._now_ms())
            if day != self._day:
                self._last = max(self._highest(day), self._after())
                # After the count: a database that could not be read is asked again. And kept only by the
                # hub in charge: the one that writes the numbers is the one that knows the last of them.
                self._day = day if getattr(self._store, "role", "primary") == "primary" else None
            self._last += 1
            return self._last

    def taking(self) -> Callable[[Any], int]:
        """The day's next number for an order that is being stored: what the log calls as it stores one
        (`pos.api.ops.number_orders`), with the connection its step runs on. Counted in memory there is no
        step of a database to be part of: it is `next`, asked once the log knows the order is new."""
        return lambda conn: self.next()

    def forget(self) -> None:
        """The day is counted again at the next number: this hub was refused a write, so another hub is in
        charge of the database, and gives numbers this one does not see go by."""
        with self._lock:
            self._day = None

    def _highest(self, day: date) -> int:
        start, end = localtime.service_day(day)
        last = 0
        for state in self._store.views(self._store.index(opened_since=start, opened_until=end)):
            number = state.fields.get("order_no")
            # Only a number a hub could have given counts: a whole number (`True` is none, though Python
            # adds it up as 1) and no more than `MOST`. Anything else is passed over, as if the order
            # said nothing: the step that carries it stays in the log for good, and the day is numbered
            # all the same.
            if type(number) is not int or number > MOST or state.first is None:
                continue
            if start <= state.first.wall_ms < end:
                last = max(last, number)
        return last


class PgOrderNumbers(OrderNumbers):
    """The same two calls, with the day's last number in PostgreSQL (`order_number`, one row for each day of
    service), so the count is there after a restart and on the hub that takes over.

    A number is taken in one statement: the day's row is made, or its number raised by one, and the new
    number handed back. PostgreSQL lets one program at a time change a row, so two that ask in the same
    moment (two workers, two hubs on one database) are given two numbers, never the same one.

    **A number is taken by an order that is stored, and by nothing else** (`taking`). The log runs that
    statement itself, in the transaction that stores the order's `create` and on its connection: the number
    and the order are both there afterwards, or neither is. Until 2026-12-25 the number was taken first, in
    a statement of its own, and an order that was then not stored had taken it all the same: the same call
    arriving twice at once, an order refused for its clock, a hub that lost its power in between. The day
    skipped a number each time, and staff looked for an order that never was. A day's numbers never step
    back and none is given twice, as before.

    **Where the day starts.** The first number this program takes on a day is given after one look through
    that day's orders, as the count in memory was: the row is raised to the highest number an order of the
    day already carries. That is what a hub needs on the day it is updated to this (the morning's orders
    were numbered from memory, and the table has no row), after a backup was put back, and after a
    `hubctl rollback` and the update that follows it (the earlier build numbers from memory and leaves the
    row behind). After that one look the row counts, never under what the look found. `forget` asks for
    the look again, and so does a number this program was refused because its database took no writes: the
    day went on without it.

    **A standby** gives no number: taking one is a write, and its database takes none. `next` raises
    `ReadOnlyError` there (the order would be refused a moment later all the same), the API answers 503
    `read_only`, and the screen moves to the hub in charge. Promoted, it counts on from the row its primary
    left, and from the orders that reached it."""

    def __init__(
        self,
        dsn: str,
        store: _Store,
        *,
        now_ms: Callable[[], int] | None = None,
        after: Callable[[], int] | None = None,
    ) -> None:
        super().__init__(store, now_ms=now_ms, after=after)

        self._pool = db.pool(dsn)
        self._looked: date | None = None  # the day whose orders this program has looked through
        self._floor = 0  # the highest number that look found: no number of that day is given at or under it

    def close(self) -> None:
        self._pool.close()

    def next(self) -> int:
        return self.taking()(None)

    def taking(self) -> Callable[[Any], int]:
        """The day's next number, taken on the connection it is handed: the one the log's own step runs on
        (`PgOpStore.append`, `number`), so that the number is part of the transaction that stores its
        order. Handed none (`next`), it is taken on a connection of its own, at once.

        Everything that reads is done here, before that step begins: the look through the day's orders, and
        seeing that the table is there. Inside the step one statement runs, on the connection the step
        holds already. A second connection asked for in there could wait a long time on a busy night: the
        pool's others are held by the calls that wait their turn to store.

        The floor a look found is given with every number of that day, not with the first alone: a first
        number whose order was not stored after all left the row where it was, and the next one must still
        start above the orders."""
        with self._lock:
            day = localtime.service_day_of(self._now_ms())
            if day != self._looked:
                if getattr(self._store, "role", "primary") != "primary":
                    # no look through the day's orders for a number that cannot be taken
                    raise ReadOnlyError("standby database")
                floor = max(self._highest(day), self._after())
                self._there()
                self._looked, self._floor = day, floor
            floor = self._floor
        return lambda conn: self._take(day, floor, conn)

    def forget(self) -> None:
        with self._lock:
            self._looked = None

    def _there(self) -> None:
        """The table is there before a number is taken from it. A database that was a standby of an older
        hub when this one started has none: it is brought up to date now. If it still is a standby it says
        so itself (nothing is raised for that): heard here, not tried for nothing."""
        with self._pool.connection() as conn:
            found = conn.execute("SELECT to_regclass(current_schema() || '.order_number')").fetchone()
        if (found is None or found[0] is None) and not migrations.migrate(self._pool).current:
            raise ReadOnlyError("standby database")

    def _take(self, day: date, floor: int, conn: Any = None) -> int:
        """The day's next number, never under `floor` + 1: one statement, so nobody else is given it. On
        `conn`, it is part of that connection's transaction, and whoever runs that hears what it refuses."""
        from psycopg import errors

        def take(on: Any) -> int:
            row: Any = on.execute(
                """
                INSERT INTO order_number (service_day, last_no) VALUES (%(day)s, %(floor)s + 1)
                ON CONFLICT (service_day) DO UPDATE
                    SET last_no = GREATEST(order_number.last_no, %(floor)s) + 1
                RETURNING last_no
                """,
                {"day": day, "floor": floor},
            ).fetchone()
            return int(row[0])

        if conn is not None:
            return take(conn)
        try:
            with self._pool.connection() as own:
                return take(own)
        except errors.ReadOnlySqlTransaction as err:
            # While this database takes no writes, whoever is in charge numbers the day's orders, and
            # not always into this row (a build that counts in memory; a backup put back). So the look
            # this program once had counts no more: the next number it can give follows another one.
            self.forget()
            raise ReadOnlyError("standby database") from err


def default_numbers(store: _Store, *, after: Callable[[], int] | None = None) -> OrderNumbers:
    """Counted in PostgreSQL when DATABASE_URL is set (every hub and the cloud), in memory otherwise (tests,
    a laptop). `store` is the order log the day's orders are looked through in."""
    dsn = os.environ.get("DATABASE_URL")
    return PgOrderNumbers(dsn, store, after=after) if dsn else OrderNumbers(store, after=after)
