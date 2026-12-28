"""The location's settings as the hub says them: the ones that belong to no one part of the restaurant
(`pos.api.settings`), the restaurant's own details (`pos.api.restaurant`), and the switches of signing in
(`pos.api.faces`) and of the desk phones (`pos.api.phones`).

A setting answers the same to whoever reads it and to the manager who just saved it, so each is declared
once, as what is kept. The settings of one part of the restaurant are declared with that part (the floor
plan with the floor, the printers with the printing, the points with the guests).

What is kept is what its `clean_*` left when it was saved, over the defaults of today
(`pos.settings.DEFAULTS`)."""

from __future__ import annotations

from typing import Literal, TypedDict


class FoodCostKept(TypedDict):
    """The food cost to aim for, all that the hub keeps of it (docs/food-cost-aim.md): what `GET
    /settings/food_cost` answers, and every call that changes any of it."""

    aim_percent: int | None  # the hundredths of its price a dish may cost to make; null where nobody set one
    categories: dict[str, int]  # the categories that aim for one of their own, by code
    dishes: dict[str, int]  # the dishes that do, by code


class QuoteMinutes(TypedDict):
    counter: int
    phone: int
    online: int
    delivery: int
    catering: int  # how long before its time the kitchen gets the ticket


class QuoteBigOrders(TypedDict):
    dishes: int  # 0 is off
    minutes: int


class RushNow(TypedDict):
    minutes: int
    until: int  # ms
    by: str


class QuotesKept(TypedDict):
    """`GET` and `PUT /settings/quotes`, and `PUT /settings/rush`: the minutes each channel promises, with
    the rush that is on now and what this hub can do with a to-go order."""

    minutes: QuoteMinutes
    pay_at_pickup: list[str]  # channels
    big_orders: QuoteBigOrders
    presets: list[int]
    rush: RushNow | None  # null when none is on
    delivers: bool
    emails: bool


class NamedById(TypedDict):
    """One of a short list a manager keeps: a course, a reason for a void, a thing for the bag."""

    id: str
    name: str


class CoursingKept(TypedDict):
    """`GET` and `PUT /settings/coursing`."""

    enabled: bool
    default: str | None  # the id of the course a dish goes to when its category names none
    courses: list[NamedById]
    # Whether the menu serves a dish in one of these courses (docs/own-course.md): a table's check then opens
    # with no course picked and each dish goes to its own. Not kept: the hub reads it off the menu each time.
    by_dish: bool


class SeatsKept(TypedDict):
    """`GET` and `PUT /settings/seats`."""

    enabled: bool


class PinEntryKept(TypedDict):
    """`GET` and `PUT /settings/pin_entry`."""

    auto_confirm: bool


class TextPreviewsKept(TypedDict):
    """`GET` and `PUT /settings/text_previews`."""

    links: bool
    maps: bool


class VoidsKept(TypedDict):
    """`GET` and `PUT /settings/voids`."""

    approval: str  # manager | none
    reasons: list[NamedById]
    unpaid_reasons: list[NamedById]  # for a check closed with money owed


class TimeClockKept(TypedDict):
    """`GET` and `PUT /settings/time_clock`."""

    enabled: bool
    breaks_paid: bool
    week_starts: str  # mon | sun


class BagKept(TypedDict):
    """`GET` and `PUT /settings/bag`."""

    enabled: bool
    question: str
    choices: list[NamedById]


class CentRoundingKept(TypedDict):
    """`GET` and `PUT /settings/cent_rounding`: the rule a new order's check rounds to the cent by."""

    rule: Literal["half_up", "half_down", "half_away_from_zero", "half_toward_zero", "half_even", "ceiling", "floor"]
    rules: list[str]  # every rule this hub knows, in the order a screen lists them
    standard: str  # the one every check went by before there was a choice


class KitchenNotesKept(TypedDict):
    """`GET` and `PUT /settings/kitchen_notes`."""

    notes: list[str]


class PowerAbout(TypedDict):
    id: str
    about: str
    session: bool  # held for as long as the person is signed in, not asked for each time


class PowersKept(TypedDict):
    """`GET` and `PUT /settings/powers`: who may do what, with what a screen needs to draw the table."""

    roles: dict[str, list[str]]  # for each power by its id, the roles it is handed to
    powers: list[PowerAbout]
    handed: list[str]  # the roles a power can be handed to
    always: list[str]  # the roles that hold every power


class RestaurantKept(TypedDict):
    """`GET` and `PUT /settings/restaurant`: the details as the papers print them. `saved` is false until a
    manager has saved them once."""

    name: str
    address: list[str]
    phone: str
    fax: str
    email: str
    website: str
    hours: list[str]
    saved: bool


class FacesKept(TypedDict):
    """`GET` and `PUT /settings/faces`."""

    enabled: bool


class PresenceKept(TypedDict):
    """`GET` and `PUT /settings/presence`."""

    switch: bool
    away_seconds: int


class DeskPhoneLink(TypedDict):
    extension: str
    device: str


class DeskPhonesKept(TypedDict):
    """`GET` and `PUT /settings/desk_phones`."""

    links: list[DeskPhoneLink]


__all__ = [
    "BagKept",
    "CentRoundingKept",
    "CoursingKept",
    "DeskPhonesKept",
    "FacesKept",
    "FoodCostKept",
    "KitchenNotesKept",
    "PinEntryKept",
    "PowersKept",
    "PresenceKept",
    "QuotesKept",
    "RestaurantKept",
    "SeatsKept",
    "TextPreviewsKept",
    "TimeClockKept",
    "VoidsKept",
]
