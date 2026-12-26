"""The long reports are read ahead: after it starts the hub reads the last months of checks through by
itself, so that the first report somebody asks for is as quick as the second (docs/sales-report.md, "After
a start").

What each check comes to is remembered in the hub's memory (`pos.orders.memo.OrderMemo`), and a hub that
starts remembers nothing. The first asking for four weeks of sales read every check of eight weeks again:
about twenty seconds at 300 checks a day, a quarter over a minute, the guest list the better part of one.
Today and the voids of thirty days took longer than the app waits for them (`PosApi.today` waits two
seconds), so the first manager to look after a start, or after an update, was told that the hub does not
answer.

Here the hub does that reading before anybody asks (`read_ahead`, for as long as the API runs, begun by its
`lifespan`): half a minute after the start, the newest day first, so that the reports most asked for are
ready first. It puts nothing down and decides nothing: it fills the very memories the reports read, through
the very call they fill them with (`OrderMemo.each`), so a report made after it is the one that would have
been made without it, and a check that changes since is read again as it always was.

It keeps out of the way of what the hub is there for:

- **a few checks at a time** (`PART`), and after each few it rests four times as long as they took (`REST`):
  at most a fifth of the one core the hub works on, and less of it the busier the hub is;
- **each check is replayed once** for all the memories that want it (`parts`), and is not kept as the
  screens' own are (`views(keep=False)`): what the day's list and the kitchen's screens have ready stays;
- **no memory is filled past what it holds** (`OrderMemo.room`): a report's newest checks are never let go
  for the sake of older ones;
- **once**, and it is over. What goes wrong is said in the log and tried again a few times, a minute apart;
  the reports then read for themselves, as they did before.
"""

from __future__ import annotations

import asyncio
import gc
import logging
import time
from collections.abc import Awaitable, Callable, Iterator, Sequence
from datetime import timedelta
from typing import TYPE_CHECKING, NamedTuple, Protocol

import psycopg
from fastapi import FastAPI
from fastapi.concurrency import run_in_threadpool

from .. import localtime
from ..orders.guests import LOOK_BACK_DAYS, in_window, window
from ..orders.sales import MAX_DAYS
from .guests import began
from .sales import orders_between

if TYPE_CHECKING:
    from ..check_guests import CheckGuests
    from ..orders.adjustments import PricingRules
    from ..orders.memo import OrderMemo
    from ..sync.oplog import OpStore, OrderEntry, OrderState
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile

log = logging.getLogger(__name__)

SET_ASIDE = 50
"""After how many parts what was remembered is set aside from Python's clean-up (`_set_aside`)."""
START_SECONDS = 30.0
"""How long after its start the hub begins: the screens come back first, all at once."""
PART = 20
"""How many checks are read at a time: a few hundredths of a second of work."""
REST = 4
"""How many times as long as a part took the hub rests after it."""
AGAIN_SECONDS = 60.0
"""How long after something went wrong it is tried again: a database that restarts is back by then."""
TRIES = 5
"""How often it is tried in all."""
FAULTS = (ValueError, TypeError, LookupError, ArithmeticError, RuntimeError, OSError, psycopg.Error)
"""What the reading can fail with: the database away or let go of, a check whose log makes no sense."""

QUARTER_DAYS = 2 * MAX_DAYS + 14
"""How far back the sales and the kitchen's times are read: a quarter that ended a few days ago, beside the
quarter before it."""
ADJUSTED_DAYS = 31
"""How far back the voids and discounts are read: "30 days" is the longest the app asks for."""
TODAY_DAYS = 9
"""How far back Today reads what was rung when: the same weekday a week ago."""


class Needs(Protocol):
    """What this reads of the hub (`app.state`), and all it reads: tests/test_route_needs.py."""

    adjusted_memo: OrderMemo
    check_guests: CheckGuests
    check_memo: OrderMemo
    kitchen_memo: OrderMemo
    pricing: PricingRules
    rung_memo: OrderMemo
    sale_memo: OrderMemo
    store: OpStore | PgOpStore
    taxes: TaxProfile
    visit_memo: OrderMemo


class _Report(NamedTuple):
    """What one report remembers of each check, how many days back it is read, and which checks it wants."""

    memo: OrderMemo
    days: int
    wants: Callable[[list[OrderEntry]], list[OrderEntry]]


def _all(entries: list[OrderEntry]) -> list[OrderEntry]:
    return entries


def _reports(hub: Needs, now_ms: int) -> list[_Report]:
    first = window(now_ms)[0]
    sat_on = {guest.order_id for guest in hub.check_guests.since(began(now_ms))}
    return [
        _Report(hub.sale_memo, QUARTER_DAYS, _all),
        _Report(hub.adjusted_memo, ADJUSTED_DAYS, _all),
        _Report(hub.kitchen_memo, QUARTER_DAYS, _all),
        _Report(hub.rung_memo, TODAY_DAYS, _all),
        # the guest list: a year of the orders that carry a number, and of the checks somebody was seated on
        _Report(hub.visit_memo, LOOK_BACK_DAYS, lambda some: in_window(some, first)),
        _Report(
            hub.check_memo,
            LOOK_BACK_DAYS,
            lambda some: in_window([entry for entry in some if entry.order_id in sat_on], first, numbered=False),
        ),
    ]


def parts(app: FastAPI) -> Iterator[int]:
    """The reading, a part at each asking: how many checks were replayed for it. The newest day first, and
    of each day `PART` checks at a time, each handed to every report that reads that far back."""
    hub: Needs = app.state
    now_ms = hub.store.now_ms()
    reports = _reports(hub, now_ms)
    today = localtime.service_day_of(now_ms)
    for back in range(max(report.days for report in reports)):
        of_the_day = orders_between(app, *localtime.service_day(today - timedelta(days=back)))
        reading = [report for report in reports if back < report.days]
        for start in range(0, len(of_the_day), PART):
            yield _read(hub, reading, of_the_day[start : start + PART])


def _read(hub: Needs, reports: Sequence[_Report], some: list[OrderEntry]) -> int:
    """Has each of the reports remember these checks; how many had to be replayed for it, each once."""
    replayed: dict[str, OrderState] = {}

    def views(entries: Sequence[OrderEntry]) -> list[OrderState]:
        missing = [entry for entry in entries if entry.order_id not in replayed]
        for entry, state in zip(missing, hub.store.views(missing, keep=False) if missing else (), strict=True):
            replayed[entry.order_id] = state
        return [replayed[entry.order_id] for entry in entries]

    for report in reports:
        wanted = report.wants(some)
        if len(wanted) <= report.memo.room:
            for _ in report.memo.each(wanted, views, taxes=hub.taxes, rules=hub.pricing):
                pass  # remembered as it is read
    return len(replayed)


def _set_aside(young: bool = True) -> None:
    """What is remembered by now is kept for as long as the hub runs, so Python need not look at it again.

    Python looks for things that only point at each other by walking everything there is, and nothing else on
    the hub moves meanwhile. With a year of checks remembered that is half a second at a time, now and then
    for the rest of the hub's days. What is set aside (`gc.freeze`) is not walked any more; it is still let go
    the moment nobody holds it, as nearly everything is. What is over by now is cleaned up first: the whole
    of it at the beginning (`young` false), after that what came since."""
    gc.collect(1 if young else 2)
    gc.freeze()


async def read_ahead(
    app: FastAPI,
    *,
    clock: Callable[[], float] = time.monotonic,
    sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
) -> None:
    """Reads ahead, once, on a thread of its own a part at a time, with a rest after each part."""
    await sleep(START_SECONDS)
    for tried in range(1, TRIES + 1):
        began_at, checks, done = clock(), 0, 0
        reading = parts(app)
        try:
            _set_aside(young=False)
            while True:
                at = clock()
                read = await run_in_threadpool(next, reading, None)
                done += 1
                if read is None or done % SET_ASIDE == 0:
                    _set_aside()
                if read is None:
                    log.info(
                        "reading ahead: %d checks in %.0f s; the long reports are ready", checks, clock() - began_at
                    )
                    return
                checks += read
                await sleep((clock() - at) * REST)
        except FAULTS as err:
            if tried == 1:
                log.warning("reading ahead: it failed (%s) and is tried again", type(err).__name__)
            elif tried == TRIES:
                log.warning("reading ahead: given up (%s); the reports read for themselves", type(err).__name__)
        if tried < TRIES:
            await sleep(AGAIN_SECONDS)
