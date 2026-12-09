"""Deliveries on the wire: what one costs, how far it goes, and the map services that say so. The fee's rules
are `pos.orders.delivery_fee`, the map services `pos.maps`; these are the calls.

- `GET` and `PUT /settings/delivery_fee`: whether a fee is charged, what it goes by, the prices, the
  restaurant's own address.
- `GET` and `PUT /settings/drive_lookups`: which map services are asked the distance and the drive right now,
  and in which order.
- `GET` and `PUT /settings/live_drive`: whether a delivery for now is promised by the roads as they are.
- `POST /delivery/distance` `{address, phone, fresh, via, now}`: how far an address is and the band of the fee
  it falls in. 409 `no_lookup`, 424 `lookup_failed`; never a 5xx for a map service that gave nothing.
- `GET /maps/status`: how the hub stands with its map services, for `hubctl maps status`.

A `PUT` wants a manager's token. The list of addresses under a box that is being typed in is
`pos.api.addresses`.
"""

from __future__ import annotations

from collections.abc import Mapping
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, Field

from ..addresses import order_of
from ..customers import saved_trip
from ..maps import (
    ADDRESS_MAX,
    PURPOSES,
    LookupFailed,
    Lookups,
    Trip,
    clean_drive_lookups,
    clean_live_drive,
    credit_of,
    may_keep,
    origin_mark,
    turned_on,
)
from ..orders.delivery_fee import band_for, clean_delivery_fee
from ..settings import SettingStore
from .answers import gives
from .answers.delivery import DeliveryFeeKept, DistanceFound, DriveLookupsKept, LiveDriveKept, MapsStatus
from .auth import a_manager
from .settings import write_setting

if TYPE_CHECKING:
    from ..addresses import Suggester
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore


class FeeBandIn(BaseModel):
    up_to: float | str = Field(description="how far the band reaches: miles to a hundredth, or whole minutes")
    fee: float | str = Field(description="what a delivery within it costs, in dollars and cents")


class DeliveryFeeIn(BaseModel):
    """What a delivery costs the customer: whether a fee is charged, what it goes by and the prices."""

    enabled: bool = False
    by: str = Field("miles", description="miles: by how far it goes; minutes: by how long the drive is")
    bands: list[FeeBandIn] = Field(default_factory=list, max_length=20)
    taxed: bool = Field(False, description="whether sales tax is charged on the fee")
    origin: str | None = Field(
        None,
        max_length=1000,
        description="the restaurant's own address, where a looked-up distance starts; left out: kept as it is",
    )
    custom: bool | None = Field(
        None,
        description="whether the fee of a delivery further than the last band may be typed; left out: kept as it is",
    )


class DistanceIn(BaseModel):
    address: str = Field(max_length=1000, description="where a delivery goes, as it was typed")
    phone: str = Field(
        "",
        max_length=40,
        description="the customer's number, to read the distance off their own earlier order; it stays on the hub",
    )
    fresh: bool = Field(False, description="ask the map service even when the customer's earlier order says how far")
    via: str = Field(
        "",
        max_length=24,
        description="the one map service to ask, by name, to try its key out; nothing saved or remembered answers",
    )
    now: bool = Field(
        False,
        description="the delivery is for now: also say how long the drive is at this minute, where that is turned on",
    )


class LiveDriveIn(BaseModel):
    """Live traffic for deliveries: whether a delivery for now is promised by the roads as they are."""

    enabled: bool = False
    before: int = Field(25, description="minutes for the cooking and getting the order out of the door")


class LookupServicesIn(BaseModel):
    """The map services asked one thing: which of them, and in which order. One that is left out stays as it
    is, and so does the order."""

    geocodio: bool | None = None
    google: bool | None = None
    mapbox: bool | None = None
    azure: bool | None = None
    order: list[str] | None = Field(
        None, max_length=8, description="the services' names in the order they are asked, each once"
    )


class DriveLookupsIn(BaseModel):
    """Who is asked how far a delivery goes, and who the drive right now. One that is left out stays as it is."""

    distance: LookupServicesIn | None = None
    traffic: LookupServicesIn | None = None


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    lookups: Lookups
    settings: SettingStore
    store: OpStore | PgOpStore
    suggester: Suggester


def add_delivery(app: FastAPI) -> None:
    """The delivery fee, the map services and live traffic as settings, `POST /delivery/distance` and
    `GET /maps/status`."""
    hub: Needs = app.state

    def delivery_fee_now(setting: Mapping[str, Any] | None = None) -> dict[str, Any]:
        """The fee's setting as a screen is told it: with `maps`, whether this hub has a map service to ask,
        `lookup`, whether a delivery's distance is looked up (a service, and the restaurant's own address
        to start from), and `services`, the names of the hub's map services in the order they are asked."""
        settings: SettingStore = hub.settings
        told = dict(setting if setting is not None else settings.get("delivery_fee"))
        asked = asking("distance")
        return {
            **told,
            "maps": bool(asked),
            "lookup": bool(asked) and bool(told.get("origin")),
            "services": asked,
            "live": live_drive_now()["live"] and bool(asked),
        }

    def asking(purpose: str) -> list[str]:
        """The map services this hub asks for a purpose (`distance` or `traffic`), in the order it asks them:
        the ones the location has turned on that the hub has a key for, as the location ordered them. One the
        setting has no name for (a hub set up with another service) is asked where it stands among them."""
        settings: SettingStore = hub.settings
        lookups: Lookups = hub.lookups
        has = lookups.traffics if purpose == "traffic" else lookups.names
        named = iter([name for name in turned_on(settings.get("drive_lookups"), purpose) if name in has])
        places = [name if name not in PURPOSES[purpose] else next(named, None) for name in has]
        return [name for name in places if name is not None]

    def drive_lookups_now(setting: Mapping[str, Any] | None = None) -> dict[str, Any]:
        """Who is asked how far a delivery goes and who the drive right now, as a screen is told it: under
        `distance` and under `traffic`, `order` and `services`, every service of that kind in the order they
        are asked, each with whether it is turned on, whether the hub has its key, and how many of its
        day's lookups are left (`Lookups.standing`)."""
        settings: SettingStore = hub.settings
        lookups: Lookups = hub.lookups
        told = setting if setting is not None else settings.get("drive_lookups")
        return {
            purpose: {
                "order": [one["name"] for one in standing],
                "services": standing,
            }
            for purpose in PURPOSES
            for standing in [lookups.standing(purpose, told)]
        }

    @app.get("/settings/drive_lookups", responses=gives(DriveLookupsKept))
    def read_drive_lookups() -> dict[str, Any]:
        """Which map services are asked how far a delivery goes (`distance`) and how long the drive is right
        now (`traffic`), in the order they are asked: the first that is turned on and has a key, and the next
        one only when the one before it gives nothing. Each service says `on`, `key`, `asks` (both), and how
        today went: `asked_today`, `daily_most` and `left`. The hub counts by the day, on its own; a service
        does not say what its account has left."""
        return drive_lookups_now()

    @app.put("/settings/drive_lookups", dependencies=[Depends(a_manager)], responses=gives(DriveLookupsKept))
    def write_drive_lookups(body: DriveLookupsIn) -> dict[str, Any]:
        """A manager turns a service on or off for the distance or for the drive right now, and puts them in
        the order they are asked. One that is left out stays as it is. The next delivery is looked up by it."""
        settings: SettingStore = hub.settings
        had = settings.get("drive_lookups")
        sent = body.model_dump(exclude_none=True)
        wanted = {purpose: {**(had.get(purpose) or {}), **(sent.get(purpose) or {})} for purpose in PURPOSES}
        return drive_lookups_now(write_setting(app, "drive_lookups", wanted, clean_drive_lookups))

    def live_drive_now(setting: Mapping[str, Any] | None = None) -> dict[str, Any]:
        """Live traffic's setting as a screen is told it: with `traffic`, whether this hub has a map service
        that knows the roads right now, `origin`, whether the restaurant's own address is set (the fee's
        setting holds it), and `live`, whether a delivery for now is promised by the roads as they are:
        turned on, with both."""
        settings: SettingStore = hub.settings
        told = dict(setting if setting is not None else settings.get("live_drive"))
        traffic = bool(asking("traffic"))
        origin = bool(settings.get("delivery_fee").get("origin"))
        return {
            **told,
            "traffic": traffic,
            "origin": origin,
            "live": told.get("enabled") is True and traffic and origin,
        }

    @app.get("/settings/live_drive", responses=gives(LiveDriveKept))
    def read_live_drive() -> dict[str, Any]:
        """Live traffic for deliveries: `enabled`, whether a manager turned it on, and `before`, the minutes
        for the cooking and getting an order out of the door. Where it is on, a delivery for now is promised
        `before` and the drive as it is at this minute (`drive_now` in the answer of `POST
        /delivery/distance`), in place of the minutes set for Delivery. `traffic` says whether this hub has
        a map service that knows the roads right now, `origin` whether the restaurant's own address is set,
        and `live` whether all three hold. The delivery fee never goes by it."""
        return live_drive_now()

    @app.put("/settings/live_drive", dependencies=[Depends(a_manager)], responses=gives(LiveDriveKept))
    def write_live_drive(body: LiveDriveIn) -> dict[str, Any]:
        """A manager turns live traffic on or off and says how long the kitchen needs before the drive. Orders
        already taken keep the time they were promised."""
        return live_drive_now(write_setting(app, "live_drive", body.model_dump(), clean_live_drive))

    @app.get("/settings/delivery_fee", responses=gives(DeliveryFeeKept))
    def read_delivery_fee() -> dict[str, Any]:
        """What a delivery costs the customer: `enabled`, whether a fee is charged at all; `by`, whether it
        goes by `miles` or by the `minutes` of the drive; `bands`, the prices in order of how far they
        reach, each `{up_to, fee}`; `taxed`, whether sales tax is charged on it; `origin`, the restaurant's
        own address; `custom`, whether whoever takes an order may type the fee of a delivery that goes further
        than the last band reaches. The band picked for an order is its `delivery_fee` field
        (`pos.orders.delivery_fee`): a screen names the band and the hub fills in what it costs, or, for such
        a delivery, says the amount that was typed. `maps` says whether this hub has a map
        service, and `lookup` whether a form may ask how far an address is (`POST /delivery/distance`)."""
        return delivery_fee_now()

    @app.put("/settings/delivery_fee", dependencies=[Depends(a_manager)], responses=gives(DeliveryFeeKept))
    def write_delivery_fee(body: DeliveryFeeIn) -> dict[str, Any]:
        """A manager turns the fee on or off, says what it goes by and lists the prices. Orders already taken
        keep the fee they were given; every screen offers the new prices from its next delivery. An app
        older than the lookup says no `origin`, and the one that is stored stays; so does `custom` (whether
        the fee of a delivery further than the last band may be typed) from an app older than that."""
        data = body.model_dump()
        settings: SettingStore = hub.settings
        if data["origin"] is None:
            data["origin"] = settings.get("delivery_fee").get("origin") or ""
        if data["custom"] is None:
            data["custom"] = settings.get("delivery_fee").get("custom") is not False
        return delivery_fee_now(write_setting(app, "delivery_fee", data, clean_delivery_fee))

    @app.post("/delivery/distance", responses=gives(DistanceFound))
    def delivery_distance(body: DistanceIn) -> dict[str, Any]:
        """How far a delivery's address is from the restaurant, asked of the hub's map service
        (`pos.maps`), and the band of the fee it falls in: `miles` (along the road, to a hundredth), `minutes`
        (the usual drive), `by` (what the fee goes by here), `band` (`{up_to, fee}`, or null) and `beyond`
        (true when the address is further than the last band reaches). The form picks that band, and whoever
        takes the order can still tap another. For an address beyond them all the form asks for the fee to be
        typed, where the location allows that (`custom` in the setting).

        A customer who had a delivery brought to this address before is not asked about again: with their
        `phone`, the figures are read off that order (`pos.customers.saved_trip`) and `saved` is true.
        `fresh` asks the service all the same. `service` (who measured it) and `from` (the mark of the
        restaurant's address it was measured from) go back to the hub with the pick, in `measured`, which
        is how the figures get onto the order for the next time.

        Where the hub has a second service, it is asked when the first gives no distance. `credit` is what
        that service's terms want shown beside its figures ("Google Maps"), or null. `keep` is false for
        figures of a service whose terms do not let them be kept: a screen shows them, picks the price by
        them and does not send them back, and they are not put on the order whatever a screen sends. `via`
        names the one service to ask, for `hubctl maps test`.

        The services are asked in the order the location set (`/settings/drive_lookups`), the ones it has
        turned on. `title` is what a screen calls the one that measured it, and `left` of `daily_most` how
        many of its day's lookups it has left by the hub's own count, for the badge beside the figures
        (both null where the hub has no key for it now).

        `now` says the delivery is for now. Where live traffic is turned on (`/settings/live_drive`), the
        answer then carries `drive_now`: `{minutes, before, credit, service, title, left, daily_most}`, the
        drive as the roads are at this minute, the minutes the kitchen needs before it, the name to show
        beside the figure, and who said it with what it has left today; or null
        when nobody could say, which is no failure: the delivery is promised its usual minutes. It is asked
        beside the distance, never remembered, and never kept. The band and the fee do not go by it.

        Only the two addresses go to the service: no name, no phone number, nothing of the order. The
        number is used on the hub alone. 409 `no_lookup` when this hub has no map service that is turned on
        or no address of its own to start from; 424 `lookup_failed`, with a `reason` and words for the form,
        when the service gave no distance. Not a 5xx: the hub itself is well, and a terminal reads a 5xx as
        a hub to turn away from."""
        settings: SettingStore = hub.settings
        lookups: Lookups = hub.lookups
        setting = settings.get("delivery_fee")
        origin = str(setting.get("origin") or "")
        asked = asking("distance")
        via = body.via.strip().lower() or None
        # a key is tried out whether its service is turned on or not
        if not (asked or via in lookups.names) or not origin:
            raise HTTPException(
                409,
                {
                    "error": "no_lookup",
                    "message": "the restaurant's own address is not set (Location, Delivery fee)"
                    if asked or via in lookups.names
                    else "no map service is turned on for the distance (Location, Delivery fee)"
                    if lookups.ready
                    else "this hub has no map service to ask",
                },
            )
        address = " ".join(body.address.split())
        if not address or len(address) > ADDRESS_MAX:
            raise HTTPException(422, {"error": "bad_value", "message": "an address of at most 200 letters"})
        if via is not None and via not in lookups.names:
            raise HTTPException(422, {"error": "bad_value", "message": f"this hub has no map service {via!r}"})
        mark = origin_mark(origin)
        live = settings.get("live_drive")
        waiting = (
            lookups.drive_ahead(origin, address, among=asking("traffic"))
            if body.now and live.get("enabled") is True and not via
            else None
        )
        kept = None if body.fresh or via else saved_trip(hub.store, body.phone, address, mark)
        if kept is not None:
            trip = Trip(Decimal(kept["miles"]), kept["minutes"], kept["service"])
            lookups.spared()
        else:
            try:
                trip = lookups.trip(origin, address, via=via, among=asked)
            except LookupFailed as err:
                raise HTTPException(424, {"error": "lookup_failed", "reason": err.reason, "message": str(err)}) from err
        band = band_for(setting, trip.miles, trip.minutes)
        charged = setting.get("enabled") is True and bool(setting.get("bands"))
        drive = waiting() if waiting is not None else None
        return {
            **trip.as_json(),
            "by": setting.get("by"),
            "band": band,
            "beyond": charged and band is None,
            "service": trip.service,
            "credit": credit_of(trip.service),
            "keep": may_keep(trip.service),
            "from": mark,
            "saved": kept is not None,
            # for the badge beside the figures: what a screen calls who measured it, and how many of its day's
            # lookups are left
            **lookups.left("distance", trip.service),
            "drive_now": None
            if drive is None
            else {
                "minutes": drive.minutes,
                "before": live.get("before"),
                "credit": credit_of(drive.service),
                "service": drive.service,
                **lookups.left("traffic", drive.service),
            },
        }

    @app.get("/maps/status", responses=gives(MapsStatus))
    def maps_status() -> dict[str, Any]:
        """For `hubctl maps status`: whether the hub has a map service, whether the restaurant's own address
        is set, and how often the service was asked today; the same of a second service under `fallback`, and
        under `traffic` how often the drive right now was asked and whether live traffic is turned on; under
        `suggests`, of each map service the list of addresses can ask, in the order they are asked: how often
        it was asked this month and today, the most it is asked in a month, and whether a manager turned it
        on (`enabled`); and under `suggest` the first of those (None on a hub with no key for any). No
        address is in it."""
        settings: SettingStore = hub.settings
        lookups: Lookups = hub.lookups
        status = lookups.status()
        live = settings.get("live_drive").get("enabled") is True
        for roads in status["traffics"]:  # `traffic` is the first of them
            roads["enabled"] = live
        looked = settings.get("drive_lookups")
        # every service there is for each, in the order the location asks them, with whether it is turned on
        status["distance"] = lookups.standing("distance", looked)
        status["drive_now"] = lookups.standing("traffic", looked)
        status["live"] = live
        turned_on = settings.get("address_list")
        order = order_of(turned_on)
        listings = sorted(hub.suggester.statuses(), key=lambda listing: order.index(listing["service"]))
        for listing in listings:
            listing["enabled"] = turned_on.get(listing["service"]) is True
        return {
            **status,
            "origin_set": bool(settings.get("delivery_fee").get("origin")),
            "suggest": listings[0] if listings else None,
            "suggests": listings,
        }
