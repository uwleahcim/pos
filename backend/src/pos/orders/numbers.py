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
"""

from __future__ import annotations

import threading
from collections.abc import Callable, Sequence
from datetime import date
from typing import Protocol

from .. import localtime
from ..sync.oplog import OrderEntry, OrderState


class _Store(Protocol):
    def index(self, *, opened_since: int | None = None, opened_until: int | None = None) -> list[OrderEntry]: ...
    def views(self, entries: Sequence[OrderEntry]) -> list[OrderState]: ...
    def now_ms(self) -> int: ...


class OrderNumbers:
    """`now_ms` is the clock the day is told by (milliseconds since the epoch): the store's own, the one its
    operations are checked against, unless another is given."""

    def __init__(self, store: _Store, *, now_ms: Callable[[], int] | None = None) -> None:
        self._store = store
        self._now_ms = now_ms if now_ms is not None else store.now_ms
        self._day: date | None = None
        self._last = 0
        self._lock = threading.Lock()

    def next(self) -> int:
        with self._lock:
            day = localtime.service_day_of(self._now_ms())
            if day != self._day:
                self._last = self._highest(day)
                # After the count: a database that could not be read is asked again. And kept only by the
                # hub in charge: the one that writes the numbers is the one that knows the last of them.
                self._day = day if getattr(self._store, "role", "primary") == "primary" else None
            self._last += 1
            return self._last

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
            if not isinstance(number, int) or state.first is None:
                continue
            if start <= state.first.wall_ms < end:
                last = max(last, number)
        return last
