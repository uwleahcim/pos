"""Online orders on the wire. The rules live in `pos.online`; these are the calls (docs/online-orders.md).

- `POST /online/push`: GloriaFood sends an order here the moment it is accepted, with this restaurant's key
  for pushes in the `Authorization` header. The body is what it answers when asked: `{"count": 1, "orders":
  [...]}` (one order by itself and a bare list are read too). The orders are written down and put on the
  POS before it is answered: 200 `{"received": n}`. An order that is here already, because the hub's asking
  brought it first or GloriaFood sent it twice, is the same order and nothing happens (but one that was
  here unanswered and comes accepted now goes on the POS: `pos.online.inbox.Inbox.again`). Turned away: 404 on
  a hub with no key for pushes, 401 `refused` without the key (the body is not read), 413 `too_big`, 422
  `unreadable` (kept as it came, for a person), 503 `standby` on a hub that cannot write orders down, 503
  `not_written` when the database would not take one (it is held, and written at the next round). Nothing
  of what was sent is in an answer, and no reason: whoever knocks learns nothing.
- `GET /online/status`: how the online orders are doing: whether the hub has GloriaFood's key for asking
  (`configured`), whether its minute's round is running (`running`) and it can write orders down
  (`writable`), when GloriaFood was last asked and last answered (`asked_ms`, `answered_ms`) and why it did
  not (`last_failure`: `at_ms`, `reason`); whether it takes pushes (`push.configured`), when the last one
  came (`push.pushed_ms`) and the last one it turned away (`push.refused`: `at_ms`, `reason`, `count`
  since the hub started), and how the tunnel that brings pushes in stands (`push.tunnel`: `there`,
  `state`, `since_ms`, `reason`, as `pos.online.wayin` reads them); today's orders by what became of them
  and by how they came first (`today`:
  `came`, `by_push`, `by_poll`, `placed`, `booked` (tables, into the reservation book), `kept`, `failed`,
  and `unread`: what GloriaFood sent that could not be read), how many are still to be put on the POS
  (`waiting`), and the ones a person should look at (`look`), each by GloriaFood's number (`id`), with its
  `kind`, `state`, how it came (`via`), the POS order it became (`order_id`) and what there is to say of it
  (`said`). Nothing of a customer is in it, and no key.
  A restaurant with several accounts at GloriaFood (`pos.online.accounts`) is told of each in `accounts`:
  its `id`, the `name` the restaurant gave it, whether it is the one for testing (`test`), whether the hub
  asks it (`configured`), when it was last asked and last answered and why it did not, and how many of
  today's orders it brought (`came`). `asked_ms`, `answered_ms` and `last_failure` beside them are of all
  the accounts together. A `look` row says its account (`account`, and `store`: its name; `test`), and so
  does a `not_answering` trouble where there are several.
  `look` rows also say since when they are as they are (`at_ms`) and whether that is after somebody last
  looked (`new`; never for one that is still being tried, nor for a push that could not be read on a hub
  that also asks); `news` counts those, and `seen_ms` is when somebody last looked. `trouble` lists what is
  wrong right now, each with a `code` (`not_answering`: asking GloriaFood has failed for five minutes;
  `pushes_refused`: orders come only by the asking while pushes are turned away), `since_ms`, the `reason`
  and whether it is `urgent` (no order is reaching the POS).
- `POST /online/seen` (`{"by": "Mike"}`): somebody looked at the ones to look at. Nothing of them changes:
  they stay listed, and are no longer `new` on any screen. Answers with the status after it. Who looked
  is whoever signed in at the screen (`pos.api.auth.acting_name`), whatever `by` says: 401 `signed_out`
  with nobody signed in. 503 `read_only` on a hub that cannot write.
- `POST /online/fetch`: asks GloriaFood now, as the hub does every minute by itself, and answers with what
  that round did (`asked`, `came`, `known`: here already, `placed`, `booked`, `kept`, `failed`), whether
  GloriaFood `answered` (every account, where there are several: `accounts` then says each, with its
  `answered`, `reason` and how many orders `came`) and the `reason` it did not, and the `status` after it.
  It is the button **Ask now** on the
  Online orders screen and `hubctl online fetch`. GloriaFood is not asked again within fifteen seconds of
  the last asking (`pos.online.service.ASK_GAP_MS`, from when that one ended), nor while it is being asked
  this moment: then nothing is done, nothing is waited for, and `soon` is true. Like the
  screens' other calls here it takes no token: it does what the hub's own minute does, no oftener than
  that. 409 `no_key` when the hub has no key for asking.
- `GET /online/orders/{id}`: one order as GloriaFood sent it, by GloriaFood's number, with everything of
  the customer taken out (`pos.online.place.hidden`): for looking at the shape of an order that went on
  wrong. 404 `unknown_order`; 410 `forgotten` once the order is older than the hub keeps it as it came.

Putting an order on the POS is this module's too (`add_online_orders` sets `OnlineOrders.put`): the
operations `pos.online.place` makes are numbered, stored and printed as a screen's are, by the same steps.
So is telling the POS what GloriaFood says of an order later (`OnlineOrders.change`, `pos.online.after`):
an order marked ready in GloriaFood's app is ready on the POS, one that was cancelled is voided and its
VOID tickets print, and a booked table that was cancelled is cancelled in the book. The customer of an
order GloriaFood marked ready is sent the POS's own ready text, as when Ready is pressed at the counter
(GloriaFood sends none; docs/texts.md), unless the hub hears of it too late for it to be news
(`pos.online.after.news`).
So is writing a table that was booked on the website into the reservation book (`OnlineOrders.book`): what
`pos.online.book` reads of it is handed to `Reservations.take`, once, and the screens that show the book are
told. No call here writes a reservation: a screen cannot make one up as the website's.
And so is where the hub writes down that it is asking GloriaFood (`OnlineOrders.mark`, `Asking`): the
setting `online_asking`, which no call reads or writes. A hub that starts and finds it still set was cut off
before it wrote down what GloriaFood answered, and says so (`pos.online.service.OnlineOrders._look_back`).
"""

from __future__ import annotations

import logging
from collections.abc import Mapping
from typing import TYPE_CHECKING, Any, Protocol

import psycopg
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool

from .. import db
from ..money import rule_of
from ..online.after import After, news, off, ops_after, slip_words, unknown
from ..online.book import BY as BOOKED_BY
from ..online.book import RESERVATION_TYPES, Booked, wanted
from ..online.door import body_of
from ..online.gloriafood import NAME, pushed_by
from ..online.inbox import Arrival
from ..online.place import DEVICE, CannotPlace, Placed, ext_id_of, hidden, ops_for, order_id_for
from ..online.service import SEVERAL, UNREADABLE, NotKept, OnlineOrders, PushRefused, cut_short
from ..orders.check import check_for
from ..orders.counts import count_ops, holds
from ..reservations import WEBSITE, Refused, Reservations
from ..sync.hlc import Clock
from ..sync.oplog import is_delivery
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.online import OnlineAsked, OnlineOrderKept, OnlinePushTaken, OnlineStatus
from .auth import Signing, acting_name, somebody
from .owed import TEXTS, TICKETS, follow

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from ..online.wayin import WayIn
    from ..orders.adjustments import PricingRules
    from ..orders.numbers import OrderNumbers
    from ..printing.service import PrintService
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .feed import ChangeFeed

log = logging.getLogger("pos.online")

SEEN = "online_seen"
"""The setting that keeps when somebody last looked at the online orders to look at, and who."""
ASKING = "online_asking"
"""The setting in which the hub writes down that it is asking GloriaFood, and since when (`Asking`)."""
TOPIC = "online"
"""What the change feed says when there is something new to look at, or somebody looked."""
LOOK = "Look at it in GloriaFood's own app."
BOOK_TOPIC = "reservations"
"""What the change feed says when the reservation book changed (`pos.api.reservations`)."""
PUSH_ERRORS = {401: "refused", 404: "not_found", 422: "unreadable", 503: "standby"}
"""What a push that is turned away is answered, by status: one word, and nothing of why."""


class OnlineSeenIn(BaseModel):
    """Who looked at the online orders that need looking at."""

    by: str = Field("", max_length=80)


class Asking:
    """Where the hub writes down that it is asking GloriaFood (`pos.online.service.Mark`): the location's
    setting `online_asking`, `{"since_ms": <when the asking began>}`, and `{"since_ms": null}` once what
    GloriaFood answered is written down. It is in the database beside the orders, so the hub that starts
    after a power cut reads it, and so does the location's other hub when it takes over. `settings` gives
    the store when it is asked: the hub's own, whichever it is by then."""

    def __init__(self, settings: Any) -> None:
        self._settings = settings

    def since(self) -> int | None:
        try:
            at = self._settings().get(ASKING).get("since_ms")
        except (psycopg.Error, db.Closed) as err:
            raise NotKept(type(err).__name__) from err
        return at if isinstance(at, int) and not isinstance(at, bool) and at > 0 else None

    def put(self, since_ms: int | None) -> None:
        try:
            self._settings().put(ASKING, {"since_ms": since_ms})
        except (ReadOnlyError, psycopg.Error, db.Closed) as err:
            raise NotKept(type(err).__name__) from err


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    feed: ChangeFeed
    menu: MenuService
    numbers: OrderNumbers
    online: OnlineOrders
    pricing: PricingRules
    printing: PrintService
    reservations: Reservations
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile
    wayin: WayIn


def add_online_orders(app: FastAPI, number_orders: Any) -> None:
    """Wires the online orders into the hub: how one is put on the POS, the slip for one somebody has to
    look at, and the calls above. `number_orders` is the hub's own numbering of to-go orders."""
    hub: Needs = app.state
    online: OnlineOrders = hub.online
    clock = Clock(DEVICE, lambda: hub.store.now_ms())

    def origin_of(ext_id: str | None) -> dict[str, Any]:
        """Which of the restaurant's accounts an order came from, as it was written down with it: the
        account, its name and that it is the one for testing. Nothing for an order no account is known of."""
        arrival = online.inbox.get(NAME, ext_id) if ext_id is not None else None
        account = online.account(arrival.account) if arrival is not None else None
        if account is None:
            return {}
        return {"account": account.id, "store": account.name, "test": account.test}

    def store_of(arrival: Arrival) -> str:
        name = online.store_of(arrival.account)
        return f" ({name})" if name else ""

    def put(order: Mapping[str, Any]) -> Placed:
        store = hub.store
        ext_id = ext_id_of(order)
        if ext_id is not None and store.entry(order_id_for(ext_id)) is not None:
            # It is on the POS: what became of it could not be written down the last time. One order.
            return Placed(order_id_for(ext_id), ())
        menu = hub.menu
        menu.refresh()
        placed = ops_for(
            order,
            menu,
            stamp=clock.now,
            check_of=lambda state: check_for(state, hub.taxes, hub.pricing),
            rules=hub.pricing,
            minutes=hub.settings.get("quotes").get("minutes"),
            now_ms=store.now_ms(),
            origin=origin_of(ext_id),
            cent_rule=rule_of(hub.settings.get("cent_rounding").get("rule")),
        )
        # Stored and taken off the numbers left as one step, like a screen's order. An online order is
        # never refused for a dish that ran out: it was sold, and somebody accepted it.
        # One that comes marked ready already goes on as ready, and its customer gets the POS's ready text
        # like any order made ready (GloriaFood sends no text). Not when that is old news: the hub was off,
        # and the customer has come and gone.
        told = order.get("ready") is not True or news(order, store.now_ms())
        owes = (TICKETS, TEXTS) if told else (TICKETS,)
        with menu.counting():
            try:
                ops, number = number_orders(hub.numbers, placed.ops)
                accepted = store.append(ops, owes=owes, number=number)
            except ReadOnlyError:
                hub.numbers.forget()  # a standby: the day's numbers are the other hub's to give meanwhile
                raise
            counted = menu.counts()
            if accepted and counted:
                menu.take({dish: n for dish, n in holds(store.state(placed.order_id), counted).items() if n})
        if accepted and not told:
            log.info("online order %s: it came ready too long ago for a text to its customer", ext_id)
        follow(app, accepted, owes)  # the screens hear of it, then its tickets print (pos.api.owed)
        return placed

    def book(order: Mapping[str, Any]) -> Booked:
        """A table booked on the website goes into the reservation book, once: under the website's own
        number for it, so one that is there already is the same one given again, and stands as a host left
        it. What the book's own rules refuse is said in the book's words, for a person to write in by hand."""
        reservations: Reservations = hub.reservations
        want = wanted(order, now_ms=reservations.now_ms())
        try:
            booking, new = reservations.take(
                want.booking_id,
                want.name,
                want.size,
                want.at_ms,
                phone=want.phone,
                note=want.note,
                by_id=DEVICE,
                by=BOOKED_BY,
            )
        except Refused as err:
            raise CannotPlace(f"the book would not take it ({err.message.rstrip('.')})") from None
        if not new:
            return Booked(booking.booking_id)
        hub.feed.changed(BOOK_TOPIC)  # the book and the floor map read it now
        return Booked(booking.booking_id, want.said, late=want.late)

    def change(arrival: Arrival, order: Mapping[str, Any]) -> After | None:
        """What GloriaFood says now of an order that is on the POS, or of a table that is in the book, is
        told to the POS. Gives what was done; nothing when the POS said it already."""
        word = unknown(order)
        if word:
            # nothing is done on a word nobody here has read; it is named, so that somebody can read it
            log.warning("online order %s: GloriaFood now says %r, which the POS does not know", arrival.ext_id, word)
            return None
        if arrival.state == "booked":
            return unbook(arrival, order)
        store = hub.store
        if arrival.order_id is None or store.entry(arrival.order_id) is None:
            return None
        after = ops_after(order, store.state(arrival.order_id), stamp=clock.now)
        if not after.ops:
            return None
        menu = hub.menu
        # Ready in GloriaFood's app is ready on the POS, and the customer is told as when Ready is pressed
        # at the counter: the ready text (none for a delivery, which is brought). Only while it is news.
        told = news(order, store.now_ms())
        owes = (TICKETS, TEXTS) if told else (TICKETS,)
        # stored like a screen's operations; a counted dish that is voided goes back on its number
        with menu.counting():
            ops, _, given_back = count_ops(menu, store, list(after.ops))
            accepted = store.append(ops, owes=owes)
            menu.take(given_back)
        if not accepted:
            return None  # it is in the log already: said before
        if not told:
            log.info("online order %s: what GloriaFood says of it is too old for a text", arrival.ext_id)
        follow(app, accepted, owes)  # the screens hear of it, then its tickets print (pos.api.owed)
        return after

    def unbook(arrival: Arrival, order: Mapping[str, Any]) -> After | None:
        """A table booked on the website that GloriaFood says is cancelled is cancelled in the book, as a
        host would cancel it, unless the party sat down already or its day is over."""
        word = off(order)
        if not word:
            return None
        reservations: Reservations = hub.reservations
        booking_id = f"{WEBSITE}{arrival.ext_id}"
        booking = reservations.store.get(booking_id)
        if booking is None or booking.status not in ("booked", "seated") or booking.day < reservations.today():
            return None  # out of the book already, or a day that is over: nothing to do, and nothing to say
        was = f"it was {word} in GloriaFood"
        if booking.status == "seated":
            said = f"{was}, and the party has a table already: it stays in the book"
            return None if arrival.said == said else After(said=said)
        reservations.cancel(booking_id, "cancelled", by=BOOKED_BY)
        hub.feed.changed(BOOK_TOPIC)  # the book and the floor map read it now
        return After(said=f"{was}: it is out of the book")

    def notice(arrival: Arrival, said: str) -> None:
        """The slip for an order somebody has to look at: one that is not on the POS, or is on it and was
        not sent to the kitchen, or was cancelled after it went on; and for a booked table that is not in
        the book, or came after its time."""
        number = f"Online order {arrival.ext_id}{store_of(arrival)}"
        key = f"online:{arrival.source}:{arrival.ext_id}"
        if cut_short(arrival):
            # the hub before this one was cut off while it asked: `said` is the hub's own sentence for it
            what, _, why = said.partition(": ")
            words = [
                "ONLINE ORDERS: LOOK",
                f"{what[:1].upper()}{what[1:]}. {why[:1].upper()}{why[1:]}.",
                "Look at GloriaFood's own app and ring in by hand what is missing.",
            ]
        elif arrival.kind == UNREADABLE:
            words = [
                "ONLINE ORDERS: LOOK",
                f"GloriaFood{store_of(arrival)} sent the hub something it could not read. There may be online "
                "orders in it that are not on the POS.",
                "Look at GloriaFood's own app and ring in by hand what is missing.",
            ]
        elif arrival.kind == SEVERAL:
            words = ["NOT ON THE POS", f"{said}.", "The hub lists them: sudo hubctl online status."]
        elif arrival.kind in RESERVATION_TYPES and arrival.state == "booked":
            words = [
                "RESERVATION CAME LATE",
                f"Online reservation {arrival.ext_id}{store_of(arrival)}: {said}.",
                "It is in the book now. See whether the party is here.",
            ]
        elif arrival.kind in RESERVATION_TYPES:
            words = [
                "NOT IN THE BOOK",
                f"Online reservation {arrival.ext_id}{store_of(arrival)}: {said}.",
                f"{LOOK} Write it into the book by hand if the table is still to come.",
            ]
        elif arrival.state == "placed":
            state = hub.store.view(arrival.order_id) if arrival.order_id else None
            order_no = state.fields.get("order_no") if state is not None else None
            if isinstance(order_no, int):
                number = f"Online order #{order_no} ({arrival.ext_id}){store_of(arrival)}"
            if arrival.raw is not None and off(arrival.raw):
                # cancelled after it went on the POS: a slip of its own, beside any it had when it came
                voided = state is not None and state.status == "void"
                delivery = state is not None and is_delivery(state.fields)
                words = slip_words(number, said, voided=voided, delivery=delivery)
                key = f"{key}:off"
            else:
                words = [
                    "NOT SENT TO THE KITCHEN",
                    f"{number}: {said}.",
                    "Send it from the order if it still has to be cooked. If it was rung in by hand meanwhile, "
                    "void one of the two.",
                ]
        else:
            words = ["NOT ON THE POS", f"{number}: {said}.", f"{LOOK} Ring it in by hand if it still has to be made."]
        hub.printing.notice(words, key=key)

    def seen_ms() -> int:
        """When somebody last looked; never, where the settings cannot be read (everything is new then)."""
        try:
            at = hub.settings.get(SEEN).get("at_ms")
        except Exception:  # noqa: BLE001 - how the online orders are doing is said without it
            return 0
        return at if isinstance(at, int) and not isinstance(at, bool) else 0

    def status() -> dict[str, Any]:
        said = online.status(seen_ms())
        # the tunnel that brings pushes in, as it says it stands (`pos.online.wayin`): for `hubctl online status`
        tunnel = hub.wayin.tunnel()
        said["push"]["tunnel"] = {name: tunnel[name] for name in ("there", "state", "since_ms", "reason")}
        return said

    online.put = put
    online.book = book
    online.change = change
    online.notice = notice
    online.news = lambda: hub.feed.changed(TOPIC)  # the screens hear that there is something to look at
    online.mark = Asking(lambda: hub.settings)  # that it is asking, written down for the hub that starts next

    @app.post("/online/push", responses=gives(OnlinePushTaken))
    async def online_push(request: Request) -> JSONResponse:
        """A push of GloriaFood's. Its key is looked at before a byte of the body is read."""
        try:
            online.admit(request.headers.get("authorization"))
            body = await body_of(request)
            if body is None:
                return JSONResponse({"error": "too_big"}, 413)
            # each order is put to the account whose key it carries, before that key is dropped
            done = await run_in_threadpool(online.push, lambda: pushed_by(body, online.whose))
        except PushRefused as err:
            return JSONResponse({"error": PUSH_ERRORS[err.status]}, err.status)
        if done["unwritten"]:
            return JSONResponse({"error": "not_written"}, 503)
        return JSONResponse({"received": done["received"]})

    @app.get("/online/status", responses=gives(OnlineStatus))
    def online_status() -> dict[str, Any]:
        return status()

    @app.post("/online/seen", dependencies=[Depends(somebody)], responses=gives(OnlineStatus))
    def online_seen(body: OnlineSeenIn) -> dict[str, Any]:
        """Somebody looked at the online orders to look at: from now on they are new on no screen."""
        by = acting_name(hub, body.by) or ""  # whoever signed in at the screen
        looked = {"at_ms": online.now_ms(), "by": " ".join(by.split())}
        try:
            hub.settings.put(SEEN, looked)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed(TOPIC)
        return status()

    @app.post("/online/fetch", responses=gives(OnlineAsked))
    def online_fetch() -> dict[str, Any]:
        if not online.configured:
            raise HTTPException(409, {"error": "no_key", "message": "This hub has no key for online orders."})
        return {**online.ask_now(), "status": status()}

    @app.get("/online/orders/{ext_id}", responses=gives(OnlineOrderKept))
    def online_order(ext_id: str) -> dict[str, Any]:
        arrival = online.inbox.get(online.name, ext_id)
        if arrival is None:
            raise HTTPException(404, {"error": "unknown_order", "message": "No online order with that number."})
        if arrival.raw is None:
            raise HTTPException(410, {"error": "forgotten", "message": "That order is older than the hub keeps."})
        store = online.store_of(arrival.account)
        return {**arrival.about(), **({"store": store} if store else {}), "order": hidden(arrival.raw)}
