"""The hub, put together (audit of 2026-11-29, workstream 7, item 3).

`create_app` makes a hub and defines none of its calls. It opens the stores and the services the hub works
with, or takes the ones it is handed (which is how the tests build a hub in memory), and puts them on
`app.state`, where every route finds them. It says what runs beside the API and ends with it (`lifespan`),
what a write that reached a standby hub is answered (503 `read_only`), and what stands in front of every
call (how much a body may hold, gzip, who is calling, a read that has not changed). Then it adds the calls.

Each part of the restaurant has a module in this package with its request models, its helpers and one
function that puts its routes on the hub (`add_orders(app)`), and `create_app` has a line for each:

    system       /health, /live, /devices, /messages
    ops          the order log (`POST /orders/{order_id}/ops`, `GET /ops`) and the hub's judges of a batch
    orders       the reads of orders, and the check
    customers    the caller at a number, and the note about them
    bills        the guest's bill and its setting
    floor        the floor map, tonight's turn, the plan
    settings     the location's settings that belong to no single part
    delivery     the fee, the distance, the map services
    phones       the desk phones, the PBX, the push relay
    adjustments  the pricing rules and the report on discounts, charges and voids
    menu         the menu as the screens read it, the 86 board, the price of a line
    identity     the sign-in, a PIN on the spot, the staff by name, a person's preferences
    photos       the pictures of major events
    printing     the printers, their tickets, the print jobs

and the ones that came with a feature, each under its own name (`kitchen`, `texts`, `shipday`, `waitlist`
and the rest). What is shared by several stands apart: `auth` (who is calling and what they may), `limits`
(how much a call may hold), `bodies` (the text of a call, as the hub can keep it), `conditional` (a read that
has not changed), `feed` (the change feed).

A new part gets a module and a line in `create_app`, and a new call goes into its part's module, never in
here: tests/test_assembly.py holds `create_app` to that, and tests/contract/routes.txt lists every call the
hub answers. The modules put their routes straight on the hub and are no `APIRouter`s that are included:
the routes are asked in the order they were added, all in one list, as they always were.

The hub's own command asks for `create_app` (`uvicorn --factory pos.api.app:create_app`, backend/Dockerfile).
"""

from __future__ import annotations

import asyncio
import functools
import logging
import os
import re
import threading
from collections.abc import AsyncIterator, Awaitable, Callable, Mapping
from contextlib import asynccontextmanager
from datetime import date
from decimal import Decimal
from typing import TYPE_CHECKING, Any

from fastapi import FastAPI, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse

from .. import db, localtime
from ..addresses import Suggester, default_asked, suggester_from_env
from ..check_guests import CheckGuests, default_check_guests
from ..customers import CustomerNotes, customer_card, default_notes
from ..customers_before import CustomersBefore, default_before
from ..devices import DevicesSeen
from ..floor import FloorPlan, load_floor
from ..guest_details import GuestDetails, default_guest_details
from ..guest_display import Showing
from ..guest_tags import GuestTags, default_guest_tags
from ..identity.faces import FaceEngine, FaceSignIn, default_face_store
from ..identity.photos import PhotoStore, default_photos
from ..identity.powers import ALWAYS
from ..identity.preferences import PreferenceStore
from ..identity.screens import EnrolledScreens, ScreenKeys, default_enrolled_screens
from ..identity.staff import Directory, staff_from_env
from ..identity.staff_list import StaffList, default_staff_store
from ..identity.tags import TagStore, default_tag_store
from ..identity.tokens import Grant, Tokens
from ..keys import HubKeys, keys_from_env
from ..maps import Lookups, lookups_from_env
from ..menu.service import MenuService
from ..messaging import Messenger, Notifier
from ..notes import ShiftNotes, default_note_store
from ..oldpos.watch import Watch as OldPosWatch
from ..online.gloriafood import push_key_from_env
from ..online.inbox import default_inbox
from ..online.service import OnlineOrders
from ..online.twilio_way import Knocks, hush
from ..online.wayin import WayIn, wayin_from_env
from ..orders.adjustments import PricingRules, load_rules
from ..orders.changes import NeverCame
from ..orders.check import check_for
from ..orders.numbers import OrderNumbers, default_numbers
from ..phones.deskphones import AmiWatcher, AnsweredCalls, watcher_from_env
from ..phones.recordings import Recordings, default_recording_store, pbx_from_env
from ..point_changes import PointChanges, default_point_changes
from ..printing.held import default_held
from ..printing.jobs import default_jobs
from ..printing.log import default_log
from ..printing.printers import Printer, printers_from_setting, skipped_stations
from ..printing.service import PrintService, printers_from_env
from ..push.apns import ApnsSender
from ..push.devices import PushDevices, default_push_devices
from ..push.relay import PushRelay
from ..reservations import Reservations, default_book_store
from ..roads import roads_from_env
from ..settings import SettingStore, default_settings
from ..shipday.board import ShipdayBoard
from ..sync.oplog import OpStore
from ..tax import TaxProfile, load_profile
from ..text_links import TILES, Outside, Previews
from ..text_media import Tools, Turns
from ..texts import Listener, Texts
from ..texts_pg import default_text_store
from ..timeclock import TimeClock, default_clock_store
from ..twilio import TwilioMessenger
from ..waitlist import Waitlist, default_wait_store
from ..waste import WasteLog, default_waste_store
from .addresses import add_address_list
from .adjustments import add_adjustments
from .answers import describe
from .auth import Caller
from .bills import NO_NAME, add_bills
from .bodies import Kept
from .calls import add_calls
from .conditional import ConditionalGet
from .contests import add_contests
from .customers import add_customers
from .dashboard import add_dashboard
from .database import NoDatabase
from .day import add_day_report
from .delivery import add_delivery
from .faces import add_face_signin
from .feed import ChangeFeed, end_on_stop
from .floor import add_floor
from .guest_display import add_guest_display
from .guests import add_guest_list
from .history import add_history
from .identity import add_identity
from .keys import (
    add_hub_keys,
    callback_for,
    hand_texts_way,
    hand_way_in,
    keys_mark,
    online_setup,
    sender_for,
    texts_for,
    texts_way,
    watch_door,
    watch_keys,
)
from .kitchen import add_kitchen
from .left_open import add_left_open
from .limits import BodyCap
from .machine import add_machine
from .menu import add_menu
from .menu_admin import add_menu_admin
from .notes import add_shift_notes
from .oldpos import add_old_pos, own_numbers_after, watch_from_env, watch_old_pos
from .online import add_online_orders
from .ops import add_order_log, number_orders
from .orders import NO_LATER, Dues, add_orders
from .owed import watch_owed
from .phones import add_phones
from .photos import add_photos
from .prep import add_prep
from .price_changes import add_price_changes
from .prices_ahead import add_prices_ahead
from .print_layouts import add_print_layouts
from .printing import add_printing
from .prints import add_print_log
from .read_ahead import read_ahead
from .reservations import add_reservations
from .restaurant import add_restaurant, greeting_of
from .runs import add_runs
from .sales import add_sales_report
from .screens import ScreenGate, add_screens
from .settings import add_settings
from .shipday import add_shipday, source_for
from .staff import add_staff_list, use_staff, watch_staff
from .system import add_system
from .texts import add_texts
from .timeclock import add_time_clock
from .today import add_today
from .urls import NoNul
from .waitlist import add_waitlist
from .waste import add_waste_log

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

from ..sync.pgstore import ReadOnlyError

log = logging.getLogger(__name__)

_ORIGIN = re.compile(r"^https?://[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?$")


def allowed_origins(environ: Mapping[str, str] | None = None) -> list[str]:
    """The websites a browser may let call this hub: the ones `POS_ALLOWED_ORIGINS` in the hub's own file
    names (`https://tools.example,http://localhost:5173`), and no other. The apps are not web pages and need
    none of this, so the line is empty on a restaurant's hub, and then a page open in somebody's browser on
    the restaurant's network cannot read or change anything here through that browser.

    An entry is an origin as a browser sends one: scheme, host and maybe a port. Everything else is left out
    and said in the log: `*` above all, which is what this line replaces (docs/security.md, "Other
    websites")."""
    line = (os.environ if environ is None else environ).get("POS_ALLOWED_ORIGINS") or ""
    named: list[str] = []
    for entry in line.split(","):
        origin = entry.strip().lower().rstrip("/")
        if not origin:
            continue
        if not _ORIGIN.fullmatch(origin):
            log.warning("POS_ALLOWED_ORIGINS: an entry is left out (https://host or http://host:port, one each)")
            continue
        if origin not in named:
            named.append(origin)
    return named


def default_store() -> OpStore | PgOpStore:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    if dsn:
        from ..sync.pgstore import PgOpStore

        return PgOpStore(dsn)
    return OpStore()


def default_menu() -> MenuService:
    """The menu in PostgreSQL when DATABASE_URL is set (seeded once from POS_MENU), else from POS_MENU alone."""
    dsn = os.environ.get("DATABASE_URL")
    if dsn:
        from ..menu.store import MenuStore

        return MenuService(store=MenuStore(dsn))
    return MenuService()


def default_preferences() -> PreferenceStore:
    """Staff preferences in PostgreSQL when DATABASE_URL is set, in memory otherwise."""
    dsn = os.environ.get("DATABASE_URL")
    if dsn:
        from ..identity.preferences import PgPreferenceStore

        return PgPreferenceStore(dsn)
    return PreferenceStore()


def _end(what: str, part: object, how: str = "stop") -> None:
    """Stops one part of a hub that is stopping (`how`: "stop" for a loop, "close" for what it holds open).
    Never raises: the parts after it are stopped too, and the hub's hold on the database is given up."""
    try:
        getattr(part, how)()
    except Exception as err:  # noqa: BLE001 - nothing must keep a hub from stopping the rest
        log.warning("stopping the hub: %s did not end as it should (%s)", what, type(err).__name__)


async def _ended(what: str, end: Callable[[], Awaitable[object]]) -> None:
    """`_end` for a part that is stopped on the server's own loop. Never raises either."""
    try:
        await end()
    except Exception as err:  # noqa: BLE001 - nothing must keep a hub from stopping the rest
        log.warning("stopping the hub: %s did not end as it should (%s)", what, type(err).__name__)


def closing_its_stores[**P](build: Callable[P, FastAPI]) -> Callable[P, FastAPI]:
    """What a hub opens of the database on its way up, it lets go of as it stops. Every store the hub makes
    for itself takes its hold on the one pool of connections while the hub is built (`pos.db`); they are
    gathered here and given up by `app.state.close_stores`, the last thing the hub does as it stops, and the
    pool closes with the last of them. A store that was handed in was opened by somebody else (a test,
    another program) and is theirs to close. A hub that could not be built keeps nothing open either."""

    @functools.wraps(build)
    def built(*args: P.args, **kwargs: P.kwargs) -> FastAPI:
        with db.collecting() as held:
            try:
                app = build(*args, **kwargs)
            except BaseException:
                for hold in reversed(held):
                    hold.close()
                raise

        def close_stores() -> None:
            for hold in reversed(held):
                hold.close()

        app.state.close_stores = close_stores
        return app

    return built


@closing_its_stores
def create_app(
    store: OpStore | PgOpStore | None = None,
    *,
    staff: Directory | None = None,
    photos: PhotoStore | None = None,
    printing: PrintService | None = None,
    menu: MenuService | None = None,
    taxes: TaxProfile | None = None,
    floor: FloorPlan | None = None,
    tokens: Tokens | None = None,
    preferences: PreferenceStore | None = None,
    pricing: PricingRules | None = None,
    settings: SettingStore | None = None,
    messenger: Messenger | None = None,
    lookups: Lookups | None = None,
    suggester: Suggester | None = None,
    location: str | None = None,
    numbers: OrderNumbers | None = None,
    today: Callable[[], date] | None = None,
    answered: AnsweredCalls | None = None,
    watcher: AmiWatcher | None = None,
    devices: DevicesSeen | None = None,
    screens: EnrolledScreens | None = None,
    screen_keys: ScreenKeys | None = None,
    showing: Showing | None = None,
    faces: FaceSignIn | None = None,
    tags: TagStore | None = None,
    push_devices: PushDevices | None = None,
    pusher: ApnsSender | None = None,
    relay: PushRelay | None = None,
    feed: ChangeFeed | None = None,
    customers: CustomerNotes | None = None,
    customers_before: CustomersBefore | None = None,
    guest_tags: GuestTags | None = None,
    guest_details: GuestDetails | None = None,
    check_guests: CheckGuests | None = None,
    point_changes: PointChanges | None = None,
    clock: TimeClock | None = None,
    notes: ShiftNotes | None = None,
    waste: WasteLog | None = None,
    waitlist: Waitlist | None = None,
    reservations: Reservations | None = None,
    online: OnlineOrders | None = None,
    keys: HubKeys | None = None,
    wayin: WayIn | None = None,
    staff_list: StaffList | None = None,
    recordings: Recordings | None = None,
    texts: Texts | None = None,
    shipday: ShipdayBoard | None = None,
    oldpos: OldPosWatch | None = None,
) -> FastAPI:
    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        """The PBX watcher runs for as long as the API does, when a PBX is configured; the face models load
        on a thread meanwhile, when the hub has them (POS_FACE_MODELS); GloriaFood is asked for online orders
        every minute, when the hub has its key (with only the key for its pushes the round still runs, for
        the orders to try again); the push relay's connection to Apple closes with the API; the screens'
        streams end when the server is told to stop, so it can.

        What runs beside the API ends with it (`_end`, `_ended`): the four watchers (of the keys, the push
        door, the staff, and of what is still owed for a stored step), the reading ahead for the long reports,
        and the watcher of the old POS's orders on a hub that has its cable (`POS_OLDPOS_DIR`), are told to
        end and waited for; the
        five loops (the asking for texts, the online orders' round, Shipday's round, the look at the call
        recordings, the printers' second chance) and the screens' feed are told to stop together and each
        is waited for a moment, so that none runs into a database the hub has let go of (the online
        orders' round the longest, for what GloriaFood is answering just then, and after it the papers of
        the orders it put on the POS); then the
        connections the hub opened to the services it asks are closed, and last its hold on the database.
        One part that will not end is written to the log, and the rest is stopped all the same. What the
        hub was handed (a test's, another program's) is stopped with it and left open for whoever handed
        it in."""
        app.state.feed.open()  # a hub that stopped and serves again tells its screens again
        pbx: AmiWatcher | None = app.state.watcher
        if pbx is not None:
            pbx.start()
        if printing is None:
            app.state.printing.start_retrying()  # runs since the hub was built: only a hub that serves again
        if recordings is None:
            app.state.recordings.start()  # looks at the PBX's call recordings, where the hub is linked to them
        if faces is None:
            app.state.faces.start(FaceEngine.from_env)
        if texts is None and messenger is None:
            # Twilio is asked for the texts that came to the restaurant's number (docs/text-inbox.md), only
            # where the API is serving. Nothing without a Twilio account; one typed in the app later starts
            # the asking (`use_texts`).
            app.state.listens_texts = True
            if isinstance(app.state.messenger, TwilioMessenger):
                app.state.text_listener.start()
        if online is None:
            # Only where the API is serving, never where this module is merely loaded: an order GloriaFood
            # hands over is put on the POS and printed by the one that asked. Nothing without a key.
            app.state.online.start()
            app.state.asks_online = True  # and a key typed in the app later starts the asking (`use_keys`)
            # The push door and the tunnel run beside the API and are told their secrets by it: the key for
            # pushes and the tunnel's token in force now, from the app or from the hub's own file.
            try:
                hand_way_in(app)
                hand_texts_way(app)  # and the door is told the hub's word for Twilio's calls, where it has one
            except Exception as err:  # noqa: BLE001 - the API starts without it, and tries again within the minute
                log.warning(
                    "the way in: the door and the tunnel could not be told at the start (%s)", type(err).__name__
                )
                app.state.keys_mark = ""  # so that the next look at the keys puts them all to work (`watch_keys`)
        if shipday is None:
            # Shipday is asked for its deliveries and drivers, only where the API is serving. Nothing without
            # its key; one typed in the app later starts the asking (`use_shipday`).
            app.state.shipday.start()
            app.state.asks_shipday = True
        # A key typed on the location's other hub, or taken back with hubctl, is found within the minute.
        watching = asyncio.create_task(watch_keys(app)) if keys is None else None
        # The push door answers a push without the key by itself: it is asked every minute what it turned
        # away, so that the status can say so. Only where the API is serving.
        hearing = asyncio.create_task(watch_door(app)) if online is None else None
        # So is a change of the staff: made on the other hub, or a PIN set with `hubctl staff pin`.
        watching_staff = asyncio.create_task(watch_staff(app)) if staff is None and staff_list is None else None
        # What a call that failed, or this hub when it last stopped, left undone for a step the log has: the
        # tickets above all. Looked for now and every few seconds (pos.api.owed, docs/after-a-step.md).
        settling = asyncio.create_task(watch_owed(app)) if store is None else None
        # The last months of checks are read through once, a few at a time, so that the first long report
        # somebody asks for is quick (pos.api.read_ahead). Over by itself; the hub does not wait for it.
        reading = asyncio.create_task(read_ahead(app)) if store is None else None
        # The orders rung on the old DOS POS, on a hub that has the cable from its network: the mirror of
        # its file is looked at every second (pos.api.oldpos, docs/old-pos-orders.md).
        bridging = asyncio.create_task(watch_old_pos(app)) if oldpos is None and app.state.oldpos is not None else None
        unhook = end_on_stop(app.state.feed)
        try:
            yield
        finally:
            unhook()
            beside = (watching, hearing, watching_staff, settling, reading, bridging)
            told = [task for task in beside if task is not None]
            for task in told:
                task.cancel()
            # Over, and not only told, before anything else is stopped. (A read of the database one of them
            # has on a thread right now is not theirs to wait for any more: it ends by itself.)
            await asyncio.gather(*told, return_exceptions=True)
            try:
                if pbx is not None:
                    await _ended("the PBX watcher", pbx.stop)
                # a key typed from here on starts nothing: the hub serves no more
                app.state.listens_texts = app.state.asks_online = app.state.asks_shipday = False
                loops = (
                    ("the asking for texts", app.state.text_listener),
                    ("the online orders' round", app.state.online),
                    ("Shipday's round", app.state.shipday),
                    ("the look at the call recordings", app.state.recordings),
                    ("the printers' second chance", app.state.printing),
                )
                await asyncio.gather(
                    # the screens are let go, and the look at the log that is under way is over
                    _ended("the screens' feed", app.state.feed.stop),
                    *(run_in_threadpool(_end, what, loop) for what, loop in loops),
                )
                # The online orders' round is waited for longer than the printers' lines were: an order it
                # put on the POS in its last moment was sent to the kitchen after they were told. The paper
                # a printer is taking of it is waited for like any other, so that it is written down as
                # printed and does not come out once more after the start.
                await run_in_threadpool(_end, "the papers of the last online orders", app.state.printing.lines)
                await _ended("the push relay", app.state.relay.close)
                await _ended("the way in", app.state.wayin.close)
                _end("the links' connections", app.state.text_previews, "close")
                if callable(getattr(app.state.messenger, "close", None)):
                    # the texts still in the line are dropped with the hub; the one on its way is waited
                    # for a moment, on a thread: the server's loop does not stand still for it
                    await run_in_threadpool(_end, "the texts' line", app.state.messenger, "close")
                for made, what, service in (
                    (online is None, "GloriaFood's connections", app.state.online),
                    (shipday is None, "Shipday's connection", app.state.shipday),
                    (lookups is None, "the map services' connections", app.state.lookups),
                    (suggester is None, "the address services' connections", app.state.suggester),
                ):
                    if made:
                        _end(what, service, "close")
            finally:
                # last, what the hub holds of the database: nothing of it stays open behind a hub that stopped
                await run_in_threadpool(app.state.close_stores)

    app = FastAPI(title="POS backend", version="0.1.0 (phase 1)", lifespan=lifespan)
    # Every route that is put on the hub from here on reads its call's JSON body without what no store can
    # keep: a NUL, half of an emoji (pos.api.bodies). tests/contract/test_bodies.py holds every route to it.
    app.router.route_class = Kept

    @app.exception_handler(RequestValidationError)
    async def not_as_asked(request: Request, err: RequestValidationError) -> JSONResponse:
        """A body or a parameter that is not as the route asks: 422 with each problem's `type`, `loc`, `msg`
        and `ctx`, as the framework answers it, and without the framework's `input`, the piece of the call
        each problem is about. The sender has what it sent, and echoing it made the answer as big as the
        call: a list too long by thousands came back whole, under the one line that said so
        (docs/security.md, "How much the hub takes")."""
        problems = [{name: value for name, value in problem.items() if name != "input"} for problem in err.errors()]
        return JSONResponse({"detail": jsonable_encoder(problems)}, 422)

    @app.exception_handler(ReadOnlyError)
    async def read_only(request: Request, err: ReadOnlyError) -> JSONResponse:
        """A write that reached a store on a standby hub from a call that does not say so itself (a paper
        asked of the standby, a relay's report on a print job): the answer every other write gets there,
        503 `read_only`, on which a screen moves to the hub in charge. It was a fault of the hub (500)."""
        return JSONResponse({"detail": {"error": "read_only"}}, 503)

    app.state.menu = menu if menu is not None else default_menu()
    app.state.taxes = taxes if taxes is not None else load_profile()
    app.state.pricing = pricing if pricing is not None else load_rules()
    app.state.spending = threading.Lock()  # held while a guest's points are read and spent (pos.orders.spend)
    app.state.moving = threading.Lock()  # held while a dish is taken from another check (pos.orders.moves)
    # held while a discount or a charge is judged against its check, and stored (pos.api.ops.adjusting)
    app.state.adjusting = threading.Lock()
    # held while a dish is put on hold, and while one is fired: one of the two is stored first (pos.orders.on_hold)
    app.state.holding = threading.Lock()
    # the changed dishes this hub refused, each with the dish that stayed on the check for it (pos.orders.changes)
    app.state.never_came = NeverCame()
    # held while a table a screen saw free is asked about, and its check stored (pos.orders.free_table)
    app.state.seating = threading.Lock()
    # held while a check is closed, or asked whether it is closed for what lands on it, and stored (pos.orders.closed)
    app.state.closing = threading.Lock()
    # held while tonight's turn is read, a host's word put in, and the whole written back (pos.api.floor)
    app.state.turning = threading.Lock()
    app.state.floor = floor if floor is not None else load_floor()
    app.state.floor_drawn = None  # the plan a manager drew, as last read from the settings (pos.floor.plan_of)
    app.state.store = store if store is not None else default_store()
    # The staff: the list a manager keeps in the app once anything was changed there, and until then the
    # hub's own (`POS_STAFF`, or the demo staff). One directory for as long as the hub runs: a change of the
    # staff is put into it where it stands (`pos.identity.staff_list`, `use_staff`; docs/staff.md).
    if staff_list is not None:
        app.state.staff_list = staff_list
        app.state.staff = staff if staff is not None else Directory([])
    elif staff is not None:  # a directory handed in is the staff, and what is changed is kept in memory
        app.state.staff_list = StaffList(own=staff.all())
        app.state.staff = staff
    else:
        own, source = staff_from_env()
        app.state.staff_list = StaffList(default_staff_store(), own=own, source=source)
        # as they sign in before the list was read: the guide's PINs are no PINs here, whether the read
        # that follows goes through or not
        app.state.staff = Directory(app.state.staff_list.own())
    try:
        use_staff(app, sweep=False)
        if staff is None and app.state.staff_list.source() == "app" and (os.environ.get("POS_STAFF") or "").strip():
            log.warning("staff: the list is kept in the app; POS_STAFF in the hub's file is not read any more")
        left = app.state.staff_list.without_pin()
        if left:
            log.warning(
                "staff: %d of the staff have only the PIN from the guide, which signs nobody in on this hub. "
                "Give a manager a PIN at the hub (sudo hubctl staff pin <name>), and they give the rest theirs "
                "in the app (Location, Staff and PINs). For a demo: POS_DEMO=1 in /opt/pos/.env.",
                len(left),
            )
    except Exception as err:  # noqa: BLE001 - the hub starts with its own list, and looks again within the minute
        log.warning("staff: the list could not be read at the start (%s)", type(err).__name__)
        # no mark at all: a list that holds nobody has the mark "", and that one is to be put in force too
        app.state.staff_mark = None
    # Event photos: on a hub their rows are in the database and the pictures in its photos folder.
    app.state.photos = photos if photos is not None else default_photos()
    app.state.preferences = preferences if preferences is not None else default_preferences()
    app.state.tokens = tokens if tokens is not None else Tokens()

    def on_staff(grant: Grant) -> bool:
        person = app.state.staff.get(grant.staff_id)
        if person is None:
            return False
        # a manager made an owner (or an owner a manager) may do everything either way: their session goes on
        return person.role == grant.role or {person.role, grant.role} <= ALWAYS

    app.state.tokens.still = on_staff
    app.state.dues = Dues()  # what is still to pay on the to-go orders a list names
    app.state.settings = settings if settings is not None else default_settings()
    # The change feed: what the screens hold open instead of polling (see `feed`). It tells what arrives in
    # the log, whoever wrote it, and what the menu says changed: a save, one made on another hub, the 86 board.
    app.state.feed = feed if feed is not None else ChangeFeed()
    app.state.feed.follow(app.state.store, also=lambda: app.state.menu.refresh())
    app.state.menu.on_change = lambda: app.state.feed.changed("menu")

    def printers_now() -> list[Printer]:
        """The manager's printers; a hub whose setting is still empty prints as POS_PRINTERS says."""
        return printers_from_setting(app.state.settings.get("printers")) or printers_from_env()

    app.state.printing = (
        printing
        if printing is not None
        # what waits of the orders sent ahead of their time is kept in the database: a restart loses nothing;
        # so is the log of what was printed (`pos.printing.log`), and so are the print jobs themselves
        # (`pos.printing.jobs.PgJobStore`): a paper that waited for its printer when the hub stopped prints
        # after the start, here or on the hub that took over
        else PrintService(
            printers_now,
            store=default_jobs(),
            direct=os.environ.get("POS_PRINT_DIRECT", "1") != "0",
            held=default_held(),
            log=default_log(),
        )
    )
    # The keys for the services outside the building: a manager's, typed in the app, over the hub's own file
    # (`pos.keys`, docs/hub-keys.md). `outside` is the hub's environment as it reads with them in it.
    app.state.keys = keys if keys is not None else keys_from_env()
    # The texts to customers go out through Twilio once a manager typed the restaurant's account in the app,
    # and are only written to the log until then (docs/texts.md). The messenger is exchanged where it stands
    # when the account changes (`use_texts`), unless one was handed in here.
    app.state.texts_given = messenger is not None
    app.state.texts_made_with = {}
    app.state.messenger = messenger if messenger is not None else texts_for(app.state.keys)
    # The conversations by text (docs/text-inbox.md): every text to and from the restaurant's number, by the
    # customer's number. The messenger writes down in them what it sends (it is their `keeper`), and what
    # Twilio says came is written down by the listener, which asks it every few seconds.
    app.state.texts = (
        texts
        if texts is not None
        else Texts(
            default_text_store(),
            # what the orders call a number, for a conversation that begins with the customer's own text
            name_of=lambda digits: str(
                customer_card(
                    app.state.store,
                    app.state.customers,
                    digits,
                    total=lambda state: "",
                    before=app.state.customers_before,
                    details=app.state.guest_details,
                )["name"]
            ),
            on_change=lambda: app.state.feed.changed("texts"),
            now=lambda: app.state.store.now_ms() / 1000,  # the clock the orders go by
        )
    )
    if isinstance(app.state.messenger, TwilioMessenger) and app.state.messenger.keeper is None:
        app.state.messenger.keeper = app.state.texts
    if isinstance(app.state.messenger, TwilioMessenger) and app.state.messenger.callback is None:
        # where the hub can be reached from outside, Twilio is told with every text where to say what became of it
        app.state.messenger.callback = callback_for(app)
    app.state.text_listener = Listener(
        app.state.texts,
        lambda: app.state.messenger if isinstance(app.state.messenger, TwilioMessenger) else None,
        now=lambda: app.state.store.now_ms() / 1000,
        screens=lambda: app.state.feed.screens,
    )
    app.state.listens_texts = False
    # What a text carries besides words is made showable by the hub (pos.text_media: a voice clip as an MP3,
    # a video as an MP4, a PDF as pages), and what a link in a text leads to is looked at by the hub
    # (pos.text_links), each the first time somebody opens it. Neither does anything at the start.
    app.state.text_tools = Tools()
    app.state.text_turns = Turns()
    app.state.text_previews = Previews(Outside(), tiles=(os.environ.get("POS_MAP_TILES") or "").strip() or TILES)
    outside = app.state.keys.environ()
    app.state.keys_mark = keys_mark(app.state.keys, app.state.settings)
    app.state.asks_online = False
    # How often the map services were asked, counted in the database (pos.addresses): the list of addresses
    # by the month, the distances and the drives right now by the day, so that a hub started again goes on
    # counting where it stopped. Opened only where the hub makes either of the two itself.
    map_counts = default_asked() if lookups is None or suggester is None else None
    # how far a delivery goes, asked of a map service when the hub has a key for one (docs/delivery.md)
    # (Mapbox and Azure Maps are handed in from here: `pos.roads` is built on `pos.maps`, not the other way)
    app.state.lookups = (
        lookups if lookups is not None else lookups_from_env(outside, asked=map_counts, others=roads_from_env(outside))
    )
    # the list of addresses under a box that is being typed in asks the same Google key, and Mapbox and Azure
    # Maps when Google gives no answer
    app.state.suggester = suggester if suggester is not None else suggester_from_env(outside, asked=map_counts)
    # Mapbox may not be asked where the restaurant stands (nothing of its answers may be kept): it is told what
    # Geocodio says, whose answers may be kept and used with anybody's map
    app.state.suggester.place_with(app.state.lookups.locate)
    # Mapbox and Azure Maps search for where a delivery's address stands before they can say the drive to it:
    # counted against the same month's free amount as the list's own askings
    app.state.lookups.count_with(app.state.suggester.spend)
    app.state.location = location if location is not None else os.environ.get("POS_LOCATION") or NO_NAME
    app.state.location_named = app.state.location != NO_NAME  # the hub knows what the restaurant is called
    if texts is None:
        # who the first text to a number says it is from; a hub without a name says nothing there
        app.state.texts.location = app.state.location if app.state.location != NO_NAME else ""
    # The location's day (POS_TIMEZONE): order numbers count through it, and a caller's orders are looked up in it.
    app.state.today = today if today is not None else localtime.today
    # Counted in the database on a hub (`order_number`): a restart and the hub that takes over count on. A hub
    # that takes the old DOS POS's orders counts its own from 901 (`own_numbers_after`).
    app.state.numbers = (
        numbers if numbers is not None else default_numbers(app.state.store, after=lambda: own_numbers_after(app))
    )
    # The one line kept about a customer, by phone number; the rest of a customer is read from the order log.
    app.state.customers = customers if customers is not None else default_notes()
    # The customers the restaurant had before this POS, by phone number too: its own list, loaded at the
    # hub's terminal (docs/customer-list.md). A number on it is known before its first order here.
    app.state.customers_before = customers_before if customers_before is not None else default_before()
    # The tags a manager puts on a guest, by phone number too (docs/guest-list.md).
    app.state.guest_tags = guest_tags if guest_tags is not None else default_guest_tags()
    # What a manager typed about a guest in the guest list: their name, e-mail address and address.
    app.state.guest_details = guest_details if guest_details is not None else default_guest_details()
    # Who sat on which check, by phone number: what the guest list counts a seated party's visit from.
    app.state.check_guests = check_guests if check_guests is not None else default_check_guests()
    # The points a manager gave a guest or took away by hand, with why (docs/points.md, "By hand").
    app.state.point_changes = point_changes if point_changes is not None else default_point_changes()
    # Desk phones: the links are the manager's setting, read when a phone answers; the watcher needs POS_AMI_HOST.
    app.state.answered = (
        answered
        if answered is not None
        else AnsweredCalls(
            lambda: {link["extension"]: link["device"] for link in app.state.settings.get("desk_phones")["links"]}
        )
    )
    # Push relay: the screens' push tokens, the Apple key (`hubctl push apple`) and what turns a ring into a push.
    app.state.push_devices = push_devices if push_devices is not None else default_push_devices()
    app.state.relay = (
        relay
        if relay is not None
        else PushRelay(app.state.push_devices, pusher if pusher is not None else sender_for(app.state.keys))
    )
    app.state.watcher = watcher if watcher is not None else watcher_from_env(app.state.answered, app.state.relay)
    # Call recordings on phone orders (docs/call-recordings.md): the PBX records, the hub reads what it has
    # (POS_PBX_RECORDINGS, written by `hubctl pbx recordings link`). The watcher says when a call has ended,
    # so its recording is found a few seconds later.
    app.state.recordings = (
        recordings if recordings is not None else Recordings(default_recording_store(), pbx_from_env())
    )
    if app.state.watcher is not None:
        app.state.watcher.on_call_end = app.state.recordings.call_ended
    app.state.recordings.on_change = lambda: app.state.feed.changed("calls")  # an open order shows its new call
    app.state.devices = devices if devices is not None else DevicesSeen()  # the screens the hub hears from
    # The screens that were enrolled, and the keys they were handed (pos.identity.screens, docs/screens.md).
    app.state.screens = screens if screens is not None else default_enrolled_screens()
    app.state.screen_keys = screen_keys if screen_keys is not None else ScreenKeys()
    app.state.screens_rule = None  # the screens' rules as last read, with when (pos.api.screens._rule)
    # The order each screen has open, for a guest display linked to it (docs/guest-display.md): in memory too.
    app.state.showing = showing if showing is not None else Showing(app.state.devices.last_heard)
    # Face sign-in: templates in the database, the location's switch in its settings, the models from the image.
    app.state.faces = (
        faces
        if faces is not None
        else FaceSignIn(
            default_face_store(), app.state.staff.get, enabled=lambda: app.state.settings.get("faces")["enabled"]
        )
    )
    # The time clock: who is on the clock, their breaks, and the log of every change to them.
    app.state.clock = clock if clock is not None else TimeClock(default_clock_store())
    # Notes for the shift (each person sees one once) and the manager's log.
    app.state.notes = notes if notes is not None else ShiftNotes(default_note_store())
    # The waste log: food that was not sold, written down beside the orders and never part of them.
    app.state.waste = waste if waste is not None else WasteLog(default_waste_store())
    # The waitlist: the parties waiting for a table tonight, and how each went off the list.
    app.state.waitlist = waitlist if waitlist is not None else Waitlist(default_wait_store())
    # The reservation book: the tables booked ahead, a day at a time, and how each booking ended.
    app.state.reservations = reservations if reservations is not None else Reservations(default_book_store())
    # Online orders: asked of GloriaFood every minute when the hub has its key, and put on the POS.
    # Sent by GloriaFood itself too, the moment one is accepted, when the hub has the key its pushes carry.
    # A restaurant with several accounts there has a key for each, and every one is asked (`online_setup`).
    if online is not None:
        app.state.online = online
    else:
        sources, accounts = online_setup(app.state.keys, app.state.settings)
        pushes = push_key_from_env(outside)  # typed in the app, or in the hub's own file
        app.state.online = OnlineOrders(sources, default_inbox(), push_key=pushes, accounts=accounts)
    # Shipday's deliveries and drivers, read with the restaurant's own key when the hub has one
    # (docs/shipday.md): asked every few seconds while a screen looks, and kept in memory only.
    app.state.shipday_made_with = {}
    app.state.asks_shipday = False
    app.state.shipday = shipday if shipday is not None else ShipdayBoard(source_for(app.state.keys))
    # What the API hands the push door and the tunnel, and hears back (`pos.online.wayin`). Nothing on a
    # machine that runs neither.
    app.state.wayin = wayin if wayin is not None else wayin_from_env()
    # Twilio's way in (`pos.online.twilio_way`; docs/text-inbox.md): the hub's own word for Twilio's calls,
    # which come through the same door. Read here; the door is told where the API is serving (`lifespan`).
    hush()  # the word is in a path: it stays out of the server's lines about its calls
    app.state.way_secret = None
    app.state.way_knocks = Knocks()
    app.state.texts_way = lambda: texts_way(app)
    try:
        hand_texts_way(app, tell=False)
    except Exception as err:  # noqa: BLE001 - the hub starts without it, and looks again within the minute
        log.warning("texts: the hub's word for Twilio could not be read at the start (%s)", type(err).__name__)
        app.state.keys_mark = ""
    # Staff tags: a badge held to a reader at the terminal, kept by the person's id, never by name.
    app.state.tags = tags if tags is not None else default_tag_store()
    app.state.notifier = Notifier(
        app.state.messenger,
        location=app.state.location,
        unpaid=lambda state: Decimal(check_for(state, app.state.taxes, app.state.pricing)["due"]) > 0,
    )
    # The kitchen ticket says "Course: Appetizers", as the manager named it, where a line only carries the id.
    app.state.printing.course_names = lambda: {
        c["id"]: c["name"] for c in app.state.settings.get("coursing")["courses"]
    }
    # The ticket is headed with the station's name as the menu has it, and a to-go order prints whole at the
    # takeout station the manager chose.
    app.state.printing.station_names = lambda: {
        code: app.state.menu.defs.localizer.text(st.names, "en") for code, st in app.state.menu.defs.stations.items()
    }
    app.state.printing.takeout_station = lambda: app.state.settings.get("printers")["takeout_station"]
    # A station that packs several dishes together (a sushi bar) prints a ticket for each bag too.
    app.state.printing.bag_stations = lambda: frozenset(app.state.settings.get("printers")["bag_stations"])
    # An allergy told at the table prints by the allergen's name as the menu has it.
    app.state.printing.allergen_names = lambda: {
        code: app.state.menu.defs.localizer.text(a.names, "en") for code, a in app.state.menu.defs.allergens.items()
    }
    # Whether a ticket says "Ticket 2 of 3" and "Also at: Wok 2, Sushi Bar" is the manager's to say.
    app.state.printing.ticket_words = lambda: app.state.settings.get("tickets")
    # A screen can be told to print no ticket at some stations: the bar's own screen and the bar printer.
    app.state.printing.skips = lambda device: skipped_stations(app.state.settings.get("ticket_skips"), device)
    # The takeout counter's copy of a to-go order says PAID or NOT PAID, by the check as the hub reckons it.
    app.state.printing.check_of = lambda state: check_for(state, app.state.taxes, app.state.pricing)
    # A guest's bill prints at the printer the manager chose for bills, unless the screen asks for its own.
    app.state.printing.bill_place = lambda: app.state.settings.get("bill")["printer"]
    # A ticket that waited for its order's time is made from the order as the log has it then.
    app.state.printing.state_of = lambda order_id: app.state.store.view(order_id)
    if printing is None:
        if app.state.printing.held.fresh:
            try:
                # orders sent ahead before this hub wrote down what waits: their tickets were in its memory
                ahead = app.state.store.index(promised=(app.state.store.now_ms(), NO_LATER))
                app.state.printing.adopt(app.state.store.views(ahead))
            except Exception as err:  # noqa: BLE001 - a hub starts whatever its printing does
                log.warning(
                    "printing: the orders sent ahead could not be looked through at the start (%s): one whose "
                    "tickets waited in the memory of the hub before this one prints none when its time comes",
                    type(err).__name__,
                )
        app.state.printing.start_retrying()
    # Which websites a browser may let call the hub: none, unless the hub's own file names them. The apps are
    # no web pages (macOS, iOS, Android), so nothing of theirs asks.
    websites = allowed_origins()
    if websites:
        app.add_middleware(CORSMiddleware, allow_origins=websites, allow_methods=["*"], allow_headers=["*"])
    # A read that is the same as the one a screen already has is answered 304, with no body (see the module).
    app.add_middleware(ConditionalGet)
    app.add_middleware(Caller)  # who is at the screen, for the calls made in a person's name (pos.api.auth)
    # Which screen is calling, by its own key; a screen without one is turned away once the location says so
    # (pos.api.screens). Outside the two above: a call that is turned away is neither answered 304 nor read.
    app.add_middleware(ScreenGate)
    # A call the database did not answer for is answered 503 `no_database`, not 500. Outside the gate and
    # the reading of who is at the screen, which ask the database themselves (pos.api.database).
    app.add_middleware(NoDatabase)
    # Every dish's choices at once (`/menu/items`) is over ten megabytes of JSON for this menu and a couple of
    # hundred kilobytes compressed (the same rolls over and over); the menu itself a couple of hundred kilobytes.
    # A client that accepts gzip (the app does) gets it compressed; one that does not gets it as before. Level
    # 5, not the default 9: the open orders go out to every screen whenever one of them changes, and the last
    # levels cost the hub four times the work for a twentieth off the size (7.5 ms against 1.9 ms for forty
    # checks, measured 2026-11-12).
    app.add_middleware(GZipMiddleware, minimum_size=1024, compresslevel=5)
    # A call whose path or query holds a NUL names nothing the hub keeps, and PostgreSQL will not even look
    # for it: turned away here, with nothing of it read (pos.api.urls).
    app.add_middleware(NoNul)
    # The first thing a call meets: it is weighed before anything of it is read (pos.api.limits).
    app.add_middleware(BodyCap)

    # The calls the hub answers. Each part of the restaurant has a module of its own in this package, with
    # one function that puts its routes on the hub, and none is defined here. The routes are asked in the
    # order they are added, so a module that has `/orders/ahead` beside `/orders/{order_id}` adds the word
    # first; tests/contract/test_routes.py tries every call against the whole list.
    add_system(app)
    add_machine(app)
    add_screens(app)
    add_order_log(app)
    add_left_open(app)  # before one order by its id: `left-open` is none
    add_orders(app)
    add_customers(app)
    add_bills(app)
    add_restaurant(app)
    add_floor(app)
    add_settings(app)
    add_delivery(app)
    add_phones(app)
    add_adjustments(app)
    add_menu(app)
    add_identity(app)
    add_photos(app)
    add_printing(app)
    add_print_log(app)
    add_print_layouts(app)
    add_menu_admin(app)
    add_price_changes(app)
    add_prices_ahead(app)
    add_face_signin(app)
    add_time_clock(app)
    add_shift_notes(app)
    add_waste_log(app)
    add_waitlist(app)
    add_reservations(app)
    add_day_report(app)
    add_prep(app)
    add_kitchen(app)
    add_sales_report(app)
    add_contests(app)  # after the sales: it reads through their remembered checks
    add_today(app)
    add_guest_list(app)
    add_history(app)
    add_calls(app)
    add_texts(app)
    add_runs(app)
    add_online_orders(app, number_orders)
    add_old_pos(app, oldpos if oldpos is not None else watch_from_env())
    add_shipday(app)
    add_hub_keys(app)
    add_address_list(app)
    add_staff_list(app)
    add_guest_display(app, lambda: greeting_of(app))
    add_dashboard(app)  # the page a browser opens, and its files; it asks the calls above for what it shows
    describe(app)  # after every route is on: what each says it answers, in the hub's description of itself
    return app


def __getattr__(name: str) -> Any:
    """`pos.api.app:app`, for whoever still asks for the hub by that name: made when it is first asked for.
    It used to be made as this module was loaded, so every program that only wanted something from here
    (the tests, `hubctl`) opened the database for a hub that never served. The hub's own command asks for
    `create_app` (`uvicorn --factory pos.api.app:create_app`, backend/Dockerfile).

    What moved out of here with the routes is asked of the module that holds it (`pos.api.ops.sellable`):
    this module passed those names on until nothing asked it for them."""
    if name == "app":
        made = create_app()
        globals()["app"] = made
        return made
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
