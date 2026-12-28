"""Orders as the screens read them. They are written through the order log (`pos.api.ops`); these are the reads.

- `GET /orders?status=&hours=&day=&brief=&recent=`: the orders, newest activity first; what the screens list.
  It is asked for the open ones (`status=open`), the last hours (`hours`) or one day (`day`): 422 `bad_window`
  for a list of every order the hub ever took. With `recent`, without the checks that were left open
  (`pos.orders.left_open`), and with how many those are.
- `GET /orders/ahead?recent=`: the orders still to come, by the day each is for (`pos.orders.ahead`).
- `GET /orders/last?phone=`: the order a number opened last today, for the screen that picks up its call.
- `GET /orders/{order_id}`: one order as the log replays it, with the kitchen's word on each dish.
- `GET /orders/{order_id}/again`: a past order's dishes for a new one to start from ("same again").
- `GET /orders/{order_id}/check`: what the table owes.

`/orders/ahead` and `/orders/last` stand before `/orders/{order_id}`, which would take either word for an
order's id.

A `brief` list is what the home screens ask for whenever an order changes, each at most once a second, and
late on a busy day it is every check of the day. The last answer to each such list is kept with what it was
made of (`Lists`): a screen that asks again while nothing changed is answered from it, twenty that ask in
the same moment wait for one working, and a change writes the check that changed
(docs/finding-checks.md, "Late on a busy day").
"""

from __future__ import annotations

import threading
from collections import OrderedDict
from collections.abc import Hashable, Mapping, Sequence
from dataclasses import dataclass
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import FastAPI, HTTPException, Query, Request, Response

from .. import localtime
from ..customers import same_again
from ..orders.adjustments import PricingRules
from ..orders.ahead import orders_ahead
from ..orders.callers import last_order, phone_digits
from ..orders.check import check_for
from ..orders.left_open import closed_late, parted
from ..printing.made import kitchen_words, with_kitchen
from ..printing.service import PrintService
from ..sync.hlc import HLC
from ..sync.oplog import OpStore, OrderEntry, OrderState
from ..tax import TaxProfile
from .answers import gives
from .answers.ahead import OrdersAhead
from .answers.check import Check
from .answers.customers import SameAgain
from .answers.order import LastOrder, Order, Orders
from .conditional import Written, answered, as_json, polled, written_from
from .old_logs import check_answer, order_answer
from .ops import sellable
from .sales import OneWorking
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


KEPT_LISTS = 8
"""How many lists of checks the hub keeps the last answer of (`Lists`): the open checks, the last day's with
the closed ones, and a day or two a manager is looking through. The one asked for the longest ago goes
first."""

KEPT_CHECKS = 2000
"""The longest list whose answer is kept: a day of this restaurant is 400 to 800 checks. A longer one (a
year of checks, for whoever asks: `hours` goes up to 8,784) is written for each caller, as every list was,
and nothing of it stays in the hub's memory."""


class Stands:
    """How everything a `brief` list of checks is made of stood when somebody asked: which checks the index
    picked and how far the history of each goes (`version` and `tip`, which move whenever a check changes
    and never otherwise), the names of the parties seated on them, how many checks were left open and are
    not among them (`left`; None for a list that holds those too), the log's cursor, and the taxes and the
    rules a to-go order's `due` is reckoned by. Two are the same when a list written of the one is, to the
    byte, the list of the other: the same checks in the same order, the same names, the same number, the
    same cursor, and the very same taxes and rules (as `Dues` tells them apart)."""

    __slots__ = ("checks", "cursor", "entries", "left", "names", "rules", "taxes")

    def __init__(
        self,
        entries: Sequence[OrderEntry],
        names: Mapping[str, list[str]],
        cursor: int,
        taxes: TaxProfile,
        rules: PricingRules | None,
        left: int | None = None,
    ) -> None:
        self.entries, self.left = entries, left
        self.checks = tuple((entry.order_id, entry.version, entry.tip) for entry in entries)
        self.names, self.cursor, self.taxes, self.rules = names, cursor, taxes, rules

    def __eq__(self, other: object) -> bool:
        return (
            isinstance(other, Stands)
            and self.cursor == other.cursor
            and self.taxes is other.taxes
            and self.rules is other.rules
            and self.checks == other.checks
            and self.left == other.left
            and self.names == other.names
        )

    __hash__ = None  # type: ignore[assignment]


@dataclass(frozen=True, slots=True)
class Part:
    """One check as a `brief` list says it, written (`body`), with what it was written of: the check as the
    log replays it, what is still to pay on it and who was seated on it. Good for as long as a list finds
    those three the same: the very same replay (the store hands one out until the check changes, `Views`),
    the same sum and the same names."""

    state: OrderState
    due: str | None
    seated: list[str] | None
    body: bytes


@dataclass(frozen=True, slots=True)
class Kept:
    """The last answer to one list: how things stood (`of`), the answer as it travels, and its checks as
    they were written, in the list's order."""

    of: Stands
    answer: Written
    parts: Mapping[str, Part]


class Writes(Protocol):
    """What writes the checks of a list: handed how things stand and the checks as the list before had
    them written, it gives each check of the list written, in the list's order."""

    def __call__(self, found: Stands, before: Mapping[str, Part]) -> dict[str, Part]: ...


class Lists:
    """The last answer to each list of checks the screens ask for, kept until what it is made of changes.

    The home screens ask for their list whenever the hub says an order changed, each at most once a second:
    the open checks, and on a screen that shows closed checks every check of the last 24 hours. Late on a
    busy day that is 600 checks and a megabyte and a half, and the hub wrote all of it for every read
    before it could say "nothing changed": 80 ms of its one processor each time, so twenty screens took all
    of it and a dish rung in waited two seconds (shift test of 2026-12-25; docs/finding-checks.md, "Late on
    a busy day"). Three things end that:

    - **Nothing changed, nothing is written.** Each caller reads how things stand (`Stands`: a few small
      queries, no check). Where that is how they stood for the answer kept, the answer is the one kept.
    - **One works, the others wait.** Those who ask for the same list while it is being written wait for the
      one working, and take its answer when they found things standing as it did (`OneWorking`). Twenty
      screens told of the same change cost one writing.
    - **A change writes the check that changed.** The checks of the answer are kept as they were written
      (`Part`), and a new answer is put together from them: a dish rung in writes one check of 600.

    What is kept is the answer to the byte, under the tag `polled` and `ConditionalGet` gave it. The lists
    asked for last are kept (`KEPT_LISTS`), and none longer than `KEPT_CHECKS`. Nothing is kept of an
    answer that could not be written. `_lock` is held to look a kept list up or to put one away, never
    while anything is read or written."""

    def __init__(self) -> None:
        self._working = OneWorking()
        self._kept: OrderedDict[Hashable, Kept] = OrderedDict()  # the last asked for last
        self._lock = threading.Lock()

    def answer(self, asked_for: Hashable, read: Callable[[], Stands], write: Writes) -> Written:
        """The list `asked_for` as it travels. `read` says how things stand, for each caller; `write` writes
        its checks, for the one caller that finds no answer kept of how things stand. Shared: never changed."""
        return self._working.once(asked_for, read, lambda found: self._of(asked_for, found, write))

    def _of(self, asked_for: Hashable, found: Stands, write: Writes) -> Written:
        """Called by one at a time for each list (`OneWorking`), so what is kept of a list has one writer."""
        with self._lock:
            kept = self._kept.get(asked_for)
            if kept is not None:
                self._kept.move_to_end(asked_for)
        if kept is not None and kept.of == found:
            return kept.answer
        parts = write(found, kept.parts if kept is not None else {})
        checks = b",".join(part.body for part in parts.values())
        # the list as `polled` wrote it whole: {"orders": [...], "cursor": ...}, and `left_open` where it was asked
        left = b"" if found.left is None else b'"left_open":' + as_json(found.left) + b","
        answer = written_from(b'{"orders":[' + checks + b"]," + left + b'"cursor":' + as_json(found.cursor) + b"}")
        if len(parts) <= KEPT_CHECKS:
            with self._lock:
                self._kept[asked_for] = Kept(found, answer, parts)
                self._kept.move_to_end(asked_for)
                while len(self._kept) > KEPT_LISTS:
                    self._kept.popitem(last=False)  # the one nobody asked for the longest
        return answer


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
    lists = Lists()

    @app.get("/orders", responses=gives(Orders))
    def list_orders(
        request: Request,
        status: str | None = Query(None, pattern="^(open|closed|void)$"),
        hours: float | None = Query(None, gt=0, le=24 * 366, description="only orders changed this recently"),
        day: str | None = Query(None, pattern=r"^\d{4}-\d{2}-\d{2}$", description="only that day's service"),
        brief: bool = Query(False, description="lines without `request` and `priced`, with `opened_ms`"),
        recent: bool = Query(False, description="without the checks left open for days: `left_open` counts them"),
    ) -> Response:
        """The orders, newest activity first; `status` filters. With `hours`, the orders that changed
        within that many hours and, whatever their age, the ones still open: what a screen lists, the same
        size on the hub's thousandth day as on its first. With `day` (which `hours` then adds nothing to),
        the orders opened during that day's service, four in the morning to four the next, the location's
        time: what a manager looks through to find an older check. With `status=open` alone, the open ones.

        One of the three is said, or the list is refused (422 `bad_window`) before an order is looked for:
        with none it was every order the hub ever took, each replayed, far more than the hub remembers of
        the orders that are not open (`pos.sync.views.Views`). No screen asks for that
        (docs/finding-checks.md, "Which checks a list is of"). With `brief`, each line
        comes without what it was configured as and priced at: a list shows neither, and they are most of
        the answer. A `brief` check the host seated a party on, from its reservation or the waitlist, says
        whose it is: `seated`, the names of its parties, the first to sit first
        (`pos.api.seated.names_by_check`). The names are read from the book and the waitlist each time and
        are on no order; the number and the note are not told. The orders come from the log's index and are
        replayed only when they changed, so a screen asking every two seconds costs a query.

        With `recent`, an open check that was left open (nobody touched it for three days of service, and it is
        for none of them: `pos.orders.left_open`) is not on the list, and is not read; `left_open` says how
        many those are, and `GET /orders/left-open` lists them. An app from before 2026-12-28 does not ask and
        gets them all, as it did. On a day's list it does nothing: that is a day's checks, whatever became of them.

        A `brief` list is answered from the one kept while nothing it is made of changed, and one check
        changed is one check written (`Lists`): the bytes and the `ETag` are the ones a list written whole
        has. A list that is not `brief` is written whole each time; no screen asks for one."""
        store: OpStore | PgOpStore = hub.store
        opened: tuple[int, int] | None = None
        if day is not None:
            try:
                opened = localtime.service_day(localtime.a_day(day))
            except ValueError as err:
                raise HTTPException(422, {"error": "bad_value", "message": "That is not a day."}) from err
        elif hours is None and status != "open":
            # every order there ever was, or every closed or voided one: nothing here is read for that
            raise HTTPException(422, {"error": "bad_window", "message": WHICH_ORDERS})

        def picked() -> tuple[list[OrderEntry], int | None]:
            """The checks the list is of, as the index has them now, and how many were left open and are not
            on it (None where nobody asked)."""
            if opened is not None:
                # that day's and no other's: not every order opened since, to throw the later days away
                return store.index(status=status, opened_since=opened[0], opened_until=opened[1]), None
            if hours is None:
                entries = store.index(status="open")
            else:
                entries = store.index(status=status, active_since=store.now_ms() - int(hours * 3_600_000))
                if status in (None, "open"):
                    lately = {entry.order_id for entry in entries}
                    entries += [entry for entry in store.index(status="open") if entry.order_id not in lately]
            if not recent:
                return entries, None
            # (nor what a manager closed with the others that were left open: it is no news of these hours)
            entries, left = parted((entry for entry in entries if not closed_late(entry)), store.now_ms())
            return entries, len(left)

        def newest_first(entries: Sequence[OrderEntry]) -> list[OrderState]:
            return sorted(store.views(entries), key=lambda state: state.last or _NEVER, reverse=True)

        if not brief:
            entries, left = picked()
            said = {} if left is None else {"left_open": left}
            orders = [order_answer(state) for state in newest_first(entries)]
            return polled({"orders": orders, **said, "cursor": store.cursor})

        def read() -> Stands:
            entries, left = picked()
            # whose table it is, where the host seated a party from the book or the waitlist: read, not kept
            named = names_by_check(hub, (entry.order_id for entry in entries))
            return Stands(entries, named, store.cursor, hub.taxes, hub.pricing, left)

        def write(found: Stands, before: Mapping[str, Part]) -> dict[str, Part]:
            parts: dict[str, Part] = {}
            for state in newest_first(found.entries):
                # a to-go order that took money says what is still to pay: a deposit is not the whole of it
                due = hub.dues.of(state, found.taxes, found.rules)
                seated = found.names.get(state.order_id)
                part = before.get(state.order_id)
                if part is None or part.state is not state or part.due != due or part.seated != seated:
                    order = listed(state)
                    if due is not None:
                        order["due"] = due
                    if seated is not None:
                        order["seated"] = seated
                    part = Part(state, due, seated, as_json(order))
                parts[state.order_id] = part
            return parts

        # neither `hours` nor `recent` adds anything to a day, so a day's list is one list whatever came along
        asked_for = (status, None if opened is not None else hours, day, recent and opened is None)
        return answered(request, lists.answer(asked_for, read, write))

    # before /orders/{order_id}, which would take "ahead" for an id
    @app.get("/orders/ahead", responses=gives(OrdersAhead))
    def read_orders_ahead(
        recent: bool = Query(False, description="without the orders left open for days: `left_open` counts them"),
    ) -> Response:
        """The orders still to come, by the day each is for (`pos.orders.ahead`): every to-go order the
        customer named a time for that was not voided or handed over, an open one however late it is, a
        closed one while its time is still ahead. `days` is `[{day, orders, count, guests, unsent, total,
        paid, due}]`, the earliest first; an order says who and when, how it leaves (`handover`, `address`,
        `event_note`, `guests`), its `dishes` and how many of them nobody sent (`unsent`), `items` by name,
        and `total`, `paid` and `due` as its check reckons them. With `recent`, the late ones are those of
        these three days, and `left_open` is how many open checks are older (`pos.orders.left_open`): of any
        kind, the number the list of checks says. Anyone at a terminal may read it, like the list of orders."""
        store: OpStore | PgOpStore = hub.store
        now_ms = store.now_ms()
        still_open, said = store.index(status="open"), {}
        if recent:
            still_open, left = parted(still_open, now_ms)
            said = {"left_open": len(left)}
        entries = {entry.order_id: entry for entry in still_open}
        for entry in store.index(promised=(now_ms, NO_LATER)):
            entries.setdefault(entry.order_id, entry)
        states = store.views(list(entries.values()))
        return polled({**orders_ahead(states, now_ms=now_ms, taxes=hub.taxes, rules=hub.pricing), **said})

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
