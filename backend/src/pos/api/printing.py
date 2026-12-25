"""The printers on the wire: the location's printers and what their tickets say, finding printers on the
network, and the print jobs a relay takes. Printing itself is `pos.printing`; the log of what was printed
is `pos.api.prints`, the guest's bill `pos.api.bills`.

- `GET` and `PUT /settings/printers`: the printers with their stations, in the order they stand.
- `GET` and `PUT /settings/tickets`: what a kitchen ticket says about the other tickets of the same send.
- `GET` and `PUT /settings/ticket_skips`: the stations each screen prints no ticket at.
- `GET /print/printers`, `GET /print/stations`: the printers as they stand, and every station the menu knows
  with the printer that serves it.
- `POST /print/discover`, `POST /print/identify` (manager token): looks for printers on the restaurant's own
  network, and asks one which language it speaks. 422 `not_a_printer` for anywhere else.
- `GET /print/jobs`, `POST /print/jobs/claim`, `POST /print/jobs/{job_id}/done` and `/failed`: the jobs, and
  how a terminal in relay mode takes one and says what became of it.
- `POST /print/test`: the demo ticket to a printer.

A `PUT` wants a manager's token.
"""

from __future__ import annotations

import base64
from dataclasses import replace
from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel, Field

from ..menu.service import MenuService
from ..printing import discover
from ..printing.jobs import PrintJob
from ..printing.printers import clean_printers, clean_ticket_skips, clean_tickets, printers_from_setting
from ..printing.service import PrintService, printers_from_env
from ..printing.ticket import DEMO
from ..settings import SettingStore
from .answers import gives
from .answers.printing import PrintersKept, TicketsKept, TicketSkipsKept
from .answers.prints import (
    DemoPrinted,
    JobClaimed,
    PrinterIdentity,
    PrintersFound,
    PrintersStanding,
    PrintJobNow,
    PrintJobs,
    StationsPrinting,
)
from .auth import a_manager
from .settings import write_setting


class ClaimIn(BaseModel):
    relay: str
    printers: list[str] = Field(max_length=100)


class ReportIn(BaseModel):
    by: str
    error: str | None = None


class TestPrintIn(BaseModel):
    printer: str


class PrinterIn(BaseModel):
    id: str | None = Field(None, description="left out for a printer new on the screen: the hub names it")
    station: str = Field("", description="the kitchen station it prints for, by its code, when it is only one")
    stations: list[str] = Field(
        max_length=100, default_factory=list, description="the stations it prints for (wok1, bar, takeout)"
    )
    address: str = Field(description="host or IP, with :port when it is not 9100")
    dialect: str = Field("escpos", description="escpos, star, or auto: the language the printer was found to speak")
    detected: str | None = Field(None, description="what /print/identify said it speaks; printed in when auto")
    fallbacks: list[str] = Field(
        max_length=50, default_factory=list, description="ids of the printers that take over, in order"
    )
    tickets: str | None = Field(
        None, description="one: its stations' dishes on one ticket; each: a ticket for each station. Left out: as saved"
    )
    groups: list[Annotated[list[str], Field(max_length=100)]] | None = Field(
        None, max_length=50, description="with each: the stations that share a ticket all the same. Left out: as saved"
    )


class PrintersIn(BaseModel):
    """The location's printers in the order they stand, and the station a to-go order prints whole at."""

    printers: list[PrinterIn] = Field(default_factory=list, max_length=100)
    takeout_station: str | None = "takeout"
    bag_stations: list[str] | None = Field(
        None,
        max_length=100,
        description="the stations that print a ticket for each bag of a to-go order, besides the takeout "
        "station (docs/bags.md). Left out: as saved",
    )


class TicketsIn(BaseModel):
    """What a kitchen ticket says about the other tickets of the same send. One left out stays as it is."""

    numbered: bool | None = Field(None, description='"Ticket 2 of 3" when more than one station is cooking')
    also_at: bool | None = Field(None, description='"Also at: Wok 2, Sushi Bar": the other stations cooking')
    paid: bool | None = Field(None, description="PAID or NOT PAID on the takeout station's ticket of a to-go order")
    moved: bool | None = Field(None, description="a MOVED slip at the stations when food on its way changes table")
    pack: bool | None = Field(None, description="a pack sheet with a catering order's first tickets")


class TicketSkipIn(BaseModel):
    device: str = Field(description="the device name the app shows under Settings")
    stations: list[str] = Field(
        max_length=100, default_factory=list, description="the stations it prints no ticket at, by code"
    )


class TicketSkipsIn(BaseModel):
    """The stations each screen prints no ticket at. A screen with none listed prints everywhere."""

    screens: list[TicketSkipIn] = Field(default_factory=list, max_length=500)


class DiscoverIn(BaseModel):
    """Where to look for printers: the addresses the terminal has (its own and the hub's) name the subnets,
    with any given outright; the hub adds its printers' and its own."""

    addresses: list[Annotated[str, Field(max_length=64)]] = Field(default_factory=list, max_length=64)
    subnets: list[Annotated[str, Field(max_length=64)]] = Field(default_factory=list, max_length=discover.MAX_SUBNETS)
    port: int = Field(9100, ge=1, le=65535)


class IdentifyIn(BaseModel):
    address: str = Field(max_length=64)


NOT_A_PRINTER = (
    "A printer's address is a number on the restaurant's own network, like 192.168.1.50, "
    "on port 9100 unless the printer was set to another from 9100 to 9109."
)
"""What a search for printers is told when it is sent somewhere else (docs/security.md, "Where the hub can be
sent")."""


def job_out(job: PrintJob, *, with_data: bool = False, due_in: float = 0.0) -> dict[str, Any]:
    out: dict[str, Any] = {
        "job_id": job.job_id,
        "printer": job.printer,
        "status": job.status,
        "attempts": job.attempts,
        "bytes": job.bytes,  # a job that printed has let go of its paper, and still says how big it was
        "leased_to": job.leased_to,
        "done_by": job.done_by,
        "last_error": job.last_error,
        "due_in": round(due_in),  # seconds until a future order's ticket may print; 0 for the rest
        "fallbacks": [address for address, _ in job.fallbacks],
        "moved": job.moved,
    }
    if with_data:
        out["data_b64"] = base64.b64encode(job.data).decode("ascii")
    return out


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    printing: PrintService
    settings: SettingStore


def add_printing(app: FastAPI) -> None:
    """The printers' settings and `/print/*` (all but the bill's sample)."""
    hub: Needs = app.state

    @app.get("/settings/printers", responses=gives(PrintersKept))
    def read_printers() -> dict[str, Any]:
        """The kitchen printers: each with its stations, address, language (`dialect`: escpos, star or auto, with
        `detected`) and fallbacks, in the order they stand, and the station a to-go order prints whole at.
        `tickets` says whether a printer with several stations prints a send on `one` ticket or on one for
        `each` station, and `groups` the stations that share a ticket all the same; both are always there, so
        a screen knows this hub prints either way (a printer saved before it could reads `one`).
        `bag_stations` is the stations that print a ticket for each bag of a to-go order rung into bags, as
        the takeout station does (docs/bags.md); always there too, empty until a manager ticks one.
        `source` says where they come from: the setting, or `env` (POS_PRINTERS on a hub whose setting is
        still empty, shown so a save keeps them)."""
        settings: SettingStore = hub.settings
        setting = settings.get("printers")
        if setting["printers"]:
            listed = [p.as_setting() for p in printers_from_setting(setting)]
            return {**setting, "printers": listed, "source": "settings"}
        seeded = printers_from_env()
        return {
            "printers": [p.as_setting() for p in seeded],
            "takeout_station": setting["takeout_station"],
            "bag_stations": setting["bag_stations"],
            "source": "env" if seeded else "none",
        }

    @app.put("/settings/printers", dependencies=[Depends(a_manager)], responses=gives(PrintersKept))
    def write_printers(body: PrintersIn) -> dict[str, Any]:
        """A manager sets the printers for the location. A printer sent without an id is new and gets one;
        the rest keep theirs, since fallbacks name them. The next ticket prints by the new list. A printer sent
        without `tickets` or `groups` (an app not rebuilt since printers could print a ticket a station) keeps
        what is saved for it, so a save from an old screen does not put the tickets back together. The same
        for `bag_stations`: a call without it keeps the stations that print a ticket for each bag. A printer
        whose address changed takes the papers that waited for it along (`PrintService.follow`)."""
        settings: SettingStore = hub.settings
        printing: PrintService = hub.printing
        before = printing.printers
        asked = body.model_dump()
        if asked["bag_stations"] is None:
            asked["bag_stations"] = settings.get("printers")["bag_stations"]
        saved = {p.get("id"): p for p in settings.get("printers")["printers"]}
        for printer in asked["printers"]:
            was = saved.get(printer["id"]) or {}
            for name in ("tickets", "groups"):
                if printer[name] is None:
                    printer[name] = was.get(name)
        saved = write_setting(app, "printers", asked, clean_printers)
        printing.follow(before, printing.printers)
        return {**saved, "source": "settings"}

    @app.get("/settings/tickets", responses=gives(TicketsKept))
    def read_tickets() -> dict[str, Any]:
        """What a kitchen ticket says about the other tickets of the same send: `numbered` ("Ticket 2 of 3",
        when more than one station is cooking) and `also_at` ("Also at: Wok 2, Sushi Bar", the other stations
        cooking). And `paid`: the takeout station's ticket of a to-go order says PAID, or NOT PAID with what
        is still to collect. And `moved`: food on its way that changes table prints a MOVED slip at its
        stations. And `pack`: a catering order's first tickets come with a pack sheet."""
        settings: SettingStore = hub.settings
        return settings.get("tickets")

    @app.put("/settings/tickets", dependencies=[Depends(a_manager)], responses=gives(TicketsKept))
    def write_tickets(body: TicketsIn) -> dict[str, Any]:
        """A manager turns any of the lines on or off; one left out of the call stays as it is. The next
        ticket prints by it."""
        settings: SettingStore = hub.settings
        asked = body.model_dump(exclude_none=True)
        return write_setting(app, "tickets", {**settings.get("tickets"), **asked}, clean_tickets)

    @app.get("/settings/ticket_skips", responses=gives(TicketSkipsKept))
    def read_ticket_skips() -> dict[str, Any]:
        """The stations each screen prints no ticket at: `screens`, a list of `{device, stations}`. Dishes sent
        or voided from such a screen print nothing at those stations (the person ringing them in makes them:
        the bar's own screen and the bar printer); the rest of the order prints where it always does. A screen
        that is not listed prints everywhere."""
        settings: SettingStore = hub.settings
        return settings.get("ticket_skips")

    @app.put("/settings/ticket_skips", dependencies=[Depends(a_manager)], responses=gives(TicketSkipsKept))
    def write_ticket_skips(body: TicketSkipsIn) -> dict[str, Any]:
        """A manager says which stations each screen prints no ticket at; the whole list at once, each screen
        once. A screen sent with no station is dropped from it. The next send prints by it."""
        return write_setting(app, "ticket_skips", body.model_dump(), clean_ticket_skips)

    # Printing: the hub prints its own jobs; a terminal in relay mode claims what is left ------------------
    @app.get("/print/printers", responses=gives(PrintersStanding))
    def list_printers() -> dict[str, Any]:
        """The printers as they stand: `name` is the station each prints for (the first of `stations`), `dialect`
        the language its tickets are in (resolved when the setting says auto); a relay prints to `address`."""
        printing: PrintService = hub.printing
        return {
            "printers": [
                {
                    "id": p.id,
                    "name": p.name,
                    "station": p.name,
                    "stations": list(p.stations),
                    "address": p.address,
                    "dialect": p.dialect,
                    "fallbacks": list(p.fallbacks),
                }
                for p in printing.printers
            ],
            "direct": printing.direct,
        }

    @app.get("/print/stations", responses=gives(StationsPrinting))
    def list_stations() -> dict[str, Any]:
        """Every station the menu knows, with how many dishes print there (their own or their category's), how
        many choices send a dish there as well, and the id of the printer serving it, if any; `missing` lists
        the stations with dishes and no printer, the takeout station among them when to-go orders print there.
        The printer settings screen shows these as the printers to add."""
        printing: PrintService = hub.printing
        menu: MenuService = hub.menu
        defs = menu.defs
        served: dict[str, str] = {}
        for p in printing.printers:
            for station in p.stations:
                served.setdefault(station, p.id)
        takeout = hub.settings.get("printers")["takeout_station"]
        dishes: dict[str, int] = {}
        for item in defs.items.values():
            prints_at = defs.inherited(item, "station") if item.active else None
            if prints_at:
                dishes[prints_at] = dishes.get(prints_at, 0) + 1
        routed: dict[str, int] = {}
        for option in defs.options.values():
            if option.routes_to and option.active:
                routed[option.routes_to] = routed.get(option.routes_to, 0) + 1
        codes = list(defs.stations) + [c for c in (*dishes, *routed, *served, takeout) if c and c not in defs.stations]
        stations = [
            {
                "code": code,
                "name": defs.localizer.text(defs.stations[code].names, "en") if code in defs.stations else code,
                "known": code in defs.stations,
                "dishes": dishes.get(code, 0),
                "choices": routed.get(code, 0),
                "printer": served.get(code),
                "takeout": code == takeout,
            }
            for code in dict.fromkeys(codes)
        ]
        missing = [
            st["code"] for st in stations if st["printer"] is None and (st["dishes"] or st["choices"] or st["takeout"])
        ]
        return {"stations": stations, "takeout_station": takeout, "missing": missing}

    @app.post("/print/discover", dependencies=[Depends(a_manager)], responses=gives(PrintersFound))
    async def discover_printers(body: DiscoverIn) -> dict[str, Any]:
        """Looks for printers (port 9100 open) on the subnets of the addresses given, of the printers already
        set and of this machine, and tells each one's language. A few seconds."""
        printing: PrintService = hub.printing
        # Only the restaurant's own network is searched, on a printer's port: never this machine, the hub's
        # own services beside the API, or anything outside (`discover.lan_subnets`). A subnet named outright
        # that is none of the restaurant's is refused; an address that only hints at one is passed over.
        own = discover.container_networks()
        try:
            if body.port not in discover.PRINTER_PORTS:
                raise discover.NotAPrinter(str(body.port))
            named = discover.lan_subnets(body.subnets, own=own, strict=True)
        except discover.NotAPrinter:
            raise HTTPException(422, {"error": "not_a_printer", "message": NOT_A_PRINTER}) from None
        printers = await run_in_threadpool(lambda: printing.printers)  # a setting: read off the server's loop
        hints = [*body.addresses, *(p.address for p in printers), *discover.own_addresses()]
        hinted = discover.lan_subnets(discover.subnets_for(hints, limit=len(hints)), own=own)
        subnets = list(dict.fromkeys([*named, *hinted]))[: discover.MAX_SUBNETS]
        found = await discover.discover(subnets, port=body.port) if subnets else []
        return {"subnets": subnets, "found": [f.as_json() for f in found]}

    @app.post("/print/identify", dependencies=[Depends(a_manager)], responses=gives(PrinterIdentity))
    async def identify_printer(body: IdentifyIn) -> dict[str, Any]:
        """Whether the printer at an address answers, and which language it speaks, without printing. The
        address is one of the restaurant's own network, on a printer's port (`discover.lan_target`): 422
        `not_a_printer` for anything else, and nothing is connected to."""
        try:
            discover.lan_target(body.address, own=discover.container_networks())
        except discover.NotAPrinter:
            raise HTTPException(422, {"error": "not_a_printer", "message": NOT_A_PRINTER}) from None
        return (await discover.identify(body.address)).as_json()

    @app.get("/print/jobs", responses=gives(PrintJobs))
    def list_jobs(status: str | None = Query(None, pattern="^(queued|leased|done|failed)$")) -> dict[str, Any]:
        """The newest print jobs, and `held`: the orders sent ahead of their time whose tickets are not made
        yet, each with when they print (`starts_ms`) and how many dishes wait."""
        printing: PrintService = hub.printing
        jobs = sorted(printing.store.all(), key=lambda j: j.created, reverse=True)
        if status is not None:
            jobs = [j for j in jobs if j.status == status]
        held = [{"order_id": h.order_id, "starts_ms": h.start_ms, "lines": len(h.lines)} for h in printing.held.all()]
        return {"jobs": [job_out(j, due_in=printing.store.due_in(j)) for j in jobs[:200]], "held": held}

    @app.post("/print/jobs/claim", responses=gives(JobClaimed))
    def claim_job(body: ClaimIn) -> dict[str, Any]:
        """A relay asks for one job for a printer it can reach; the bytes come with it. The tickets of orders
        sent ahead whose time has come are made first, so a relay finds them whether or not the hub's own
        loop got to them."""
        printing: PrintService = hub.printing
        printing.release_due()
        job = printing.store.claim(body.printers, body.relay)
        return {"job": job_out(job, with_data=True) if job else None}

    @app.post("/print/jobs/{job_id}/done", responses=gives(PrintJobNow))
    def job_done(job_id: str, body: ReportIn) -> dict[str, Any]:
        printing: PrintService = hub.printing
        try:
            return job_out(printing.store.done(job_id, body.by))
        except KeyError:  # never made, or printed so long ago that it is forgotten: one look, under the lock
            raise HTTPException(404, "no such job") from None

    @app.post("/print/jobs/{job_id}/failed", responses=gives(PrintJobNow))
    def job_failed(job_id: str, body: ReportIn) -> dict[str, Any]:
        printing: PrintService = hub.printing
        try:
            return job_out(printing.store.failed(job_id, body.by, body.error or "relay failed"))
        except KeyError:
            raise HTTPException(404, "no such job") from None

    @app.post("/print/test", status_code=202, responses=gives(DemoPrinted, 202))
    def test_print(body: TestPrintIn) -> dict[str, Any]:
        """The demo ticket to a configured printer, by id or station: the settings screen's test button. A
        printer that prints a ticket for each station prints the demo once for each, headed as its tickets
        will be, so the paper shows what was set; `tickets` says how many."""
        printing: PrintService = hub.printing
        printer = printing.printer(body.printer)
        if printer is None:
            raise HTTPException(404, {"error": "no_such_printer", "printers": [p.id for p in printing.printers]})
        jobs = [
            printing.queue(replace(DEMO, station=printing.head(printer, stations)), printer, title="Test print")
            for stations in printer.sets()
        ]
        return {**job_out(jobs[0]), "tickets": len(jobs)}
