"""Per-location settings a manager changes from the app and every terminal reads: the list of them, and
where what was saved is kept.

A setting belongs to the part of the hub it is a setting of. That part says what the setting is to start
with (`DEFAULT_BAG` in `pos.orders.bag`) and checks what the app may set it to (`clean_bag` beside it); the
calls in `pos.api` take a body to that check and what comes out of it to a store. Here is what is left
when each part keeps its own: `DEFAULTS`, every setting by its key with what it starts as, and the two
stores (`SettingStore` in memory, `PgSettingStore` in the database), which lay what was saved over that.

So this module knows every part that has a setting, and none of them knows this module: each is handed a
store by whoever puts the hub together (docs/module-map.md, "Settings sit above what they describe").

Phase 1 holds these sets:

- `quotes`: how many minutes each channel promises a takeout order (architecture section 12, "Quote times":
  set by hand until kitchen pacing quotes them in phase 2) and which channels may pay at pickup instead of
  before the kitchen sees the order (counter mode pays first). `big_orders`: an order of `dishes` dishes or
  more is promised `minutes` later than the channel's quote (0 for either: no such rule). The terminal
  settles that as the order is first sent, when it knows how big the order is. `presets`: the times from
  now, in minutes, a to-go order offers as buttons between ASAP and Later (15, 30 and 60 to start, the
  restaurant's choice; none: ASAP and Later alone). The terminals alone read them: a button names the
  order's time (`for_later`, `promised_at`) like a time picked by hand.
- `rush`: the kitchen is behind tonight. `minutes` is added to every quote made from now on, on every
  terminal, until `until` (the end of the night, `pos.localtime.night_end`), so a rush set at seven is not
  still on the next morning. `by` is the manager who set it. `GET /settings/quotes` carries it while it runs.
- `coursing`: whether dishes are coursed at all, the courses by name in the order the kitchen serves them
  (any number of them; the standard four to start) and which course a new dish goes to. A line in the order
  log carries only its course's id, so a course can be renamed or moved without touching any order.
- `seats`: whether a table's dishes are rung in on seats (`enabled`, on to start, as it was before a location
  could say). Off, the order screen offers no seats: every dish is the table's, a table's allergy is the
  table's, and a check is not split by seat. The party's size stays on the order either way. Nothing is
  refused for it: a dish already on a seat keeps it, on the check and on its ticket.
- `pin_entry`: how a PIN is taken wherever a screen asks for one (`auto_confirm`, on to start, as the sign-in
  pad always did): on, a screen sends the PIN the moment its fourth digit is typed, with nothing more to
  press; off, it waits for OK or Enter. The screens alone follow it: the hub checks a PIN the same either
  way, and counts a wrong one the same.
- `text_previews`: what the Texts screen shows of a link in a text (`links`, on to start: the hub looks at
  what the link leads to, a video, a place or a page, and the screen shows it beside the text) and of a
  place (`maps`, on to start: a small map drawn from OpenStreetMap's tiles). Off, a link is shown as the
  words it is and the hub calls nothing for it (pos.text_links).
- `shipday`: whether what Shipday says of a delivery moves its check on the POS (`moves_checks`, on to start:
  the restaurant's choice, `pos/shipday/follow.py`). Off, the hub still reads Shipday and shows it, and
  every check is moved by hand as before. And whether a delivery's check marked Ready on the POS tells
  Shipday it is ready for pickup (`tells_ready`, on to start: the restaurant's choice too,
  `pos/shipday/ready.py`). Off, Shipday is told only by the button on the Deliveries screen. Neither means
  anything on a hub without a key for Shipday. And what Shipday is told of the restaurant with a delivery
  the POS sends it (`pos/shipday/send.py`): `pickup_name` and `pickup_address`, one line each, empty to
  start, when the hub's own name for the restaurant and the delivery fee's address stand in.
- `desk_phones`: which screen each desk phone is linked to (a PBX extension to a device name), so a call
  taken on the phone opens the caller's order on that screen (`pos/phones/deskphones.py`).
- `faces`: whether staff may sign in by face at this location (`pos/identity/faces.py`); off until a manager
  turns it on, since the location decides that after its own legal review and the staff's consent.
- `presence`: hands-free switching. `switch`: whether a face recognised or a tag read while someone is signed
  in switches the screen to that person at once (on by default: a server walks up and orders); `away_seconds`:
  how long the camera may go without seeing the person signed in by face before the screen signs them out
  (0 keeps them signed in until someone else steps up or they sign out).
- `printers`: the kitchen printers (`pos/printing/service.py`): each with the stations it serves, its address,
  its language (escpos, star, or auto with the one it was found to speak) and the ids of the printers that
  take its tickets when it fails, in order; `tickets`, whether one that prints for several stations puts a
  send on `one` ticket or on a ticket for `each` station, and `groups`, the stations that share a ticket all
  the same;
  and `takeout_station`, the station a to-go order prints whole at (null for none), and `bag_stations`, the
  stations that print a ticket for each bag of a to-go order rung into bags, as the takeout station does
  (`docs/bags.md`: a station that packs several dishes together, a sushi bar). An empty list leaves the
  hub on `POS_PRINTERS`.
- `table_timers`: the timer ring around each table on the floor map (`pos/floor/plan.py`, `check_timer`):
  whether it is drawn, and for each thing a table can be waiting on (`sat`, `unsent`, `held`, `fired`) after
  how many minutes the ring warns and after how many it is overdue; 0 for never.
- `floor_plan`: the floor plan a manager drew in the app's floor editor (`pos/floor/plan.py`,
  `clean_floor_plan`): `plan`, its rooms and tables, with who saved it and when (`by`, `saved_ms`); null to
  start, which leaves the hub on the plan it came with (`POS_FLOOR`).
- `voids`: what voiding a dish the kitchen already has takes (`pos/orders/voids.py`): `approval`, whether a
  manager's PIN is needed (`manager`, the default) or a reason alone will do (`none`), and `reasons`, the
  short list the person voiding picks from, by name in the order the screen shows them. A void in the order
  log carries its reason's id and the name it had then, so a reason can be renamed or dropped later.
- `tickets`: what a kitchen ticket says about the other tickets of the same send (`PrintService.send`), each on
  to start: `numbered`, "Ticket 2 of 3" when more than one station is cooking, and `also_at`, the names of the
  other stations cooking ("Also at: Wok 2, Sushi Bar"). And `paid`: the takeout station's ticket of a to-go
  order says PAID, or NOT PAID with what is still to collect. And `moved`: food on its way that changes table
  prints a MOVED slip at its stations, with the table it was sent for and the table it goes to now. And
  `pack`: a catering order's first tickets come with a pack sheet (`pos.printing.pack`).
- `ticket_skips`: the stations each screen prints no ticket at (`screens`, a list of `{device, stations}`):
  dishes sent or voided from that screen print nothing there, since whoever rings them in makes them (the
  bar's own screen and the bar printer). Empty to start: every screen prints everywhere.
- `time_clock`: the time clock (`pos/timeclock.py`): `enabled`, whether the location uses it (off to start);
  `breaks_paid`, whether a break counts as time worked (off: a break is off the clock); `week_starts`, the
  day the pay week starts on (`mon` or `sun`). The hours themselves are not a setting: they are in the
  clock's own tables.
- `screens`: the screens' own keys (`pos/identity/screens.py`, docs/screens.md): `enrolled_only`, whether a
  call from a screen without a key is turned away (off to start, while the screens are enrolled one by one);
  `encrypted_only`, whether a screen's call in plain http is turned away (off to start, while the screens'
  apps are rebuilt; docs/tls.md).
  The screens themselves are not a setting: they are in the list's own table.
- `bill`: the guest's bill on paper (`pos/printing/bill.py`): `printer`, the id of the printer the location's
  bills print at (null: the takeout station's printer, else the first; a screen may ask for another),
  `header`, the lines that stood at its top before the restaurant's details had a page of their own (the
  first printed big; they stand in until `restaurant` is saved once), and `footer`, the lines that close it.
- `restaurant`: what the restaurant says of itself on its papers (`pos/restaurant.py`): `name`, `address`
  (its lines, as on an envelope), `phone`, `fax`, `email`, `website` and `hours` (a line for each stretch of
  the week), each empty to start; and `saved`, whether a manager has saved them once. Until then the top of
  the bill is what `bill.header` says, as before.
- `bag`: the one question asked before a to-go order is first sent (`pos/orders/bag.py`): `enabled`,
  whether it is asked (on to start); `question`, its words; `choices`, what the customer may want in the
  bag, by name in the order the buttons show (chopsticks, forks and napkins to start). "Nothing" is always
  an answer. An answer on an order carries each choice's id and the name it had then, so a choice can be
  renamed or dropped later.
- `delivery_fee`: what a delivery costs the customer (`pos/orders/delivery_fee.py`): `enabled`, whether a
  fee is charged at all (off to start: nothing goes on a check until the owner lists the prices); `by`,
  whether the fee goes by `miles` or by the `minutes` of the drive; `bands`, the prices in order, each
  `{up_to, fee}` ("up to 2.5 miles, 5.00"); `taxed`, whether sales tax is charged on the fee (off to
  start: the owner's accountant says); `origin`, the restaurant's own address, from which a map service is
  asked how far a delivery is (`pos/maps.py`; empty to start, and nothing is looked up without it). An
  order carries the band it was given and what that cost then, so the prices can change without touching
  an order already taken.
- `live_drive`: whether a delivery that is for now is promised by the roads as they are (`pos.maps`, "Live
  traffic" in docs/delivery.md): `enabled`, off until a manager turns it on, and `before`, the minutes for
  the cooking and getting it out of the door. The promise is then `before` and the drive right now, in place
  of the minutes set for Delivery. It needs a map service that knows the roads right now; the fee never
  goes by it.
- `drive_lookups`: which map services are asked how far a delivery goes (`distance`) and how long the drive
  is right now (`traffic`), and in which order (`pos.maps`, "Which service is asked first" in
  docs/delivery.md): under each, the services by name, true for one that is asked, and `order`, their names
  in the order they are asked. Geocodio and Google are asked wherever the hub has their key, as before a
  location could say; Mapbox and Azure Maps are off until a manager turns one on.
- `address_list`: whether the list of addresses under a box that is being typed in (`pos.addresses`, "A list
  of addresses while typing" in docs/delivery.md) asks a map service as well: `google`, `mapbox` and `azure`,
  each off until a manager turns it on. They are asked in that order, each after the first only when the
  one before it gives no answer. The restaurant's own earlier deliveries are listed either way.
  `near_miles` is how far around the restaurant a service's addresses come first (4 unless set).
- `cent_rounding`: how an amount that falls between two cents is rounded on a check (`pos/money.py`,
  docs/rounding.md): `rule`, one of seven (`half_up`, `half_down`, `half_away_from_zero`, `half_toward_zero`,
  `half_even`, `ceiling`, `floor`), which starts as the one every check went by before there was a choice
  (`half_away_from_zero`). An order keeps the rule it began under (`pos/orders/cent_rule.py`), so changing
  this moves no check that is already open and no day that is already closed.
- `kitchen_screens`: the colours of a ticket on a station's screen (`pos/printing/screen.py`): the minutes it
  has been in the kitchen when it turns amber (`warn`) and red (`late`); 0 for never. And `marks_ready`:
  whether the kitchen's last mark on a to-go order marks it Ready, as a tap on Ready does
  (`pos/printing/finished.py`); off until a manager turns it on.
- `guest_display`: what the screens turned to the guests show besides the order (`pos/guest_display.py`):
  `tips`, whether they suggest a tip under the total (off until a manager turns it on), `tip_percents`, the
  one to three percentages suggested, and `tip_base`, what they are percentages of: `before_tax`, the food
  and drink less discounts, or `after_tax`, the check's total.
- `kitchen_notes`: the one-tap notes to the kitchen (`notes`, a list of short words in the order the buttons
  show): what a server would otherwise type on a dish again and again, such as "Rush" or "Split for 2". A
  tap puts the words in the dish's note, so an order carries the words themselves and a note can be reworded
  or dropped later. An empty list offers none.
- `waste`: why food is written into the waste log (`reasons`, a list of short words in the order the buttons
  show, at least one): dropped, burnt, made wrong. An entry of the log carries the words themselves
  (`pos.waste`), so a reason can be reworded or dropped later.
- `powers`: who may do what (`pos/identity/powers.py`): `roles`, for each power (approve a void, read the
  sales, change the menu) the roles it is handed to besides the managers and the owners, who hold every
  power always. To start it says what the hub did before the table could be changed.
- `contests`: the contests a manager set up for the staff (`pos/orders/contest.py`, which also checks them):
  `contests`, each with its name, what it counts (sales, a dish or a category), its first and last day, the
  roles that take part and who sees the numbers. None to start. Only what a contest is lives here: who is
  ahead is added up from the sales each time it is asked.
- `food_cost`: the food cost the location aims for (docs/food-cost-aim.md): `aim_percent`, the hundredths
  of its price a dish may cost to make, a whole number from 1 to 99, or null, to start: no aim, and nothing
  is held against one. With one, the menu editor's page of every cost and Dishes sold mark what is over it
  and say the price that would meet it (`pos.orders.sales.over_aim`, `aim_price`). It changes no price, no
  sale and no other figure. `categories`: the categories that aim for a food cost of their own, each by its
  code with its whole percent (the bar and the sushi do not cost what the kitchen does); none to start. A
  category that is not in it goes by the nearest category above it that is, else by `aim_percent`, and is
  held against nothing where that is none. `dishes`: the dishes that aim for a food cost of their own, each
  by its code with its whole percent (one kept cheap on purpose, one that must earn more); none to start. A
  dish that is in it is held to that, and its sizes with it, whatever its category goes by.

Stored like staff preferences: in memory on a laptop, in PostgreSQL on every hub and in the cloud.
"""

from __future__ import annotations

import copy
import os
import threading
import time
from collections.abc import Callable, Mapping
from typing import Any

from psycopg import errors
from psycopg.types.json import Jsonb

from . import db
from .floor.plan import DEFAULT_TABLE_TIMERS
from .guest_display import DEFAULT_GUEST_DISPLAY
from .identity.powers import STANDARD as STANDARD_POWERS
from .identity.screens import DEFAULT_SCREENS
from .identity.sign_in import DEFAULT_PIN_ENTRY, DEFAULT_PRESENCE
from .maps import DEFAULT_ADDRESS_LIST, DEFAULT_DRIVE_LOOKUPS, DEFAULT_LIVE_DRIVE
from .money import DEFAULT_CENT_ROUNDING
from .orders.bag import DEFAULT_BAG
from .orders.coursed import DEFAULT_COURSING
from .orders.delivery_fee import DEFAULT_DELIVERY_FEE
from .orders.food_cost import DEFAULT_FOOD_COST
from .orders.kitchen_notes import DEFAULT_KITCHEN_NOTES
from .orders.quotes import DEFAULT_QUOTES, DEFAULT_RUSH
from .orders.seated import DEFAULT_SEATS
from .orders.voids import DEFAULT_VOIDS
from .phones.deskphones import DEFAULT_DESK_PHONES
from .printing.bill import DEFAULT_BILL
from .printing.layouts import default_print_layouts
from .printing.printers import DEFAULT_PRINTERS, DEFAULT_TICKET_SKIPS, DEFAULT_TICKETS
from .printing.screen import DEFAULT_KITCHEN_SCREENS
from .restaurant import DEFAULT_RESTAURANT
from .shipday.setting import DEFAULT_SHIPDAY
from .sync.pgstore import ReadOnlyError
from .text_links import DEFAULT_TEXT_PREVIEWS
from .timeclock import DEFAULT_TIME_CLOCK
from .waste import DEFAULT_WASTE

DEFAULTS: dict[str, dict[str, Any]] = {
    "quotes": DEFAULT_QUOTES,
    "rush": DEFAULT_RUSH,
    # Who the hosts put in tonight's turn for a table, or took out of it (pos/floor/turn.py): the words of
    # one day of service, by staff id. No screen sets it as a setting: `POST /floor/turn` adds a word.
    "turn": {"day": "", "said": {}},
    # When somebody last looked at the online orders that need looking at, and who (docs/online-orders.md,
    # "On the screens"): what came up after that is new, on every screen.
    "online_seen": {"at_ms": 0, "by": ""},
    # Since when the hub is asking GloriaFood, written down before it asks and set back to null once what
    # GloriaFood answered is written down (docs/online-orders.md, "When something is off"): a hub that
    # starts and finds a time here was cut off in between, and says so. No screen and no call sets it.
    "online_asking": {"since_ms": None},
    # The restaurant's accounts with GloriaFood beyond the first, with the name each was given and which
    # one is for testing (`pos.online.accounts`). No key is here: those are sealed in `pos.keys`.
    "online_accounts": {"accounts": []},
    # The name on the internet GloriaFood sends its pushes to (docs/online-orders.md, "Push"), as a manager
    # typed it for trying the way in. No secret, and no screen but a manager's is told it (`GET /hub/keys`).
    "online_push_address": {"address": ""},
    "coursing": DEFAULT_COURSING,
    "seats": DEFAULT_SEATS,
    "pin_entry": DEFAULT_PIN_ENTRY,
    "text_previews": DEFAULT_TEXT_PREVIEWS,
    "shipday": DEFAULT_SHIPDAY,
    "desk_phones": DEFAULT_DESK_PHONES,
    "faces": {"enabled": False},
    "presence": DEFAULT_PRESENCE,
    "printers": DEFAULT_PRINTERS,
    "table_timers": DEFAULT_TABLE_TIMERS,
    "floor_plan": {"plan": None, "by": "", "saved_ms": 0},
    "voids": DEFAULT_VOIDS,
    "tickets": DEFAULT_TICKETS,
    "ticket_skips": DEFAULT_TICKET_SKIPS,
    "bill": DEFAULT_BILL,
    "restaurant": DEFAULT_RESTAURANT,
    "print_layouts": default_print_layouts(),
    "time_clock": DEFAULT_TIME_CLOCK,
    "screens": DEFAULT_SCREENS,
    "bag": DEFAULT_BAG,
    "delivery_fee": DEFAULT_DELIVERY_FEE,
    "live_drive": DEFAULT_LIVE_DRIVE,
    "drive_lookups": DEFAULT_DRIVE_LOOKUPS,
    "address_list": DEFAULT_ADDRESS_LIST,
    # Off: no version of the rules, so nobody earns a point until the owner sets how many a dollar earns
    # (pos.orders.points, which also checks what the app may set).
    "points": {"rules": [], "days": 365},
    "kitchen_notes": DEFAULT_KITCHEN_NOTES,
    "cent_rounding": DEFAULT_CENT_ROUNDING,
    "waste": DEFAULT_WASTE,
    "kitchen_screens": DEFAULT_KITCHEN_SCREENS,
    "guest_display": DEFAULT_GUEST_DISPLAY,
    # Who may do what, as the hub did before the table could be changed: only a manager or an owner approves
    # a void or a discount and opens the back office; servers and bartenders take tables, hosts give them out.
    "powers": {"roles": STANDARD_POWERS},
    # None until a manager sets one up.
    "contests": {"contests": []},
    "food_cost": DEFAULT_FOOD_COST,
}






































































































def _merged(key: str, stored: Mapping[str, Any] | None) -> dict[str, Any]:
    """What is stored over the defaults, one level deep (a channel left out keeps its default minutes)."""
    out = copy.deepcopy(DEFAULTS.get(key, {}))
    for name, value in (stored or {}).items():
        if isinstance(value, Mapping) and isinstance(out.get(name), dict):
            out[name] = {**out[name], **value}
        else:
            out[name] = copy.deepcopy(value)
    return out


class SettingStore:
    """In memory: tests and a laptop. Every hub and the cloud use `PgSettingStore`."""

    def __init__(self) -> None:
        self._data: dict[str, dict[str, Any]] = {}

    def get(self, key: str) -> dict[str, Any]:
        return _merged(key, self._data.get(key))

    def put(self, key: str, data: Mapping[str, Any]) -> dict[str, Any]:
        """Stores the whole set for `key` (checked by the caller); returns it with defaults filled in."""
        self._data[key] = dict(data)
        return self.get(key)


FRESH_SECONDS = 2.0
"""How long a setting read from the database is taken as read. The screens ask for the same few settings
many times a second (the floor map alone asked for `ticket_skips` once for every dish the kitchen had marked),
and each asking was a call to the database. What a manager saves on this hub is in force here at once; what
was saved through the location's other hub, or with `hubctl`, is in force here within this long."""


class PgSettingStore(SettingStore):
    """In PostgreSQL, one row for each setting. What was read is remembered for `FRESH_SECONDS`, each setting
    by itself; a save here is remembered as it is written. Whoever asks is handed their own copy, to change
    as they like."""

    def __init__(
        self, dsn: str, *, clock: Callable[[], float] = time.monotonic, fresh_for: float = FRESH_SECONDS
    ) -> None:
        super().__init__()
        self._pool = db.pool(dsn)
        self._clock = clock
        self._fresh_for = fresh_for
        self._lock = threading.Lock()
        self._read: dict[str, tuple[float, Any]] = {}  # setting -> when it was read, and the row (None: no row)
        # setting -> how many times it was saved here: a read that set out before a save and comes back
        # after it brings the old row, which is not to be remembered over the new one
        self._saves: dict[str, int] = {}
        self._saving = threading.Lock()  # one save at a time, so the last one written is the one remembered

    def close(self) -> None:
        self._pool.close()

    def forget(self) -> None:
        """Whoever asks next reads the database, whatever was read a moment ago."""
        with self._lock:
            self._read.clear()

    def get(self, key: str) -> dict[str, Any]:
        now = self._clock()
        with self._lock:
            kept = self._read.get(key)
            saves = self._saves.get(key, 0)
        if kept is not None and 0 <= now - kept[0] < self._fresh_for:
            return _merged(key, copy.deepcopy(kept[1]))
        with self._pool.connection() as conn:
            row = conn.execute("SELECT data FROM setting WHERE key = %s", (key,)).fetchone()
        stored = row[0] if row else None
        with self._lock:
            if self._saves.get(key, 0) == saves:
                self._read[key] = (now, copy.deepcopy(stored))
        return _merged(key, stored)

    def put(self, key: str, data: Mapping[str, Any]) -> dict[str, Any]:
        with self._saving:
            try:
                with self._pool.connection() as conn:
                    row = conn.execute(
                        """
                        INSERT INTO setting (key, data) VALUES (%s, %s)
                        ON CONFLICT (key) DO UPDATE SET data = EXCLUDED.data, updated_at = now()
                        RETURNING data
                        """,
                        (key, Jsonb(dict(data))),
                    ).fetchone()
            except errors.ReadOnlySqlTransaction as err:
                raise ReadOnlyError("this database is a standby") from err
            stored = row[0] if row else None
            with self._lock:  # written and committed: in force on this hub from here on
                self._saves[key] = self._saves.get(key, 0) + 1
                self._read[key] = (self._clock(), copy.deepcopy(stored))
        return _merged(key, stored)


def default_settings() -> SettingStore:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise."""
    dsn = os.environ.get("DATABASE_URL")
    return PgSettingStore(dsn) if dsn else SettingStore()
