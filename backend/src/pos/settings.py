"""Per-location settings a manager changes from the app and every terminal reads. Phase 1 holds these sets:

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
- `kitchen_screens`: the colours of a ticket on a station's screen (`pos/printing/screen.py`): the minutes it
  has been in the kitchen when it turns amber (`warn`) and red (`late`); 0 for never.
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
import itertools
import os
import re
import threading
import time
from collections.abc import Callable, Mapping
from decimal import Decimal, InvalidOperation
from typing import Any

from psycopg import errors
from psycopg.types.json import Jsonb

from . import db, restaurant
from .floor.plan import STAGES
from .identity.powers import STANDARD as STANDARD_POWERS
from .orders import delivery_fee as fees
from .printing.layouts import default_print_layouts
from .printing.ticket import AUTO, DIALECTS, EACH, ONE
from .sync.pgstore import ReadOnlyError

CHANNELS = ("counter", "phone", "online", "delivery", "catering")
STANDARD_COURSES = [
    {"id": "drinks", "name": "Drinks"},
    {"id": "1", "name": "Appetizers"},
    {"id": "2", "name": "Entrees"},
    {"id": "3", "name": "Dessert"},
]
STANDARD_VOID_REASONS = [
    {"id": "guest-changed-mind", "name": "Guest changed mind"},
    {"id": "rung-in-wrong", "name": "Rung in wrong"},
    {"id": "kitchen-error", "name": "Kitchen error"},
    {"id": "out-of-stock", "name": "Out of stock"},
]
STANDARD_BAG_CHOICES = [
    {"id": "chopsticks", "name": "Chopsticks"},
    {"id": "forks", "name": "Forks"},
    {"id": "napkins", "name": "Napkins"},
]
BAG_QUESTION = "What goes in the bag?"
STANDARD_KITCHEN_NOTES = ["Rush", "Split for 2", "Well done", "Less oil", "Less salt", "See server"]
STANDARD_WASTE_REASONS = ["Dropped", "Burnt", "Made wrong", "Expired", "Spoiled", "Staff meal"]
DEFAULTS: dict[str, dict[str, Any]] = {
    "quotes": {
        # For catering the minutes are how long before its time the kitchen gets the ticket: an order for an
        # event always names its time.
        "minutes": {"counter": 15, "phone": 20, "online": 25, "delivery": 45, "catering": 60},
        "pay_at_pickup": ["phone"],
        "big_orders": {"dishes": 0, "minutes": 0},
        "presets": [15, 30, 60],
    },
    "rush": {"minutes": 0, "until": 0, "by": ""},
    # Who the hosts put in tonight's turn for a table, or took out of it (pos/floor/turn.py): the words of
    # one day of service, by staff id. No screen sets it as a setting: `POST /floor/turn` adds a word.
    "turn": {"day": "", "said": {}},
    # When somebody last looked at the online orders that need looking at, and who (docs/online-orders.md,
    # "On the screens"): what came up after that is new, on every screen.
    "online_seen": {"at_ms": 0, "by": ""},
    # The restaurant's accounts with GloriaFood beyond the first, with the name each was given and which
    # one is for testing (`pos.online.accounts`). No key is here: those are sealed in `pos.keys`.
    "online_accounts": {"accounts": []},
    # The name on the internet GloriaFood sends its pushes to (docs/online-orders.md, "Push"), as a manager
    # typed it for trying the way in. No secret, and no screen but a manager's is told it (`GET /hub/keys`).
    "online_push_address": {"address": ""},
    "coursing": {"enabled": True, "default": "1", "courses": STANDARD_COURSES},
    # On, as before a location could say: turning seats off is for a house that rings dishes for the table.
    "seats": {"enabled": True},
    # On, as the sign-in pad always sent a PIN on its fourth digit: off is for a house that wants an OK first.
    "pin_entry": {"auto_confirm": True},
    # Both on: a link in a text shows what it leads to, and a place gets its small map. The hub looks, on the
    # public internet only, and only when somebody opens the conversation (pos.text_links).
    "text_previews": {"links": True, "maps": True},
    # Both on: the restaurant chose that Shipday moves the check, and that a check marked Ready tells
    # Shipday its delivery is ready for pickup (2026-11-28). Nothing happens without a key.
    # The pickup name and address are what Shipday is told of the restaurant with a delivery the POS sends
    # it; empty to start, when the hub's own name and the delivery fee's address stand in (pos.api.shipday).
    "shipday": {"moves_checks": True, "tells_ready": True, "pickup_name": "", "pickup_address": ""},
    "desk_phones": {"links": []},
    "faces": {"enabled": False},
    "presence": {"switch": True, "away_seconds": 60},
    "printers": {"printers": [], "takeout_station": "takeout", "bag_stations": []},
    # Minutes. Seated with no order, or dishes not sent: five to notice, ten is a guest left waiting. A held
    # course: the one before it has had a quarter of an hour. Everything sent: a nudge to look in on the
    # table, never overdue, since the hub does not hear when food reaches it.
    "table_timers": {
        "enabled": True,
        "stages": {
            "sat": {"warn": 5, "late": 10},
            "unsent": {"warn": 5, "late": 10},
            "held": {"warn": 15, "late": 25},
            "fired": {"warn": 25, "late": 0},
        },
    },
    "floor_plan": {"plan": None, "by": "", "saved_ms": 0},
    "voids": {"approval": "manager", "reasons": STANDARD_VOID_REASONS},
    "tickets": {"numbered": True, "also_at": True, "paid": True, "moved": True, "pack": True},
    "ticket_skips": {"screens": []},
    "bill": {"printer": None, "header": [], "footer": ["Thank you!"]},
    # Nothing until a manager types it: what the restaurant is called and where it is are the owner's to say.
    # Not saved yet: the lines typed at the top of the bill stand in (`pos.restaurant.carried_over`).
    "restaurant": {
        "name": "",
        "address": [],
        "phone": "",
        "fax": "",
        "email": "",
        "website": "",
        "hours": [],
        "saved": False,
    },
    "print_layouts": default_print_layouts(),
    # Off until a manager turns it on: a clock changes what every person does when they come in. A break
    # is the meal break, off the clock, unless the location pays for breaks. The pay week starts on Monday.
    "time_clock": {"enabled": False, "breaks_paid": False, "week_starts": "mon"},
    # Off until every screen is enrolled: a hub that turns it on turns away every screen without a key of its
    # own (pos.identity.screens, docs/screens.md). A revoked key is turned away either way.
    "screens": {"enrolled_only": False, "encrypted_only": False},
    # On to start, with what the old POS rang as free dishes: the owner asked for the question.
    "bag": {"enabled": True, "question": BAG_QUESTION, "choices": STANDARD_BAG_CHOICES},
    # Off, with no prices: a fee is the owner's to set, and nothing is added to a check until it is.
    "delivery_fee": {"enabled": False, "by": "miles", "bands": [], "taxed": False, "origin": "", "custom": True},
    # Off: asking a map service about every delivery costs money, and how long the kitchen needs is the
    # owner's to say.
    "live_drive": {"enabled": False, "before": 25},
    # Who is asked how far a delivery goes, and the drive right now, in the order they are asked. Geocodio
    # and Google as before a location could say. Mapbox and Azure Maps off: turning one on sends a
    # delivery's address to it, and that is the owner's to decide.
    "drive_lookups": {
        "distance": {
            "order": ["geocodio", "google", "mapbox", "azure"],
            "geocodio": True,
            "google": True,
            "mapbox": False,
            "azure": False,
        },
        "traffic": {"order": ["google", "mapbox", "azure"], "google": True, "mapbox": False, "azure": False},
    },
    # Off: it sends what is typed in an address box to Google, and that is the owner's to decide.
    # Four miles: as far as the restaurant this was built for usually delivers (the owner, 2026-11-25).
    "address_list": {
        "google": False,
        "mapbox": False,
        "azure": False,
        "near_miles": 4.0,
        "order": ["google", "mapbox", "azure"],
    },
    # Off: no version of the rules, so nobody earns a point until the owner sets how many a dollar earns
    # (pos.orders.points, which also checks what the app may set).
    "points": {"rules": [], "days": 365},
    # A short list to start with; the location makes it its own.
    "kitchen_notes": {"notes": STANDARD_KITCHEN_NOTES},
    # Why food went into the waste log. A dish given to a guest is not here: that is a comp, on the check.
    "waste": {"reasons": STANDARD_WASTE_REASONS},
    # Minutes a ticket has been in the kitchen before a station's screen turns it amber, and then red.
    "kitchen_screens": {"warn": 10, "late": 20},
    # what a guest display shows besides the order: tip suggestions, off until a manager turns them on; a
    # display with rules of its own (`devices`, by its name) follows those instead
    "guest_display": {
        "tips": False,
        "tip_percents": [18, 20, 25],
        "tip_base": "before_tax",
        "tip_tap": False,
        "no_tip": False,
        "small_under": "10.00",
        "small_amounts": ["1.00", "2.00", "3.00"],
        "devices": {},
    },
    # Who may do what, as the hub did before the table could be changed: only a manager or an owner approves
    # a void or a discount and opens the back office; servers and bartenders take tables, hosts give them out.
    "powers": {"roles": STANDARD_POWERS},
    # None until a manager sets one up.
    "contests": {"contests": []},
    # None until a manager types one: what a dish may cost is the owner's to say, and nothing is marked before.
    # No category has one of its own until a manager types it: each goes by the location's.
    "food_cost": {"aim_percent": None, "categories": {}, "dishes": {}},
}
WEEK_STARTS = ("mon", "sun")
ORIGIN_MAX = 200
SHIPDAY_NAME_MAX = 80
"""The restaurant's own address for the delivery fee: as long as an order's address may be."""
RUSH_MAX = 120
"""The most minutes a rush can add to a quote: past two hours the kitchen is closed, not busy."""
BIG_ORDER_DISHES_MAX = 500
BIG_ORDER_MINUTES_MAX = 240
PRESETS_MAX = 4
"""The most time buttons a to-go order offers between ASAP and Later: a phone's row holds no more."""
PRESET_MINUTES_MAX = 24 * 60
AWAY_MAX = 3600
TIMER_MAX = 24 * 60
"""The longest a table timer can be set to, in minutes."""
STATION = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
"""A kitchen station's code as the menu names it (`wok1`, `takeout`)."""
PRINTER_ID = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
ADDRESS = re.compile(r"^(?P<host>[A-Za-z0-9.-]{1,253})(?::(?P<port>\d{1,5}))?$")
"""A printer's address: a host name or IP, with a port when it is not 9100."""
EXTENSION = re.compile(r"^[A-Za-z0-9_.-]{1,32}$")
"""A PBX extension (the endpoint's name): digits as a rule, never spaces or slashes."""
DEVICE = re.compile(r"^[A-Za-z0-9]{1,40}$")
"""A device name as the app keeps it: letters and digits only."""
COURSE_ID = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
"""A course's id: short, no spaces, never `*` (which a `fire` uses for every course)."""
COURSE_NAME_MAX = 40
VOID_APPROVALS = ("manager", "none")
"""Who stands behind a void of a sent dish: a manager's PIN on the spot, or nobody beyond the reason."""
VOID_REASON_ID = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
VOID_REASON_NAME_MAX = 40
VOID_REASONS_MAX = 12
"""A screenful of buttons on a phone: the person voiding picks one at a glance."""
VOID_WORDS = frozenset({"void", "fewer", "changed"})
BAG_CHOICE_ID = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
BAG_CHOICE_NAME_MAX = 24
"""A button on a phone, and a line of the bag's ticket in big letters."""
BAG_CHOICES_MAX = 8
"""One screenful of buttons: the question is asked on every to-go order."""
BAG_QUESTION_MAX = 60
KITCHEN_NOTE_MAX = 24
"""A chip on a phone, and words a cook reads at a glance under the dish."""
KITCHEN_NOTES_MAX = 12
"""Two or three rows of chips on a phone: more than that and typing the note is as quick."""
WASTE_REASON_MAX = 24
"""A button on a phone."""
WASTE_REASONS_MAX = 12
"""One screenful of buttons: whoever logs the waste picks one at a glance."""
BILL_LINES_MAX = 8
"""The most lines the top or the foot of a bill may have: a name, an address, a phone, hours, a thank-you."""
BILL_LINE_MAX = 64
"""The longest such line; one longer than the paper is wide goes on over the next."""
RESTAURANT_LINES_MAX = BILL_LINES_MAX
"""The most lines the restaurant's address or its hours take: as many as the top of the bill held before
they had boxes of their own, so what was typed there can be kept as it is."""
RESTAURANT_LINE_MAX = BILL_LINE_MAX
"""The longest line of any of the restaurant's details, as a line at the top of the bill was."""
RESTAURANT_WORDS = {
    "name": "name",
    "address": "address",
    "phone": "phone number",
    "fax": "fax number",
    "email": "email address",
    "website": "website",
    "hours": "hours",
}
"""Each of the restaurant's details as a refusal names it."""
"""What a `void_line` said in place of a reason before reasons were asked, and what the void half of an edit
still says (`changed`): never a reason's id, so the reports can tell them apart."""


def clean_quotes(data: Mapping[str, Any]) -> dict[str, Any]:
    """The quote settings as the app may set them, checked. Raises ValueError on a bad value."""
    minutes = data.get("minutes") or {}
    if not isinstance(minutes, Mapping):
        raise ValueError("minutes must map a channel to minutes")
    out: dict[str, Any] = {"minutes": {}, "pay_at_pickup": []}
    for channel, value in minutes.items():
        if channel not in CHANNELS:
            raise ValueError(f"unknown channel {channel!r}; one of {', '.join(CHANNELS)}")
        try:
            number = int(value)
        except (TypeError, ValueError) as err:
            raise ValueError(f"minutes for {channel} must be a whole number") from err
        if not 0 <= number <= 24 * 60:
            raise ValueError(f"minutes for {channel} must be between 0 and a day")
        out["minutes"][channel] = number
    pay = data.get("pay_at_pickup", [])
    if not isinstance(pay, list | tuple):
        raise ValueError("pay_at_pickup must list channels")
    for channel in pay:
        if channel not in CHANNELS:
            raise ValueError(f"unknown channel {channel!r} in pay_at_pickup")
    out["pay_at_pickup"] = sorted(set(pay))
    big = data.get("big_orders") or {}
    if not isinstance(big, Mapping):
        raise ValueError("big_orders is how many dishes make a big order and the minutes it adds")
    out["big_orders"] = {
        "dishes": _whole(big.get("dishes", 0), "the dishes that make a big order", BIG_ORDER_DISHES_MAX),
        "minutes": _whole(big.get("minutes", 0), "the minutes a big order adds", BIG_ORDER_MINUTES_MAX),
    }
    out["presets"] = clean_presets(data.get("presets", DEFAULTS["quotes"]["presets"]))
    return out


def clean_presets(presets: Any) -> list[int]:
    """The time buttons of a to-go order, checked: whole minutes from now, each once, the soonest first.
    Raises ValueError on a bad value."""
    if not isinstance(presets, list | tuple):
        raise ValueError("presets must list minutes")
    out: set[int] = set()
    for value in presets:
        minutes = _whole(value, "the minutes of a time button", PRESET_MINUTES_MAX)
        if minutes == 0:
            raise ValueError("a time button is 1 minute to a day from now")
        out.add(minutes)
    if len(out) > PRESETS_MAX:
        raise ValueError(f"at most {PRESETS_MAX} time buttons")
    return sorted(out)


def clean_rush(data: Mapping[str, Any]) -> dict[str, Any]:
    """The rush as a manager may set it: `minutes` added to every new quote, 0 to take it off. Raises
    ValueError on a bad value. When it ends and who set it are the hub's to say."""
    return {"minutes": _whole(data.get("minutes", 0), "the rush minutes", RUSH_MAX)}


def rush_now(stored: Mapping[str, Any], now_ms: int) -> dict[str, Any] | None:
    """The rush that is running at `now_ms`, as the terminals read it, or None: none was set, it was taken
    off, or the night it was set for is over."""
    minutes, until = stored.get("minutes"), stored.get("until")
    if not isinstance(minutes, int) or not isinstance(until, int) or minutes <= 0 or until <= now_ms:
        return None
    return {"minutes": minutes, "until": until, "by": str(stored.get("by") or "")}


def _whole(value: Any, what: str, most: int) -> int:
    if isinstance(value, bool) or not isinstance(value, int | float) or value != int(value):
        raise ValueError(f"{what} must be a whole number")
    if not 0 <= value <= most:
        raise ValueError(f"{what} is 0 (none) to {most}")
    return int(value)


def clean_coursing(data: Mapping[str, Any]) -> dict[str, Any]:
    """The coursing settings as the app may set them, checked: `enabled`, `courses` as a list of `{id, name}`
    in kitchen order, and `default`, the course a new dish goes to (the first course when not named). A
    course without an id is new on the screen and gets one from its name, unique among the rest; ids never
    change after that, since order lines carry them. Raises ValueError on a bad value."""
    enabled = data.get("enabled", True)
    if not isinstance(enabled, bool):
        raise ValueError("enabled must be true or false")
    raw = data.get("courses") or []
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("courses must be a list of {id, name}")
    names: set[str] = set()
    taken: set[str] = set()
    for entry in raw:
        name = str(entry.get("name") or "").strip()
        if not name:
            raise ValueError("every course needs a name")
        if len(name) > COURSE_NAME_MAX:
            raise ValueError(f"a course name is at most {COURSE_NAME_MAX} characters")
        if name.casefold() in names:
            raise ValueError(f"the course {name!r} is listed twice")
        names.add(name.casefold())
        ident = entry.get("id")
        if ident not in (None, ""):
            if not isinstance(ident, str) or not COURSE_ID.match(ident):
                raise ValueError(f"a course id is letters, digits, - or _, not {ident!r}")
            if ident in taken:
                raise ValueError(f"the course id {ident!r} is listed twice")
            taken.add(ident)
    courses: list[dict[str, str]] = []
    for entry in raw:
        ident = entry.get("id")
        if ident in (None, ""):
            ident = _new_course_id(str(entry["name"]), taken)
            taken.add(ident)
        courses.append({"id": str(ident), "name": str(entry["name"]).strip()})
    if enabled and not courses:
        raise ValueError("coursing needs at least one course, or turn it off")
    default = data.get("default")
    if default in (None, ""):
        default = courses[0]["id"] if courses else None
    elif not any(c["id"] == default for c in courses):
        raise ValueError(f"the default course {default!r} is not on the list")
    return {"enabled": enabled, "default": default, "courses": courses}


def clean_shipday(data: Mapping[str, Any], was: Mapping[str, Any] | None = None) -> dict[str, Any]:
    """The Shipday setting as the app may set it, checked: `moves_checks`, whether a delivery picked up or
    delivered in Shipday takes its check Out or Delivered on the POS; `tells_ready`, whether a delivery's
    check marked Ready on the POS tells Shipday it is ready for pickup; and `pickup_name` and
    `pickup_address`, what Shipday is told of the restaurant with a delivery the POS sends it. One that
    `data` does not name (or names as None) stays as it stands (`was`): an app from before a part was added
    sends the ones it knows. Raises ValueError on a bad value."""
    stands = {**DEFAULTS["shipday"], **(was or {})}
    cleaned: dict[str, Any] = {}
    for name in ("moves_checks", "tells_ready"):
        value = data.get(name)
        if value is None:
            value = stands[name]
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        cleaned[name] = value
    # what Shipday is told of the restaurant with a delivery the POS sends it: one line each, empty for
    # "as the hub knows it"
    for name, most in (("pickup_name", SHIPDAY_NAME_MAX), ("pickup_address", ORIGIN_MAX)):
        value = data.get(name)
        if value is None:
            value = stands[name]
        if not isinstance(value, str):
            raise ValueError(f"{name} must be text")
        value = " ".join(value.split())
        if len(value) > most:
            raise ValueError(f"{name} is longer than {most} letters")
        cleaned[name] = value
    return cleaned


def clean_seats(data: Mapping[str, Any]) -> dict[str, Any]:
    """The seats setting as the app may set it, checked: `enabled`, whether a table's dishes are rung in on
    seats. Raises ValueError on a bad value."""
    enabled = data.get("enabled", DEFAULTS["seats"]["enabled"])
    if not isinstance(enabled, bool):
        raise ValueError("enabled must be true or false")
    return {"enabled": enabled}


def clean_text_previews(data: Mapping[str, Any]) -> dict[str, Any]:
    """Whether the hub looks at the links in a text (`links`) and draws a place's small map (`maps`), as
    the app may set them, checked. Raises ValueError on a bad value."""
    out: dict[str, Any] = {}
    for key in ("links", "maps"):
        value = data.get(key, DEFAULTS["text_previews"][key])
        if not isinstance(value, bool):
            raise ValueError(f"{key} must be true or false")
        out[key] = value
    return out


def clean_pin_entry(data: Mapping[str, Any]) -> dict[str, Any]:
    """How a PIN is taken, as the app may set it, checked: `auto_confirm`, whether a screen sends a PIN on
    its last digit. Raises ValueError on a bad value."""
    auto_confirm = data.get("auto_confirm", DEFAULTS["pin_entry"]["auto_confirm"])
    if not isinstance(auto_confirm, bool):
        raise ValueError("auto_confirm must be true or false")
    return {"auto_confirm": auto_confirm}


def clean_voids(data: Mapping[str, Any]) -> dict[str, Any]:
    """The void rules as the app may set them, checked: `approval` (`manager` or `none`) and `reasons`, a list
    of `{id, name}` in the order the screen shows them, at least one. A reason without an id is new on the
    screen and gets one from its name; ids never change after that, since voids in the order log carry
    them. Raises ValueError on a bad value."""
    approval = data.get("approval", "manager")
    if approval not in VOID_APPROVALS:
        raise ValueError("approval must be manager or none")
    raw = data.get("reasons") or []
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("reasons must be a list of {id, name}")
    if not raw:
        raise ValueError("voids need at least one reason to pick from")
    if len(raw) > VOID_REASONS_MAX:
        raise ValueError(f"at most {VOID_REASONS_MAX} reasons, so they fit one screen")
    names: set[str] = set()
    taken: set[str] = set(VOID_WORDS)
    for entry in raw:
        name = str(entry.get("name") or "").strip()
        if not name:
            raise ValueError("every reason needs a name")
        if len(name) > VOID_REASON_NAME_MAX:
            raise ValueError(f"a reason is at most {VOID_REASON_NAME_MAX} characters")
        if name.casefold() in names:
            raise ValueError(f"the reason {name!r} is listed twice")
        names.add(name.casefold())
        ident = entry.get("id")
        if ident not in (None, ""):
            if not isinstance(ident, str) or not VOID_REASON_ID.match(ident):
                raise ValueError(f"a reason id is letters, digits, - or _, not {ident!r}")
            if ident in VOID_WORDS:
                raise ValueError(f"the reason id {ident!r} is taken")
            if ident in taken:
                raise ValueError(f"the reason id {ident!r} is listed twice")
            taken.add(ident)
    reasons: list[dict[str, str]] = []
    for entry in raw:
        ident = entry.get("id")
        if ident in (None, ""):
            ident = _new_id(str(entry["name"]), taken, "reason")
            taken.add(ident)
        reasons.append({"id": str(ident), "name": str(entry["name"]).strip()})
    return {"approval": approval, "reasons": reasons}


def clean_desk_phones(data: Mapping[str, Any]) -> dict[str, Any]:
    """The desk phone links as the app may set them, checked: `links`, a list of `{extension, device}`, each
    extension once (a phone rings one screen; a screen may have several phones). Raises ValueError on a bad
    value."""
    raw = data.get("links") or []
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("links must be a list of {extension, device}")
    links: list[dict[str, str]] = []
    seen: set[str] = set()
    for entry in raw:
        extension = str(entry.get("extension") or "").strip()
        device = str(entry.get("device") or "").strip()
        if not extension:
            raise ValueError("every link needs the phone's extension")
        if not EXTENSION.match(extension):
            raise ValueError(f"an extension is digits or letters, not {extension!r}")
        if not device:
            raise ValueError(f"the link for extension {extension} needs a device name")
        if not DEVICE.match(device):
            raise ValueError(f"a device name is letters and digits, as the app shows it, not {device!r}")
        if extension in seen:
            raise ValueError(f"extension {extension} is linked twice")
        seen.add(extension)
        links.append({"extension": extension, "device": device})
    return {"links": links}


def clean_tickets(data: Mapping[str, Any]) -> dict[str, Any]:
    """What the tickets of one send say about each other, as the app may set it: `numbered` and `also_at`; and
    `paid`, whether the takeout counter's copy of a to-go order says PAID or NOT PAID; and `moved`, whether a
    station gets a slip when food it is cooking changes table; and `pack`, whether a catering order's first
    tickets come with a pack sheet. Each true or false; one left out keeps its default. Raises ValueError on
    a bad value."""
    out = {}
    for name, default in DEFAULTS["tickets"].items():
        value = data.get(name, default)
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        out[name] = value
    return out


TICKET_SKIP_SCREENS_MAX = 200
"""More screens than a location has: the list is a manager's, typed by hand."""


def clean_ticket_skips(data: Mapping[str, Any]) -> dict[str, Any]:
    """The stations each screen prints no ticket at, as the app may set them, checked: `screens`, a list of
    `{device, stations}`, each screen once (whatever the case of its name), its stations by code, each once. A
    screen left with no station is dropped: it prints everywhere, like a screen that is not listed. Raises
    ValueError on a bad value."""
    raw = data.get("screens") or []
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("screens must be a list of {device, stations}")
    if len(raw) > TICKET_SKIP_SCREENS_MAX:
        raise ValueError(f"at most {TICKET_SKIP_SCREENS_MAX} screens")
    screens: list[dict[str, Any]] = []
    seen: set[str] = set()
    for entry in raw:
        device = str(entry.get("device") or "").strip()
        if not device:
            raise ValueError("every entry needs the screen's device name")
        if not DEVICE.match(device):
            raise ValueError(f"a device name is letters and digits, as the app shows it, not {device!r}")
        if device.casefold() in seen:
            raise ValueError(f"the screen {device} is listed twice")
        seen.add(device.casefold())
        listed = entry.get("stations") or []
        if not isinstance(listed, list | tuple):
            raise ValueError(f"the stations {device} does not print at are a list of station codes")
        stations = list(dict.fromkeys(str(code or "").strip() for code in listed))
        stations = [code for code in stations if code]
        for code in stations:
            if not STATION.match(code):
                raise ValueError(f"a station is a short code of letters, digits, - or _, not {code!r}")
        if stations:
            screens.append({"device": device, "stations": stations})
    return {"screens": screens}


def clean_time_clock(data: Mapping[str, Any]) -> dict[str, Any]:
    """The time clock's setting as the app may set it, checked: whether the location uses the clock
    (`enabled`), whether a break counts as time worked (`breaks_paid`) and the day the pay week starts on
    (`week_starts`: `mon` or `sun`). Raises ValueError on a bad value."""
    out: dict[str, Any] = {}
    for name in ("enabled", "breaks_paid"):
        value = data.get(name, DEFAULTS["time_clock"][name])
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        out[name] = value
    week = str(data.get("week_starts") or DEFAULTS["time_clock"]["week_starts"]).strip().lower()
    if week not in WEEK_STARTS:
        raise ValueError("week_starts must be mon or sun")
    out["week_starts"] = week
    return out


def clean_screens(data: Mapping[str, Any]) -> dict[str, Any]:
    """The screens' rules as the app may set them, checked: `enrolled_only`, whether a call from a screen
    without a key of its own is turned away (`pos.api.screens`), and `encrypted_only`, whether a screen's
    call in plain http is (docs/tls.md). Either left out is off. Raises ValueError on a bad value."""
    cleaned: dict[str, Any] = {}
    for name in ("enrolled_only", "encrypted_only"):
        value = data.get(name, DEFAULTS["screens"][name])
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        cleaned[name] = value
    return cleaned


def clean_bag(data: Mapping[str, Any]) -> dict[str, Any]:
    """The to-go question as the app may set it, checked: `enabled`, whether it is asked; `question`, its
    words (the standard ones when left empty); `choices`, a list of `{id, name}` in the order the buttons
    show. A choice without an id is new on the screen and gets one from its name; ids never change after
    that, since answers on orders carry them. Asked, it needs at least one choice. Raises ValueError on a bad
    value."""
    enabled = data.get("enabled", DEFAULTS["bag"]["enabled"])
    if not isinstance(enabled, bool):
        raise ValueError("enabled must be true or false")
    question = data.get("question")
    question = " ".join(question.split()) if isinstance(question, str) else ""
    if len(question) > BAG_QUESTION_MAX:
        raise ValueError(f"the question takes {BAG_QUESTION_MAX} letters")
    raw = data.get("choices")
    if raw is None:
        raw = DEFAULTS["bag"]["choices"]  # left out: the standard ones
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("choices must be a list of {id, name}")
    if enabled and not raw:
        raise ValueError("list at least one thing to offer, or turn the question off")
    if len(raw) > BAG_CHOICES_MAX:
        raise ValueError(f"at most {BAG_CHOICES_MAX} choices, so they fit one screen")
    names: set[str] = set()
    taken: set[str] = set()
    for entry in raw:
        name = " ".join(str(entry.get("name") or "").split())
        if not name:
            raise ValueError("every choice needs a name")
        if len(name) > BAG_CHOICE_NAME_MAX:
            raise ValueError(f"a choice is at most {BAG_CHOICE_NAME_MAX} characters")
        if name.casefold() in names:
            raise ValueError(f"the choice {name!r} is listed twice")
        names.add(name.casefold())
        ident = entry.get("id")
        if ident not in (None, ""):
            if not isinstance(ident, str) or not BAG_CHOICE_ID.match(ident):
                raise ValueError(f"a choice id is letters, digits, - or _, not {ident!r}")
            if ident in taken:
                raise ValueError(f"the choice id {ident!r} is listed twice")
            taken.add(ident)
    choices: list[dict[str, str]] = []
    for entry in raw:
        ident = entry.get("id")
        name = " ".join(str(entry["name"]).split())
        if ident in (None, ""):
            ident = _new_id(name, taken, "choice")
            taken.add(ident)
        choices.append({"id": str(ident), "name": name})
    return {"enabled": enabled, "question": question or BAG_QUESTION, "choices": choices}


LIVE_BEFORE_MAX = 240


def clean_live_drive(data: Mapping[str, Any]) -> dict[str, Any]:
    """Live traffic for deliveries as the app may set it, checked: `enabled`, and `before`, the whole minutes
    for the cooking and getting an order out of the door (0 to four hours). Raises ValueError on a bad
    value."""
    enabled = data.get("enabled", False)
    if not isinstance(enabled, bool):
        raise ValueError("enabled is true or false")
    return {
        "enabled": enabled,
        "before": _whole(data.get("before", 25), "the minutes before the drive", LIVE_BEFORE_MAX),
    }


NEAR_MILES_LEAST = 0.25
NEAR_MILES_MOST = 30.0
"""How near and how far "nearby" may be set for the list of addresses: Google takes no circle wider than
50 km."""


def clean_drive_lookups(data: Mapping[str, Any]) -> dict[str, Any]:
    """Who is asked how far a delivery goes (`distance`) and the drive right now (`traffic`), as the app may
    set it, checked: under each, every service of that kind by name, whether it is asked (as it is unless
    set, where it is left out), and `order`, their names in the order they are asked, each once (one that is
    left out comes after the ones named). A purpose that is left out is as it is unless set. Raises
    ValueError on a bad value."""
    out: dict[str, Any] = {}
    for purpose, unless_set in DEFAULTS["drive_lookups"].items():
        told = data.get(purpose)
        told = unless_set if told is None else told
        if not isinstance(told, Mapping):
            raise ValueError(f"{purpose} is its services and their order")
        names = list(unless_set["order"])
        cleaned: dict[str, Any] = {}
        for name in names:
            on = told.get(name, unless_set[name])
            if not isinstance(on, bool):
                raise ValueError(f"{name} is true or false")
            cleaned[name] = on
        order = told.get("order")
        order = names if order is None else order
        if not isinstance(order, list | tuple) or not all(isinstance(name, str) for name in order):
            raise ValueError("order is a list of the services' names")
        if any(name not in names for name in order):
            raise ValueError("order names a service there is none of")
        if len(set(order)) != len(order):
            raise ValueError("order names each service once")
        cleaned["order"] = [*order, *(name for name in names if name not in order)]
        out[purpose] = cleaned
    return out


def clean_address_list(data: Mapping[str, Any]) -> dict[str, Any]:
    """The list of addresses as the app may set it, checked: `google`, `mapbox` and `azure`, whether each map
    service is asked as well as the restaurant's own deliveries (false for one that is left out);
    `near_miles`, how far around the restaurant addresses come first, from a quarter of a mile to thirty, to
    a hundredth (four where it is left out); and `order`, the services' names in the order they are asked, each once
    (one that is left out comes after the ones named, and the usual order stands where it is left out
    altogether). Raises ValueError on a bad value."""
    out: dict[str, Any] = {}
    names = [name for name, unless_set in DEFAULTS["address_list"].items() if isinstance(unless_set, bool)]
    for name in names:
        on = data.get(name, False)
        if not isinstance(on, bool):
            raise ValueError(f"{name} is true or false")
        out[name] = on
    order = data.get("order")
    order = list(names) if order is None else order
    if not isinstance(order, list | tuple) or not all(isinstance(name, str) for name in order):
        raise ValueError("order is a list of the services' names")
    if any(name not in names for name in order):
        raise ValueError("order names a service there is none of")
    if len(set(order)) != len(order):
        raise ValueError("order names each service once")
    near = data.get("near_miles")
    near = DEFAULTS["address_list"]["near_miles"] if near is None else near
    if isinstance(near, bool) or not isinstance(near, int | float) or near != near:
        raise ValueError("near_miles is a number of miles")
    near = round(float(near), 2)  # a quarter of a mile is a distance a slider stops at
    if not NEAR_MILES_LEAST <= near <= NEAR_MILES_MOST:
        raise ValueError(f"nearby is from {NEAR_MILES_LEAST:g} to {NEAR_MILES_MOST:g} miles")
    out["near_miles"] = near
    out["order"] = [*order, *(name for name in names if name not in order)]
    return out


def clean_delivery_fee(data: Mapping[str, Any]) -> dict[str, Any]:
    """The delivery fee as the app may set it, checked: `enabled`, whether a fee is charged; `by`, miles or
    minutes; `bands`, a list of `{up_to, fee}` (miles to a hundredth or whole minutes, and dollars), kept in
    order of how far they reach; `taxed`, whether sales tax is charged on the fee; `origin`, the
    restaurant's own address, where every delivery starts when the distance is looked up (`pos.maps`; empty:
    nothing is looked up); `custom`, whether whoever takes an order may type the fee of a delivery that goes
    further than the last band reaches (on unless it is turned off). Charged, it needs at least one band. A
    band may cost nothing (free close by). Raises ValueError on a bad value."""
    out: dict[str, Any] = {}
    for name in ("enabled", "taxed", "custom"):
        value = data.get(name, DEFAULTS["delivery_fee"][name])
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        out[name] = value
    by = str(data.get("by") or DEFAULTS["delivery_fee"]["by"]).strip().lower()
    if by not in fees.MEASURES:
        raise ValueError("by must be miles or minutes")
    told = data.get("origin")
    if told is not None and not isinstance(told, str):
        raise ValueError("origin is the restaurant's own address, as one line")
    origin = " ".join((told or "").split())
    if len(origin) > ORIGIN_MAX:
        raise ValueError(f"the restaurant's address is at most {ORIGIN_MAX} letters")
    raw = data.get("bands")
    raw = [] if raw is None else raw
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("bands must be a list of {up_to, fee}")
    if out["enabled"] and not raw:
        raise ValueError("list at least one distance and what it costs, or turn the fee off")
    if len(raw) > fees.BANDS_MAX:
        raise ValueError(f"at most {fees.BANDS_MAX} bands, so they fit one screen")
    bands: dict[Any, str] = {}
    for entry in raw:
        reach = fees.measure(entry.get("up_to"), by)
        if reach is None:
            raise ValueError(
                f"a band reaches up to a number of miles, to a hundredth, from 0.01 to {fees.MILES_MAX}"
                if by == "miles"
                else f"a band reaches up to a whole number of minutes, from 1 to {fees.MINUTES_MAX}"
            )
        if reach in bands:
            raise ValueError(f"up to {fees.measure_text(reach)} {by} is listed twice")
        fee = fees.money(entry.get("fee"))
        if fee is None:
            raise ValueError(f"a fee is dollars and cents, from 0.00 to {fees.FEE_MAX}")
        bands[reach] = str(fee)
    return {
        "enabled": out["enabled"],
        "by": by,
        "bands": [{"up_to": fees.measure_text(reach), "fee": bands[reach]} for reach in sorted(bands)],
        "taxed": out["taxed"],
        "origin": origin,
        "custom": out["custom"],
    }


def clean_kitchen_notes(data: Mapping[str, Any]) -> dict[str, Any]:
    """The one-tap notes to the kitchen as the app may set them, checked: `notes`, a list of short words in
    the order the buttons show (the standard ones when left out; an empty list offers none). A note holds no
    comma: several notes on one dish are joined with commas, and the screen tells them apart by those. Raises
    ValueError on a bad value."""
    raw = data.get("notes")
    if raw is None:
        raw = DEFAULTS["kitchen_notes"]["notes"]  # left out: the standard ones
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, str) for entry in raw):
        raise ValueError("notes must be a list of words")
    if len(raw) > KITCHEN_NOTES_MAX:
        raise ValueError(f"at most {KITCHEN_NOTES_MAX} notes, so they stay one tap away")
    notes: list[str] = []
    seen: set[str] = set()
    for entry in raw:
        note = " ".join(entry.split())
        if not note:
            raise ValueError("every note needs its words")
        if len(note) > KITCHEN_NOTE_MAX:
            raise ValueError(f"a note is at most {KITCHEN_NOTE_MAX} characters")
        if "," in note:
            raise ValueError(f"a note holds no comma: {note!r}")
        if note.casefold() in seen:
            raise ValueError(f"the note {note!r} is listed twice")
        seen.add(note.casefold())
        notes.append(note)
    return {"notes": notes}


def clean_waste(data: Mapping[str, Any]) -> dict[str, Any]:
    """The waste log's reasons as the app may set them, checked: `reasons`, a list of short words in the
    order the buttons show (the standard ones when left out), at least one, since every entry of the log
    says why. Raises ValueError on a bad value."""
    raw = data.get("reasons")
    if raw is None:
        raw = DEFAULTS["waste"]["reasons"]  # left out: the standard ones
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, str) for entry in raw):
        raise ValueError("reasons must be a list of words")
    if not raw:
        raise ValueError("the waste log needs at least one reason to pick from")
    if len(raw) > WASTE_REASONS_MAX:
        raise ValueError(f"at most {WASTE_REASONS_MAX} reasons, so they fit one screen")
    reasons: list[str] = []
    seen: set[str] = set()
    for entry in raw:
        reason = " ".join(entry.split())
        if not reason:
            raise ValueError("every reason needs its words")
        if len(reason) > WASTE_REASON_MAX:
            raise ValueError(f"a reason is at most {WASTE_REASON_MAX} characters")
        if not reason.isprintable():
            raise ValueError("a reason has a character that cannot be printed")
        if reason.casefold() in seen:
            raise ValueError(f"the reason {reason!r} is listed twice")
        seen.add(reason.casefold())
        reasons.append(reason)
    return {"reasons": reasons}


def skipped_stations(setting: Mapping[str, Any], device: str) -> frozenset[str]:
    """The stations the screen named `device` prints no ticket at, by the `ticket_skips` setting; none for a
    screen that is not listed."""
    name = device.strip().casefold()
    for entry in setting.get("screens") or ():
        if str(entry.get("device") or "").casefold() == name:
            return frozenset(str(code) for code in entry.get("stations") or ())
    return frozenset()


def _bill_lines(value: Any, what: str) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list | tuple) or not all(isinstance(text, str) for text in value):
        raise ValueError(f"the {what} of the bill is a list of lines")
    # a line is one line: whatever a paste brought along (tabs, line ends) becomes a space
    lines = [" ".join(text.split()) for text in value]
    while lines and not lines[0]:
        lines.pop(0)
    while lines and not lines[-1]:
        lines.pop()
    if len(lines) > BILL_LINES_MAX:
        raise ValueError(f"the {what} of the bill is at most {BILL_LINES_MAX} lines")
    for text in lines:
        if len(text) > BILL_LINE_MAX:
            raise ValueError(f"a line at the {what} of the bill is at most {BILL_LINE_MAX} characters")
    return lines


def clean_bill(data: Mapping[str, Any]) -> dict[str, Any]:
    """The guest's bill as the app may set it, checked: `printer`, the id of the printer bills print at (null
    or empty for the location's usual one), and `header` and `footer`, each a list of lines (an empty line
    between two others is a gap; the ones at either end are dropped). Raises ValueError on a bad value."""
    printer = data.get("printer")
    if printer in ("", None):
        printer = None
    elif not isinstance(printer, str) or not PRINTER_ID.match(printer):
        raise ValueError(f"the bill's printer is a printer's id, not {printer!r}")
    return {
        "printer": printer,
        "header": _bill_lines(data.get("header"), "top"),
        "footer": _bill_lines(data.get("footer"), "foot"),
    }


def clean_restaurant(data: Mapping[str, Any]) -> dict[str, Any]:
    """The restaurant's details as the app may set them, checked: `name`, `phone`, `fax`, `email` and
    `website`, a line each, and `address` and `hours`, each a list of lines (an empty line between two others
    is a gap on the paper; the ones at either end are dropped). Each is printed as it is typed: a phone
    number is not reshaped, and an address that is not an email address is not refused. What comes out is
    marked `saved`: from here on the papers print these and not the lines once typed at the top of the bill.
    Raises ValueError on a bad value."""
    cleaned: dict[str, Any] = {}
    for part in restaurant.PARTS:
        what, value = RESTAURANT_WORDS[part], data.get(part)
        if part in restaurant.LINES:
            if value is None:
                value = []
            if not isinstance(value, list | tuple) or not all(isinstance(text, str) for text in value):
                raise ValueError(f"the restaurant's {what} is a list of lines")
            # a line is one line: whatever a paste brought along (tabs, line ends) becomes a space
            lines = [" ".join(text.split()) for text in value]
            while lines and not lines[0]:
                lines.pop(0)
            while lines and not lines[-1]:
                lines.pop()
            if len(lines) > RESTAURANT_LINES_MAX:
                raise ValueError(f"the restaurant's {what} is at most {RESTAURANT_LINES_MAX} lines")
            if any(len(text) > RESTAURANT_LINE_MAX for text in lines):
                raise ValueError(f"a line of the restaurant's {what} is at most {RESTAURANT_LINE_MAX} characters")
            cleaned[part] = lines
        else:
            if value is None:
                value = ""
            if not isinstance(value, str):
                raise ValueError(f"the restaurant's {what} is text")
            text = " ".join(value.split())
            if len(text) > RESTAURANT_LINE_MAX:
                raise ValueError(f"the restaurant's {what} is at most {RESTAURANT_LINE_MAX} characters")
            cleaned[part] = text
    return {**cleaned, "saved": True}


def clean_presence(data: Mapping[str, Any]) -> dict[str, Any]:
    """The hands-free switching settings as the app may set them: `switch` on or off, `away_seconds` 0 (never)
    to an hour. Raises ValueError on a bad value."""
    switch = data.get("switch", True)
    if not isinstance(switch, bool):
        raise ValueError("switch must be true or false")
    away = data.get("away_seconds", 60)
    if isinstance(away, bool) or not isinstance(away, int | float) or away != int(away):
        raise ValueError("away_seconds must be a whole number of seconds")
    if not 0 <= away <= AWAY_MAX:
        raise ValueError(f"away_seconds is 0 (never) to {AWAY_MAX}")
    return {"switch": switch, "away_seconds": int(away)}


def clean_table_timers(data: Mapping[str, Any]) -> dict[str, Any]:
    """The table timers as the app may set them, checked: `enabled`, and `stages`, for each of `sat`, `unsent`,
    `held` and `fired` the whole minutes after which the ring warns (`warn`) and is overdue (`late`); 0 turns
    that one off, and with both off the stage is not timed. A warning comes before overdue. A stage left out
    keeps the default. Raises ValueError on a bad value."""
    enabled = data.get("enabled", True)
    if not isinstance(enabled, bool):
        raise ValueError("enabled must be true or false")
    raw = data.get("stages") or {}
    if not isinstance(raw, Mapping):
        raise ValueError("stages must map a stage to its warn and late minutes")
    stages = copy.deepcopy(DEFAULTS["table_timers"]["stages"])
    for stage, times in raw.items():
        if stage not in STAGES:
            raise ValueError(f"unknown stage {stage!r}; one of {', '.join(STAGES)}")
        if not isinstance(times, Mapping):
            raise ValueError(f"the times for {stage} are its warn and late minutes")
        for name in ("warn", "late"):
            value = times.get(name, 0)
            if isinstance(value, bool) or not isinstance(value, int | float) or value != int(value):
                raise ValueError(f"the {name} time for {stage} must be a whole number of minutes")
            if not 0 <= value <= TIMER_MAX:
                raise ValueError(f"the {name} time for {stage} is 0 (never) to {TIMER_MAX} minutes")
            stages[stage][name] = int(value)
        if 0 < stages[stage]["late"] <= stages[stage]["warn"]:
            raise ValueError(f"the late time for {stage} must come after its warning")
    return {"enabled": enabled, "stages": stages}


def clean_kitchen_screens(data: Mapping[str, Any]) -> dict[str, Any]:
    """The colours of a ticket on a station's screen, checked: the whole minutes it has been in the kitchen
    when it turns amber (`warn`) and red (`late`); 0 for never. Amber comes before red. One left out keeps
    the default. Raises ValueError on a bad value."""
    times = dict(DEFAULTS["kitchen_screens"])
    for name in ("warn", "late"):
        if name not in data or data[name] is None:
            continue
        value = data[name]
        if isinstance(value, bool) or not isinstance(value, int | float) or value != int(value):
            raise ValueError(f"the {name} time must be a whole number of minutes")
        if not 0 <= value <= TIMER_MAX:
            raise ValueError(f"the {name} time is 0 (never) to {TIMER_MAX} minutes")
        times[name] = int(value)
    if 0 < times["late"] <= times["warn"]:
        raise ValueError("red must come after amber")
    return times


AIM_LEAST, AIM_MOST = 1, 99
"""The food cost to aim for, in whole hundredths of the price: a dish that may cost nothing, or all it sells
for, is no aim."""


AIM_CATEGORIES_MAX = 500
"""More categories with a food cost of their own than any menu has categories."""
AIM_CATEGORY_CODE_MAX = 200
AIM_DISHES_MAX = 5000
"""More dishes with a food cost of their own than any menu has dishes."""
AIM_DISH_CODE_MAX = 200


def _aim_percent(aim: Any) -> int:
    """A food cost to aim for, checked: a whole number from `AIM_LEAST` to `AIM_MOST`."""
    if isinstance(aim, bool) or not isinstance(aim, int | float):
        raise ValueError("the food cost to aim for is a whole number of percent")
    if not AIM_LEAST <= aim <= AIM_MOST:  # (first: what is no number at all, or without end, is not in it)
        raise ValueError(f"the food cost to aim for is {AIM_LEAST} to {AIM_MOST} percent")
    if aim != int(aim):
        raise ValueError("the food cost to aim for is a whole number of percent")
    return int(aim)


def _own_aims(said: Any, what: str, many: str, most: int, code_most: int) -> dict[str, int]:
    """The categories, or the dishes, with a food cost of their own, checked: each by its code with a whole
    percent (`_aim_percent`). One sent with null has none of its own and is left out. `what` and `many` name
    them where one is refused."""
    if said is None:
        return {}
    if not isinstance(said, Mapping):
        raise ValueError(f"the food cost of each {what} is a table: the {what}'s code and its percent")
    if len(said) > most:
        raise ValueError(f"at most {most} {many} have a food cost of their own")
    own: dict[str, int] = {}
    for code, percent in said.items():
        if not isinstance(code, str) or not code or code != code.strip() or len(code) > code_most:
            raise ValueError(f"a {what} is named by its code")
        if percent is not None:
            own[code] = _aim_percent(percent)
    return dict(sorted(own.items()))


def clean_food_cost(data: Mapping[str, Any]) -> dict[str, Any]:
    """The food cost to aim for, as the app may set it, checked: `aim_percent`, a whole number from
    `AIM_LEAST` to `AIM_MOST`, or null (or left out) for no aim; `categories`, the categories with one of
    their own, each by its code with such a number; and `dishes`, the dishes with one of their own, in the
    same way. A category or a dish sent with null has none of its own and is left out; whether the menu has
    one of that code is not looked up (one the menu loses is held against nothing, and says nothing).
    Raises ValueError on a bad value."""
    aim = data.get("aim_percent")
    return {
        "aim_percent": None if aim is None else _aim_percent(aim),
        "categories": _own_aims(
            data.get("categories"), "category", "categories", AIM_CATEGORIES_MAX, AIM_CATEGORY_CODE_MAX
        ),
        "dishes": _own_aims(data.get("dishes"), "dish", "dishes", AIM_DISHES_MAX, AIM_DISH_CODE_MAX),
    }


def _food_cost(settings: Any) -> dict[str, Any]:
    """The food cost to aim for as the settings have it, no further trusted than `clean_food_cost` would
    take it: nothing set where there are no settings at all (a test's app, a laptop) or what is stored is
    not what the hub takes."""
    nothing: dict[str, Any] = {"aim_percent": None, "categories": {}, "dishes": {}}
    if settings is None:
        return nothing
    try:
        return clean_food_cost(settings.get("food_cost"))
    except ValueError:
        return nothing


def food_cost_aims(settings: Any) -> tuple[int | None, dict[str, int]]:
    """The food cost the location aims for as its settings have it, and the categories that aim for one of
    their own, by code. `(None, {})` where none is set, or (a test's app, a laptop) there are no settings at
    all. What was stored is not trusted further than `clean_food_cost` would take it."""
    cleaned = _food_cost(settings)
    return cleaned["aim_percent"], cleaned["categories"]


def food_cost_dishes(settings: Any) -> dict[str, int]:
    """The dishes that aim for a food cost of their own as the settings have them, by code (`food_cost_aims`
    says the location's and the categories'). None where none is set."""
    return _food_cost(settings)["dishes"]


def food_cost_aim(settings: Any) -> int | None:
    """The food cost the location aims for (`food_cost_aims`), without its categories' own."""
    return food_cost_aims(settings)[0]


TIP_BASES = ("before_tax", "after_tax")
"""What a suggested tip is a percentage of: the food and drink less discounts, or the check's total."""
TIP_PERCENTS_MAX = 6
"""The most tips a guest display suggests: six are two rows of three on a phone."""
TIP_PERCENT_MOST = 100
TIP_AMOUNT_MOST = Decimal(1000)
"""The most a suggested tip in dollars, and a "small check", may be."""
TIP_DISPLAYS_MAX = 50
"""The most guest displays that keep tip rules of their own."""
TIP_RULES = ("tips", "tip_percents", "tip_base", "tip_tap", "no_tip", "small_under", "small_amounts")
"""What the tip rules are made of, for the location and for each display with its own."""


def _tip_money(value: Any, what: str, *, least: Decimal) -> str:
    """An amount of money as the rules keep it ("10.00"), from a number or its text. ValueError otherwise."""
    if isinstance(value, bool) or not isinstance(value, int | float | str | Decimal):
        raise ValueError(f"{what} is an amount of money")
    try:
        amount = Decimal(str(value).strip().replace(",", "").removeprefix("$") or "0")
    except InvalidOperation as err:
        raise ValueError(f"{what} is an amount of money") from err
    if not amount.is_finite() or amount != amount.quantize(Decimal("0.01")):
        raise ValueError(f"{what} is dollars and cents")
    if not least <= amount <= TIP_AMOUNT_MOST:
        raise ValueError(f"{what} is {least:,.2f} to {TIP_AMOUNT_MOST:,.2f}")
    return f"{amount:.2f}"


def _clean_tip_rules(data: Mapping[str, Any]) -> dict[str, Any]:
    """One set of tip rules, checked (see `clean_guest_display`); what is left out is as the hub starts."""
    start = DEFAULTS["guest_display"]
    switches = {}
    for name in ("tips", "tip_tap", "no_tip"):
        switches[name] = data.get(name, start[name])
        if not isinstance(switches[name], bool):
            raise ValueError(f"{name} must be true or false")
    percents = data.get("tip_percents", start["tip_percents"])
    if not isinstance(percents, list | tuple) or not 1 <= len(percents) <= TIP_PERCENTS_MAX:
        raise ValueError(f"one to {TIP_PERCENTS_MAX} percentages to suggest")
    for percent in percents:
        if isinstance(percent, bool) or not isinstance(percent, int | float) or percent != int(percent):
            raise ValueError("a percentage to suggest is a whole number")
        if not 1 <= percent <= TIP_PERCENT_MOST:
            raise ValueError(f"a percentage to suggest is 1 to {TIP_PERCENT_MOST}")
    if len({int(percent) for percent in percents}) != len(percents):
        raise ValueError("the percentages to suggest must differ")
    base = data.get("tip_base", start["tip_base"])
    if base not in TIP_BASES:
        raise ValueError(f"tip_base is one of {', '.join(TIP_BASES)}")
    under = _tip_money(data.get("small_under", start["small_under"]), "a small check", least=Decimal(0))
    amounts = data.get("small_amounts", start["small_amounts"])
    if not isinstance(amounts, list | tuple) or not 1 <= len(amounts) <= TIP_PERCENTS_MAX:
        raise ValueError(f"one to {TIP_PERCENTS_MAX} amounts to suggest on a small check")
    dollars = sorted({Decimal(_tip_money(amount, "an amount to suggest", least=Decimal("0.01"))) for amount in amounts})
    if len(dollars) != len(amounts):
        raise ValueError("the amounts to suggest must differ")
    return {
        "tips": switches["tips"],
        "tip_percents": sorted(int(percent) for percent in percents),
        "tip_base": base,
        "tip_tap": switches["tip_tap"],
        "no_tip": switches["no_tip"],
        "small_under": under,
        "small_amounts": [f"{amount:.2f}" for amount in dollars],
    }


def clean_guest_display(data: Mapping[str, Any]) -> dict[str, Any]:
    """What the guest displays show besides the order, checked. The tip rules: `tips` (suggest a tip),
    `tip_percents` (one to six whole percentages from 1 to 100, no two alike; kept lowest first), `tip_base`
    (one of `TIP_BASES`), `tip_tap` (the guest taps a suggestion and the tip goes on the check), `no_tip` (a
    "No tip" button beside them), `small_under` (a check whose tip base is under this is a small one; "0.00"
    for never) and `small_amounts` (one to six dollar amounts a small check suggests instead of percentages).
    `devices` gives a display rules of its own, by its name whatever the case: the same seven, whole; a
    display not named there follows the location's. One left out keeps the default. Raises ValueError on a
    bad value."""
    cleaned = _clean_tip_rules(data)
    devices = data.get("devices", {})
    if not isinstance(devices, Mapping) or len(devices) > TIP_DISPLAYS_MAX:
        raise ValueError(f"devices are up to {TIP_DISPLAYS_MAX} displays by name")
    own: dict[str, Any] = {}
    for name, rules in devices.items():
        device = str(name).strip().casefold()
        if not device or len(device) > 120 or not isinstance(rules, Mapping):
            raise ValueError("a display's own rules go by its name")
        try:
            own[device] = _clean_tip_rules(rules)
        except ValueError as err:
            raise ValueError(f"{name}: {err}") from err
    cleaned["devices"] = dict(sorted(own.items()))
    return cleaned


def fallback_loop(fallbacks: Mapping[str, list[str]]) -> list[str] | None:
    """A way round the fallbacks that comes back to where it started, as the ids on it with the first one
    again at the end (`["a", "b", "a"]`: a falls back to b, b to a); None when there is none. Ids that are no
    printer's are passed over."""
    done: set[str] = set()

    def walk(ident: str, path: list[str]) -> list[str] | None:
        if ident in path:
            return [*path[path.index(ident) :], ident]
        if ident in done:
            return None
        for following in fallbacks.get(ident, ()):
            if following in fallbacks and (found := walk(following, [*path, ident])):
                return found
        done.add(ident)
        return None

    for start in fallbacks:
        if found := walk(start, []):
            return found
    return None


def station_groups(raw: Any, stations: list[str]) -> list[list[str]]:
    """The stations of one printer that share a ticket when it prints a ticket a station (`tickets: each`), as
    the app may set them, checked: a list of groups, each a list of station codes. A group keeps the stations
    the printer still prints for, in the order they stand on it, and is dropped once fewer than two are left
    (a station taken off the printer takes itself out of its group). A station is in one group at most.
    Raises ValueError on a bad value."""
    if raw in (None, ""):
        return []
    if not isinstance(raw, list | tuple) or not all(isinstance(group, list | tuple) for group in raw):
        raise ValueError("a printer's groups are a list of lists of station codes")
    groups: list[list[str]] = []
    placed: set[str] = set()
    for group in raw:
        wanted = {str(code or "").strip() for code in group}
        twice = sorted(wanted & placed & set(stations))
        if twice:
            raise ValueError(f"the station {twice[0]} is in two groups: a station prints on one ticket")
        members = [code for code in stations if code in wanted]
        if len(members) > 1:
            groups.append(members)
            placed.update(members)
    return groups


def clean_printers(data: Mapping[str, Any]) -> dict[str, Any]:
    """The printers as the app may set them, checked: `printers`, a list of `{id, stations, address, dialect,
    detected, fallbacks}` in the order they stand (the first takes whatever has no printer of its own), and
    `takeout_station`, and `bag_stations` (station codes, each once, the takeout station never among them:
    it prints a ticket for each bag anyway). A printer prints for one station or several (`stations`;
    `station` alone, as an older app sends it, is a list of one, and what comes back carries both, `station`
    being the first). Its
    `dialect` is `escpos`, `star` or `auto`: with `auto` the tickets go out in the language the printer was
    found to speak, `detected` (what `POST /print/identify` said of it; ESC/POS until it has been told). A
    printer sent without an id (new on the screen) gets one; ids never change after that, since the other
    printers' fallbacks name them. Fallbacks may not go round in a loop (a printer falling back, directly or
    through others, to one that falls back to it). `tickets` says how a printer with several stations prints
    one send: `one` ticket for all of them (what a printer starts on), or a ticket for `each`; `groups` lists
    the stations that share a ticket all the same when it is `each` (`station_groups`). Raises ValueError on a
    bad value."""
    raw = data.get("printers") or []
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("printers must be a list of {id, stations, address, dialect, fallbacks}")
    taken: set[str] = set()
    for entry in raw:
        ident = entry.get("id")
        if ident in (None, ""):
            continue
        if not isinstance(ident, str) or not PRINTER_ID.match(ident):
            raise ValueError(f"a printer id is letters, digits, - or _, not {ident!r}")
        if ident in taken:
            raise ValueError(f"the printer id {ident!r} is listed twice")
        taken.add(ident)
    printers: list[dict[str, Any]] = []
    addresses: dict[str, str] = {}
    for entry in raw:
        listed = entry.get("stations") or [entry.get("station")]
        if not isinstance(listed, list | tuple):
            raise ValueError("a printer's stations are a list of station codes")
        stations = list(dict.fromkeys(str(code or "").strip() for code in listed))
        stations = [code for code in stations if code]
        if not stations:
            raise ValueError("every printer needs the station it prints for")
        for code in stations:
            if not STATION.match(code):
                raise ValueError(f"a station is a short code of letters, digits, - or _, not {code!r}")
        station = stations[0]
        address = str(entry.get("address") or "").strip()
        if not address:
            raise ValueError(f"the {station} printer needs its address")
        found = ADDRESS.match(address)
        if found is None or (found.group("port") and not 0 < int(found.group("port")) < 65536):
            raise ValueError(f"a printer address is a host or IP, with :port when it is not 9100, not {address!r}")
        if address.lower() in addresses:
            raise ValueError(
                f"the {addresses[address.lower()]} and {station} printers have the same address, {address}: "
                "one printer prints for several stations, so list them on one"
            )
        addresses[address.lower()] = station
        dialect = str(entry.get("dialect") or "escpos")
        if dialect not in (*DIALECTS, AUTO):
            languages = ", ".join((AUTO, *sorted(DIALECTS)))
            raise ValueError(f"the {station} printer's language is one of {languages}, not {dialect!r}")
        detected = entry.get("detected")
        ident = entry.get("id")
        if ident in (None, ""):
            ident = next(f"p{n}" for n in itertools.count(1) if f"p{n}" not in taken)
            taken.add(ident)
        fallbacks = entry.get("fallbacks") or []
        if not isinstance(fallbacks, list | tuple):
            raise ValueError(f"the {station} printer's fallbacks must list printer ids")
        tickets = entry.get("tickets") or ONE
        if tickets not in (ONE, EACH):
            raise ValueError(
                f"the {station} printer prints its stations on {ONE!r} ticket or a ticket for {EACH!r}, not {tickets!r}"
            )
        printers.append(
            {
                "id": str(ident),
                "station": station,
                "stations": stations,
                "address": address,
                "dialect": dialect,
                "detected": detected if detected in DIALECTS else None,
                "fallbacks": [str(f) for f in fallbacks],
                "tickets": tickets,
                "groups": station_groups(entry.get("groups"), stations),
            }
        )
    for printer in printers:
        seen: list[str] = []
        for fallback in printer["fallbacks"]:
            if fallback == printer["id"]:
                raise ValueError(f"the {printer['station']} printer cannot be its own fallback")
            if fallback not in taken:
                raise ValueError(f"the {printer['station']} printer falls back to {fallback!r}, which is not a printer")
            if fallback in seen:
                raise ValueError(f"the {printer['station']} printer lists the fallback {fallback!r} twice")
            seen.append(fallback)
        printer["fallbacks"] = seen
    loop = fallback_loop({printer["id"]: printer["fallbacks"] for printer in printers})
    if loop:
        names = {printer["id"]: printer["station"] for printer in printers}
        said = f"the {names[loop[0]]} printer falls back to the {names[loop[1]]} printer"
        said += "".join(f", which falls back to the {names[ident]} printer" for ident in loop[2:])
        raise ValueError(f"the fallbacks go round in a loop: {said}. Take one of them out")
    takeout = data.get("takeout_station")
    if takeout in ("", None):
        takeout = None
    elif not isinstance(takeout, str) or not STATION.match(takeout):
        raise ValueError(f"the takeout station is a station code, not {takeout!r}")
    asked = data.get("bag_stations") or []
    if not isinstance(asked, list) or not all(isinstance(code, str) and STATION.match(code) for code in asked):
        raise ValueError("the stations that print a ticket for each bag are a list of station codes")
    bag_stations = [code for code in dict.fromkeys(asked) if code != takeout]
    return {"printers": printers, "takeout_station": takeout, "bag_stations": bag_stations}


def _new_course_id(name: str, taken: set[str]) -> str:
    return _new_id(name, taken, "course")


def _new_id(name: str, taken: set[str], kind: str) -> str:
    """An id from the name (`Soup & Salad` -> `soup-salad`), numbered when that one is taken; `kind` when
    the name has no letter or digit to make one from."""
    base = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:28] or kind
    if base not in taken:
        return base
    return next(f"{base}-{n}" for n in itertools.count(2) if f"{base}-{n}" not in taken)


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
