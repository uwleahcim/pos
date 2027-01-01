"""A station's screen (docs/kitchen-screens.md): what the station has to make, as its tickets say it, on a
screen beside the printer or in its place on the wall.

`kitchen_screen` reads the orders and gives the screen its tickets. One ticket is the dishes of one send of an
order that this screen's stations make, in the words the paper ticket has them, routed by the same rule: a
dish stands where it is cooked, the choices a station does not read are left off, a to-go order stands whole
at the station that packs it, and a screen told to print no ticket at a station (`ticket_skips`) sends that
station's screen nothing either.

A cook marks a dish made, or a whole ticket, with a `done` operation on the order (`pos.sync.oplog`): the
kitchen's own word beside the check, which changes no dish, price or payment. A ticket with every dish marked
leaves the screen and is kept among the last ones made, where a tap brings it back.

What is on the screen, and when:

- a dish is on it from the moment it is in the kitchen: when it was sent, or, for an order sent ahead of its
  time, when its paper ticket prints (`PrintService.not_yet`);
- a dish voided while it is still on the screen stays on its ticket, struck out, until the cook marks it
  seen; one that was made before it was voided does not come back;
- a table's check or a bar tab that was closed is off it (the food was eaten), and so is a to-go order marked
  ready or picked up, and an order voided whole;
- a to-go order that was closed stays on it, since it may be paid for and closed before it is made, until its
  day ends (`pos.orders.closed.over_from`): a dish that lands on it days later is nobody's supper;
- a ticket nobody marked leaves by itself after `KEEP_MS`: a screen nobody tends does not fill up for good.

The pass (`passing`) is the screen of whoever calls the orders: every dish of a send on one ticket, each with
the stations that cook it and whether they have made it. The pass has a word of its own, a `done` named `PASS`:
the dish went out. A ticket leaves the pass when all of it went out, and a dish that went out is made at its
stations too, unless a station says otherwise afterwards.

Where the location has the kitchen mark a to-go order Ready (`pos.printing.finished`), a ticket says whether
marking the rest of it on this screen does so (`readies`), and its button says it before it is tapped.

A screen looks whenever an order changes, so what one order comes to on a screen is worked out by itself
(`order_tickets`) and can be kept while the order stands as it did (`pos.api.kitchen.Looks`). The clock alone
moves a ticket at three moments, when its time comes, when it is `KEEP_MS` old and when the day of a closed
to-go order ends: whatever asks the clock asks it through a `Look`, which notes between which moments what it
saw stands.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Mapping
from typing import Any

from ..orders.bags import bag_names
from ..orders.closed import over_from
from ..orders.coursed import is_coursed
from ..orders.seated import has_seats
from ..sync.oplog import Line, OrderState, in_words, table_in_words, whole_number
from .reading import (
    SOON_MS,
    Takes,
    allergy_lines,
    allergy_words,
    changes_of,
    is_to_go,
    online_store,
    order_note,
    starts_ms,
    ticket_lines,
)

KEEP_MS = 4 * 60 * 60 * 1000
"""How long a ticket stays on a screen when nobody marks it: past this the food is long gone from the kitchen."""
RECENT = 10
"""How many of the tickets a station finished last it keeps at hand, to bring one back."""
MINUTES = {"warn": 10, "late": 20}
"""After how many minutes a ticket turns amber and then red, until the location says otherwise."""
PASS = "*pass"
"""What a `done` of the pass names in place of a station: the dish went out to the guest. No station's code
can be this (`pos.printing.printers.STATION`)."""


def stations_of(line: Line) -> list[str | None]:
    return [k.get("station") for k in (line.priced or {}).get("kitchen") or [{}]]


def said_made(line: Line, station: str) -> int | None:
    """When `station` said this dish is made, or when the pass sent it out with the station silent since; None
    while it is still the station's to make."""
    at = line.done.get(station)
    if at is not None:
        return at
    out = line.done.get(PASS)
    if out is None:
        return None
    word, passed = line.done_stamps.get(station), line.done_stamps.get(PASS)
    if word is not None and (passed is None or word > passed):
        return None  # the station took its word back after the dish went out: its later word stands
    return out


def tickets_due(state: OrderState) -> int | None:
    """When the tickets of an order made for a time print (`lead_delay`); None for one that names no time."""
    start = starts_ms(state) if is_to_go(state) else None
    return None if start is None else start - SOON_MS


class Look:
    """The moment of one look at an order, and between which moments what it saw stands.

    The clock is asked one thing only, whether a moment has come (`reached`), and each asking is noted: the
    latest moment that had come (`since`) and the earliest that had not (`until`; None for none). A look at
    the same order at any moment from `since` up to, not at, `until` is answered the same by the clock, so
    what was worked out can be kept until then and no longer (`stands`). Nothing here may read `now_ms` to
    compare it by itself: what it decided would be kept past the moment it turns."""

    __slots__ = ("now_ms", "since", "until")

    def __init__(self, now_ms: int) -> None:
        self.now_ms = now_ms
        self.since: int | None = None
        self.until: int | None = None

    def reached(self, moment: int) -> bool:
        """Whether `moment` has come: the clock stands at it or past it."""
        if moment <= self.now_ms:
            if self.since is None or moment > self.since:
                self.since = moment
            return True
        if self.until is None or moment < self.until:
            self.until = moment
        return False

    def stands(self, now_ms: int) -> bool:
        """Whether the clock at `now_ms` answers everything this look asked as it answered then."""
        return (self.since is None or self.since <= now_ms) and (self.until is None or now_ms < self.until)


def order_tickets(
    state: OrderState,
    own: frozenset[str],
    look: Look,
    *,
    held: frozenset[str],
    takeout: str | None,
    skips: Callable[[str], frozenset[str]],
    names: Mapping[str, str],
    courses: Mapping[str, str],
    allergens: Mapping[str, str],
    passing: bool,
    readies: Callable[..., bool] | None = None,
) -> list[dict[str, Any]]:
    """The tickets of one order on the screen of `own` (the pass when `passing`), as `kitchen_screen` words
    them: one for each send of it that the screen has dishes of. A ticket whose every dish is made carries
    `done_ms`, when the last of them was: it stands among the finished ones (`place`).

    `readies` is asked of a ticket that is still to make, where the location has the kitchen mark a to-go
    order Ready (`pos.printing.finished.readies`, told the takeout station and the skips): whether this
    screen marking the rest of the ticket finishes the order. The ticket then says `readies`.

    `held` is the order's sent dishes that are not in the kitchen yet. `look` is asked for every moment that
    decides anything here; besides it, what this gives hangs on nothing but what it is handed, which is what
    lets it be kept for the order while all of that stands."""
    to_go = is_to_go(state)
    if state.status == "void":
        return []
    if to_go and state.fields.get("stage") in ("ready", "out", "picked_up"):
        return []
    if not to_go and state.status != "open":
        return []
    done_with = over_from(state)
    if done_with is not None and look.reached(done_with):
        return []  # closed on an earlier day: whoever it was for has gone home
    store, test = online_store(state)
    whole = takeout if to_go and takeout in own and not passing else None
    by_seat = {told["seat"]: allergy_words(told, allergens) for told in state.allergy_list() if told.get("seat")}
    # the dishes by the send they went with: all of them, to say who else cooks for it
    due = tickets_due(state)
    sends: dict[int, list[Line]] = {}
    for line in state.ordered_lines():
        if line.fired_at is None or line.line_id in held or line.status == "removed":
            continue
        # in the kitchen since it was sent, or for an order sent ahead of its time, since that time came.
        # It does not move with the clock, so a ticket keeps its place
        sent = line.fired_at.wall_ms
        if due is not None and due > sent:
            if not look.reached(due):
                continue  # moved to a later time after it was sent: not the kitchen's until then
            if line.voided is not None and line.voided["at_ms"] < due:
                continue  # taken off before then: there is nothing of it to stop
            sent = due
        sends.setdefault(sent, []).append(line)
    tickets: list[dict[str, Any]] = []
    for since, lines in sends.items():
        if look.reached(since + KEEP_MS + 1):
            continue  # longer in the kitchen than `KEEP_MS`: it left by itself
        rows: list[dict[str, Any]] = []
        others: dict[str, None] = {}
        for line in lines:
            skip = skips(line.fired_at.node) if line.fired_at is not None else frozenset()
            # (the pass with no station named stands for all of them, like a kitchen's one printer)
            takes = Takes(own=own, first=passing and not own, whole=None if whole in skip else whole, skip=skip)
            here = sorted({s for s in stations_of(line) if s is not None and takes.cooks(s)})
            if takes.whole is not None and takes.whole not in here:
                here.append(takes.whole)
            for station in stations_of(line):
                if station is not None and not takes.cooks(station) and station != takeout and station not in skip:
                    if line.active:
                        others.setdefault(names.get(station) or station)
            if not here and not passing:
                continue
            void = line.status == "void"
            if passing:
                marks, at = [PASS], line.done.get(PASS)
                told = marks if at is not None else []
                done = at is not None
            else:
                marks = here
                told = [station for station in here if said_made(line, station) is not None]
                done = len(told) == len(here)
                at = max((said_made(line, station) or 0 for station in here), default=0) if done else None
            if void and done:
                continue  # made before it was voided: nothing for the cook to stop
            changed = changes_of(state, [line], had_ms=since)
            for said in ticket_lines([line], takes, void=void, allergies=by_seat, changed=changed):
                cooks = [
                    {"code": station, "name": names.get(station) or station, "made": station in line.done}
                    for station in said.stations
                    if takes.cooks(station)
                ]
                rows.append(
                    {
                        "line_id": line.line_id,
                        "stations": marks,
                        "made": told,
                        **({"cooks": cooks} if passing else {}),
                        "qty": said.qty,
                        "label": said.label,
                        "modifiers": list(said.modifiers),
                        "depths": list(said.depths),
                        "note": said.note,
                        # a to-go order has bags where a table has seats (pos.orders.bags), and a bar tab
                        # neither (pos.orders.seated)
                        "seat": said.seat if has_seats(state.fields) else None,
                        **({"bag": said.seat} if to_go and said.seat else {}),
                        "header": said.header or "",
                        "allergy": said.allergy,
                        "void": void,
                        "changed": said.changed,
                        "done": done,
                        "done_ms": at,
                    }
                )
        if not rows:
            continue
        fields = state.fields
        # (only a table's check is coursed, pos.orders.coursed: a to-go order's ticket and a tab's say none)
        course_ids = {line.course for line in lines if line.active} if is_coursed(fields) else set()
        course = course_ids.pop() if len(course_ids) == 1 else None
        promised = fields.get("promised_at")
        ticket = {
            "id": f"{state.order_id}:{since}",
            "order_id": state.order_id,
            "since_ms": since,
            # what the order is called by, as its paper ticket says it (`pos.sync.oplog.in_words`): words
            # or a whole number, whatever a log from before the door holds, and `true` is no number
            "table": table_in_words(fields),
            "tab": state.tab_name,
            "order_no": whole_number(fields, "order_no"),
            "customer": in_words(fields, "customer_name") if to_go else "",
            "to_go": to_go,
            "channel": in_words(fields, "channel") if to_go else "",
            "promised_ms": promised if to_go and type(promised) is int else None,
            "server": in_words(fields, "server"),
            "guests": whole_number(fields, "guests"),
            "course": (courses.get(course) or course) if course else "",
            "allergies": list(allergy_lines(state, allergens)),
            # what the customer wrote for the whole order (an online order's instructions)
            "note": order_note(state),
            "also_at": list(others),
            "lines": rows,
            # what the bags of a to-go order are called, for the ones that were given a name
            **({"bag_names": {str(bag): name for bag, name in bag_names(fields).items()}} if to_go else {}),
            # an order from one of the restaurant's websites: which, where it has several (`store`), and
            # that it came from the account it tests with (`test`): nobody is to make it
            **({"store": store} if store else {}),
            **({"test": True} if test else {}),
        }
        if all(row["done"] for row in rows):
            ticket["done_ms"] = max(row["done_ms"] or 0 for row in rows)
        elif readies is not None and readies(
            state,
            {row["line_id"]: row["stations"] for row in rows},
            # (`lead_delay`, asked of this look: a kept ticket is worked out again when that moment comes)
            ticket_waits=due is not None and not look.reached(due),
        ):
            ticket["readies"] = True  # (a table's ticket never does: the rule itself says so)
        tickets.append(ticket)
    return tickets


def place(ticket: Mapping[str, Any]) -> tuple[bool, tuple[int, str]]:
    """Where a ticket stands on its screen: whether among the finished ones, and what it is put in order by
    there. The ones to make stand the longest in the kitchen first, the finished ones the latest first."""
    if "done_ms" in ticket:
        return True, (-ticket["done_ms"], ticket["id"])
    return False, (ticket["since_ms"], ticket["id"])


def screen_head(
    own: frozenset[str], names: Mapping[str, str], minutes: Mapping[str, int] | None, passing: bool
) -> dict[str, Any]:
    """What a screen's answer says before its tickets: that it is the pass, its stations by name, and the
    minutes after which a ticket turns amber and red."""
    times = {**MINUTES, **(minutes or {})}
    return {
        **({"pass": True} if passing else {}),
        "stations": [{"code": code, "name": names.get(code) or code} for code in sorted(own)],
        "warn": int(times["warn"]),
        "late": int(times["late"]),
    }


def kitchen_screen(
    states: Iterable[OrderState],
    stations: Iterable[str],
    *,
    now_ms: int,
    waiting: Callable[[OrderState], frozenset[str]] = lambda state: frozenset(),
    takeout: str | None = None,
    skips: Callable[[str], frozenset[str]] = lambda device: frozenset(),
    station_names: Mapping[str, str] | None = None,
    course_names: Mapping[str, str] | None = None,
    allergens: Mapping[str, str] | None = None,
    minutes: Mapping[str, int] | None = None,
    passing: bool = False,
    readies: Callable[..., bool] | None = None,
) -> dict[str, Any]:
    """The screen of `stations` (one as a rule; a screen can stand for two woks): `tickets`, the ones still to
    make, the longest in the kitchen first, and `recent`, the last `RECENT` it finished, the latest first.

    A ticket says whose it is (`table`, `tab`, or `order_no` and `customer` of a to-go order with `channel`
    and `promised_ms`), `server`, `guests`, `course`, since when it is in the kitchen (`since_ms`), the
    allergies told on the order, what the customer wrote for the whole of it (`note`: an online order's
    instructions), the other stations cooking for the same send (`also_at`) and its `lines`. An order from one
    of the restaurant's websites says which, where it has several (`store`), and `test` when it came from the
    account the restaurant only tests with.
    A line is a dish as the paper ticket words it (`qty`, `label`, `modifiers` with their `depths`, `note`,
    `seat`, or for a to-go order's dish that was put in a bag its `bag`, with the bags' names on the ticket
    as `bag_names`; `header`, `allergy`), the order line it stands for (`line_id`), the stations of this screen that
    make it (`stations`: what a `done` names) and the ones of them that said it is made (`made`), and whether
    it is `done` (all of them did), a `void`, or `changed` after it was sent. `warn` and `late` are the
    minutes after which a ticket turns amber and red.

    `waiting(state)` is the sent dishes of an order that are not in the kitchen yet; `skips(device)` the
    stations the screen that sent a dish prints no ticket at.

    `passing` makes it the pass: the dishes of `stations` (none named: of every station) whole on one ticket,
    never a to-go order a second time for the bag. A line's `stations` is then the pass itself (`PASS`: what
    its `done` names), `done` says it went out, and `cooks` lists where it is cooked (`code`, `name`) and
    whether that station has `made` it.

    `readies` is handed on to `order_tickets`: with it a to-go order's ticket says where marking the rest of
    it here marks the order Ready.

    This is the whole screen worked out at once, every order read through. The hub answers a screen that
    looks again and again from what it kept of each order (`pos.api.kitchen.Looks`), which gives the same
    to the letter (tests/printing/test_kitchen_look.py)."""
    own = frozenset(stations)
    names = station_names or {}
    open_: list[tuple[tuple[int, str], dict[str, Any]]] = []
    made: list[tuple[tuple[int, str], dict[str, Any]]] = []
    for state in states:
        tickets = order_tickets(
            state,
            own,
            Look(now_ms),
            held=waiting(state),
            takeout=takeout,
            skips=skips,
            names=names,
            courses=course_names or {},
            allergens=allergens or {},
            passing=passing,
            readies=readies,
        )
        for ticket in tickets:
            finished, where = place(ticket)
            (made if finished else open_).append((where, ticket))
    open_.sort(key=lambda one: one[0])
    made.sort(key=lambda one: one[0])
    return {
        **screen_head(own, names, minutes, passing),
        "tickets": [ticket for _, ticket in open_],
        "recent": [ticket for _, ticket in made[:RECENT]],
    }


# --- its setting, as a manager may set it -------------------------------------------------------------------------

TIMER_MAX = 24 * 60
"""The longest a ticket's amber or red can be set to, in minutes: a day, as a table timer's is."""
DEFAULT_KITCHEN_SCREENS: dict[str, Any] = {"warn": 10, "late": 20, "marks_ready": False}
"""The `kitchen_screens` setting to start with: the minutes a ticket has been in the kitchen before a station's screen
turns it amber, and then red; and the kitchen's last mark on a to-go order marks nothing Ready
(`pos.printing.finished`): the staff do, until a manager says otherwise."""


def clean_kitchen_screens(data: Mapping[str, Any]) -> dict[str, Any]:
    """The `kitchen_screens` setting, checked. The colours of a ticket on a station's screen: the whole minutes
    it has been in the kitchen when it turns amber (`warn`) and red (`late`); 0 for never. Amber comes before
    red. And `marks_ready`, yes or no: whether the kitchen's last mark on a to-go order marks it Ready. One
    left out keeps the default. Raises ValueError on a bad value."""
    times = dict(DEFAULT_KITCHEN_SCREENS)
    marks = data.get("marks_ready")
    if marks is not None:
        if not isinstance(marks, bool):
            raise ValueError("whether the kitchen marks a to-go order Ready is yes or no")
        times["marks_ready"] = marks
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
