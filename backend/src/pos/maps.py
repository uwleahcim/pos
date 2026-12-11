"""How far a delivery goes, asked of a map service (docs/delivery.md, "Looking the distance up").

The delivery fee goes by miles or by the minutes of the drive (`pos.orders.delivery_fee`), and whoever takes
the order picks the band. With a map service's key on the hub (`POS_MAPS_KEY` in /opt/pos/.env, put there by
`hubctl maps key`) and the restaurant's own address in the fee's setting (`origin`), the hub asks the
service how far a delivery's address is, and the form picks the band for it. Without either, nothing is
asked and the band is tapped by hand, as before. A lookup that fails is said on the form, and the band is
tapped by hand.

What leaves the building: the two addresses, the restaurant's and the delivery's, and nothing else. No
name, no phone number, nothing of the order. An answer is kept in memory for a day so the same address is
not asked twice, and is never written down; the log names no address. The key goes in a header, never in an
address a log could show.

The hub asks at most `POS_MAPS_DAILY` times a day (500 unless set), so a screen gone wrong cannot run up a
bill: past that the form says so and the band is tapped by hand.

A customer who orders again to the same address is not asked about at all: what the map said the last time
is on their own order, beside the fee, and the hub reads it there (`pos.orders.delivery_fee.saved_trip`).
Those figures say which service measured them and carry a mark of the restaurant's address they were measured
from (`origin_mark`), so a restaurant whose address is corrected does not go on charging by the old one.

There may be a second service, asked only when the first gives no distance ("A second map service" in the
guide): Google Maps, with a key of its own (`POS_MAPS_GOOGLE_KEY`, put there by `hubctl maps google`) and
a day's most of its own (`POS_MAPS_GOOGLE_DAILY`, 100 unless set). Google's terms do not let its distances
and drive times be kept, so what it says picks the price and is then gone: it is not remembered for the
day, it does not go onto the order, and a customer measured by it is asked about again the next time
(`may_keep`). Its terms also want its name beside its figures wherever they are shown (`credit_of`).

Google also knows the roads as they are right now ("Live traffic" in the guide). Where a manager turned
that on, a delivery that is for now is promised its cooking and the drive as it is at this minute
(`Lookups.drive_ahead`): one more request to Google, of its dearer kind, at most `POS_MAPS_TRAFFIC_DAILY` a
day (150 unless set). That figure is used for the promise and kept nowhere, and it never touches the fee,
which goes by the usual drive.

Mapbox and Azure Maps can be asked both things as well (`pos.roads`), with the keys the list of addresses
uses, each where a manager turned it on for that ("Which service is asked first" in the guide). The order
the services are asked in, for the distance and for the drive right now, is the location's own
(`drive_lookups` in pos.settings, `turned_on` here): the first that is turned on and has a key, and the
next one only when the one before it gives nothing. Each has a day's most of its own, and a form is told
who answered and how many of its day's lookups are left, for the little badge beside the figures.
"""

from __future__ import annotations

import hashlib
import logging
import os
import threading
import time
from collections import OrderedDict
from collections.abc import Callable, Mapping, Sequence
from concurrent.futures import CancelledError, Future, ThreadPoolExecutor
from concurrent.futures import wait as wait_for
from dataclasses import dataclass, field, replace
from decimal import ROUND_HALF_UP, Decimal, InvalidOperation
from typing import Any, Protocol

import httpx

from . import localtime
from .cleaning import whole

log = logging.getLogger("pos.maps")

ADDRESS_MAX = 200
"""As long as an order's own address may be."""
TIMEOUT_SECONDS = 4.0
"""How long one service is waited for, in all (`_within`). Two of them, one after the other, still answer
inside the nine seconds a form waits for the hub, and somebody is on the phone with a customer meanwhile."""
CHAIN_WAITS = 2
ASKING_MOST = 8
"""How many askings of the map services are on their way at one time, at most, of each kind the hub has (a
figure somebody waits for; what runs behind a form, like the drive right now). There used to be a new
thread for every asking, and with a service that hangs they piled up for as long as it hung. Now such a
service holds this many and no more: an asking that finds none free waits its turn, and one nobody waits
for any more is dropped before it is sent (`Asking`)."""
"""How many such waits all the services asked how far one address is get between them, however many a
location turned on: the form has stopped waiting past that, so nobody else is asked."""
KEEP_SECONDS = 24 * 3600
KEEP_MOST = 500
DAILY_MOST = 500
FALLBACK_DAILY_MOST = 100
"""The most the second service is asked in a day unless set: about 3,000 a month, inside what Google's
price list gave away each month when this was written (10,000 plain routes)."""
TRAFFIC_DAILY_MOST = 150
"""The most the drive right now is asked in a day unless set: about 4,650 a month, inside what Google's
price list gave away each month when this was written (5,000 routes with traffic)."""
OTHER_DAILY_MOST = {"mapbox": 500, "azure": 15}
"""The most Mapbox and Azure Maps are asked how far a delivery goes in a day unless set. Mapbox gave away
100,000 directions a month when this was written, and Azure Maps 1,000 routes (their price lists, read
2026-11-25); the drive right now is counted by itself (`OTHER_TRAFFIC_DAILY_MOST`), and the two together
stay inside those."""
OTHER_TRAFFIC_DAILY_MOST = {"mapbox": 500, "azure": 15}
"""The most each of them is asked the drive right now in a day unless set."""
START_SECONDS = 25 * 86400.0
"""How long where the restaurant stands is remembered, for a service that is asked the drive between two
places and not between two addresses. Geocodio says it, whose answers may be kept."""
START_AGAIN = 3600.0
"""How long after Geocodio did not say where the restaurant stands it is asked again."""
METERS_A_MILE = Decimal("1609.344")
TENTH = Decimal("0.1")
HUNDREDTH = Decimal("0.01")
MILES_MOST = Decimal(1000)
"""An answer further than this is no delivery: the address was read as one somewhere else."""
SECONDS_MOST = Decimal(7 * 86_400)
"""Nor is a drive that takes longer than this, a week: a thousand miles take that at a walking pace. The
number is a service's own, and one of thirty figures could not be brought to minutes at all."""

GEOCODIO = "https://api.geocod.io/v2.1"
GOOGLE = "https://routes.googleapis.com"

NOT_KEPT = frozenset({"google", "mapbox", "azure"})
"""The services whose terms do not let a distance or a drive time be kept. Google's (the Routes API's
policies and the Google Maps Platform Service Specific Terms, read 2026-11-18) allow place IDs to be kept,
and coordinates for thirty days, and nothing else of an answer. Mapbox's and Azure Maps' pages on their
routes say nothing that lets a figure be kept (read 2026-11-25), so theirs are not kept either."""
CREDIT = {"google": "Google Maps", "mapbox": "\u00a9 Mapbox \u00a9 OpenStreetMap", "azure": "Azure Maps"}
"""What a service's terms want shown beside its figures, in these exact words."""
TITLE = {"geocodio": "Geocodio", "google": "Google Maps", "mapbox": "Mapbox", "azure": "Azure Maps"}
"""What a screen calls each service."""
ORDER = ("geocodio", "google", "mapbox", "azure")
"""The services a hub can ask how far a delivery goes, in the order they are asked unless the location
sets another."""
TRAFFIC_ORDER = ("google", "mapbox", "azure")
"""The ones that know the roads as they are right now, in the order they are asked unless set."""
PURPOSES = {"distance": ORDER, "traffic": TRAFFIC_ORDER}
ON_UNLESS_SET = {"distance": frozenset({"geocodio", "google"}), "traffic": frozenset({"google"})}
"""The services that are asked wherever the hub has their key, until a manager turns one off: the ones
that were asked before a location could say. Mapbox and Azure Maps are off until one is turned on, since
that sends a delivery's address to a service nobody chose for it."""

SAID = {
    "not_found": "The map service could not find that address. Check it, or pick the fee by hand.",
    "unreachable": "The map service is not answering. Pick the fee by hand.",
    "refused": "The map service refused the hub's key. Pick the fee by hand, and tell the owner.",
    "limit": "The map service has been asked as often as it may be today. Pick the fee by hand.",
}


@dataclass(frozen=True)
class Trip:
    """A drive from the restaurant to a delivery's address."""

    miles: Decimal  # along the road, to a hundredth: as fine as a band of the fee may be listed
    minutes: int  # the usual drive, to the nearest minute and never less than one
    service: str = field(default="", compare=False)  # who measured it, once `Lookups` knows

    def as_json(self) -> dict[str, Any]:
        return {"miles": miles_text(self.miles), "minutes": self.minutes}


@dataclass(frozen=True)
class Driven:
    """The drive as the roads are at this minute, and who said so."""

    minutes: int
    service: str


def may_keep(service: object) -> bool:
    """Whether a distance this service measured may be kept: on the order, and in the hub's memory for the
    day. Figures that do not say who measured them may not: nobody can tell whose terms they fall under."""
    return isinstance(service, str) and bool(service) and service not in NOT_KEPT


def credit_of(service: object) -> str | None:
    """The words a service's terms want beside its figures on a screen, or None."""
    return CREDIT.get(service) if isinstance(service, str) else None


def order_of(setting: Mapping[str, Any] | None, purpose: str) -> list[str]:
    """The order a location asks the services in for one purpose (`distance`, how far a delivery goes, or
    `traffic`, the drive right now), as its setting has it (`drive_lookups`): the names it gives that are
    services for that, each once, and after them any it leaves out, in the usual order."""
    usual = PURPOSES[purpose]
    told = setting.get(purpose) if setting is not None else None
    given = told.get("order") if isinstance(told, Mapping) else None
    named: list[str] = []
    if isinstance(given, list | tuple):
        for name in given:
            if name in usual and name not in named:
                named.append(name)
    return [*named, *(name for name in usual if name not in named)]


def is_on(setting: Mapping[str, Any] | None, purpose: str, name: str) -> bool:
    """Whether a location has that service turned on for that purpose: what its setting says, and where it
    says nothing, whether the service was asked before a location could say (`ON_UNLESS_SET`)."""
    told = setting.get(purpose) if setting is not None else None
    said = told.get(name) if isinstance(told, Mapping) else None
    return said if isinstance(said, bool) else name in ON_UNLESS_SET[purpose]


def turned_on(setting: Mapping[str, Any] | None, purpose: str) -> list[str]:
    """The services a location asks for one purpose, in the order it asks them."""
    return [name for name in order_of(setting, purpose) if is_on(setting, purpose, name)]


class LookupFailed(Exception):
    """A lookup that gave no distance. `reason` is one of `SAID`; the message is for whoever takes the order.
    `code` is the status the service answered with, where it answered something that was no answer."""

    def __init__(self, reason: str, code: int | None = None) -> None:
        super().__init__(SAID[reason])
        self.reason = reason
        self.code = code


class Maps(Protocol):
    name: str

    def trip(self, origin: str, destination: str) -> Trip:
        """The drive from one address to the other. Raises LookupFailed."""
        ...


def miles_text(miles: Decimal) -> str:
    """Road miles as they are said and kept: to a hundredth, "3.24", and with one figure after the point
    where the hundredths are nothing, "3.2", "3.0", as every distance read before a band could be listed
    finer than a tenth."""
    far = miles.quantize(HUNDREDTH, rounding=ROUND_HALF_UP)
    return format(far.quantize(TENTH) if far == far.quantize(TENTH) else far, "f")


def trip_of(miles: Any, seconds: Any) -> Trip | None:
    """A service's two numbers, read: road miles to a hundredth and the drive in whole minutes. None when
    either is no such number, or is past its most (`MILES_MOST`, `SECONDS_MOST`)."""
    try:
        far = Decimal(str(miles))
        took = Decimal(str(seconds))
    except (InvalidOperation, ValueError):  # no number, or a whole number too long to be written out
        return None
    if isinstance(miles, bool) or isinstance(seconds, bool) or not far.is_finite() or not took.is_finite():
        return None
    if far < 0 or took < 0 or far > MILES_MOST or took > SECONDS_MOST:
        return None
    minutes = int((took / 60).quantize(Decimal(1), rounding=ROUND_HALF_UP))
    return Trip(miles=far.quantize(HUNDREDTH, rounding=ROUND_HALF_UP), minutes=max(1, minutes))


class _NoAddresses(logging.Filter):
    """httpx logs the address of every request it makes, and a lookup's holds two street addresses. One
    filter for every host that is asked so, however many times a key is typed: there used to be one more
    on the log with every new key."""

    hosts: set[str] = set()

    def filter(self, record: logging.LogRecord) -> bool:
        return not any(isinstance(arg, httpx.URL) and arg.host in self.hosts for arg in record.args or ())


_no_addresses = _NoAddresses()


def _quiet(base: str) -> None:
    """Keeps httpx's own line about every request to this service out of the log."""
    _NoAddresses.hosts.add(httpx.URL(base).host)
    logger = logging.getLogger("httpx")
    if _no_addresses not in logger.filters:
        logger.addFilter(_no_addresses)


class Geocodio:
    """Geocodio's distance call (https://www.geocod.io/docs/): one origin, one destination, by road. And its
    plain geocoding of one address (`locate`), for where the restaurant itself stands: its terms let an
    answer be kept and shown or used with anybody's map, which Google's and Mapbox's do not."""

    name = "geocodio"

    def __init__(self, key: str, *, base: str = GEOCODIO, client: httpx.Client | None = None) -> None:
        self._key = key
        self._base = base.rstrip("/")
        self._own = client is None
        self._client = client if client is not None else httpx.Client(timeout=TIMEOUT_SECONDS)
        _quiet(self._base)

    def close(self) -> None:
        """Gives back the connection this one opened for itself, as the hub stops or its key is replaced.
        One that was handed in is whoever handed it in's to close. Closing twice is closing once."""
        if self._own:
            self._client.close()

    def trip(self, origin: str, destination: str) -> Trip:
        try:
            answer = self._client.get(
                f"{self._base}/distance",
                params={"origin": origin, "destinations[]": destination, "mode": "driving"},
                headers={"Authorization": f"Bearer {self._key}"},
            )
        except (httpx.HTTPError, RuntimeError) as err:  # RuntimeError: its connection was closed (`close`)
            log.warning("the map service did not answer (%s)", type(err).__name__)  # its text holds the addresses
            raise LookupFailed("unreachable") from None
        status = answer.status_code
        if status in (401, 403):
            log.warning("the map service refused the key (%d)", status)
            raise LookupFailed("refused")
        if status in (402, 429):
            log.warning("the map service says the account is at its limit (%d)", status)
            raise LookupFailed("limit")
        if status == 422:
            raise LookupFailed("not_found")
        if status >= 400:
            log.warning("the map service answered %d", status)
            raise LookupFailed("unreachable")
        try:
            data = answer.json()
        except ValueError:
            log.warning("the map service's answer could not be read")
            raise LookupFailed("unreachable") from None
        found = _destination(data)
        trip = trip_of(found.get("distance_miles"), found.get("duration_seconds")) if found is not None else None
        if trip is None:
            raise LookupFailed("not_found")
        return trip

    def locate(self, address: str) -> tuple[float, float] | None:
        """Where an address stands, as latitude and longitude: the first place the service reads it as. None
        when it reads it as none. Raises LookupFailed."""
        try:
            answer = self._client.get(
                f"{self._base}/geocode",
                params={"q": address, "limit": "1"},
                headers={"Authorization": f"Bearer {self._key}"},
            )
        except (httpx.HTTPError, RuntimeError) as err:  # RuntimeError: its connection was closed (`close`)
            log.warning("the map service did not answer (%s)", type(err).__name__)  # its text holds the address
            raise LookupFailed("unreachable") from None
        status = answer.status_code
        if status in (401, 403):
            log.warning("the map service refused the key (%d)", status)
            raise LookupFailed("refused")
        if status in (402, 429):
            log.warning("the map service says the account is at its limit (%d)", status)
            raise LookupFailed("limit")
        if status == 422:
            return None
        if status >= 400:
            log.warning("the map service answered %d", status)
            raise LookupFailed("unreachable")
        try:
            data = answer.json()
        except ValueError:
            log.warning("the map service's answer could not be read")
            raise LookupFailed("unreachable") from None
        results = data.get("results") if isinstance(data, Mapping) else None
        first = results[0] if isinstance(results, list) and results and isinstance(results[0], Mapping) else {}
        stands = first.get("location")
        if not isinstance(stands, Mapping):
            return None
        return _point(stands.get("lat"), stands.get("lng"))


def _point(latitude: Any, longitude: Any) -> tuple[float, float] | None:
    """A place on the map as two numbers, or None for anything else."""
    numbers = (latitude, longitude)
    if any(isinstance(one, bool) or not isinstance(one, int | float) for one in numbers):
        return None
    if not (-90 <= latitude <= 90 and -180 <= longitude <= 180):
        return None
    return float(latitude), float(longitude)


class Google:
    """Google's Routes API (https://developers.google.com/maps/documentation/routes): one route by car from
    one address to the other, with no traffic in it (`TRAFFIC_UNAWARE`, the plain kind of request). The two
    addresses go in the body and the key in a header, so neither is in the address of the request, which a
    log could show. Only the length and the time of the route are asked for (the field mask)."""

    name = "google"

    def __init__(self, key: str, *, base: str = GOOGLE, client: httpx.Client | None = None) -> None:
        self._key = key
        self._base = base.rstrip("/")
        self._own = client is None
        self._client = client if client is not None else httpx.Client(timeout=TIMEOUT_SECONDS)

    def close(self) -> None:
        """Gives back the connection this one opened for itself, as the hub stops or its key is replaced.
        One that was handed in is whoever handed it in's to close. Closing twice is closing once."""
        if self._own:
            self._client.close()

    def trip(self, origin: str, destination: str) -> Trip:
        route = self._route(origin, destination, "TRAFFIC_UNAWARE", "routes.distanceMeters,routes.duration")
        trip = _google_trip(route) if route is not None else None
        if trip is None:  # no route between the two: an address read as one overseas, or not read at all
            raise LookupFailed("not_found")
        return trip

    def drive_now(self, origin: str, destination: str) -> int:
        """The minutes of the drive as the roads are at this minute (`TRAFFIC_AWARE`: Google's dearer kind
        of request, and the only thing asked for is the time). Raises LookupFailed."""
        route = self._route(origin, destination, "TRAFFIC_AWARE", "routes.duration")
        minutes = _google_minutes(route.get("duration")) if route is not None else None
        if minutes is None:
            raise LookupFailed("not_found")
        return minutes

    def _route(self, origin: str, destination: str, preference: str, mask: str) -> Mapping[str, Any] | None:
        """The first route Google gives from one address to the other, with the fields the mask names; None
        when it gives none. Raises LookupFailed."""
        try:
            answer = self._client.post(
                f"{self._base}/directions/v2:computeRoutes",
                json={
                    "origin": {"address": origin},
                    "destination": {"address": destination},
                    "travelMode": "DRIVE",
                    "routingPreference": preference,
                    "regionCode": "us",
                },
                headers={"X-Goog-Api-Key": self._key, "X-Goog-FieldMask": mask},
            )
        except (httpx.HTTPError, RuntimeError) as err:  # RuntimeError: its connection was closed (`close`)
            log.warning("the second map service did not answer (%s)", type(err).__name__)
            raise LookupFailed("unreachable") from None
        status = answer.status_code
        if status in (401, 403):  # a wrong key, the Routes API not turned on, or billing not set up
            log.warning("the second map service refused the key (%d)", status)
            raise LookupFailed("refused")
        if status == 429:
            log.warning("the second map service says the account is at its limit (%d)", status)
            raise LookupFailed("limit")
        if status in (400, 404):  # an address it cannot read
            raise LookupFailed("not_found")
        if status >= 400:
            log.warning("the second map service answered %d", status)
            raise LookupFailed("unreachable")
        try:
            data = answer.json()
        except ValueError:
            log.warning("the second map service's answer could not be read")
            raise LookupFailed("unreachable") from None
        routes = data.get("routes") if isinstance(data, Mapping) else None
        return routes[0] if isinstance(routes, list) and routes and isinstance(routes[0], Mapping) else None


def _google_trip(route: Mapping[str, Any]) -> Trip | None:
    """A route's length in meters and its time as "545s", read. A length of nothing is left out of the
    answer altogether, as every zero is."""
    took = route.get("duration")
    if not isinstance(took, str) or not took.endswith("s"):
        return None
    meters = route.get("distanceMeters", 0)
    if isinstance(meters, bool) or not isinstance(meters, int | float):
        return None
    return trip_of(Decimal(str(meters)) / METERS_A_MILE, took[:-1])


def _destination(data: Any) -> Mapping[str, Any] | None:
    """The one destination of an answer: the first of its `destinations`, or the answer itself where the
    numbers stand at the top."""
    if not isinstance(data, Mapping):
        return None
    listed = data.get("destinations")
    if isinstance(listed, list) and listed and isinstance(listed[0], Mapping):
        return listed[0]
    return data if "distance_miles" in data else None


def plain_address(address: str) -> str:
    """An address as two spellings of it compare: the case and the spaces aside."""
    return " ".join(address.split()).casefold()


def origin_mark(origin: str) -> str:
    """A short mark of the address deliveries start from, kept beside a distance measured from it. A
    distance measured from another address has another mark, and is not used again. It says nothing of the
    address itself."""
    return hashlib.sha256(plain_address(origin).encode()).hexdigest()[:8]


def same_address(one: object, other: object) -> bool:
    """Whether two spellings are one address: the case and the spaces aside, and nothing else. "12 Elm St"
    and "12 Elm Street" are two, and the second is looked up."""
    first = plain_address(str(one or ""))
    return bool(first) and first == plain_address(str(other or ""))


def _google_minutes(took: Any) -> int | None:
    """A route's time as Google writes it, "545s", in whole minutes and never less than one."""
    if not isinstance(took, str) or not took.endswith("s"):
        return None
    trip = trip_of(0, took[:-1])
    return trip.minutes if trip is not None else None


class Asking:
    """A few threads that do the asking of the services (`ASKING_MOST`), kept for as long as the hub runs
    and stopped with it (`close`)."""

    def __init__(self, name: str, most: int = ASKING_MOST) -> None:
        self._threads = ThreadPoolExecutor(max_workers=most, thread_name_prefix=name)

    def start[T](self, work: Callable[[], T]) -> Future[T] | None:
        """Starts `work` on one of the threads, or puts it in line for the next that is free. None once
        closed: the hub is stopping, and nothing new is asked."""
        try:
            return self._threads.submit(work)
        except RuntimeError:
            return None

    def within[T](self, seconds: float, ask: Callable[[], T], *, who: str = "a map service") -> T:
        """What `ask` answers, or LookupFailed("unreachable") when it has not answered in `seconds`. A
        request's own timeout bounds each of its steps, not their sum, and not the looking up of the
        service's name; the form waits only so long. An asking that is on its way then goes on behind, and
        what it answers is dropped; one that was still in line for a thread is never sent."""
        asking = self.start(ask)
        if asking is None:
            raise LookupFailed("unreachable")
        wait_for([asking], timeout=seconds)
        if not asking.done():
            asking.cancel()
            log.warning("%s was not heard from in %.1f s", who, seconds)
            raise LookupFailed("unreachable")
        try:
            return asking.result()  # or what the asking itself raised
        except CancelledError:  # the hub stopped meanwhile
            raise LookupFailed("unreachable") from None

    def close(self) -> None:
        """No more askings: the ones in line are dropped, and the threads end as the ones on their way
        come back."""
        self._threads.shutdown(wait=False, cancel_futures=True)


def let_go(service: object) -> None:
    """Closes the connection a service holds, where it has one to close (`close`). Never raises: it is
    done as keys change and as the hub stops."""
    close = getattr(service, "close", None)
    if not callable(close):
        return
    try:
        close()
    except Exception as err:  # noqa: BLE001  nothing depends on a connection that is being given up
        log.warning("a service's connection could not be closed (%s)", type(err).__name__)


class Counts(Protocol):
    """Where the day's askings are written down, so that a hub started again goes on counting where it
    stopped: the count the list of addresses keeps its months in (`pos.addresses.Asked`), under the day
    for a month and a name that says what was asked ("trip:geocodio", "traffic:google")."""

    def add(self, service: str, month: str, askings: int) -> int: ...

    def of(self, month: str) -> dict[str, int]: ...


@dataclass
class _Asked:
    """One service, and how today went with it."""

    maps: Maps
    daily: int
    asked: int = 0
    failed: int = 0
    last_failure: str | None = None
    failing: str | None = None  # why the last asking of it gave nothing; None once it answered again
    other: bool = False  # one after the first two (Mapbox, Azure Maps): off until a manager turns it on

    def status(self) -> dict[str, Any]:
        return {
            "service": self.maps.name,
            "asked_today": self.asked,
            "failed_today": self.failed,
            "daily_most": self.daily,
            "left": max(0, self.daily - self.asked),
            "last_failure": self.last_failure,
        }


def _carried(asked: _Asked, was: Mapping[str, _Asked]) -> _Asked:
    """`asked` with the day's counts of the same service as it stood before."""
    before = was.get(asked.maps.name)
    if before is not None:
        asked.asked, asked.failed, asked.last_failure = before.asked, before.failed, before.last_failure
        asked.failing = before.failing
    return asked


def _in_turn(asked: list[_Asked], among: Sequence[str] | None) -> list[_Asked]:
    """These services as a location asks them: the ones `among` names, in its order. All of them as they
    stand where it names none."""
    if among is None:
        return list(asked)
    by = {one.maps.name: one for one in asked}
    return [by[name] for name in among if name in by]


class Lookups:
    """The hub's lookups: the services it has a key for, asked in the order the location sets and the next
    one only when the one before it gives nothing; each answer that may be kept remembered for a day; and
    none of them asked more in a day than the owner would expect to pay for."""

    def __init__(
        self,
        maps: Maps | None = None,
        *,
        fallback: Maps | None = None,
        others: Sequence[Maps | None] = (),
        daily: int = DAILY_MOST,
        fallback_daily: int = FALLBACK_DAILY_MOST,
        traffic_daily: int = TRAFFIC_DAILY_MOST,
        other_daily: Mapping[str, int] | None = None,
        other_traffic_daily: Mapping[str, int] | None = None,
        wait: float = TIMEOUT_SECONDS,
        clock: Callable[[], float] = time.time,
        asked: Counts | None = None,
    ) -> None:
        self._daily = daily
        self._fallback_daily = fallback_daily
        self._traffic_daily = traffic_daily
        self._other_daily = {**OTHER_DAILY_MOST, **(other_daily or {})}
        self._other_traffic_daily = {**OTHER_TRAFFIC_DAILY_MOST, **(other_traffic_daily or {})}
        self._wait = wait
        self._clock = clock
        self._counts = asked
        self._lock = threading.Lock()
        self._kept: OrderedDict[tuple[str, str], tuple[float, Trip]] = OrderedDict()
        self._day = ""  # the restaurant's day the counts are of
        self._read = False  # whether what was written down of that day has been read
        self._spared = 0
        self._services: list[_Asked] = []
        self._traffics: list[_Asked] = []
        self._stands: tuple[str, float, tuple[float, float] | None] | None = None  # which address, when, where
        self._finding: Future[Any] | None = None
        self._spend: Callable[[str, int], bool] | None = None
        self._asks = Asking("maps-ask")  # an asking of a service, which somebody waits for
        self._behind = Asking("maps-behind")  # what runs behind a form, and asks through the other
        self._retired: list[Maps] = []  # the services before the last change of keys
        self._closed = False
        self.use(maps, fallback, *others)

    def use(self, maps: Maps | None, fallback: Maps | None = None, *others: Maps | None) -> None:
        """These services from now on: a key was typed, replaced or removed while the hub runs
        (`pos.keys`). What the day already counted against a service stays counted against it, so typing a
        key again does not start the day's most over. `others` are the ones after the first two (Mapbox,
        Azure Maps), each with a day's most by its name.

        The services these replace are not closed at once: an asking that is on its way with the old key
        finishes. They are closed at the next change of keys, or as the hub stops (`close`)."""
        with self._lock:
            before = [asked.maps for asked in self._services]
            was = {asked.maps.name: asked for asked in self._services}
            roads = {asked.maps.name: asked for asked in self._traffics}
            fresh = [
                _carried(_Asked(service, most), was)
                for service, most in ((maps, self._daily), (fallback, self._fallback_daily))
                if service is not None
            ]
            fresh += [
                _carried(_Asked(other, self._other_daily.get(other.name, self._fallback_daily), other=True), was)
                for other in others
                if other is not None
            ]
            # the ones that know the roads as they are right now, each counted by itself
            traffics = [
                _carried(
                    _Asked(
                        asked.maps,
                        self._other_traffic_daily.get(asked.maps.name, self._traffic_daily),
                        other=asked.other,
                    ),
                    roads,
                )
                for asked in fresh
                if callable(getattr(asked.maps, "drive_now", None))
            ]
            # put in place whole, each in one step, and never changed after: whoever holds a list holds
            # the services as they stood at one moment (`_standing`)
            self._services, self._traffics = fresh, traffics
            self._read = False  # what was written down of the day is read again, for the ones that are new
            used = {id(asked.maps) for asked in self._services}
            over = [service for service in self._retired if id(service) not in used]
            self._retired = [service for service in before if id(service) not in used]
            if self._closed:  # a hub that is stopping keeps nothing for later
                over, self._retired = [*over, *self._retired], []
        for service in over:
            let_go(service)

    def close(self) -> None:
        """The hub is stopping: nothing more is asked, the threads end, and every connection the services
        opened is closed. Closing twice is closing once."""
        with self._lock:
            if self._closed:
                return
            self._closed = True
            services = [*self._retired, *(asked.maps for asked in self._services)]
            self._retired = []
        self._asks.close()
        self._behind.close()
        for service in {id(service): service for service in services}.values():
            let_go(service)

    def count_with(self, spend: Callable[[str, int], bool] | None) -> None:
        """Who counts the searches a service makes before it can say a drive (Mapbox and Azure Maps are asked
        where an address stands first): the list of addresses, against the same month's free amount as its
        own (`Suggester.spend`). It says False where the month has no room, and the service is then not
        asked. None for nobody, and they are not counted."""
        self._spend = spend

    def _standing(self) -> tuple[list[_Asked], list[_Asked]]:
        """The services, and the ones among them that know the roads right now, as they stand at this
        moment: both read under the lock and looked at outside it. The lists are exchanged whole when the
        keys change (`use`) and never changed in place, so what is handed out here stays what it was."""
        with self._lock:
            return self._services, self._traffics

    @property
    def ready(self) -> bool:
        """Whether there is a service to ask."""
        return bool(self._standing()[0])

    @property
    def names(self) -> list[str]:
        """The services the hub has a key for, as they stand: the first, the one for when it gives nothing,
        and the others."""
        return [service.maps.name for service in self._standing()[0]]

    def _today(self, now: float) -> None:
        """Starts the day's counts over when the day has turned: the restaurant's day, which turns at its
        own midnight. (It used to be London's, which is seven or eight in the evening here: the day's most
        started over in the middle of dinner.) And reads what was written down of the day, when it turned
        and when the services changed: a hub started again goes on counting where it stopped. Called with
        the lock held."""
        day = localtime.day_of(int(now * 1000)).isoformat()
        if day != self._day:
            self._day, self._spared, self._read = day, 0, False
            for service in (*self._services, *self._traffics):
                service.asked, service.failed, service.failing = 0, 0, None
        if not self._read:
            self._read = True
            counted = self._counted(day)
            for what, services in (("trip", self._services), ("traffic", self._traffics)):
                for service in services:
                    service.asked = max(service.asked, counted.get(f"{what}:{service.maps.name}", 0))

    def _counted(self, day: str) -> dict[str, int]:
        """What was written down of that day's askings. Nothing where it cannot be read, or where nobody
        writes it down (a test, a laptop)."""
        if self._counts is None:
            return {}
        try:
            return self._counts.of(day)
        except Exception as err:  # noqa: BLE001  a count is never worth a lookup
            log.warning("the day's count of the map services could not be read (%s)", type(err).__name__)
            return {}

    def _write_down(self, what: str, service: _Asked, day: str, askings: int = 1) -> None:
        """Writes so many askings of a service down for that day ("trip" or "traffic"; less than none takes
        one back that was not made after all). Never with the lock held, and never a reason for a lookup
        to fail."""
        if self._counts is None:
            return
        try:
            self._counts.add(f"{what}:{service.maps.name}", day, askings)
        except Exception as err:  # noqa: BLE001  a count is never worth a lookup
            log.warning("the day's count of the map services could not be written (%s)", type(err).__name__)

    def spared(self) -> None:
        """A distance was read off a customer's own earlier order, and nobody was asked: counted, so
        `hubctl maps status` can say how often."""
        with self._lock:
            self._today(self._clock())
            self._spared += 1

    def start_of(self, origin: str) -> tuple[float, float] | None:
        """Where the restaurant stands (latitude, longitude), from memory, for a service that is asked the
        drive between two places and not between two addresses. Geocodio says it, whose answers may be kept
        and given to anybody (`locate`), and it is remembered for 25 days. When it is not known, the address
        changed or the memory is old, Geocodio is asked behind this call, and after it did not say not again
        for an hour. Nobody at a form waits for it: until it is known, such a service finds the restaurant
        itself, each time, and keeps nothing. None also where the hub has no Geocodio."""
        now = self._clock()
        mark = plain_address(origin)
        with self._lock:
            held = self._stands
            if held is not None and held[0] == mark:
                if now - held[1] < (START_SECONDS if held[2] is not None else START_AGAIN):
                    return held[2]
            if not any(
                may_keep(one.maps.name) and callable(getattr(one.maps, "locate", None)) for one in self._services
            ):
                return None
            self._stands = (mark, now, None)  # asked for: nobody else asks meanwhile

            def find() -> None:
                try:
                    found = self.locate(origin)
                except LookupFailed:
                    found = None
                except Exception:  # noqa: BLE001  a help: the service finds the restaurant itself
                    log.warning("where the restaurant stands could not be asked")
                    found = None
                with self._lock:
                    if self._stands is not None and self._stands[0] == mark:
                        self._stands = (mark, now, found)

            self._finding = self._behind.start(find)
        return None

    def started(self, seconds: float = 5.0) -> None:
        """Waits until the asking for where the restaurant stands is over, where one runs: for a test."""
        finding = self._finding
        if finding is not None:
            wait_for([finding], timeout=seconds)

    def _ask_of(self, service: _Asked, what: str, origin: str, destination: str) -> Callable[[], Any]:
        """The asking of one service for the drive (`trip`) or for the drive right now (`drive_now`). A
        service that is asked the drive between two places says how many searches it makes first
        (`searches`): it is told where the restaurant stands where the hub knows (`start_of`), and its
        searches are counted against its month before they are made (`count_with`). Raises
        LookupFailed("limit") where the month has no room for them."""
        maps = service.maps
        call = getattr(maps, what)
        searches = getattr(maps, "searches", None)
        if not callable(searches):
            return lambda: call(origin, destination)
        start = self.start_of(origin)
        spend = self._spend
        if spend is not None and not spend(maps.name, searches(start is not None)):
            raise LookupFailed("limit")
        return lambda: call(origin, destination, start=start)

    def trip(
        self, origin: str, destination: str, *, via: str | None = None, among: Sequence[str] | None = None
    ) -> Trip:
        """The drive from the restaurant to a delivery's address, and who measured it (`Trip.service`). The
        services `among` names are asked in its order (the ones the location turned on, as it ordered them;
        all of them as they stand where it names none), the next one only when the one before it gives no
        distance, whatever its reason, and only while the form still waits (`CHAIN_WAITS`): a service that
        refuses or finds nothing says so at once, and one that does not answer uses its whole wait up. `via`
        names the one service to ask, for trying a key out: nothing remembered answers for it.
        Raises LookupFailed: that the address was not found when any of them said so (it is what somebody at
        the form can do something about), else what the first one said."""
        standing = self._standing()[0]
        services = (
            [service for service in standing if service.maps.name == via]
            if via is not None
            else _in_turn(standing, among)
        )
        if not services:
            raise LookupFailed("unreachable")
        key = (plain_address(origin), plain_address(destination))
        now = self._clock()
        if via is None:
            with self._lock:
                kept = self._kept.get(key)
                if (
                    kept is not None
                    and now - kept[0] < KEEP_SECONDS
                    and kept[1].service in {service.maps.name for service in services}
                ):
                    self._kept.move_to_end(key)
                    return kept[1]
        reasons: list[str] = []
        until = time.monotonic() + CHAIN_WAITS * self._wait
        for service in services:
            left = until - time.monotonic()
            if left <= 0:  # the form has stopped waiting: nobody else is asked, and nothing is counted
                break
            with self._lock:
                self._today(now)
                if service.asked >= service.daily:
                    service.last_failure = service.failing = "limit"
                    reasons.append("limit")
                    continue
                service.asked += 1
                day = self._day
            self._write_down("trip", service, day)
            try:
                ask = self._ask_of(service, "trip", origin, destination)
            except LookupFailed as err:  # its month has no room for the searches: it is not asked
                with self._lock:
                    service.asked = max(0, service.asked - 1)
                    service.last_failure = service.failing = err.reason
                self._write_down("trip", service, day, -1)
                reasons.append(err.reason)
                continue
            try:
                trip: Trip = replace(self._asks.within(min(self._wait, left), ask), service=service.maps.name)
            except LookupFailed as err:
                with self._lock:
                    service.failed += 1
                    service.last_failure = service.failing = err.reason
                reasons.append(err.reason)
                continue
            with self._lock:
                service.failing = None
            if may_keep(trip.service):  # the others' answers are used once and are gone
                with self._lock:
                    self._kept[key] = (now, trip)
                    self._kept.move_to_end(key)
                    while len(self._kept) > KEEP_MOST:
                        self._kept.popitem(last=False)
            return trip
        raise LookupFailed("not_found" if "not_found" in reasons else reasons[0] if reasons else "unreachable")

    def locate(self, address: str) -> tuple[float, float] | None:
        """Where an address stands (latitude, longitude), as the first service says that can be asked that
        and whose answers may be kept and given to anybody: Geocodio. For the restaurant's own address,
        which the list of addresses puts what is near first by (`pos.addresses`). Counted as one of the
        day's askings. None when the service reads the address as no place. Raises LookupFailed, also
        where there is no such service."""
        with self._lock:
            # `Maps` asks no service for this: the one that can be asked it is taken with its way of answering
            service, where = next(
                (
                    (one, locate)
                    for one in self._services
                    if may_keep(one.maps.name) and callable(locate := getattr(one.maps, "locate", None))
                ),
                (None, None),
            )
            if service is None or where is None:
                raise LookupFailed("unreachable")
            self._today(self._clock())
            if service.asked >= service.daily:
                service.last_failure = service.failing = "limit"
                raise LookupFailed("limit")
            service.asked += 1
            day = self._day
        self._write_down("trip", service, day)
        try:
            found: tuple[float, float] | None = self._asks.within(self._wait, lambda: where(address))
            with self._lock:
                service.failing = None
            return found
        except LookupFailed as err:
            with self._lock:
                service.failed += 1
                service.last_failure = service.failing = err.reason
            raise

    @property
    def traffic(self) -> str | None:
        """The name of the first service that knows the roads as they are right now, as they stand, or None
        where none does."""
        traffics = self._standing()[1]  # looked at twice below: the same list both times
        return traffics[0].maps.name if traffics else None

    @property
    def traffics(self) -> list[str]:
        """The services the hub has a key for that know the roads as they are right now, as they stand."""
        return [asked.maps.name for asked in self._standing()[1]]

    def drive_ahead(
        self, origin: str, destination: str, *, among: Sequence[str] | None = None
    ) -> Callable[[], Driven | None]:
        """Starts asking how long the drive to a delivery's address is at this minute, and hands back the
        waiting for it. The asking runs beside the looking up of the distance, so a form hears of both
        inside the time it waits. The services `among` names are asked in its order, the next one only when
        the one before it gives nothing; each but the last is given half the wait at most, so the next one
        still has its turn. What the waiting gives is the minutes and who said them, or None: nobody here
        knows the roads right now, each was asked as often as it may be today, or no answer came in time.
        None is no failure to a form: the delivery is promised its usual minutes.

        The figure is never remembered and never written down: it is right for this minute alone, and the
        services' terms do not let it be kept."""
        turn = _in_turn(self._standing()[1], among)
        if not turn:
            return lambda: None
        box: list[Driven | Exception] = []
        asking: list[_Asked] = []  # the one that is being asked right now
        over: list[bool] = []  # the one who waited went away
        until = time.monotonic() + self._wait

        def run() -> None:
            for place, asked in enumerate(turn):
                left = until - time.monotonic()
                if left <= 0:
                    return
                with self._lock:
                    self._today(self._clock())
                    if asked.asked >= asked.daily:
                        asked.last_failure = asked.failing = "limit"
                        continue
                    asked.asked += 1
                    day = self._day
                self._write_down("traffic", asked, day)
                try:
                    ask = self._ask_of(asked, "drive_now", origin, destination)
                except LookupFailed as err:  # its month has no room for the searches: it is not asked
                    with self._lock:
                        asked.asked = max(0, asked.asked - 1)
                        asked.last_failure = asked.failing = err.reason
                    self._write_down("traffic", asked, day, -1)
                    continue
                asking[:] = [asked]
                try:
                    minutes = self._asks.within(left if place == len(turn) - 1 else min(left, self._wait / 2), ask)
                except LookupFailed as err:
                    with self._lock:
                        if not over:
                            asked.failed += 1
                            asked.last_failure = asked.failing = err.reason
                    continue
                except Exception as err:  # noqa: BLE001  handed to the one who waits, below
                    box.append(err)
                    return
                with self._lock:
                    asked.failing = None
                box.append(Driven(minutes, asked.maps.name))
                return
            asking.clear()

        running = self._behind.start(run)
        if running is None:  # the hub is stopping
            return lambda: None

        def wait() -> Driven | None:
            wait_for([running], timeout=max(0.0, until - time.monotonic()))
            if not box:
                with self._lock:
                    if not running.done() and not over:  # still asking: no answer came in time
                        over.append(True)
                        for asked in asking:
                            asked.failed += 1
                            asked.last_failure = asked.failing = "unreachable"
                running.cancel()  # one still in line for a thread asks nobody: the form has gone on
                return None
            told = box[0]
            if isinstance(told, Exception):
                raise told
            return told

        return wait

    def standing(self, purpose: str, setting: Mapping[str, Any] | None = None) -> list[dict[str, Any]]:
        """Every service there is for a purpose (`distance` or `traffic`), in the order the location asks
        them, as a screen is told it: `name`, `title`, `credit` (the words its terms want beside its
        figures, or None), `on` (a manager has it turned on for that), `key` (the hub has a key for it),
        `asks` (both), and how today went with it: `asked_today`, `failed_today`, `daily_most`, `left`,
        `last_failure` and `failing` (why its last asking gave nothing, None once it answered again), the
        last four None where the hub has no key."""
        with self._lock:
            self._today(self._clock())
            have = {asked.maps.name: asked for asked in (self._traffics if purpose == "traffic" else self._services)}
            out = []
            for name in order_of(setting, purpose):
                asked = have.get(name)
                on = is_on(setting, purpose, name)
                out.append(
                    {
                        "name": name,
                        "title": TITLE.get(name, name),
                        "credit": CREDIT.get(name),
                        "on": on,
                        "key": asked is not None,
                        "asks": on and asked is not None,
                        "asked_today": asked.asked if asked is not None else 0,
                        "failed_today": asked.failed if asked is not None else 0,
                        "daily_most": asked.daily if asked is not None else None,
                        "left": max(0, asked.daily - asked.asked) if asked is not None else None,
                        "last_failure": asked.last_failure if asked is not None else None,
                        "failing": asked.failing if asked is not None else None,
                    }
                )
            return out

    def left(self, purpose: str, name: object) -> dict[str, Any]:
        """What a form shows beside a figure of that service: `title`, and how many of its day's lookups for
        that purpose are `left` of `daily_most`, both None where the hub has no key for it now."""
        with self._lock:
            self._today(self._clock())
            asked = next(
                (one for one in (self._traffics if purpose == "traffic" else self._services) if one.maps.name == name),
                None,
            )
            return {
                "title": TITLE.get(name, name) if isinstance(name, str) and name else None,
                "left": max(0, asked.daily - asked.asked) if asked is not None else None,
                "daily_most": asked.daily if asked is not None else None,
            }

    def status(self) -> dict[str, Any]:
        """For `hubctl maps status`: whether there is a service, and how today went: how often it was asked,
        how often it gave no distance, and how often a customer's own earlier order spared the asking;
        under `fallback` the same of the second service, or None where there is none, under `others` of the
        ones after those two (Mapbox, Azure Maps), and under `traffics` how often the drive right now was
        asked of each that knows it (`traffic` is the first of them, or None). No address is in it."""
        with self._lock:
            self._today(self._clock())
            usual = [asked for asked in self._services if not asked.other]
            head = usual[0] if usual else self._services[0] if self._services else None
            first = head.status() if head is not None else None
            roads = [asked.status() for asked in self._traffics]
            return {
                "configured": first is not None,
                "service": first["service"] if first else None,
                "asked_today": first["asked_today"] if first else 0,
                "failed_today": first["failed_today"] if first else 0,
                "saved_today": self._spared,
                "daily_most": first["daily_most"] if first else self._daily,
                "last_failure": first["last_failure"] if first else None,
                "fallback": usual[1].status() if len(usual) > 1 else None,
                "others": [asked.status() for asked in self._services if asked.other and asked is not head],
                "traffic": roads[0] if roads else None,
                "traffics": roads,
            }


def maps_from_env(environ: Mapping[str, str] | None = None) -> Maps | None:
    """`POS_MAPS_KEY` is the service's key and `POS_MAPS` names the service (`geocodio` unless set); None
    with no key, as on a laptop or a hub before `hubctl maps key`."""
    env = os.environ if environ is None else environ
    key = env.get("POS_MAPS_KEY", "").strip()
    if not key:
        return None
    service = (env.get("POS_MAPS", "") or "geocodio").strip().lower()
    if service != "geocodio":
        log.warning("map service %r is not built: no distance is looked up", service)
        return None
    return Geocodio(key, base=env.get("POS_MAPS_URL", "").strip() or GEOCODIO)


def fallback_from_env(environ: Mapping[str, str] | None = None) -> Maps | None:
    """`POS_MAPS_GOOGLE_KEY` is a Google Maps Platform key that may call the Routes API; None with no key,
    as on every hub before `hubctl maps google`."""
    env = os.environ if environ is None else environ
    key = env.get("POS_MAPS_GOOGLE_KEY", "").strip()
    return Google(key, base=env.get("POS_MAPS_GOOGLE_URL", "").strip() or GOOGLE) if key else None


def _most(env: Mapping[str, str], name: str, unless_set: int) -> int:
    try:
        return max(0, int(env.get(name, "") or unless_set))
    except ValueError:
        return unless_set


def lookups_from_env(
    environ: Mapping[str, str] | None = None, *, asked: Counts | None = None, others: Sequence[Maps] = ()
) -> Lookups:
    """The hub's services as its own file names them. With Google's key alone, Google is the one service.
    `asked` is where the day's askings are written down. `others` are Mapbox and Azure Maps, each where the
    hub has its key: whoever puts the hub together hands them in (`pos.roads.roads_from_env`), because
    `pos.roads` is built on this module and this one knows nothing of it (docs/module-map.md). Their day's
    most is read here all the same."""
    env = os.environ if environ is None else environ
    return Lookups(
        maps_from_env(env),
        asked=asked,
        fallback=fallback_from_env(env),
        others=list(others),
        daily=_most(env, "POS_MAPS_DAILY", DAILY_MOST),
        fallback_daily=_most(env, "POS_MAPS_GOOGLE_DAILY", FALLBACK_DAILY_MOST),
        traffic_daily=_most(env, "POS_MAPS_TRAFFIC_DAILY", TRAFFIC_DAILY_MOST),
        other_daily={
            name: _most(env, f"POS_MAPS_{name.upper()}_ROUTES_DAILY", most) for name, most in OTHER_DAILY_MOST.items()
        },
        other_traffic_daily={
            name: _most(env, f"POS_MAPS_{name.upper()}_TRAFFIC_DAILY", most)
            for name, most in OTHER_TRAFFIC_DAILY_MOST.items()
        },
    )


# --- its settings, as a manager may set them ----------------------------------------------------------------------

LIVE_BEFORE_MAX = 240
DEFAULT_LIVE_DRIVE: dict[str, Any] = {"enabled": False, "before": 25}
"""The `live_drive` setting to start with. Off: asking a map service about every delivery costs money, and how long
the kitchen needs is the owner's to say."""
DEFAULT_DRIVE_LOOKUPS: dict[str, Any] = {
    "distance": {
        "order": ["geocodio", "google", "mapbox", "azure"],
        "geocodio": True,
        "google": True,
        "mapbox": False,
        "azure": False,
    },
    "traffic": {"order": ["google", "mapbox", "azure"], "google": True, "mapbox": False, "azure": False},
}
"""The `drive_lookups` setting to start with. Who is asked how far a delivery goes, and the drive right now, in the
order they are asked. Geocodio and Google as before a location could say. Mapbox and Azure Maps off: turning one on
sends a delivery's address to it, and that is the owner's to decide."""
DEFAULT_ADDRESS_LIST: dict[str, Any] = {
    "google": False,
    "mapbox": False,
    "azure": False,
    "near_miles": 4.0,
    "order": ["google", "mapbox", "azure"],
}
"""The `address_list` setting to start with. Off: it sends what is typed in an address box to Google, and that is
the owner's to decide. Four miles: as far as the restaurant this was built for usually delivers (the owner,
2026-11-25)."""


def clean_live_drive(data: Mapping[str, Any]) -> dict[str, Any]:
    """Live traffic for deliveries as the app may set it, checked: `enabled`, and `before`, the whole minutes
    for the cooking and getting an order out of the door (0 to four hours). Raises ValueError on a bad
    value."""
    enabled = data.get("enabled", False)
    if not isinstance(enabled, bool):
        raise ValueError("enabled is true or false")
    return {
        "enabled": enabled,
        "before": whole(data.get("before", 25), "the minutes before the drive", LIVE_BEFORE_MAX),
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
    for purpose, unless_set in DEFAULT_DRIVE_LOOKUPS.items():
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
    names = [name for name, unless_set in DEFAULT_ADDRESS_LIST.items() if isinstance(unless_set, bool)]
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
    near = DEFAULT_ADDRESS_LIST["near_miles"] if near is None else near
    if isinstance(near, bool) or not isinstance(near, int | float) or near != near:
        raise ValueError("near_miles is a number of miles")
    near = round(float(near), 2)  # a quarter of a mile is a distance a slider stops at
    if not NEAR_MILES_LEAST <= near <= NEAR_MILES_MOST:
        raise ValueError(f"nearby is from {NEAR_MILES_LEAST:g} to {NEAR_MILES_MOST:g} miles")
    out["near_miles"] = near
    out["order"] = [*order, *(name for name in names if name not in order)]
    return out


__all__ = [
    "ADDRESS_MAX",
    "ASKING_MOST",
    "DEFAULT_ADDRESS_LIST",
    "DEFAULT_DRIVE_LOOKUPS",
    "DEFAULT_LIVE_DRIVE",
    "LIVE_BEFORE_MAX",
    "NEAR_MILES_LEAST",
    "NEAR_MILES_MOST",
    "ORDER",
    "PURPOSES",
    "TITLE",
    "TRAFFIC_ORDER",
    "Asking",
    "Counts",
    "Driven",
    "Geocodio",
    "Google",
    "LookupFailed",
    "Lookups",
    "Maps",
    "Trip",
    "clean_address_list",
    "clean_drive_lookups",
    "clean_live_drive",
    "credit_of",
    "fallback_from_env",
    "is_on",
    "let_go",
    "lookups_from_env",
    "maps_from_env",
    "may_keep",
    "miles_text",
    "order_of",
    "origin_mark",
    "same_address",
    "trip_of",
    "turned_on",
]
