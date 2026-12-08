"""Delivery's settings as the hub says them (`pos.api.delivery`, `pos.api.addresses`, docs/delivery.md): the
fee, the map services asked how far a delivery goes, the drive as it is right now, and the list of
addresses while typing.

Each answers the same to whoever reads it and to the manager who just saved it, and is declared once: what
is kept, with what the hub knows of itself beside it (whether it has a map service, how many lookups are
left)."""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Money, Number


class FeeBandPrice(TypedDict):
    """A band of the delivery fee and what it costs: how far it reaches, and the fee up to there."""

    up_to: Number  # miles to a hundredth, or whole minutes
    fee: Money


class DeliveryFeeKept(TypedDict):
    """`GET` and `PUT /settings/delivery_fee`."""

    enabled: bool
    by: str  # miles | minutes
    bands: list[FeeBandPrice]  # in order of how far they reach
    taxed: bool
    origin: str  # the restaurant's own address; "" until it is typed
    custom: bool  # the fee of a delivery further than the last band may be typed
    maps: bool  # this hub has a map service to ask
    lookup: bool  # and the restaurant's address to start from
    services: list[str]  # the map services asked how far, in the order they are asked
    live: bool  # a delivery for now is promised by the roads as they are


class MapService(TypedDict):
    """A map service as it stands for one purpose (`pos.maps.Lookups.standing`). The last four are null
    where the hub has no key for it."""

    name: str
    title: str
    credit: str | None  # the words its terms want beside its figures
    on: bool
    key: bool
    asks: bool  # on, and the hub has its key
    asked_today: int
    failed_today: int
    daily_most: int | None
    left: int | None
    last_failure: str | None  # refused | unreachable | limit
    failing: str | None  # null once it answered again


class MapServices(TypedDict):
    order: list[str]
    services: list[MapService]


class DriveLookupsKept(TypedDict):
    """`GET` and `PUT /settings/drive_lookups`: who is asked how far a delivery goes, and who the drive right
    now."""

    distance: MapServices
    traffic: MapServices


class LiveDriveKept(TypedDict):
    """`GET` and `PUT /settings/live_drive`."""

    enabled: bool
    before: int  # minutes for the cooking and getting an order out of the door
    traffic: bool  # this hub has a map service that knows the roads right now
    origin: bool  # the restaurant's own address is set
    live: bool  # turned on, with both


class AddressService(TypedDict):
    """A map service as it stands for the list of addresses."""

    name: str
    title: str
    credit: str
    on: bool
    key: bool
    asks: bool
    left: int | None  # askings left for the month; null where the hub has no key
    monthly_most: int
    used_up: bool
    resting: bool  # it gave no answer a moment ago, and the next one is asked meanwhile


class AddressListKept(TypedDict):
    """`GET` and `PUT /settings/address_list`. `service`, `asks` and `credit` say of Google alone what
    `services` says of each: an app from before there were several reads those."""

    google: bool
    mapbox: bool
    azure: bool
    near_miles: float
    order: list[str]
    origin_set: bool
    service: bool
    asks: bool
    credit: str
    services: list[AddressService]


class AddressListTried(TypedDict):
    """`POST /settings/address_list/try`: how one asking of a service went."""

    ok: bool
    found: int
    reason: str | None  # refused | limit | unreachable; null when it went well
    message: str  # words for the manager; "" when it went well
    service: str
    left: int


__all__ = ["AddressListKept", "AddressListTried", "DeliveryFeeKept", "DriveLookupsKept", "LiveDriveKept"]


class AddressParts(TypedDict):
    """An address in the parts a form asks for (`pos.addresses.Parts`). A part nobody said is empty."""

    street: str
    unit: str
    city: str
    state: str  # by its two letters
    zip: str


AddressSuggestion = TypedDict(
    "AddressSuggestion",
    {
        "address": str,  # what a tap puts in the box
        "main": str,  # the same in two parts, where they are told apart
        "rest": str,
        "from": str,  # customer | orders | the map service that answered
        "parts": NotRequired[AddressParts],  # where the service said town, state and ZIP each by itself
        "ref": NotRequired[str],  # the service's own name for the place, where one more asking gives a part
    },
)
"""One line of a list of addresses (`pos.addresses.Suggestion`)."""


class AddressesSuggested(TypedDict):
    """`POST /addresses/suggest`: at most six, in the order a screen lists them. The last five say who
    answered and how much of its month is left, and are null for a list of the restaurant's own addresses."""

    typed: str
    suggestions: list[AddressSuggestion]
    credit: str | None
    service: str | None
    title: str | None
    left: int | None
    monthly_most: int | None


class AddressWhole(TypedDict):
    """`POST /addresses/whole`: the parts of one address a map service listed, or null: a service that is
    turned off or does not answer is no error, and the form keeps what the line said."""

    parts: AddressParts | None


class DriveNow(TypedDict):
    """The drive as the roads are at this minute, and who said so."""

    minutes: int
    before: int  # the minutes the kitchen needs before it
    credit: str | None
    service: str
    title: str | None
    left: int | None  # of its day's lookups
    daily_most: int | None


DistanceFound = TypedDict(
    "DistanceFound",
    {
        "miles": Number,  # along the road, to a hundredth
        "minutes": int,  # the usual drive
        "by": str,  # miles | minutes: what the fee goes by here
        "band": FeeBandPrice | None,  # the band of the fee it falls in
        "beyond": bool,  # further than the last band reaches
        "service": str,  # who measured it
        "credit": str | None,
        "keep": bool,  # false for figures of a service whose terms do not let them be kept
        "from": str,  # the mark of the restaurant's address it was measured from
        "saved": bool,  # read off an earlier order of the customer's, and nobody was asked
        "title": str | None,
        "left": int | None,
        "daily_most": int | None,
        "drive_now": DriveNow | None,  # null when the delivery is not for now, or nobody could say
    },
)
"""`POST /delivery/distance`: how far a delivery's address is from the restaurant."""


class LookupsToday(TypedDict):
    """How a map service was asked today for one purpose (`pos.maps._Asked.status`)."""

    service: str
    asked_today: int
    failed_today: int
    daily_most: int
    left: int
    last_failure: str | None


class TrafficToday(LookupsToday):
    enabled: bool  # live traffic is turned on


class ListingMonth(TypedDict):
    """A map service as the list of addresses asks it (`pos.addresses.Suggester.statuses`)."""

    service: str
    asked_month: int
    monthly_most: int
    left: int
    asked_today: int
    failed_today: int
    last_failure: str | None
    placed: bool  # it knows where the restaurant stands
    resting: bool
    enabled: bool  # a manager turned it on


class MapsStatus(TypedDict):
    """`GET /maps/status`, for `hubctl maps status`. The first seven say of the first service what
    `fallback` says of the second and `others` of the ones after; `traffic` is the first of `traffics`,
    and `suggest` the first of `suggests`. No address is in it."""

    configured: bool
    service: str | None
    asked_today: int
    failed_today: int
    saved_today: int  # how often a customer's own earlier order spared the asking
    daily_most: int
    last_failure: str | None
    fallback: LookupsToday | None
    others: list[LookupsToday]
    traffic: TrafficToday | None
    traffics: list[TrafficToday]
    distance: list[MapService]  # every service there is for each, in the order the location asks them
    drive_now: list[MapService]
    live: bool
    origin_set: bool
    suggest: ListingMonth | None
    suggests: list[ListingMonth]
