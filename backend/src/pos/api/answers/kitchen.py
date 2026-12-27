"""`GET /kitchen/screen` and `GET /kitchen/pass`: what a station's screen and the pass have to make, as
`pos.printing.screen.kitchen_screen` lists it (docs/kitchen-screens.md).

The two answer the same things with three differences, and each is said here so that neither can drift into
the other: the pass says it is one (`pass`), each of its dishes says where it is cooked (`cooks`), and the
`stations` of a dish there is the pass's own name, not a station's.

And `GET /reports/kitchen`: how long the kitchen took over a span of days, by what those screens marked, as
`pos.printing.took.kitchen_times` adds it up (docs/kitchen-times.md).
"""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict


class KitchenStation(TypedDict):
    """A station the screen stands for."""

    code: str
    name: str  # what the location calls it; its code where it gave it no name


class KitchenCook(TypedDict):
    """Where a dish on the pass is cooked, and whether that station said it is made."""

    code: str
    name: str
    made: bool


class KitchenLine(TypedDict):
    """A dish on a ticket, in the words the paper ticket has it."""

    line_id: str  # the order line it stands for
    stations: list[str]  # the stations of this screen that make it: what a `done` names
    made: list[str]  # the ones of them that said it is made
    qty: int
    label: str
    modifiers: list[str]
    depths: list[int]  # for each of `modifiers`: 1 for a choice of a choice
    note: str
    seat: int | None  # null: no seat was said, and always on a bar tab and a to-go order
    bag: NotRequired[int]  # only on a to-go order's dish that was put in a bag: which
    header: str
    allergy: str  # what was told for this dish's seat, in words
    void: bool
    changed: bool  # after it was sent
    done: bool  # every one of `stations` said it is made
    done_ms: int | None  # when the last of them did


class PassLine(KitchenLine):
    """A dish on the pass: `stations` is the pass's own name (`*pass`), and `done` says the dish went out."""

    cooks: list[KitchenCook]


class _Ticket(TypedDict):
    """What a ticket says on a station's screen and on the pass alike: all but its dishes."""

    id: str  # the order and the send: an order sent twice has two tickets
    order_id: str
    since_ms: int  # in the kitchen since: when it was sent, or when its time came for one sent ahead
    table: str
    tab: str
    order_no: int | None
    customer: str  # a to-go order's; "" on a table's and a tab's
    to_go: bool
    channel: str  # a to-go order's (pickup, delivery, online and so on); "" otherwise
    promised_ms: int | None  # the time a to-go order was promised for
    server: str
    guests: int | None
    course: str  # by its name; "" where the send was of several courses or of none
    allergies: list[str]  # what was told on the order, a line for each
    note: str  # what the customer wrote for the whole order
    also_at: list[str]  # the other stations cooking for the same send, by name
    bag_names: NotRequired[dict[str, str]]  # only on a to-go order: a bag's number, and the name it was given
    store: NotRequired[str]  # only on an order from one of several websites of the restaurant: which
    test: NotRequired[Literal[True]]  # only on an order from the account the restaurant tests with
    done_ms: NotRequired[int]  # only on a ticket that is finished (`recent`): when its last dish was
    # only on a to-go order's ticket still to make, where the location has the kitchen mark such an order
    # Ready: marking the rest of this ticket here does (`pos.printing.finished`)
    readies: NotRequired[Literal[True]]


class KitchenTicket(_Ticket):
    lines: list[KitchenLine]


class PassTicket(_Ticket):
    lines: list[PassLine]


class KitchenScreen(TypedDict):
    stations: list[KitchenStation]
    warn: int  # minutes in the kitchen after which a ticket turns amber; 0: never
    late: int  # and red
    tickets: list[KitchenTicket]  # still to make, the longest in the kitchen first
    recent: list[KitchenTicket]  # the last ones finished, the latest first


# (`pass` is a word of the language, so this one is written the other way)
KitchenPass = TypedDict(
    "KitchenPass",
    {
        "pass": Literal[True],
        "stations": list[KitchenStation],  # the ones it was told to watch; none: it watches them all
        "warn": int,
        "late": int,
        "tickets": list[PassTicket],  # with a dish still to go out, the longest in the kitchen first
        "recent": list[PassTicket],  # the last ones that went out whole, the latest first
    },
)


class _Took(TypedDict):
    """How long some tickets took. The three times are null where none of them was timed."""

    avg_ms: int | None
    median_ms: int | None
    longest_ms: int | None
    late: int  # how many took the location's red minutes or more; 0 where it has none
    open: int  # how many beside them were sent and not marked through


class TicketsTook(_Took):
    tickets: int  # how many were timed


class StationTook(TicketsTook):
    code: str
    name: str  # what the location calls it; its code where it gave it no name


class SilentStation(TypedDict):
    """A station that finished marking no ticket in the span: it is in none of the figures."""

    code: str
    name: str
    open: int  # how many tickets it was sent


class HourTook(TicketsTook):
    hour: int  # the hour of the day its tickets were sent in


class DayTook(TicketsTook):
    day: str  # "2026-11-16"


class DishTook(_Took):
    name: str
    count: int  # how many times it was timed


class SlowTicket(TypedDict):
    """One of the longest tickets, with whose it was."""

    order_id: str
    table: str  # "" for a check with none
    tab: str  # the name on a bar tab; "" for any other check
    order_no: int | None
    customer: str  # of a to-go order; "" for any other
    to_go: bool
    station: str
    station_name: str
    sent_ms: int
    took_ms: int


class KitchenTotals(TypedDict):
    """The days of a span and what all their tickets come to."""

    first: str
    last: str
    since_ms: int
    until_ms: int
    running: bool
    made: TicketsTook  # the tickets of every station that marks
    out: TicketsTook  # the sends that went out


class KitchenSpan(KitchenTotals):
    stations: list[StationTook]  # the most tickets first
    silent: list[SilentStation]
    hours: list[HourTook]  # in the order a night runs
    days: list[DayTook]  # every day of the span
    dishes: list[DishTook]  # the slowest first, a hundred at the most
    slowest: list[SlowTicket]  # the ten longest


class KitchenTimes(TypedDict):
    span: KitchenSpan
    before: KitchenTotals  # as many days the fewest whole weeks earlier
    late_min: int  # the minutes from which a ticket counts as late; 0: none do
    max_days: int
    now_ms: int


class KitchenScreensKept(TypedDict):
    """`GET` and `PUT /settings/kitchen_screens`: minutes until a ticket turns amber, and red; 0 for never.
    And whether the kitchen's last mark on a to-go order marks it Ready."""

    warn: int
    late: int
    marks_ready: bool


__all__ = ["KitchenPass", "KitchenScreen", "KitchenScreensKept", "KitchenTimes"]
