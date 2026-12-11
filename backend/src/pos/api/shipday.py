"""Shipday's deliveries on the wire. The asking and the picture are `pos.shipday`; these are the calls
(docs/shipday.md).

- `GET /shipday`: Shipday's deliveries and drivers as the hub last heard of them.
  `on`: the hub has a key for Shipday; `read`: Shipday has answered at least once since the hub started
  (or since the key was typed); `trouble`: null, or why the last asking got no answer (`since_ms`,
  `reason`: `refused`, `limit`, `unreachable`, `slow`, `error`, `unreadable`, and `said` in words) while
  the rest stays as it was last heard; `eta`: whether Shipday says how far away a delivery is (`off`: not
  asked yet, `on`, `plan`: the account's plan has no such call).
  `orders`: the active ones, as Shipday lists them, each with Shipday's `id` and `number`, where it stands
  (`state`, Shipday's own word), the customer's `name`, `address` and `phone`, the `driver` who has it
  (`id`, `name`, `phone`) or null, its times in ms (`placed_ms`, `due_ms`, `assigned_ms`, `started_ms`,
  `picked_up_ms`, `arrived_ms`, `delivered_ms`), when it is expected there (`eta_ms`, or `eta_said` as
  Shipday wrote it), its amounts as text (`total`, `fee`, `tip`), `payment`, how many dishes (`items`),
  the `note` for the driver, the customer's `tracking` page, whether it was placed for later
  (`scheduled`), and `pos`: the check it is on the POS (`order_id`, `order_no`, `status`, `stage`, and
  `by`: how the two were put together, `number` or `phone`) or null when the hub finds none.
  `moves_checks`: whether what Shipday says moves those checks (below).
  `done`: the ones that left the list during this day of service, the last first, the same way, with
  `ended_ms` and the `state` Shipday gave them at the end (`GONE` when it did not say).
  `drivers`: every driver of the account, with `id`, `name`, `phone`, `on_shift`, `active` and how many
  active orders they have (`orders`).
  With `looking=true` the hub takes it that a screen shows the answer, and asks Shipday oftener for the
  next two minutes. Without, that somebody is at a terminal: it keeps asking once a minute, where a hub
  nobody has asked for ten minutes asks every five. Anyone at a terminal may read it, like the list of
  orders: it names customers and where their orders go, as that list does. 404 on a hub older than this.
- `POST /shipday/ask`: asks Shipday now, out of the hub's own turn: the screen's button. Not passed on to
  Shipday within ten seconds of the last asking (`soon` is then true). Answers `asked`, `answered`, `soon`,
  why it was not answered (`reason`, `said`) and the picture after it (`shipday`). 409 `no_key` on a hub
  without a key.

- `POST /shipday/orders/{id}/driver` `{staff_id, driver_id}`: gives a delivery nobody has to a driver, by
  Shipday's own ids of both. Shipday tells the driver.
- `POST /shipday/orders/{id}/driver/back` `{staff_id, driver_id}`: takes a delivery back from the driver the
  screen showed it with (`driver_id`), so that nobody has it.
- `POST /shipday/orders/{id}/status` `{staff_id, status, was}`: marks a delivery as it goes. `status` is one
  of Shipday's own words (`STARTED`, `PICKED_UP`, `READY_TO_DELIVER`, `ALREADY_DELIVERED`, `FAILED_DELIVERY`,
  `INCOMPLETE`) and one of the steps the picture lists for that delivery (`steps`); `was` is where the
  screen showed it standing.
- `POST /shipday/orders/{id}/ready` `{staff_id}`: tells Shipday the delivery is made and waits for its
  driver ("ready for pickup"), with a driver or without one, as long as it was not picked up. Shipday's
  list never says whether a delivery was marked so: `shown` is always false here, `done` is Shipday's own
  answer, and the hub remembers that it told (`ready_ms` on the delivery: in memory for the day, and
  written on the delivery's check where it has one, so a hub that restarted still knows). The tap marks
  the delivery's check Ready as well, where it is still cooking and somebody could have marked it Ready at
  the POS (`pos.shipday.ready.marks`): the answer's `check` is then `ready`, and null where the check
  stays as it stands or there is none. `GET /shipday` says that this hub does so (`ready_marks`).

  All four: the hub asks Shipday for its list first and sends nothing where the delivery no longer stands
  as the screen showed it; after the change it asks once more. The answer says `done` (Shipday made the
  change, as far as it said or its list shows), `sent` (it was asked to), `shown` (its list shows it), why
  not (`reason`: `not_listed`, `has_driver`, `no_driver`, `other_driver`, `on_its_way`, `unsure`,
  `unknown_driver`, `moved`, `not_a_step`, or a reason Shipday gave no answer for, or `rejected` and
  `not_found` when it would not; `said` in words; `told`: what Shipday itself said) and the picture after
  it (`shipday`). 409 `no_key` on a hub without a key, 401 `signed_out` with nobody signed in.

  Who may: whoever is signed in, as anybody hands a bag to a driver on the POS's own Deliveries screen
  (docs/delivery.md). Who that is comes from the token of their sign-in and not from `staff_id`
  (`pos.api.auth.acting`), and the hub writes down who asked, by Shipday's ids and with no customer.

- `POST /shipday/send` `{staff_id, order_id}`: makes a delivery in Shipday of a check that was taken at the
  POS (`pos.shipday.send`): a real delivery, which Shipday's drivers can then be given. The hub reads
  Shipday's list first and sends nothing where Shipday already has a delivery for that check; after it the
  list is read once more. Answers `done` (Shipday has it), `sent`, `shown` (its list shows it), `id`
  (Shipday's own id of it), `number` (what it was sent under), why not (`reason`: `already` when Shipday
  had it and nothing was sent, which is `done` all the same; `not_delivery`, `closed`, `online`, `sent`,
  `left`, `empty`, `no_phone`, `no_address` of the check; `listed`: Shipday has a delivery the hub takes
  for this check; `no_pickup`: the hub does not know the restaurant's name or address; `standby`: this hub
  stands by; `unsure_sent`: it was sent a moment ago and Shipday has not said whether it took it; or why
  Shipday gave no answer, or `rejected` with what it said in `told`) and the picture after it (`shipday`).
  404 `unknown_order`, and the errors of the calls above. That it was sent is written on the check
  (`shipday_sent`), once, with who sent it.

`GET /shipday` lists what this hub changes in Shipday when asked (`can`: `driver`, `status`, `ready`,
`send`), so a screen offers nothing an older hub would not do, and of each delivery what it can be marked as
from where it stands (`steps`), whether it can be said ready for pickup (`can_ready`) and when this hub said
so (`ready_ms`, null where it did not). It also lists the POS's own deliveries of the day that are not in
Shipday (`unsent`: each with `order_id`, `order_no`, the customer's `name`, `address` and `phone`,
`promised_ms`, the `total` and what is still `due` on it as text, how many dishes (`items`), and `why`: null
where it can be sent, else what it lacks, `no_phone` or `no_pickup`), and what Shipday would be told of the
restaurant with one (`pickup`: `name`, `address`, either empty where the hub does not know it).

- `GET /settings/shipday`, `PUT /settings/shipday` `{moves_checks, tells_ready, pickup_name,
  pickup_address}` (a manager's): whether what Shipday says of a delivery moves its check on the POS, and
  whether a check marked Ready on the POS tells Shipday its delivery is ready for pickup. Both on to start,
  which is the restaurant's choice. And what Shipday is told of the restaurant with a delivery the POS sends
  it: its name and the address a driver picks up at, one line each. Empty, the hub's own name for the
  restaurant (`POS_LOCATION`) and the delivery fee's address (Location › Delivery fee) stand in, and the
  answer says what would be told as it stands (`pickup`: `name`, `address`). A `PUT` may name any of the
  four: one it leaves out stays as it stands (an app from before a part was added sends the ones it knows).
  `GET /shipday` says the switches too (`moves_checks`, `tells_ready`).

**Shipday moves the check** (`follow`, `pos.shipday.follow`). After every round Shipday answered, the hub
looks at each delivery that is picked up, delivered, failed or incomplete there and has a check here: a
check that has not left goes Out with Shipday's driver, and a delivered one with nothing left to pay is
marked delivered and closed; one with money due stays open, with what Shipday said written on it. The
operations are stored as a screen's are, the screens are told, and **no text is sent**: Shipday tells the
customer itself.

**A check marked Ready tells Shipday** (`tell_ready`, `pos.shipday.ready`). After the same round, and at
once when a screen marks a delivery's check Ready (`mark_ready`, which brings the next round forward), the
hub looks at each delivery Shipday lists that is not picked up, has a check here that is open and marked
Ready, and was not told yet: Shipday is told it is ready for pickup, and that it was told is written on the
check, once (an operation with a fixed id), so neither a restart nor the location's other hub tells it
twice. A hub that stands by tells nothing. No text is sent. That is the one thing the POS tells Shipday by
itself: nothing else a person does to a check on the POS is told to Shipday.

**Ready for pickup marks the check Ready** (`write_told`). The other way round, which the restaurant asked
for on 2026-11-30 ("They should be sync"): a person's tap on Ready for pickup, once Shipday answered that
it is, marks the delivery's check Ready with the operation that writes down who told Shipday. Ready made in
Shipday's own app cannot be followed: nothing Shipday answers says that a delivery was marked ready there.

The key is one of the hub's (`shipday`; `pos.keys`, `pos.api.keys`): `GET /hub/keys` says how the asking
goes (`shipday`) and `POST /hub/shipday/try` tries the key.

**A delivery sent to Shipday is written on its check** (`note_sent`). After every round Shipday answered,
a delivery it lists under a check's own number whose check does not say so yet has it written on (the other
hub sent it, or a sending whose answer never came made it after all), so no hub offers to send it again.

Reading changes nothing in Shipday. The four changes above and a delivery that is sent are the only things
the hub ever does there: all only because a person tapped exactly that, but for ready for pickup, which the
hub also says by itself for a check marked Ready while that setting is on. What Shipday says changes one
thing on the POS: where a delivery's check stands, as above, while its setting is on. And a person's tap on
Ready for pickup marks the delivery's check Ready, whatever the settings: it is somebody saying at the POS
that the food is made.
"""

from __future__ import annotations

import logging
import threading
import time
import traceback
from collections.abc import Callable, Iterator, Mapping
from contextlib import contextmanager
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Literal, Protocol

import psycopg
from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field, StrictBool
from starlette.concurrency import run_in_threadpool

from .. import localtime
from ..identity.staff import Staff
from ..keys import SHIPDAY, HubKeys
from ..orders.check import check_for
from ..printing.reading import lead_delay
from ..settings import SettingStore
from ..shipday.board import ShipdayBoard
from ..shipday.client import Shipday
from ..shipday.follow import DELIVERED, DEVICE, DUE, FOLLOWED, NOTED, OUT, ops_following
from ..shipday.match import BY_SENT, OnPos, on_pos
from ..shipday.ready import marks, op_told, waits
from ..shipday.ready import op_id as ready_op_id
from ..shipday.send import MENDED_ON_THE_CHECK, NOT_DELIVERY, body_for, cannot, number_for, op_sent
from ..shipday.send import op_id as sent_op_id
from ..shipday.setting import clean_shipday
from ..sync.hlc import Clock
from ..sync.oplog import Op, OrderState, in_words, is_delivery
from ..sync.pgstore import ReadOnlyError
from . import owed
from .answers import gives
from .answers.shipday import (
    ShipdayAsked,
    ShipdayDeliveries,
    ShipdayDone,
    ShipdayKept,
    ShipdayReadied,
    ShipdaySend,
)
from .auth import Signing, a_manager, acting
from .sales import orders_between

if TYPE_CHECKING:
    from ..orders.adjustments import PricingRules
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .feed import ChangeFeed

log = logging.getLogger("pos.shipday")

TOPIC = "shipday"
"""What the change feed says when Shipday's deliveries or drivers read differently, or the key changed."""


class DriverIn(BaseModel):
    staff_id: str = Field(max_length=120)
    driver_id: int = Field(ge=0, le=2**53)
    """Shipday's own id of the driver: the one to give it to, or the one it is taken back from."""


class MarkIn(BaseModel):
    staff_id: str = Field(max_length=120)
    status: Literal["STARTED", "PICKED_UP", "READY_TO_DELIVER", "ALREADY_DELIVERED", "FAILED_DELIVERY", "INCOMPLETE"]
    """What it is marked as, in Shipday's own word."""
    was: str = Field(max_length=40)
    """Where the screen showed it standing when the person tapped, in Shipday's own word."""


class ReadyIn(BaseModel):
    staff_id: str = Field(max_length=120)


class SendIn(BaseModel):
    staff_id: str = Field(max_length=120)
    order_id: str = Field(min_length=1, max_length=200)
    """The check on the POS that is sent to Shipday."""


class MovesIn(BaseModel):
    """Whether what Shipday says of a delivery moves its check on the POS, whether a check marked Ready on
    the POS tells Shipday its delivery is ready for pickup, and what Shipday is told of the restaurant with
    a delivery the POS sends it. One that is left out stays as it stands."""

    moves_checks: StrictBool | None = None
    tells_ready: StrictBool | None = None
    pickup_name: str | None = Field(None, max_length=400)
    pickup_address: str | None = Field(None, max_length=1000)


SETTING = "shipday"
LISTED, NO_PICKUP, STANDBY = "listed", "no_pickup", "standby"
"""Why the hub sends a check to Shipday no delivery, besides what the check itself lacks
(`pos.shipday.send.cannot`): Shipday already has a delivery the hub takes for this check; the hub does not
know what the restaurant is called or where it is; this hub stands by, and the one that serves sends."""
SAID = {
    OUT: "is out, as Shipday says it was picked up",
    DELIVERED: "is delivered and closed, as Shipday says it was delivered",
    DUE: "stays open for the money due on it, though Shipday says it was delivered",
    NOTED: "stays as it is, with what Shipday says written on it",
}
"""What became of a check the hub looked at, for its log."""


def source_for(keys: HubKeys, **made_with: Any) -> Shipday | None:
    """What the hub asks Shipday with: the key in force, or nothing without one. `made_with` is handed to
    the client (the tests give it a stand-in for the internet)."""
    data = keys.data(SHIPDAY)
    return Shipday(data["key"], **made_with) if data is not None else None


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    asks_shipday: bool
    feed: ChangeFeed
    keys: HubKeys
    location: str
    location_named: bool
    pricing: PricingRules
    settings: SettingStore
    shipday: ShipdayBoard
    shipday_made_with: dict[str, Any]
    store: OpStore | PgOpStore
    taxes: TaxProfile


def use_shipday(app: FastAPI) -> None:
    """The key in force now is the one Shipday is asked with: typed, replaced or removed while the hub runs.
    The asking starts with the first key, where the hub is serving."""
    hub: Needs = app.state
    board: ShipdayBoard = hub.shipday
    was = board.configured
    board.use(source_for(hub.keys, **hub.shipday_made_with))
    if hub.asks_shipday:
        board.start()  # nothing where it already runs, and nothing without a key
    if was != board.configured:
        log.warning("shipday: %s", "the hub asks it now" if board.configured else "no key now, nothing is asked")
    hub.feed.changed(TOPIC)  # the screens say whether the hub reads Shipday


def deliveries_on_pos(app: FastAPI) -> list[OnPos]:
    """The POS's own deliveries as the matching wants them: those of the day of service that is running,
    and every one that is still open from another day (`OnPos.other_day`). The Deliveries screen lists every
    open delivery, so one nobody ended overnight has to be found here too, or it is listed twice the next
    morning: as its check, and as Shipday's own."""
    hub: Needs = app.state
    store = hub.store
    since, until = localtime.service_day(localtime.service_day_of(store.now_ms()))
    of_the_day = orders_between(app, since, until)
    known = {entry.order_id for entry in of_the_day}
    still_open = [entry for entry in store.index(status="open") if entry.order_id not in known]
    found = [on_pos(state) for state in store.views(of_the_day)]
    found += [on_pos(state, other_day=True) for state in store.views(still_open)]
    return [delivery for delivery in found if delivery is not None]


PASSED_BY = (ValueError, TypeError, LookupError, ArithmeticError, psycopg.Error)
"""What one delivery can make go wrong by what is in it, in the hub's own work after a round: a value no rule
or store takes, a row the database refuses (`Alone`)."""
PASSED_AN_HOUR = 200
"""The most deliveries in an hour that the hub's lines say were passed by: a fault that meets every delivery
at every round does not fill them."""


class Alone:
    """Each delivery of a round by itself, in what the hub does of its own accord once Shipday answered
    (`note_sent`, `follow`, `tell_ready`).

    One delivery whose check could not be written on used to end the turn for every delivery listed after
    it, at every round, for as long as Shipday listed it (the audit of 2026-12-10, fourth pass, finding 2).
    What goes wrong by what one delivery holds (`PASSED_BY`) is that delivery's alone now. It is said in
    the hub's lines once in an hour, by Shipday's id, the check's number, the kind of the error and the
    place in the code, and never with the error's words, which can quote a customer. The deliveries after
    it have their turn, and this one is tried again at the next round.

    A database that is away is nobody's alone: it ends the turn as before, and the next round tries again."""

    def __init__(self, ticks: Callable[[], float] = time.monotonic) -> None:
        self._ticks = ticks
        self._said: dict[tuple[str, str], float] = {}  # what was said of which delivery, and when
        self._lock = threading.Lock()

    @contextmanager
    def turn(self, what: str, delivery: Mapping[str, Any]) -> Iterator[None]:
        """One delivery's turn at `what`: the words the hub's lines say it by."""
        try:
            yield
        except psycopg.OperationalError:
            raise  # the database is away, which is no one delivery's doing: the turn ends for all of them
        except PASSED_BY as err:
            ident = str(delivery.get("id"))
            now = self._ticks()
            with self._lock:
                self._said = {key: at for key, at in self._said.items() if at > now - 3600}
                news = (what, ident) not in self._said and len(self._said) < PASSED_AN_HOUR
                if news:
                    self._said[(what, ident)] = now
            if news:
                on = delivery.get("pos")
                number = (on.get("order_no") if isinstance(on, Mapping) else None) or "?"
                where = "".join(traceback.format_tb(err.__traceback__)[-3:])
                log.error(
                    "shipday: %s went wrong for its order %s, check #%s (%s)\n%s",
                    what,
                    ident,
                    number,
                    type(err).__name__,
                    where,
                )


def moves_checks(app: FastAPI) -> bool:
    """Whether what Shipday says moves a check here: the location's setting, on to start."""
    hub: Needs = app.state
    settings: SettingStore = hub.settings
    return settings.get(SETTING)["moves_checks"] is True


def follow(app: FastAPI, clock: Clock, alone: Alone | None = None) -> int:
    """Moves the POS's checks by what Shipday now says of their deliveries (`pos.shipday.follow`): picked
    up there is Out here, delivered there is Delivered here unless money is due. Called after every round
    Shipday answered. Answers how many checks it wrote on.

    What it writes is stored and told to the screens as a screen's own operations are, and the tickets
    hear of it. The texts do not: a check that leaves because Shipday says so sends its customer no "on its
    way", since Shipday tells them itself. Nothing is logged of a customer: a check by its number, a
    delivery by Shipday's id."""
    hub: Needs = app.state
    if not moves_checks(app):
        return 0
    board: ShipdayBoard = hub.shipday
    store = hub.store
    picture = board.said()
    wrote = 0
    alone = alone or Alone()
    for delivery in (*picture["orders"], *picture["done"]):
        with alone.turn("moving its check as Shipday says", delivery):
            on = delivery["pos"]
            if on is None or on["status"] != "open" or delivery["state"] not in FOLLOWED:
                continue
            state = store.view(on["order_id"])
            if state is None:
                continue
            if state.last is not None:
                clock.observe(state.last)  # after everything a screen wrote on it, whatever that screen's clock says

            def owes(state: OrderState = state) -> bool:  # this turn's check, whenever it is asked
                return Decimal(check_for(state, hub.taxes, hub.pricing)["due"]) > 0

            ops, what = ops_following(
                delivery,
                state,
                due=owes,
                stamp=clock.now,
                now_ms=store.now_ms(),
            )
            fresh = [op for op in ops if op.op_id not in store]
            if not fresh:
                continue  # said already: each step of a delivery is written once
            try:
                accepted = store.append(fresh, owes=(owed.TICKETS,))
            except ReadOnlyError:
                return wrote  # a hub that stands by writes nothing: the one that serves does this
            if not accepted:
                continue
            wrote += 1
            # the screens hear of it now, and what it changes for the kitchen prints; no text goes out for what
            # Shipday moved (pos.api.owed)
            owed.follow(app, accepted, (owed.TICKETS,))
            log.warning("shipday: check #%s %s (its order %s)", on["order_no"] or "?", SAID[what], delivery["id"])
    return wrote


def tells_ready(app: FastAPI) -> bool:
    """Whether a check marked Ready here tells Shipday its delivery is ready for pickup: the location's
    setting, on to start."""
    hub: Needs = app.state
    settings: SettingStore = hub.settings
    return settings.get(SETTING)["tells_ready"] is True


def write_told(
    app: FastAPI, clock: Clock, order_id: str, delivery: int, at_ms: int, *, by: str | None
) -> tuple[bool, bool]:
    """Writes on a check that Shipday was told its delivery is ready for pickup (`pos.shipday.ready`): once
    for a check and a delivery, whoever told. `by` is the person who tapped it; None where the hub told
    Shipday by itself. Stored and told to the screens as a screen's own operation is; no text comes of it.

    A person's tap marks the check Ready with the same operation, where it is one somebody could have
    marked Ready at the POS (`pos.shipday.ready.marks`): ready in Shipday is Ready here. The tickets hear of
    that as of a screen's own Ready; the texts do not, and a delivery marked Ready gets none anyway.

    Answers whether it was written now, and whether that marked the check Ready."""
    hub: Needs = app.state
    store = hub.store
    if ready_op_id(order_id, delivery) in store:
        return False, False
    state = store.view(order_id)
    if state is None or state.first is None:
        return False, False
    if state.last is not None:
        clock.observe(state.last)  # after everything a screen wrote on it
    ready = by is not None and marks(state, ticket_waits=lead_delay(state, store.now_ms()) > 0)
    owes = (owed.TICKETS,) if ready else ()  # only a check this marks Ready changes anything on paper
    try:
        told = op_told(order_id, delivery, at_ms, by=by, stamp=clock.now, ready=ready)
        accepted = store.append([told], owes=owes)
    except ReadOnlyError:
        return False, False  # a hub that stands by writes nothing
    if not accepted:
        return False, False
    owed.follow(app, accepted, owes)
    return True, ready


def tell_ready(app: FastAPI, clock: Clock, alone: Alone | None = None) -> int:
    """Tells Shipday of every delivery whose check on the POS is marked Ready that it is ready for pickup
    (`pos.shipday.ready`), and writes on the check that it was told. Called after every round Shipday
    answered, inside that round. Answers how many it told.

    Only a delivery Shipday lists as not picked up, matched to a check here that is open, of the day of
    service that is running (a check left open from another day is told of only by a person's tap) and
    stands at Ready, and not told yet as far as the hub's memory and the check say. A hub that stands by tells
    nothing: the one that serves does. Nothing is logged of a customer."""
    hub: Needs = app.state
    if not tells_ready(app):
        return 0
    store = hub.store
    if getattr(store, "role", "memory") == "replica":
        return 0
    board: ShipdayBoard = hub.shipday
    told = 0
    deliveries = deliveries_on_pos(app)
    other_days = {each.order_id for each in deliveries if each.other_day}
    alone = alone or Alone()
    for delivery in board.said(deliveries)["orders"]:
        with alone.turn("telling Shipday that it is ready", delivery):
            on = delivery["pos"]
            if on is None or on["status"] != "open" or on["stage"] != "ready" or not delivery["can_ready"]:
                continue
            if on["order_id"] in other_days:
                continue
            ident = int(delivery["id"])
            if ready_op_id(on["order_id"], ident) in store:
                continue  # its check says it was told (and about another delivery since): once is once
            state = store.view(on["order_id"])
            if state is None or not waits(state):
                continue
            at = board.ready_by_itself(ident)
            if at is None:
                continue
            told += 1
            # Shipday was told. Where the check cannot be written on, the hub remembers it until it restarts
            wrote, _ = write_told(app, clock, on["order_id"], ident, at, by=None)
            log.warning(
                "shipday: check #%s %s that Shipday was told it is ready (its order %s)",
                on["order_no"] or "?",
                "says" if wrote else "could not be written on to say",
                ident,
            )
    return told


def mark_ready(app: FastAPI, ops: list[Op]) -> None:
    """Operations a screen just stored: where one of them marks a delivery's check Ready, Shipday is asked
    and told now and not at the hub's next turn. Nothing where Shipday is not told by itself."""
    hub: Needs = app.state
    board: ShipdayBoard = hub.shipday
    marked = [op.order_id for op in ops if op.kind == "set_field" and op.data.get("stage") == "ready"]
    if not marked or not board.configured or not tells_ready(app):
        return
    store = hub.store
    for order_id in marked:
        state = store.view(order_id)
        if state is not None and is_delivery(state.fields):
            board.hurry()
            return


def pickup_known(app: FastAPI) -> dict[str, str]:
    """What the hub knows of the restaurant without anybody typing it for Shipday: its own name for the
    restaurant (`POS_LOCATION`), and the address the delivery fee's distances start from. Either is empty
    where the hub has none."""
    hub: Needs = app.state
    settings: SettingStore = hub.settings
    named = str(hub.location) if hub.location_named else ""
    origin = str(settings.get("delivery_fee").get("origin") or "")
    return {"name": " ".join(named.split()), "address": " ".join(origin.split())}


def pickup_of(app: FastAPI) -> dict[str, str]:
    """What Shipday is told of the restaurant with a delivery the POS sends it: its `name` and the `address`
    a driver picks up at. What a manager typed for it (the setting's `pickup_name`, `pickup_address`), else
    what the hub knows anyway (`pickup_known`). Either is empty where neither says."""
    hub: Needs = app.state
    settings: SettingStore = hub.settings
    typed = settings.get(SETTING)
    known = pickup_known(app)
    return {
        "name": str(typed.get("pickup_name") or "") or known["name"],
        "address": str(typed.get("pickup_address") or "") or known["address"],
    }


def setting_out(app: FastAPI) -> dict[str, Any]:
    """The Shipday setting as a screen is told it: what is stored, what Shipday would be told of the
    restaurant as it stands (`pickup`), and what it would be told with nothing typed (`pickup_default`)."""
    hub: Needs = app.state
    settings: SettingStore = hub.settings
    return {**settings.get(SETTING), "pickup": pickup_of(app), "pickup_default": pickup_known(app)}


def write_sent(
    app: FastAPI, clock: Clock, order_id: str, ident: int | None, number: str, at_ms: int, *, by: str | None
) -> bool:
    """Writes on a check that it was sent to Shipday (`pos.shipday.send`): once for a check, whoever sent
    it. `by` is the person who tapped it; None where the hub read the delivery off Shipday's list and does
    not know who sent it. Stored and told to the screens as a screen's own operation is; no ticket and no
    text come of it. Answers whether it was written now."""
    hub: Needs = app.state
    store = hub.store
    if sent_op_id(order_id) in store:
        return False
    state = store.view(order_id)
    if state is None or state.first is None:
        return False
    if state.last is not None:
        clock.observe(state.last)  # after everything a screen wrote on it
    try:
        # a note on the check of what Shipday has: nothing of it is the kitchen's or the customer's
        accepted = store.append([op_sent(order_id, ident, number, at_ms, by=by, stamp=clock.now)], owes=())
    except ReadOnlyError:
        return False  # a hub that stands by writes nothing
    owed.follow(app, accepted, ())  # the screens hear of it
    return bool(accepted)


def note_sent(app: FastAPI, clock: Clock, alone: Alone | None = None) -> int:
    """Writes on every check Shipday lists a delivery for under the check's own number, and that does not
    say so yet, that it was sent (`pos.shipday.send`). Called after every round Shipday answered. Such a
    delivery was sent by the location's other hub, or by a sending of this one whose answer never came and
    that Shipday made after all: either way no hub offers to send the check again. Answers how many it wrote
    on. Nothing is logged of a customer."""
    hub: Needs = app.state
    board: ShipdayBoard = hub.shipday
    store = hub.store
    picture = board.said()
    wrote = 0
    alone = alone or Alone()
    for delivery in (*picture["orders"], *picture["done"]):
        with alone.turn("writing on its check that it is in Shipday", delivery):
            on = delivery["pos"]
            if on is None or on["by"] != BY_SENT or sent_op_id(on["order_id"]) in store:
                continue
            number = str(delivery["number"])
            sender = board.sender_of(number)
            if sender is not None:
                by, at = sender  # a person at this hub tapped it: the tap is when it was sent
            else:
                by, at = None, delivery["placed_ms"] if isinstance(delivery["placed_ms"], int) else store.now_ms()
            if write_sent(app, clock, on["order_id"], int(delivery["id"]), number, at, by=by):
                wrote += 1
                log.warning(
                    "shipday: check #%s says that it is in Shipday (its order %s)",
                    on["order_no"] or "?",
                    delivery["id"],
                )
    return wrote


def unsent_of(app: FastAPI, deliveries: list[OnPos], taken: set[str]) -> list[dict[str, Any]]:
    """The POS's own deliveries of the day that are not in Shipday and could be sent there, as a screen
    lists them: of the day that is running (one left open from another day is not offered), open, with
    dishes on them, not from the website (GloriaFood sends those), not sent before,
    not gone with a driver, and not one Shipday already has a delivery for (`taken`: the checks the matching
    found one for). Each with what a person needs to know it by, what is to pay on it, and `why`: None where
    it can be sent as it stands, else what it lacks (`no_phone`: Shipday wants the customer's number;
    `no_pickup`: the hub does not know the restaurant's name or address)."""
    hub: Needs = app.state
    store = hub.store
    pickup = pickup_of(app)
    listed: list[dict[str, Any]] = []
    for delivery in deliveries:
        if delivery.order_id in taken or delivery.sent or not delivery.sent_as or delivery.status != "open":
            continue
        if delivery.other_day:
            continue
        if delivery.dishes == 0 or delivery.stage in ("out", "picked_up"):
            continue
        state = store.view(delivery.order_id)
        if state is None:
            continue
        why = cannot(state)
        if why is not None and why not in MENDED_ON_THE_CHECK:
            continue
        if why is None and not (pickup["name"] and pickup["address"]):
            why = NO_PICKUP
        check = check_for(state, hub.taxes, hub.pricing)
        listed.append(
            {
                "order_id": delivery.order_id,
                "order_no": delivery.order_no,
                "name": delivery.name,
                "address": delivery.address,
                "phone": in_words(state.fields, "phone"),
                "promised_ms": delivery.promised_ms,
                "total": check["total"],
                "due": check["due"],
                "items": delivery.dishes,
                "why": why,
            }
        )
    listed.sort(key=lambda row: (row["promised_ms"] is None, row["promised_ms"] or 0, row["order_no"] or 0))
    return listed


def send_one(app: FastAPI, clock: Clock, writing: threading.Lock, order_id: str, by: str) -> dict[str, Any]:
    """Sends one check to Shipday because `by` asked for that at a terminal (`pos.shipday.send`), and writes
    on the check that it was sent. Answers what came of it, as `ShipdayBoard.send` does, with the `number`
    it went under. Nothing is sent for a check that is not one to send, by a hub that stands by, or without
    the restaurant's name and address."""
    hub: Needs = app.state
    board: ShipdayBoard = hub.shipday
    store = hub.store
    answer: dict[str, Any] = {
        "done": False,
        "sent": False,
        "shown": False,
        "reason": None,
        "said": "",
        "told": "",
        "id": None,
        "number": "",
    }
    state = store.view(order_id)
    if state is None or state.first is None:
        raise HTTPException(404, {"error": "unknown_order", "message": "There is no such check."})
    if getattr(store, "role", "memory") == "replica":
        return {**answer, "reason": STANDBY}
    why = cannot(state)
    if why is not None:
        return {**answer, "reason": why}
    pickup = pickup_of(app)
    if not (pickup["name"] and pickup["address"]):
        return {**answer, "reason": NO_PICKUP}
    number = number_for(order_id, state.fields.get("order_no"))
    check = check_for(state, hub.taxes, hub.pricing)
    body = body_for(state, check, number=number, pickup_name=pickup["name"], pickup_address=pickup["address"])

    def after_all() -> str | None:
        """Asked once Shipday's list was read: a delivery Shipday already has for this check (told by the
        customer's phone number: somebody typed it into Shipday), or a check that changed meanwhile."""
        picture = board.said()
        for each in (*picture["orders"], *picture["done"]):
            if each["pos"] is not None and each["pos"]["order_id"] == order_id:
                return LISTED
        now = store.view(order_id)
        return NOT_DELIVERY if now is None else cannot(now)

    came = board.send(number, body, by=by, check=after_all)
    at = came.pop("at_ms")
    if came["done"]:
        # where the round inside the sending wrote it already (`note_sent`), this writes nothing
        with writing:
            write_sent(app, clock, order_id, came["id"], number, at if at is not None else store.now_ms(), by=by)
    return {**came, "number": number}


def add_shipday(app: FastAPI) -> None:
    hub: Needs = app.state
    board: ShipdayBoard = hub.shipday
    board.pos = lambda: deliveries_on_pos(app)
    board.on_change = lambda: hub.feed.changed(TOPIC)
    clock = Clock(DEVICE, lambda: hub.store.now_ms())
    writing = threading.Lock()  # the clock stamps for one writer at a time: the round's, or a person's change
    alone = Alone()  # what the hub's lines said of a delivery lately, whichever round met it

    def heard() -> None:
        """Shipday answered a round: its word moves the checks, and the checks marked Ready are told to it.
        Each delivery by itself (`Alone`)."""
        with writing:
            note_sent(app, clock, alone)
            follow(app, clock, alone)
            tell_ready(app, clock, alone)

    board.on_round = heard

    def pictured() -> dict[str, Any]:
        """The picture as a screen is told it: the board's, whether it moves the checks, whether a check
        marked Ready tells Shipday, the POS's own deliveries that are not in Shipday, and what Shipday would
        be told of the restaurant with one."""
        deliveries = deliveries_on_pos(app)
        picture = board.said(deliveries)
        taken = {each["pos"]["order_id"] for each in (*picture["orders"], *picture["done"]) if each["pos"] is not None}
        return {
            **picture,
            "moves_checks": moves_checks(app),
            "tells_ready": tells_ready(app),
            "ready_marks": True,
            "unsent": unsent_of(app, deliveries, taken) if picture["on"] and picture["read"] else [],
            "pickup": pickup_of(app),
        }

    @app.get("/shipday", responses=gives(ShipdayDeliveries))
    def read_shipday(
        looking: bool = Query(False, description="a screen shows the answer: Shipday is asked oftener for a while"),
    ) -> dict[str, Any]:
        """Shipday's deliveries and drivers as the hub last heard of them, each delivery with the check it
        is on the POS."""
        board: ShipdayBoard = hub.shipday
        if looking:
            board.watched()
        else:
            board.seen()
        return pictured()

    @app.post("/shipday/ask", responses=gives(ShipdayAsked))
    async def ask_shipday() -> dict[str, Any]:
        """Asks Shipday now, as the hub does by itself every few seconds while a screen looks."""
        board: ShipdayBoard = hub.shipday
        if not board.configured:
            raise HTTPException(409, {"error": "no_key", "message": "this hub has no key for Shipday yet"})
        board.watched()
        asked = await run_in_threadpool(board.ask_now)
        return {**asked, "shipday": await run_in_threadpool(pictured)}

    def asking(staff_id: str) -> tuple[ShipdayBoard, Staff]:
        """The board, and who asks for a change: whoever signed in at the screen (`pos.api.auth.acting`)."""
        board: ShipdayBoard = hub.shipday
        person = acting(hub, staff_id)
        if not board.configured:
            raise HTTPException(409, {"error": "no_key", "message": "this hub has no key for Shipday yet"})
        board.watched()
        return board, person

    @app.post("/shipday/orders/{order_id}/driver", responses=gives(ShipdayDone))
    async def give_to_driver(order_id: int, body: DriverIn) -> dict[str, Any]:
        """Gives a delivery nobody has to a driver. Shipday tells the driver."""
        board, person = asking(body.staff_id)
        answer = await run_in_threadpool(board.give, order_id, body.driver_id, by=person.name)
        return {**answer, "shipday": await run_in_threadpool(pictured)}

    @app.post("/shipday/orders/{order_id}/driver/back", responses=gives(ShipdayDone))
    async def take_back_from_driver(order_id: int, body: DriverIn) -> dict[str, Any]:
        """Takes a delivery back from the driver the screen showed it with: nobody has it then."""
        board, person = asking(body.staff_id)
        answer = await run_in_threadpool(board.take_back, order_id, body.driver_id, by=person.name)
        return {**answer, "shipday": await run_in_threadpool(pictured)}

    @app.post("/shipday/orders/{order_id}/status", responses=gives(ShipdayDone))
    async def mark_delivery(order_id: int, body: MarkIn) -> dict[str, Any]:
        """Marks a delivery as it goes: started, picked up, at the customer's, delivered, failed, incomplete."""
        board, person = asking(body.staff_id)
        answer = await run_in_threadpool(board.mark, order_id, body.status, body.was, by=person.name)
        return {**answer, "shipday": await run_in_threadpool(pictured)}

    @app.post("/shipday/orders/{order_id}/ready", responses=gives(ShipdayReadied))
    async def ready_for_pickup(order_id: int, body: ReadyIn) -> dict[str, Any]:
        """Tells Shipday a delivery is made and waits for its driver."""
        board, person = asking(body.staff_id)

        def tell() -> dict[str, Any]:
            answer = board.ready(order_id, by=person.name)
            marked = False
            if answer["done"]:
                # written on its check where it has one: its history says who told Shipday, and the hub
                # does not tell it again by itself. A check that is still cooking is marked Ready with it
                listed = next((each for each in board.said()["orders"] if each["id"] == order_id), None)
                if listed is not None and listed["pos"] is not None and listed["ready_ms"] is not None:
                    on = listed["pos"]
                    with writing:
                        _, marked = write_told(app, clock, on["order_id"], order_id, listed["ready_ms"], by=person.name)
                    if marked:
                        log.warning(
                            "shipday: check #%s marked Ready with its delivery (its order %s), asked by %s",
                            on["order_no"] or "?",
                            order_id,
                            person.name,
                        )
            return {**answer, "check": "ready" if marked else None}

        answer = await run_in_threadpool(tell)
        return {**answer, "shipday": await run_in_threadpool(pictured)}

    @app.post("/shipday/send", responses=gives(ShipdaySend))
    async def send_to_shipday(body: SendIn) -> dict[str, Any]:
        """Makes a delivery in Shipday of a check taken at the POS: a real one, for Shipday's drivers."""
        _, person = asking(body.staff_id)
        answer = await run_in_threadpool(send_one, app, clock, writing, body.order_id, person.name)
        return {**answer, "shipday": await run_in_threadpool(pictured)}

    @app.get("/settings/shipday", responses=gives(ShipdayKept))
    def read_moves() -> dict[str, Any]:
        """Whether what Shipday says of a delivery moves its check on the POS (`moves_checks`), whether a
        check marked Ready tells Shipday its delivery is ready for pickup (`tells_ready`): each on unless a
        manager turned it off. And what Shipday is told of the restaurant with a delivery the POS sends it:
        what a manager typed (`pickup_name`, `pickup_address`), what would be told as it stands
        (`pickup`), and what stands in for what is left empty (`pickup_default`)."""
        return setting_out(app)

    @app.put("/settings/shipday", dependencies=[Depends(a_manager)], responses=gives(ShipdayKept))
    def write_moves(body: MovesIn) -> dict[str, Any]:
        """A manager turns either on or off; one the body does not name stays as it stands.

        `moves_checks` off: the hub still reads Shipday and shows it, and every check is moved by hand;
        what Shipday moved before stays as it is. On again, the hub acts on what Shipday says at its next
        reading, also of the deliveries it heard of meanwhile.

        `tells_ready` off: Shipday is told a delivery is ready only by the button on the Deliveries screen.
        On again, the hub tells Shipday at its next reading of every delivery whose check stands at Ready
        and was not told, also the ones marked meanwhile.

        `pickup_name`, `pickup_address`: what Shipday is told of the restaurant with a delivery the POS
        sends it from now on. Empty, the hub's own name for the restaurant and the delivery fee's address
        stand in. What was sent before stays as it was sent."""
        settings: SettingStore = hub.settings
        try:
            cleaned = clean_shipday(body.model_dump(), settings.get(SETTING))
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        try:
            settings.put(SETTING, cleaned)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("settings")
        hub.feed.changed(TOPIC)  # the Deliveries screens say whether the checks follow
        return setting_out(app)
