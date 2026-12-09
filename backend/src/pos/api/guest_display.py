"""The guest display on the wire (docs/guest-display.md). What a guest reads is worked out in
`pos.guest_display`; these are the calls.

- `POST /guest-display/showing` `{"device": "mac1", "order_id": "o-17"}`: the screen `mac1` has this order
  open now; `order_id` null, or left out, when it has none open any more. Every screen where orders are taken
  says it, whether a display is linked to it or not: it is one small call as an order is opened and one as
  it is left. News of it goes out on the change feed as the topic `showing`.
- `GET /guest-display?of=mac1&by=ipad1`: what the display `ipad1`, linked to `mac1`, shows now. `showing` is
  the order that screen has open (null: none); `order` is that order as a guest reads it (`guest_view`), or
  null while there is nothing to show of it (no dish on it yet, an order the hub has not been sent yet, a
  voided one); `left` is the order that screen had open before (`order_id`), whether it is paid in full now
  (`paid_in_full`) and what to call its guest (`name`), so the display can thank the guest whose order was
  paid and left in one tap, or null;
  `guest` is how to greet the guest of the order that screen has open: `name`, what to call them, and
  `back`, whether they have been here before; null when the order names nobody and carries no number that
  ordered before. It is there before the first dish is, so the display greets by name the moment the order
  is opened;
  `head` is the restaurant's own lines, as on its bills, for the display to greet with; `known` says whether
  the hub hears from that screen at all right now. A display holds the change feed open and reads this again
  when `showing` is told or the order it shows changes, so an answer that has not changed costs a 304.
  `by` is the display's own name: it picks the tip rules the display follows (its own, or the location's),
  and is how the hub knows which displays there are. One that leaves it out follows the location's.
- `GET /guest-display/displays`: the guest displays the hub has heard from since it started, and the ones
  with tip rules of their own, by name: `{"displays": [{"device", "of", "seen_ms", "own"}]}`, for the page
  where a manager sets a display's own rules.
- `POST /guest-display/tip` `{"of": "mac1", "by": "ipad1", "order_id": "o-17", "percent": 20}`: the guest
  tapped a tip on the display. One of `percent` (a suggested percentage), `amount` (a suggested dollar
  amount, on a small check), `round_up` (a suggested round-up of the total, by its step: 1, 5 or 10), `none`
  (the "No tip" button) or `change` (they want to choose again). It is
  taken only where the rules that display follows say guests tap (`tip_tap`), for the order open on `of`,
  while that order is open and not paid in full, and only for a suggestion the display shows right now: the
  hub works the amount out again and takes no amount from the display. A tip goes on the check as a charge,
  a gratuity (`pos.guest_display.tip_ops`), written by the hub as the device `guest`; staff take it off on
  the register like any charge. "No tip" is written nowhere: the hub remembers it until it restarts.
  `change` takes the guest's own tip off again, or forgets the "No tip". Answers `{"order": ...}`, the order
  as that display shows it now; 409 `{"error"}` with `no_taps`, `not_showing`, `not_open`, `paid` or
  `not_offered` otherwise.
- `GET /settings/guest_display`, `PUT /settings/guest_display` (manager token): the tip rules
  (`pos.guest_display.clean_guest_display`): `tips` (suggest a tip under the total; off until a manager turns it
  on), `tip_percents` (one to six whole percentages), `tip_round_ups` (none to three of 1, 5 and 10: tips that
  round the total up to the next whole dollar, $5 or $10), `tip_base` (`before_tax` or `after_tax`), `tip_tap`
  (guests tap a suggestion), `no_tip` (a "No tip" button with them), `small_under` and `small_amounts` (a
  check under this suggests these dollar amounts instead), and `devices`, the displays with rules of their
  own, by name: the same eight each. A PUT that names `devices` replaces all of them. An order's `tips` in
  the answer above are worked out from the rules its display follows (`pos.guest_display.tips_of`).

Who the guest is follows the guest list (docs/guest-list.md): the one who pays the check (`payer_of`), so
the number typed on the order, or the party seated on a table's check. "Back" means that number ordered
before, or sat on another check: read from the log's index, and kept for a minute, since a display reads
again with every dish.

Anyone at a terminal may read it, like an order's check: it is the check, with less on it. A tap needs no
sign-in either: nobody is signed in on a guest display, and all a tap can do is put one of the suggested
tips on the order a register has open, where staff see it at once and can take it off.
"""

from __future__ import annotations

import json
import threading
import time
from collections.abc import Callable
from decimal import Decimal, InvalidOperation
from typing import TYPE_CHECKING, Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query, Response
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, Field

from .. import localtime
from ..customers import SHORTEST
from ..devices import DevicesSeen
from ..guest_display import (
    DEVICE,
    Showing,
    clean_guest_display,
    guest_view,
    host_view,
    offered,
    rules_for,
    tip_off_ops,
    tip_ops,
    tip_tapped,
    tips_of,
)
from ..orders.check import check_for
from ..orders.guests import payer_of
from ..printing.bill import bill_for
from ..settings import SettingStore
from ..sync.hlc import Clock
from ..sync.oplog import Op, OrderState, in_words, phone_digits
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.display import Displays, GuestDisplay, GuestDisplayKept, ShowingSaid, TipTapped
from .auth import a_manager
from .owed import TICKETS, follow

if TYPE_CHECKING:
    from ..check_guests import CheckGuests
    from ..orders.adjustments import PricingRules
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .feed import ChangeFeed

BACK_KEPT_S = 60.0
"""How long the hub keeps whether a number has been here before: a display reads again with every dish rung
in, and the answer changes only when an older order is voided."""


class ShowingIn(BaseModel):
    """What a screen has open: `device` is its name, `order_id` the order, or null for none."""

    device: str = Field(min_length=1, max_length=120)
    order_id: str | None = Field(None, max_length=200)


DISPLAYS_KEPT = 200
"""The most guest displays the hub keeps the names of, and the most orders it remembers a "No tip" for."""


class GuestDisplayIn(BaseModel):
    """What the guest displays show besides the order; one left out keeps its value. `devices` are the
    displays with rules of their own, by name; naming it replaces all of them."""

    tips: bool | None = None
    tip_percents: list[int] | None = Field(None, max_length=10)
    tip_round_ups: list[int] | None = Field(None, max_length=10)
    tip_base: str | None = None
    tip_tap: bool | None = None
    no_tip: bool | None = None
    small_under: str | float | None = None
    small_amounts: list[str | float] | None = Field(None, max_length=10)
    devices: dict[str, Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(None, max_length=200)


class TipIn(BaseModel):
    """A guest's tap on a display's tip suggestions: `of` the screen the display is linked to, `by` the
    display's own name, `order_id` the order it shows, and one of `percent`, `amount`, `round_up`, `none` or
    `change`."""

    of: str = Field(min_length=1, max_length=120)
    by: str = Field("", max_length=120)
    order_id: str = Field(min_length=1, max_length=200)
    percent: int | None = None
    amount: str | None = Field(None, max_length=20)
    round_up: int | None = None
    none: bool = False
    change: bool = False


def _figure(value: Any) -> str:
    """An amount as a display says it: "1,250.00"."""
    try:
        return f"{Decimal(str(value or '0')):,.2f}"
    except InvalidOperation:
        return "0.00"


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    check_guests: CheckGuests
    devices: DevicesSeen
    feed: ChangeFeed
    pricing: PricingRules
    settings: SettingStore
    showing: Showing
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_guest_display(app: FastAPI, head: Callable[[], tuple[str, ...]]) -> None:
    """`head` answers the restaurant's own lines as its bills carry them."""
    hub: Needs = app.state
    devices: DevicesSeen = hub.devices
    been: dict[tuple[str, str], tuple[float, bool]] = {}  # (order, number) -> (when asked, been here before)
    displays: dict[str, tuple[str, str, int]] = {}  # a display, by name -> (as it spells it, linked to, when)
    declined: dict[str, None] = {}  # the orders whose guest tapped "No tip", oldest first
    clock = Clock(DEVICE, lambda: hub.store.now_ms())
    writing = threading.Lock()  # the clock stamps for one tap at a time
    listing = threading.Lock()  # `displays` is written by every read and read by the manager's page

    def seen(state: OrderState | None, by: str | None = None) -> dict[str, Any] | None:
        """An order as a guest reads it now on the display `by`, or None: the hub does not have it, or there
        is nothing to show. Where the guest taps, what they chose stands in for the suggestions."""
        if state is None:
            return None
        settings: SettingStore = hub.settings
        rules = rules_for(settings.get("guest_display"), by)
        check = check_for(state, hub.taxes, hub.pricing)
        tips = tips_of(check, rules)
        tip: dict[str, Any] | None = None
        if rules.get("tips") and rules.get("tip_tap") and state.status == "open":
            tapped = tip_tapped(state)
            if tapped is not None:
                tips, tip = None, {"amount": _figure(tapped.value)}
            elif tips is not None and state.order_id in declined:
                tips, tip = None, {"amount": None}
        return guest_view(
            bill_for(check, state.fields, at=localtime.now()), state.fields, state.status, tips=tips, tip=tip
        )

    def write(state: OrderState, ops: list[Op]) -> None:
        """Stores what a tap wrote on a check, as a screen's own operations are, and tells the screens."""
        store = hub.store
        fresh = [op for op in ops if op.op_id not in store]
        if not fresh:
            return
        try:
            accepted = store.append(fresh, owes=(TICKETS,))
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        follow(app, accepted, (TICKETS,))  # the screens hear of it, and the kitchen where it is theirs

    def back(state: OrderState, phone: str) -> bool:
        """Whether this number ordered before this order was opened, or sat on another check."""
        if len(phone) < SHORTEST:
            return False
        now, key = time.monotonic(), (state.order_id, phone)
        kept = been.get(key)
        if kept is not None and now - kept[0] < BACK_KEPT_S:
            return kept[1]
        opened = state.first.wall_ms if state.first is not None else None
        answer = any(
            entry.order_id != state.order_id
            and entry.status != "void"
            and entry.first_ms is not None
            and (opened is None or entry.first_ms < opened)
            for entry in hub.store.index(phone=phone)
        ) or any(guest.order_id != state.order_id for guest in hub.check_guests.of_phone(phone))
        if len(been) > 500:
            been.clear()
        been[key] = (now, answer)
        return answer

    def host(state: OrderState | None) -> dict[str, Any] | None:
        """How to greet the guest of an order (`host_view`), or None: a voided order, or nobody to name. The
        guest is the one who pays the check, as the guest list has it: the number typed on the order, or the
        party seated on a table's check; with several parties and no word on who pays, nobody yet."""
        if state is None or state.status == "void":
            return None
        typed = phone_digits(state.fields.get("phone"))
        seated = hub.check_guests.on({state.order_id})
        said = next((guest.phone for guest in seated if guest.pays), "")
        payer = payer_of(typed, [guest.phone for guest in seated], said)
        name: Any = in_words(state.fields, "customer_name")
        party = next((guest for guest in seated if guest.phone == payer), None) if payer else None
        if party is not None and (payer != typed or not str(name or "").strip()):
            name = party.name
        elif seated and not payer and not typed:
            name = None  # several parties at the table and nobody said who pays: no name is the right one
        return host_view(name, back=back(state, payer) if payer else False)

    @app.get("/settings/guest_display", responses=gives(GuestDisplayKept))
    def read_guest_display_setting() -> dict[str, Any]:
        """What the guest displays show besides the order: the tip rules of the location, and of each display
        with its own (`devices`); see the module."""
        settings: SettingStore = hub.settings
        return settings.get("guest_display")

    @app.put("/settings/guest_display", dependencies=[Depends(a_manager)], responses=gives(GuestDisplayKept))
    def write_guest_display_setting(body: GuestDisplayIn) -> dict[str, Any]:
        """A manager sets it. Every guest display follows at once."""
        settings: SettingStore = hub.settings
        try:
            cleaned = clean_guest_display({**settings.get("guest_display"), **body.model_dump(exclude_none=True)})
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        try:
            saved = settings.put("guest_display", cleaned)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("settings")
        return saved

    @app.post("/guest-display/showing", responses=gives(ShowingSaid))
    def say_showing(body: ShowingIn) -> dict[str, Any]:
        """A screen says which order it has open, or that it has none. Answers what the hub now holds."""
        showing: Showing = hub.showing
        devices.heard(body.device)
        order_id = (body.order_id or "").strip() or None
        if showing.say(body.device, order_id):
            hub.feed.changed("showing")
        return {"device": body.device, "order_id": order_id}

    @app.get("/guest-display/displays", responses=gives(Displays))
    def read_displays() -> dict[str, Any]:
        """The guest displays the hub has heard from since it started, and the ones with tip rules of their
        own, by name: `device`, the screen it is linked to (`of`; empty for one not heard from), when it last
        read (`seen_ms`; null likewise) and whether it has rules of its own (`own`)."""
        settings: SettingStore = hub.settings
        own = settings.get("guest_display").get("devices") or {}
        with listing:
            heard = list(displays.items())
        found = {name: {"device": said, "of": of, "seen_ms": at, "own": name in own} for name, (said, of, at) in heard}
        for name in own:
            found.setdefault(name, {"device": name, "of": "", "seen_ms": None, "own": True})
        return {"displays": sorted(found.values(), key=lambda row: row["device"].casefold())}

    @app.post("/guest-display/tip", responses=gives(TipTapped))
    def tap_tip(body: TipIn) -> dict[str, Any]:
        """A guest tapped one of the tips the display suggests, "No tip", or Change (see the module). Answers
        the order as that display shows it now."""
        showing: Showing = hub.showing
        settings: SettingStore = hub.settings
        store = hub.store
        rules = rules_for(settings.get("guest_display"), body.by)
        if not (rules.get("tips") and rules.get("tip_tap")):
            raise HTTPException(409, {"error": "no_taps"})
        if showing.of(body.of) != body.order_id:
            raise HTTPException(409, {"error": "not_showing"})
        with writing:
            state = store.view(body.order_id)
            view = seen(state, body.by)
            if state is None or view is None or state.status != "open":
                raise HTTPException(409, {"error": "not_open"})
            if view["paid_in_full"]:
                raise HTTPException(409, {"error": "paid"})
            if state.last is not None:
                clock.observe(state.last)  # after everything a screen wrote on it, whatever that screen's clock says
            if body.change:
                declined.pop(body.order_id, None)
                write(state, tip_off_ops(state, clock.now))
            elif body.none:
                if view["tips"] is None or not view["tips"]["no_tip"]:
                    raise HTTPException(409, {"error": "not_offered"})
                while len(declined) >= DISPLAYS_KEPT:
                    declined.pop(next(iter(declined)))
                declined[body.order_id] = None
            else:
                amount = offered(view["tips"], percent=body.percent, amount=body.amount, round_up=body.round_up)
                if amount is None:
                    raise HTTPException(409, {"error": "not_offered"})
                write(state, tip_ops(state, amount, clock.now))
            hub.feed.changed("showing")  # the display reads again, whatever the tap changed
            return {"order": seen(store.view(body.order_id), body.by)}

    @app.get("/guest-display", responses=gives(GuestDisplay))
    def read_guest_display(
        of: str = Query(min_length=1, max_length=120, description="the screen the display is linked to, by name"),
        by: str = Query("", max_length=120, description="the display's own name: it may have tip rules of its own"),
    ) -> Response:
        """What the guest display `by`, linked to the screen `of`, shows now (see the module)."""
        showing: Showing = hub.showing
        store = hub.store
        name = by.strip()
        if name:
            with listing:
                if name.casefold() not in displays and len(displays) >= DISPLAYS_KEPT:
                    displays.pop(next(iter(displays)))
                displays[name.casefold()] = (name, of, int(time.time() * 1000))
        order_id, left_id = showing.of(of), showing.left(of)
        state = store.view(order_id) if order_id is not None else None
        gone = store.view(left_id) if left_id is not None else None
        left = seen(gone, name)
        left_host = host(gone)
        answer = {
            "of": of,
            "known": showing.known(of),
            "head": list(head()),
            "showing": order_id,
            "order": seen(state, name),
            "guest": host(state),
            "left": None
            if left_id is None
            else {
                "order_id": left_id,
                "paid_in_full": left is not None and left["paid_in_full"],
                "name": left_host["name"] if left_host is not None else "",
            },
        }
        body = json.dumps(answer, ensure_ascii=False, allow_nan=False, separators=(",", ":"), default=jsonable_encoder)
        return Response(body.encode("utf-8"), media_type="application/json")
