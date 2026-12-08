"""The guest list (`pos.api.guests`, docs/guest-list.md): the list itself, one guest read closely, the
checks that wait for who paid, the points given and taken by hand, and what a check with a table open is
told of who sits on it."""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from . import Money, Number
from .points import PointsRules


class GuestDish(TypedDict):
    """A dish a guest orders: by its code while the menu has it, under today's name; a name that was typed
    has no code."""

    item: str | None
    name: str
    count: int


class GuestRow(TypedDict):
    """A guest of the list. One with no visit in the year (tagged before a first order, typed in by hand, a
    guest of long ago) has no `last`, `first` or `per_visit`."""

    phone: str
    name: str
    note: str
    tags: list[str]
    visits: int
    spent: Money
    per_visit: Money | None
    paid: int
    last: str | None
    first: str | None
    since_ms: int | None
    orders_ever: int
    lately: int
    regular: bool
    lapsed: bool
    new: bool
    favourites: list[GuestDish]
    points: int
    points_spent: int
    back_waits: int
    back_away: int | None
    # of a number the list of the customers from before this POS has (`pos.customers_before`)
    since_known: NotRequired[bool]
    orders_before: NotRequired[int]
    last_before: NotRequired[str | None]
    typed: NotRequired[bool]  # there and true where something a manager typed about them stands


class GuestBefore(TypedDict):
    """A customer from before this POS with no visit in the year and no tag: a guest's row with every word
    left out that says nothing (`pos.orders.guests._lean`), since the list of them is thousands long. A
    screen reads a word that is not there as that nothing."""

    phone: str
    name: NotRequired[str]
    note: NotRequired[str]
    tags: NotRequired[list[str]]
    visits: NotRequired[int]
    spent: NotRequired[Money]
    per_visit: NotRequired[Money | None]
    paid: NotRequired[int]
    last: NotRequired[str | None]
    first: NotRequired[str | None]
    since_ms: NotRequired[int | None]
    orders_ever: NotRequired[int]
    lately: NotRequired[int]
    regular: NotRequired[bool]
    lapsed: NotRequired[bool]
    new: NotRequired[bool]
    favourites: NotRequired[list[GuestDish]]
    points: NotRequired[int]
    points_spent: NotRequired[int]
    back_waits: NotRequired[int]
    back_away: NotRequired[int | None]
    since_known: NotRequired[bool]
    orders_before: NotRequired[int]
    last_before: NotRequired[str | None]
    typed: NotRequired[bool]


class TagOffered(TypedDict):
    tag: str
    guests: int  # how many carry it


class GuestsTotals(TypedDict):
    guests: int
    visits: int
    spent: Money
    per_visit: Money | None
    paid: int
    regulars: int
    lapsed: int
    new: int
    points: int
    points_spent: int
    back_waiting: int


class GuestsWaiting(TypedDict):
    """The checks of several guests nobody said who paid: their money counts for no guest yet."""

    checks: int
    net: Money


class GuestsByHand(TypedDict):
    changes: int
    given: int
    taken: int


class _GuestsAbout(TypedDict):
    """What the list and one guest of it both say: the rules of the points, the days read, and what the
    words and the boxes are held to."""

    points: PointsRules
    first: str
    last: str
    days: int
    regular_visits: int
    regular_days: int
    lapsed_days: int
    new_days: int
    now_ms: int
    note_max: int
    tag_max: int
    tags_most: int
    name_max: int
    email_max: int
    address_max: int


class Guests(_GuestsAbout):
    """`GET /reports/guests`."""

    guests: list[GuestRow]
    tagged: list[GuestRow]
    before: list[GuestBefore]
    tags: list[TagOffered]
    totals: GuestsTotals
    waiting: GuestsWaiting
    points_by_hand: GuestsByHand


class PointsNext(TypedDict):
    """Of a guest's points, the ones that stop counting first."""

    points: int
    until: str


class HandChange(TypedDict):
    """A change a manager made to a guest's points by hand (`pos.point_changes`)."""

    id: str
    phone: str
    points: int  # less than nothing: taken
    reason: str
    by: str
    at_ms: int
    day: str


class GuestHandChange(HandChange):
    until: str | None  # of points given: the last day they count
    gone: bool


class GuestVisit(TypedDict):
    order_id: str
    order_no: int | None
    day: str
    opened_ms: int
    kind: str
    net: Money
    paid: bool
    waits: bool
    guests: int
    table: str  # "" for an order with none
    points: int
    points_why: str
    points_first: int
    points_back: int
    points_times: Number | None
    points_spent: int
    dishes: list[GuestDish]


class TypedDetail(TypedDict):
    """One thing a manager typed about a guest by hand (`pos.guest_details`)."""

    said: str  # "" for a box that was emptied
    by: str
    at_ms: int


class GuestTyped(TypedDict):
    name: NotRequired[TypedDetail]
    email: NotRequired[TypedDetail]
    address: NotRequired[TypedDetail]


class GuestClosely(_GuestsAbout):
    """`GET /reports/guests/{phone}`, and the answer to a change of their points by hand."""

    guest: GuestRow
    points_next: PointsNext | None
    points_changes: list[GuestHandChange]
    note_by: str
    note_ms: int | None
    tags_by: str
    tags_ms: int | None
    latest: list[GuestVisit]
    email: str
    address: str
    typed: GuestTyped


class GuestKept(TypedDict):
    """`PUT /reports/guests/{phone}`: the note and the tags as they are kept now. Where the save said
    `details`, how the guest is reached now and their row of the list beside: `guest` is null where the list
    has nobody at the number, and left out where the reading failed after the write."""

    phone: str
    note: str
    note_by: str
    note_ms: int | None
    tags: list[str]
    tags_by: str
    tags_ms: int | None
    email: NotRequired[str]
    address: NotRequired[str]
    typed: NotRequired[GuestTyped]
    guest: NotRequired[GuestRow | None]


class PointsByHand(TypedDict):
    """`GET /reports/guests/points`."""

    first: str
    last: str
    now_ms: int
    changes: list[HandChange]
    more: bool
    given: int
    taken: int
    most: int
    reason_max: int


class TagsOffered(TypedDict):
    """`GET /reports/guests/tags`."""

    tags: list[TagOffered]
    tag_max: int
    tags_most: int
    phone: str  # "" where none was asked about
    carried: list[str]
    tags_by: str
    tags_ms: int | None


class PayingGuest(TypedDict):
    key: str
    name: str
    phone: str
    typed: bool  # the number typed on the check
    pays: bool


class GuestsCheck(TypedDict):
    """A check with every guest of it and which of them its money counts for
    (`GET` and `POST /reports/guests/payers/{order_id}`, and each check of the list of those that wait)."""

    order_id: str
    order_no: int | None
    table: str
    day: str
    opened_ms: int
    kind: str
    net: Money
    guests: list[PayingGuest]
    waits: bool
    said_by: str


class PayersWaiting(TypedDict):
    """`GET /reports/guests/payers`."""

    first: str
    last: str
    now_ms: int
    checks: list[GuestsCheck]


SeatedOnCheck = TypedDict(
    "SeatedOnCheck",
    {
        "from": Literal["reservation", "waitlist"],
        "name": str,
        "size": int,
        "note": str,
        "tags": list[str],
        "key": str,
        "listed": bool,
        "pays": bool,
        "points": int | None,
        "back_due": int,
        "first_due": int,
    },
)
"""A party the host sat down on a check, as whoever serves the table is told it: no number."""


class Seated(TypedDict):
    """`GET /orders/{order_id}/seated`, and the answer to `POST /orders/{order_id}/payer`."""

    order_id: str
    parties: list[SeatedOnCheck]
    tags: list[str]
    payer: bool


class TableTags(TypedDict):
    """`GET /orders/{order_id}/tags`."""

    order_id: str
    tags: list[str]


class SpendMost(TypedDict):
    points: int
    amount: Money


class SpendSpent(TypedDict):
    discount_id: str
    points: int
    amount: Money


class RewardListed(TypedDict):
    id: str
    name: str
    size: str
    points: int


class RewardLine(TypedDict):
    """A dish of the check that can be traded for points now; `short` is how many points are missing."""

    reward: str
    line_id: str
    name: str
    points: int
    amount: Money
    short: int


class RewardHad(TypedDict):
    discount_id: str
    reward: str
    line_id: str
    name: str
    points: int
    amount: Money


class RewardOffers(TypedDict):
    on: bool
    pin: bool
    listed: list[RewardListed]
    points: int | None
    lines: list[RewardLine]
    had: list[RewardHad]
    why: str


class Spendable(TypedDict):
    """`GET /orders/{order_id}/points`: what a screen asks before it offers to spend points on a check."""

    order_id: str
    on: bool
    worth: Number
    alcohol: bool
    pin: bool
    guest: bool
    points: int | None
    most: SpendMost
    spent: SpendSpent | None
    why: str
    rewards: RewardOffers


__all__ = [
    "GuestClosely",
    "GuestKept",
    "GuestRow",
    "GuestVisit",
    "Guests",
    "GuestsCheck",
    "PayersWaiting",
    "PointsByHand",
    "Seated",
    "Spendable",
    "TableTags",
    "TagsOffered",
]
