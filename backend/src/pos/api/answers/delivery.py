"""Delivery's settings as the hub says them (`pos.api.delivery`, `pos.api.addresses`, docs/delivery.md): the
fee, the map services asked how far a delivery goes, the drive as it is right now, and the list of
addresses while typing.

Each answers the same to whoever reads it and to the manager who just saved it, and is declared once: what
is kept, with what the hub knows of itself beside it (whether it has a map service, how many lookups are
left)."""

from __future__ import annotations

from typing import TypedDict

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
