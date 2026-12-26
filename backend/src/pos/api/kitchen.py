"""The stations' screens on the wire. What a screen lists is worked out in `pos.printing.screen`; these are
the calls.

- `GET /kitchen/screen?stations=wok,fryer`: the tickets the screen of those stations still has to make and
  the last ones it finished (`kitchen_screen`). Anyone at a terminal may read it, like the list of orders:
  it says dishes and tables, never money. A screen looks whenever an order changes, so an answer that has
  not changed costs a 304, and the hub next to nothing (`Looks`).
- `GET /kitchen/pass?stations=wok,fryer`: the pass, the screen of whoever calls the orders: the dishes of
  those stations (none named: of every station) whole on one ticket, each with where it is cooked and whether
  that station has made it. Its own `done` names `PASS`: the dish went out.
- `GET /settings/kitchen_screens`, `PUT /settings/kitchen_screens` (manager token): the minutes after which a
  ticket turns amber (`warn`) and red (`late`); 0 for never.
- `GET /reports/kitchen?from=YYYY-MM-DD&to=YYYY-MM-DD` (the `reports` power): how long the kitchen took on
  those days of service, read off the marks (`pos.printing.took`): every station's tickets together, the
  sends that went out, each station, each hour, each day, the slowest dishes and the longest tickets, with
  the totals of as many days whole weeks earlier to hold beside them. The days are asked as the sales
  report's are. Reading it changes nothing; what each order's log says is remembered while the log stays as
  it was, so a long span is slow only the first time.

A cook marks a dish made with a `done` operation on the order, through `POST /orders/{id}/ops` like every
other change to an order (`pos.sync.oplog`): there is no call of its own for it.

**A look reads through the checks that changed, and no other** (`Looks`; docs/kitchen-screens.md, "What a
look costs the hub"). A screen looks once a second in the rush, and every look read through every check of
the last four hours, for every screen. What each check comes to on a screen is kept now, each ticket as it
is written, for as long as the check, what waits of it, the clock and the settings leave it so; a look while
nothing changed is answered what was written the last time; and screens that ask in the same moment wait for
the one that works it out. What a screen is answered is the same to the letter.

What the two screens and the kitchen's times answer is written down in `pos.api.answers.kitchen`, and
every test that reads one holds it to that (docs/answers.md).
"""

from __future__ import annotations

import gzip
import json
import threading
from collections import OrderedDict
from collections.abc import Callable, Mapping, Sequence
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel

from ..orders.memo import OrderMemo
from ..orders.sales import KEEP, MAX_DAYS, comparison, span_ms
from ..printing.printers import STATION
from ..printing.screen import KEEP_MS, RECENT, Look, clean_kitchen_screens, order_tickets, place, screen_head
from ..printing.service import PrintService
from ..printing.took import kitchen_of, kitchen_times
from ..settings import SettingStore
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.kitchen import KitchenPass, KitchenScreen, KitchenScreensKept, KitchenTimes
from .auth import a_manager, holder
from .conditional import PACKED, Written, answered, etag_of
from .sales import DAY, orders_between, the_span

if TYPE_CHECKING:
    from ..orders.adjustments import PricingRules
    from ..sync.oplog import OpStore, OrderEntry, OrderState
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .feed import ChangeFeed

STATIONS_MAX = 8
"""The most stations one screen stands for: two woks and a fryer, not the whole kitchen (that is the pass)."""
PASS_MAX = 32
"""The most stations a pass can be told to watch by name; with none named it watches them all."""
AHEAD_MS = 24 * 60 * 60 * 1000
"""How far ahead an order can be promised and still be looked at for the screens: the time quoted to make one
is minutes or hours, not days."""
SCREENS_KEPT = 24
"""How many screens' answers are kept at once: a kitchen has a handful of screens and a pass. Past this the
one nobody asked for the longest is let go, and worked out whole when it is asked for again: whoever asks for
screens nobody has cannot grow the hub."""


def in_json(content: Any) -> bytes:
    """A part of an answer as it is written: as a polled answer is (`pos.api.conditional.polled`)."""
    body = json.dumps(content, ensure_ascii=False, allow_nan=False, separators=(",", ":"), default=jsonable_encoder)
    return body.encode("utf-8")


class OfOrder:
    """What one order came to on one screen, and what it was worked out of: the state of the order's log
    (the index's `version` and `tip`), its dishes that waited for their time (`held`), the clock (`look`),
    and the stations each screen that sent a dish of it prints no ticket at (`skipped`). `tickets` is each
    of its tickets as it is written, with where it stands on the screen (`pos.printing.screen.place`)."""

    __slots__ = ("held", "look", "skipped", "tickets", "tip", "version")

    def __init__(
        self,
        entry: OrderEntry,
        held: frozenset[str],
        look: Look,
        skipped: dict[str, frozenset[str]],
        tickets: list[tuple[bool, tuple[int, str], bytes]],
    ) -> None:
        self.version, self.tip = entry.version, entry.tip
        self.held, self.look, self.skipped, self.tickets = held, look, skipped, tickets

    def stands(
        self, entry: OrderEntry, held: frozenset[str], now_ms: int, skips: Callable[[str], frozenset[str]]
    ) -> bool:
        """Whether the order worked out now would come to the same: nothing it was worked out of moved."""
        return (
            (self.version, self.tip) == (entry.version, entry.tip)
            and self.held == held
            and self.look.stands(now_ms)
            and all(skips(device) == skipped for device, skipped in self.skipped.items())
        )


class OfScreen:
    """What one screen was last answered: each order's part of it (`orders`, as they were read through,
    `read`), what the answer began with (`head`), and the answer as it travels (`answer`). `under` is what
    every order of it was worked out with besides itself: where the bags are packed, and what the menu and
    the manager call the stations, the courses and the allergens. Its `lock` is held by the one look that
    reads it and brings it up to date."""

    __slots__ = ("answer", "head", "lock", "orders", "read", "under")

    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.under: tuple[Any, ...] | None = None
        self.orders: dict[str, OfOrder] = {}
        self.read: list[OfOrder] = []
        self.head = b""
        self.answer: Written | None = None


class Looks:
    """What each kitchen screen was last answered, kept for as long as it stands.

    A screen looks whenever any order changes, and nearly every check it lists is as it was at the look
    before. So each order's tickets on a screen are kept as they were written, under everything they were
    worked out of (`OfOrder`), and a look reads through the orders that no longer stand so and no other. The
    answer is their tickets put in order and joined; when every order stands as it was read the last time,
    it is the answer of the last time, with nothing put together, hashed or compressed again.

    **What lets a part go**: the order changed (another `version` or `tip` in the index, as `OrderMemo`
    tells), a ticket of it that waited for its time printed or was put on hold, the clock passed a moment
    that moves one of its tickets (its time has come, or it is `KEEP_MS` old: `Look`), or the screen that
    sent a dish of it was told to print elsewhere. All parts of a screen go when the takeout station or a
    name of the menu's changes. Every look reads all of that for itself, as it always did, and holds every
    part to it: nothing is taken as still good for a while, and a cook's tap is in the next look.

    **Asked by several at once.** Each screen has a lock, held by the one look that brings it up to date.
    Screens that ask for the same stations in the same moment wait for that one and find its work done. The
    lock is held to work out and to write, never while the orders are read from the database (the one thing
    read under it is which stations a sending screen skips, which the settings remember for two seconds).

    Nothing here can make an answer differ from one worked out whole (`pos.printing.screen.kitchen_screen`):
    only save the work. At most `keep` screens are kept, the least recently asked going first."""

    def __init__(self, keep: int = SCREENS_KEPT) -> None:
        self._keep = keep
        self._screens: OrderedDict[tuple[frozenset[str], bool], OfScreen] = OrderedDict()
        self._lock = threading.Lock()  # held to find a screen, never while anything is worked out

    def __len__(self) -> int:
        """How many screens' answers are kept."""
        return len(self._screens)

    def _screen(self, key: tuple[frozenset[str], bool]) -> OfScreen:
        with self._lock:
            screen = self._screens.get(key)
            if screen is None:
                screen = self._screens[key] = OfScreen()
            self._screens.move_to_end(key)
            while len(self._screens) > self._keep:
                self._screens.popitem(last=False)
            return screen

    def answer(
        self,
        own: frozenset[str],
        passing: bool,
        entries: Sequence[OrderEntry],
        states: Sequence[OrderState],
        *,
        now_ms: int,
        waiting: Callable[[OrderState], frozenset[str]],
        takeout: str | None,
        skips: Callable[[str], frozenset[str]],
        names: Mapping[str, str],
        courses: Mapping[str, str],
        allergens: Mapping[str, str],
        minutes: Mapping[str, int],
    ) -> Written:
        """The answer to the screen of `own` (the pass when `passing`) for these orders as the caller just
        read them (`entries`, and their `states` in the same order), as `kitchen_screen` gives it."""
        screen = self._screen((own, passing))
        asked: dict[str, frozenset[str]] = {}

        def skip_of(device: str) -> frozenset[str]:
            """Asked once for a sending screen in one look, however many dishes it sent."""
            if device not in asked:
                asked[device] = skips(device)
            return asked[device]

        under = (takeout, dict(names), dict(courses), dict(allergens))
        head = in_json(screen_head(own, names, minutes, passing))
        with screen.lock:
            if screen.under != under:
                screen.under, screen.orders = under, {}
            orders: dict[str, OfOrder] = {}
            for entry, state in zip(entries, states, strict=True):
                held = waiting(state)
                kept = screen.orders.get(entry.order_id)
                if kept is None or not kept.stands(entry, held, now_ms, skip_of):
                    look = Look(now_ms)
                    tickets = order_tickets(
                        state,
                        own,
                        look,
                        held=held,
                        takeout=takeout,
                        skips=skip_of,
                        names=names,
                        courses=courses,
                        allergens=allergens,
                        passing=passing,
                    )
                    # (every screen that sent a dish of it: more than were asked about is no harm)
                    senders = {line.fired_at.node for line in state.lines.values() if line.fired_at is not None}
                    skipped = {device: skip_of(device) for device in senders}
                    kept = OfOrder(entry, held, look, skipped, [(*place(one), in_json(one)) for one in tickets])
                orders[entry.order_id] = kept
            read = list(orders.values())
            answer = screen.answer
            if answer is None or head != screen.head or read != screen.read:
                to_make: list[tuple[tuple[int, str], bytes]] = []
                made: list[tuple[tuple[int, str], bytes]] = []
                for kept in read:
                    for finished, where, ticket in kept.tickets:
                        (made if finished else to_make).append((where, ticket))
                to_make.sort()
                made.sort()
                body = b"".join(
                    (
                        head[:-1],  # (its closing brace: the tickets come before it)
                        b',"tickets":[',
                        b",".join(ticket for _, ticket in to_make),
                        b'],"recent":[',
                        b",".join(ticket for _, ticket in made[:RECENT]),
                        b"]}",
                    )
                )
                etag = etag_of(body)
                if answer is None or answer.etag != etag:  # (the same bytes as the last time are not packed again)
                    answer = Written(etag, gzip.compress(body, compresslevel=PACKED, mtime=0))
            screen.orders, screen.read, screen.head, screen.answer = orders, read, head, answer
            return answer


class KitchenScreensIn(BaseModel):
    """After how many minutes in the kitchen a ticket turns amber and red; one left out keeps its value."""

    warn: int | None = None
    late: int | None = None


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    feed: ChangeFeed
    kitchen_looks: Looks
    kitchen_memo: OrderMemo
    pricing: PricingRules
    printing: PrintService
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_kitchen(app: FastAPI) -> None:
    hub: Needs = app.state
    # what each order's log says of the kitchen, kept while the log stays as it was: some 300 bytes a dish.
    # As many as the sales, for the same days: a quarter beside the quarter before it
    memo = OrderMemo(lambda state, taxes, rules, one: kitchen_of(state), keep=KEEP)
    hub.kitchen_memo = memo
    # what each screen was last answered, kept while it stands
    looks = Looks()
    hub.kitchen_looks = looks

    def listed(stations: str, most: int, message: str, *, none: bool = False) -> list[str]:
        codes = list(dict.fromkeys(code.strip() for code in stations.split(",") if code.strip()))
        if (not codes and not none) or len(codes) > most or not all(STATION.match(code) for code in codes):
            raise HTTPException(422, {"error": "bad_value", "message": message})
        return codes

    def answer(request: Request, codes: list[str], *, passing: bool) -> Response:
        store = hub.store
        now_ms = store.now_ms()
        # the open orders, the ones that changed while a ticket could still be on a screen (a to-go order
        # paid and closed is still being cooked), and the ones promised for about now (a catering order paid
        # and closed days ago)
        entries = {entry.order_id: entry for entry in store.index(status="open")}
        for more in (
            store.index(active_since=now_ms - KEEP_MS),
            store.index(promised=(now_ms - KEEP_MS, now_ms + AHEAD_MS)),
        ):
            for entry in more:
                entries.setdefault(entry.order_id, entry)
        printing: PrintService = hub.printing
        settings: SettingStore = hub.settings
        picked = list(entries.values())
        # every look reads how things stand for itself, as it always did; what is kept is held to that
        kept = looks.answer(
            frozenset(codes),
            passing,
            picked,
            store.views(picked),
            now_ms=now_ms,
            waiting=printing.not_yet(),
            takeout=printing.takeout_station(),
            skips=printing.skips,
            names=printing.station_names() if printing.station_names is not None else {},
            courses=printing.course_names() if printing.course_names is not None else {},
            allergens=printing.allergen_names(),
            minutes=settings.get("kitchen_screens"),
        )
        return answered(request, kept)

    @app.get("/kitchen/screen", responses=gives(KitchenScreen))
    def read_kitchen_screen(
        request: Request,
        stations: str = Query(max_length=300, description="the screen's stations by code, with commas between"),
    ) -> Response:
        """What the screen of these stations has to make: `tickets`, the longest in the kitchen first, each
        with whose it is, since when, and its `lines` as the paper ticket words them; `recent`, the last ones
        it finished; and `warn` and `late`, the minutes after which a ticket turns amber and red."""
        codes = listed(stations, STATIONS_MAX, "Name one to eight stations by their codes.")
        return answer(request, codes, passing=False)

    @app.get("/kitchen/pass", responses=gives(KitchenPass))
    def read_kitchen_pass(
        request: Request,
        stations: str = Query("", max_length=1200, description="the stations the pass watches; none: all of them"),
    ) -> Response:
        """The pass: the dishes of these stations (of every station when none is named) whole on one ticket,
        the longest in the kitchen first. Each line says where it is cooked and whether that station has made
        it (`cooks`), and is `done` once the pass sent it out; `recent` is the last tickets that went out."""
        codes = listed(stations, PASS_MAX, "Name the stations by their codes.", none=True)
        return answer(request, codes, passing=True)

    @app.get("/reports/kitchen", dependencies=[Depends(holder("reports"))], responses=gives(KitchenTimes))
    def read_kitchen_times(
        first: str | None = Query(None, alias="from", pattern=DAY, description="the first day of service"),
        last: str | None = Query(None, alias="to", pattern=DAY, description="the last day of service"),
    ) -> dict[str, Any]:
        """How long the kitchen took over a span of days, by what its screens marked: `span` with the tickets
        every station made (`made`), the sends that went out (`out`), each of the `stations`, `hours` and
        `days`, the slowest `dishes` and the `slowest` tickets; `before`, the totals of the days to hold
        beside it; and `late_min`, the minutes from which a ticket counts as late (0: none do)."""
        store = hub.store
        now_ms = store.now_ms()
        span = the_span(first, last, now_ms)
        before = comparison(*span)
        picked = orders_between(app, *span_ms(before[0], span[1]))
        printing: PrintService = hub.printing
        settings: SettingStore = hub.settings
        report = kitchen_times(
            memo.each(picked, store.views, taxes=hub.taxes, rules=hub.pricing),
            span,
            before,
            now_ms=now_ms,
            takeout=printing.takeout_station(),
            skips=printing.skips,
            station_names=printing.station_names() if printing.station_names is not None else {},
            late_min=int(settings.get("kitchen_screens")["late"]),
        )
        return {**report, "max_days": MAX_DAYS, "now_ms": now_ms}

    @app.get("/settings/kitchen_screens", responses=gives(KitchenScreensKept))
    def read_kitchen_screens() -> dict[str, Any]:
        """The colours of a ticket on a station's screen: the minutes it has been in the kitchen when it turns
        amber (`warn`) and red (`late`); 0 for never."""
        settings: SettingStore = hub.settings
        return settings.get("kitchen_screens")

    @app.put("/settings/kitchen_screens", dependencies=[Depends(a_manager)], responses=gives(KitchenScreensKept))
    def write_kitchen_screens(body: KitchenScreensIn) -> dict[str, Any]:
        """A manager sets when a ticket turns amber and red. Every station's screen follows at once."""
        settings: SettingStore = hub.settings
        try:
            cleaned = clean_kitchen_screens({**settings.get("kitchen_screens"), **body.model_dump(exclude_none=True)})
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        try:
            saved = settings.put("kitchen_screens", cleaned)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("settings")
        return saved
