"""Orders as the screens read them. They are written through the order log (`pos.api.ops`); these are the reads.

- `GET /orders?status=&hours=&day=&brief=`: the orders, newest activity first; what the screens list. It is
  asked for the open ones (`status=open`), the last hours (`hours`) or one day (`day`): 422 `bad_window`
  for a list of every order the hub ever took.
- `GET /orders/ahead`: the orders still to come, by the day each is for (`pos.orders.ahead`).
- `GET /orders/last?phone=`: the order a number opened last today, for the screen that picks up its call.
- `GET /orders/{order_id}`: one order as the log replays it, with the kitchen's word on each dish.
- `GET /orders/{order_id}/again`: a past order's dishes for a new one to start from ("same again").
- `GET /orders/{order_id}/check`: what the table owes.

`/orders/ahead` and `/orders/last` stand before `/orders/{order_id}`, which would take either word for an
order's id.
"""

from __future__ import annotations

import threading
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import FastAPI, HTTPException, Query, Response

from .. import localtime
from ..customers import same_again
from ..orders.adjustments import PricingRules
from ..orders.ahead import orders_ahead
from ..orders.callers import last_order, phone_digits
from ..orders.check import check_for
from ..printing.made import kitchen_words, with_kitchen
from ..printing.service import PrintService
from ..sync.hlc import HLC
from ..sync.oplog import OpStore, OrderState
from ..tax import TaxProfile
from .answers import gives
from .answers.ahead import OrdersAhead
from .answers.check import Check
from .answers.customers import SameAgain
from .answers.order import LastOrder, Order, Orders
from .conditional import polled
from .old_logs import check_answer, order_answer
from .ops import sellable
from .seated import Seating, names_by_check

if TYPE_CHECKING:
    from collections.abc import Callable

    from ..menu.service import MenuService

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


_NEVER = HLC(0, 0, "")


NO_LATER = 10**14  # wall-clock ms some three thousand years on: later than any order is for


_LIST_LEAVES_OUT = ("request", "priced")

WHICH_ORDERS = (
    "Say which checks: the open ones (status=open), the last hours' (hours=24) or one day's (day=2026-12-24). "
    "The hub does not list every check it ever took in one answer."
)
"""What a list of orders that names none of the three is refused with (`bad_window`)."""


def listed(state: OrderState) -> dict[str, Any]:
    """An order as a list of orders needs it: the snapshot without what each line was configured as and
    priced at, which is nine tenths of it and which only the order's own screen reads; and `opened_ms`, when
    it was opened (wall-clock ms), which a list of older checks is read by."""
    snapshot = order_answer(state)
    snapshot["lines"] = {
        line_id: {k: v for k, v in line.items() if k not in _LIST_LEAVES_OUT}
        for line_id, line in snapshot["lines"].items()
    }
    snapshot["opened_ms"] = state.first.wall_ms if state.first is not None else None
    return snapshot


class Dues:
    """What is still to pay on a to-go order that took money (`due`, as its check reckons it), for a list
    of orders: a deposit is money taken and not the whole of it, and a list that knew only "something was
    paid" would call such an order paid. Remembered under the exact state of the order's log, so a list read
    every few seconds reckons a check once; let go when the taxes or the rules are other objects, and past a
    few thousand orders."""

    def __init__(self) -> None:
        self._kept: dict[str, tuple[Any, int, str]] = {}
        self._under: tuple[Any, Any] = (None, None)
        self._lock = threading.Lock()

    def of(self, state: OrderState, taxes: TaxProfile, rules: PricingRules | None) -> str | None:
        """None for a table's check and for an order nothing was paid on: all of it is due, and a list says
        so without being told."""
        if not state.payments or str(state.fields.get("order_type") or "dine_in") == "dine_in":
            return None
        stands = (state.last, len(state.applied))
        with self._lock:
            if self._under[0] is not taxes or self._under[1] is not rules or len(self._kept) > 5000:
                self._kept.clear()
                self._under = (taxes, rules)
            kept = self._kept.get(state.order_id)
            if kept is not None and (kept[0], kept[1]) == stands:
                return kept[2]
        due = str(check_for(state, taxes, rules)["due"])
        with self._lock:
            self._kept[state.order_id] = (*stands, due)
        return due


class Needs(Seating, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    dues: Dues
    menu: MenuService
    pricing: PricingRules
    printing: PrintService
    store: OpStore | PgOpStore
    taxes: TaxProfile
    today: Callable[..., Any]


def add_orders(app: FastAPI) -> None:
    """The reads of the orders. The order they are added in is the order they are asked in: the two with a
    word where an order's id goes come first."""
    hub: Needs = app.state

    @app.get("/orders", responses=gives(Orders))
    def list_orders(
        status: str | None = Query(None, pattern="^(open|closed|void)$"),
        hours: float | None = Query(None, gt=0, le=24 * 366, description="only orders changed this recently"),
        day: str | None = Query(None, pattern=r"^\d{4}-\d{2}-\d{2}$", description="only that day's service"),
        brief: bool = Query(False, description="lines without `request` and `priced`, with `opened_ms`"),
    ) -> Response:
        """The orders, newest activity first; `status` filters. With `hours`, the orders that changed
        within that many hours and, whatever their age, the ones still open: what a screen lists, the same
        size on the hub's thousandth day as on its first. With `day` (which `hours` then adds nothing to),
        the orders opened during that day's service, four in the morning to four the next, the location's
        time: what a manager looks through to find an older check. With `status=open` alone, the open ones.

        One of the three is said, or the list is refused (422 `bad_window`) before an order is looked for:
        with none it was every order the hub ever took, each replayed, and the checks that are open now
        pushed out of what the hub remembers (`pos.sync.oplog.Views`). No screen asks for that
        (docs/finding-checks.md, "Which checks a list is of"). With `brief`, each line
        comes without what it was configured as and priced at: a list shows neither, and they are most of
        the answer. A `brief` check the host seated a party on, from its reservation or the waitlist, says
        whose it is: `seated`, the names of its parties, the first to sit first
        (`pos.api.seated.names_by_check`). The names are read from the book and the waitlist each time and
        are on no order; the number and the note are not told. The orders come from the log's index and are
        replayed only when they changed, so a screen asking every two seconds costs a query."""
        store: OpStore | PgOpStore = hub.store
        if day is not None:
            try:
                start, end = localtime.service_day(localtime.a_day(day))
            except ValueError as err:
                raise HTTPException(422, {"error": "bad_value", "message": "That is not a day."}) from err
            # that day's and no other's: not every order opened since, to throw the later days away
            entries = store.index(status=status, opened_since=start, opened_until=end)
        elif hours is not None:
            entries = store.index(status=status, active_since=store.now_ms() - int(hours * 3_600_000))
            if status in (None, "open"):
                recent = {entry.order_id for entry in entries}
                entries += [entry for entry in store.index(status="open") if entry.order_id not in recent]
        elif status == "open":
            entries = store.index(status="open")
        else:
            # every order there ever was, or every closed or voided one: nothing here is read for that
            raise HTTPException(422, {"error": "bad_window", "message": WHICH_ORDERS})
        states = sorted(store.views(entries), key=lambda state: state.last or _NEVER, reverse=True)
        if not brief:
            return polled({"orders": [order_answer(state) for state in states], "cursor": store.cursor})
        # whose table it is, where the host seated a party from the book or the waitlist: read, not kept
        named = names_by_check(hub, (state.order_id for state in states))
        orders = []
        for state in states:
            order = listed(state)
            # a to-go order that took money says what is still to pay: a deposit is not the whole of it
            due = hub.dues.of(state, hub.taxes, hub.pricing)
            if due is not None:
                order["due"] = due
            if state.order_id in named:
                order["seated"] = named[state.order_id]
            orders.append(order)
        return polled({"orders": orders, "cursor": store.cursor})

    # before /orders/{order_id}, which would take "ahead" for an id
    @app.get("/orders/ahead", responses=gives(OrdersAhead))
    def read_orders_ahead() -> Response:
        """The orders still to come, by the day each is for (`pos.orders.ahead`): every to-go order the
        customer named a time for that was not voided or handed over, an open one however late it is, a
        closed one while its time is still ahead. `days` is `[{day, orders, count, guests, unsent, total,
        paid, due}]`, the earliest first; an order says who and when, how it leaves (`handover`, `address`,
        `event_note`, `guests`), its `dishes` and how many of them nobody sent (`unsent`), `items` by name,
        and `total`, `paid` and `due` as its check reckons them. Anyone at a terminal may read it, like the
        list of orders."""
        store: OpStore | PgOpStore = hub.store
        now_ms = store.now_ms()
        entries = {entry.order_id: entry for entry in store.index(status="open")}
        for entry in store.index(promised=(now_ms, NO_LATER)):
            entries.setdefault(entry.order_id, entry)
        states = store.views(list(entries.values()))
        return polled(orders_ahead(states, now_ms=now_ms, taxes=hub.taxes, rules=hub.pricing))

    # before /orders/{order_id}, which would take "last" for an id
    @app.get("/orders/last", responses=gives(LastOrder))
    def read_last_order(phone: str = Query(min_length=1)) -> dict[str, Any]:
        """The order this number opened last today, for the terminal that picks up its call: numbers match by
        their digits, today is the location's day, a voided order does not count. `order` is null when the
        number opened none today."""
        store: OpStore | PgOpStore = hub.store
        day = hub.today()
        state = last_order(store, phone, day=day)
        order = None if state is None else order_answer(state)
        return {"phone": phone_digits(phone), "day": day.isoformat(), "order": order}

    @app.get("/orders/{order_id}", responses=gives(Order))
    def read_order(order_id: str) -> Response:
        """An order as the log replays it. A dish the kitchen has spoken of carries its word under `kitchen`
        (`pos.printing.made`): the stations that cook it and whether each has `made` its part (`cooks`), when
        it was ready (`ready_ms`: every one of them has) and when it went out (`out_ms`). A dish nobody
        marked has none, so a kitchen that works off paper answers as it always did."""
        store: OpStore | PgOpStore = hub.store
        state = store.view(order_id)
        if state is None:
            raise HTTPException(404, "no such order")
        printing: PrintService = hub.printing
        names = printing.station_names() if printing.station_names is not None else {}
        words = kitchen_words(state, skips=printing.skips, station_names=names)
        return polled(with_kitchen(order_answer(state), words))

    @app.get("/orders/{order_id}/again", responses=gives(SameAgain))
    def read_same_again(order_id: str) -> dict[str, Any]:
        """A past order's dishes for a new order to start from ("same again"): `lines`, each with its
        choices as they were (`request`), what one costs today (`unit_price`), what it cost then (`was`)
        and the course the menu serves it in today, where it names one (`course`); and `missing`, the dishes
        the menu no longer sells that way, each with `why`. Nothing is added here: the terminal appends an
        `add_line` for each line, and the hub prices them again."""
        store: OpStore | PgOpStore = hub.store
        state = store.view(order_id)
        if state is None:
            raise HTTPException(404, "no such order")
        hub.menu.refresh()
        return same_again(state, lambda request: sellable(hub.menu, request), hub.menu.course_of)

    @app.get("/orders/{order_id}/check", responses=gives(Check))
    def read_check(order_id: str) -> Response:
        """What the table owes: priced lines, discounts, charges, subtotal, tax lines by jurisdiction, total."""
        store: OpStore | PgOpStore = hub.store
        state = store.view(order_id)
        if state is None:
            raise HTTPException(404, "no such order")
        # `moves`: this hub can pass a dish from one check to another (pos.orders.moves), so a screen may offer it;
        # `exempts`: it can mark a check tax exempt (pos.orders.exempt); `bags`: it knows the bags of a to-go
        # order (pos.orders.bags), so a screen may put dishes in them; `on_hold`: it keeps a dish on hold
        # back from a fire (pos.orders.on_hold), so a screen may offer to hold one
        said = {"moves": True, "exempts": True, "bags": True, "on_hold": True}
        return polled({**check_answer(check_for(state, hub.taxes, hub.pricing)), **said})
