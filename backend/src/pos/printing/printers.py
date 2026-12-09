"""The printers as a manager sets them up: three settings of the location (`printers`, `tickets`,
`ticket_skips`).

`printers`: each kitchen printer with the stations it serves, its address, its language and the printers
that take its tickets when it fails; the station a to-go order prints whole at; and the stations that print
a ticket for each bag. `tickets`: what the tickets of one send say about each other. `ticket_skips`: the
stations each screen prints no ticket at. `pos.settings` says more of each, and keeps them.

This checks what a manager may set (`clean_printers`, `clean_tickets`, `clean_ticket_skips`), and makes of
the checked setting the printers the hub prints at (`Printer`, `printers_from_setting`): one for each the
setting lists, with the stations whose tickets it prints and how it prints them. `PrintService` is handed
those (`pos.printing.service`).
"""

from __future__ import annotations

import itertools
import re
from collections.abc import Mapping
from dataclasses import dataclass
from typing import Any

from ..devices import DEVICE
from .ticket import AUTO, DIALECTS, EACH, ONE

STATION = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
"""A kitchen station's code as the menu names it (`wok1`, `takeout`)."""
PRINTER_ID = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
ADDRESS = re.compile(r"^(?P<host>[A-Za-z0-9.-]{1,253})(?::(?P<port>\d{1,5}))?$")
"""A printer's address: a host name or IP, with a port when it is not 9100."""
DEFAULT_PRINTERS: dict[str, Any] = {"printers": [], "takeout_station": "takeout", "bag_stations": []}
"""The `printers` setting to start with."""
DEFAULT_TICKETS: dict[str, Any] = {"numbered": True, "also_at": True, "paid": True, "moved": True, "pack": True}
"""The `tickets` setting to start with."""
DEFAULT_TICKET_SKIPS: dict[str, Any] = {"screens": []}
"""The `ticket_skips` setting to start with."""


def clean_tickets(data: Mapping[str, Any]) -> dict[str, Any]:
    """What the tickets of one send say about each other, as the app may set it: `numbered` and `also_at`; and
    `paid`, whether the takeout counter's copy of a to-go order says PAID or NOT PAID; and `moved`, whether a
    station gets a slip when food it is cooking changes table; and `pack`, whether a catering order's first
    tickets come with a pack sheet. Each true or false; one left out keeps its default. Raises ValueError on
    a bad value."""
    out = {}
    for name, default in DEFAULT_TICKETS.items():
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


def skipped_stations(setting: Mapping[str, Any], device: str) -> frozenset[str]:
    """The stations the screen named `device` prints no ticket at, by the `ticket_skips` setting; none for a
    screen that is not listed."""
    name = device.strip().casefold()
    for entry in setting.get("screens") or ():
        if str(entry.get("device") or "").casefold() == name:
            return frozenset(str(code) for code in entry.get("stations") or ())
    return frozenset()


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


@dataclass(frozen=True)
class Printer:
    """One printer: `name` is the station it serves (its code, `wok1`), the first of `stations` when it
    serves several; `fallbacks` the ids of the printers that take its tickets when it does not answer, in
    order. `id` tells two printers on one station apart; it is the name unless the setting gave one.
    `dialect` is the language its tickets are rendered in; `language` is what the setting says, which may be
    `auto` (the dialect is then the one the printer was found to speak, `detected`). `tickets` says how it
    prints one send when it serves several stations: all their dishes on `one` ticket, or a ticket for `each`
    station, with the stations of a group in `groups` sharing one (`sets`)."""

    name: str
    address: str  # host or host:port
    dialect: str = "escpos"
    fallbacks: tuple[str, ...] = ()
    id: str = ""
    stations: tuple[str, ...] = ()
    language: str = ""
    detected: str | None = None
    tickets: str = ONE
    groups: tuple[tuple[str, ...], ...] = ()

    def __post_init__(self) -> None:
        if not self.id:
            object.__setattr__(self, "id", self.name)
        if not self.stations:
            object.__setattr__(self, "stations", (self.name,))
        if not self.language:
            object.__setattr__(self, "language", self.dialect)

    @property
    def station(self) -> str:
        return self.name

    @property
    def separate(self) -> bool:
        """Whether a send comes out of it as a ticket for each station rather than as one for all of them."""
        return self.tickets == EACH and len(self.stations) > 1

    def sets(self) -> tuple[tuple[str, ...], ...]:
        """The stations of each ticket it prints for one send, in the order they stand on it: all of them on
        one ticket, or each on its own, the stations of a group together where the first of them stands."""
        if not self.separate:
            return (self.stations,)
        out: list[tuple[str, ...]] = []
        placed: set[str] = set()
        for station in self.stations:
            if station in placed:
                continue
            group = next((group for group in self.groups if station in group), (station,))
            together = tuple(code for code in self.stations if code in group and code not in placed)
            out.append(together)
            placed.update(together)
        return tuple(out)

    def set_of(self, station: str | None) -> tuple[str, ...]:
        """The stations on the ticket that `station`'s dishes print on here. None of them when it prints one
        ticket for all its stations, or does not print for that one: such a ticket is headed with them all."""
        if not self.separate:
            return ()
        return next((together for together in self.sets() if station in together), ())

    @classmethod
    def parse(cls, spec: str) -> Printer:
        name, _, rest = spec.strip().partition("=")
        address, _, dialect = rest.partition("/")
        if not name or not address:
            raise ValueError(f"printer spec {spec!r}: want name=host[:port][/dialect]")
        dialect = dialect or "escpos"
        if dialect not in DIALECTS:
            raise ValueError(f"printer {name}: unknown dialect {dialect!r}")
        return cls(name=name, address=address, dialect=dialect)

    def as_setting(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "station": self.name,
            "stations": list(self.stations),
            "address": self.address,
            "dialect": self.language,
            "detected": self.detected,
            "fallbacks": list(self.fallbacks),
            "tickets": self.tickets,
            "groups": [list(group) for group in self.groups],
        }


def printers_from_setting(setting: Mapping[str, Any]) -> list[Printer]:
    """The printers as the `printers` setting holds them (checked by `clean_printers` above). One set
    to `auto` prints in the language it was found to speak, and in ESC/POS, which most printers speak, until
    it has been told. One saved before a printer could print a ticket a station prints one for all of them,
    as it always did."""
    out = []
    for p in setting.get("printers", ()):
        stations = tuple(str(code) for code in p.get("stations") or (p["station"],))
        language = str(p.get("dialect") or "escpos")
        detected = p.get("detected") if p.get("detected") in DIALECTS else None
        groups = tuple(tuple(str(code) for code in group) for group in p.get("groups") or ())
        out.append(
            Printer(
                name=stations[0],
                address=str(p["address"]),
                dialect=(detected or "escpos") if language == AUTO else language,
                fallbacks=tuple(str(f) for f in p.get("fallbacks", ())),
                id=str(p.get("id") or stations[0]),
                stations=stations,
                language=language,
                detected=detected,
                tickets=EACH if p.get("tickets") == EACH else ONE,
                groups=groups,
            )
        )
    return out
