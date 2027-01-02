"""A check that was left open: nobody closed it, and nobody has touched it for days (docs/left-open.md).

The website's orders come onto the hub by themselves, and each stays open until somebody taps Picked up. Where
nobody taps it, a few weeks make hundreds of them, orders that have long been eaten, and every list on every
screen held them all: the chip over the list counted them as cooking, Orders ahead began a month back, the board
at the pickup shelf called customers of three weeks ago, and each change of one order was a list of all of them
for every screen to read again.

So the lists keep to the checks of these days (`DAYS`), and what is older is **left open**: an open check that
nobody has done anything to since those days began, and that is not promised for a time since then either. A tab
somebody rang on yesterday is none, however old, and nor is Saturday's catering, rung three weeks ahead.

Nothing is written for it and nothing closes by it: it is read off the index's row of the order (`OrderEntry`),
so a list does not even read the ones it leaves out. The check is as open as it was, on the floor map if it has
a table, in the search and in the reports. A screen of their own lists them (`listed`).

**A manager closes them in one go** (`close_op`). Each closes as any check does: with nothing owed it is closed,
and with money owed its `close` says how much, that it was left open, and which manager approved it, as every
close with money owed does (`pos.orders.unpaid`). It is never a void and never a payment: what was sold stays
sold, on the day it was sold, and what nobody paid stands in that day's report as owed.

**Closing them is no news of the day it is done on.** Hundreds of checks change at once, each for the first time in
days, and every report and every screen asks the index for what changed since its day began. So the step, which is
the hub's own, says in its id what it is (`MARK`) and when anybody last did something to the check: whoever asks for
what changed lately (`lately`) is told of it by that, and the ones that have nothing in a day are not even read for
it. Nor does it say when a party got up or a bag was at the door (`pos.orders.closed.seen_closed`).
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from datetime import date, timedelta
from decimal import Decimal
from typing import TYPE_CHECKING, Any

from .. import localtime
from ..sync.hlc import HLC
from ..sync.oplog import Op, OrderEntry, OrderState
from .check import check_for, counted_on, day_of
from .closed import DEVICE
from .day import about, oldest_first

if TYPE_CHECKING:
    from ..identity.tokens import Grant
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .adjustments import PricingRules

DAYS = 3
"""How many days of service the lists reach back to for an open check: the day that is running and the two
before it. A manager's weekend off is inside it."""

THEM = "left-open"
"""What a manager's PIN is asked for (`POST /approvals`, `order_id`): these checks, and no other one."""

REASON, REASON_NAME = "left_open", "Left open"
"""Why one was closed with money owed. It is no reason of the location's list: only the hub writes it."""

MARK = ":left-open-"
"""What the id of the hub's own `close` holds, after the order's id. Behind it come how far the check's history went
(the same check closed twice at the same point is one step) and when anybody last did something to it."""


def first_day(now_ms: int) -> date:
    """The first of the days the lists hold."""
    return localtime.service_day_of(now_ms) - timedelta(days=DAYS - 1)


def is_left_open(entry: OrderEntry, since_ms: int) -> bool:
    """Whether this check is open and was last touched, and promised for, before `since_ms`."""
    return entry.status == "open" and max(entry.last_ms or 0, entry.promised_ms or 0) < since_ms


def parted(entries: Iterable[OrderEntry], now_ms: int) -> tuple[list[OrderEntry], list[OrderEntry]]:
    """The checks of these days, and the ones that were left open, each in the order they came in."""
    since_ms = localtime.service_day(first_day(now_ms))[0]
    recent: list[OrderEntry] = []
    left: list[OrderEntry] = []
    for entry in entries:
        (left if is_left_open(entry, since_ms) else recent).append(entry)
    return recent, left


def quiet_since(entry: OrderEntry) -> int | None:
    """When anybody last did something to a check that a manager closed with the others that were left open, and
    that nothing happened to since. None for any other check. The index's row has the moment it was closed for
    the last change; this is what the row had before."""
    _, mark, said = entry.tip.rpartition(MARK)
    last = said.partition("-")[2]
    return int(last) if mark and entry.status == "closed" and last.isdecimal() else None


def closed_late(entry: OrderEntry) -> bool:
    """Whether the last thing that happened to this check is that a manager closed it with the others that were
    left open: it was closed a moment ago, and nothing else happened to it for days."""
    return quiet_since(entry) is not None


def lately(store: OpStore | PgOpStore, since_ms: int, until_ms: int | None = None) -> list[OrderEntry]:
    """The checks that changed since `since_ms`, of the ones opened before `until_ms`: what a report asks for that
    begins then. One that was closed with the others left open counts by when anybody last did something to it: or
    the report of the day they are closed on, and of every day before it, reads all of them and finds nothing."""
    changed = store.index(active_since=since_ms, opened_until=until_ms)
    return [entry for entry in changed if (quiet := quiet_since(entry)) is None or quiet >= since_ms]


def on_day(entry: OrderEntry, day: date) -> bool:
    """Whether a check counts on this day, as its row in the index has it."""
    return entry.first_ms is not None and counted_on(entry.first_ms, entry.promised_ms) == day


def listed(
    states: Iterable[OrderState], *, now_ms: int, taxes: TaxProfile, rules: PricingRules | None
) -> dict[str, Any]:
    """The checks that were left open as `GET /orders/left-open` answers them: by the day each counts on, the
    newest first, each check in the words the day's report has for an open one."""
    days: dict[date, list[dict[str, Any]]] = {}
    for state in states:
        day = day_of(state)
        if day is not None:
            days.setdefault(day, []).append(about(state, check_for(state, taxes, rules)))
    told = [
        {"day": day.isoformat(), **_owed(rows), "orders": sorted(rows, key=oldest_first)}
        for day, rows in sorted(days.items(), reverse=True)
    ]
    return {"since": first_day(now_ms).isoformat(), **_owed([r for rows in days.values() for r in rows]), "days": told}


def _owed(rows: Sequence[dict[str, Any]]) -> dict[str, Any]:
    """How many checks these are, how many of them owe money, and how much together."""
    due = [Decimal(row["due"]) for row in rows]
    return {
        "count": len(rows),
        "unpaid": sum(1 for each in due if each > 0),
        "due": str(sum((each for each in due if each > 0), Decimal("0.00"))),
    }


def close_op(entry: OrderEntry, due: str, manager: Grant, stamp: HLC) -> Op:
    """The `close` of a check that was left open, on `manager`'s word: `due` is what is still owed on it."""
    data: dict[str, Any] = {"by": manager.name, "by_id": manager.staff_id}
    if Decimal(due) > 0:
        data |= {
            "owed": due,
            "reason": REASON,
            "reason_name": REASON_NAME,
            "approved_by": {"staff_id": manager.staff_id, "name": manager.name},
        }
    op_id = f"{entry.order_id}{MARK}{entry.version}-{entry.last_ms or 0}"
    return Op(op_id, entry.order_id, stamp, DEVICE, "close", data)


__all__ = [
    "DAYS",
    "THEM",
    "close_op",
    "closed_late",
    "first_day",
    "is_left_open",
    "lately",
    "listed",
    "on_day",
    "parted",
    "quiet_since",
]
