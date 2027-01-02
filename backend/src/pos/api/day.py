"""The day's report on the wire. The figures live in `pos.orders.day`; this is the shape of the calls.

- `GET /reports/day?day=YYYY-MM-DD` (manager token): the report for that day of service, four in the morning
  to four the next; without `day`, the day that is running. See `day_report` for every figure and how they
  add up. `clock` is the time clock's part where the location uses it (hours worked that day, how many
  people, shifts nobody clocked out of, and for the running day who is on the clock now), else null. With
  `recent=true` the running day's `earlier` holds the open checks of these three days, and `left_open` is how
  many older ones there are (docs/left-open.md): a screen asks for it so, and one from before gets them all.
- `POST /reports/day/print` `{day, printer}` (manager token): the same figures on paper, at the printer
  asked for, else where the location's bills print. 409 `no_printer` when the location has none.

Reading a day changes nothing, and no day is closed: the report is reckoned again each time it is asked.
What it answers is written down in `pos.api.answers.day`, and every test that reads it holds it to that
(docs/answers.md).
"""

from __future__ import annotations

from datetime import date
from typing import TYPE_CHECKING, Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from .. import localtime
from ..identity.tokens import Grant
from ..orders.day import day_report
from ..orders.left_open import lately, parted
from ..printing.day import day_paper
from ..printing.service import PrintService
from .answers import gives
from .answers.day import DayReport
from .answers.prints import DayPaperPrinted
from .auth import holder
from .restaurant import greeting_of

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from ..orders.adjustments import PricingRules
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from ..timeclock import TimeClock

DAY = r"^\d{4}-\d{2}-\d{2}$"


class PrintDayIn(BaseModel):
    """The day to print, and the printer this screen keeps for its bills (by id); either may be left out."""

    day: str | None = Field(None, pattern=DAY)
    printer: str | None = Field(None, max_length=64)


def the_day(asked: str | None, now_ms: int) -> date:
    """The day of service asked for, as the hub names one; the running day when none is."""
    if asked is None:
        return localtime.service_day_of(now_ms)
    try:
        return localtime.a_day(asked)
    except ValueError as err:
        raise HTTPException(422, {"error": "bad_value", "message": "That is not a day."}) from err


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    clock: TimeClock
    menu: MenuService
    pricing: PricingRules
    printing: PrintService
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile


def clock_part(app: FastAPI, since: int, until: int, today: bool) -> dict[str, Any] | None:
    """The time clock's part of a day, where the location uses it: the hours worked, by how many people,
    the shifts nobody clocked out of, and for the running day who is on the clock now."""
    hub: Needs = app.state
    setting = hub.settings.get("time_clock")
    if not setting["enabled"]:
        return None
    hours = hub.clock.report(since, until, breaks_paid=setting["breaks_paid"])
    return {
        "worked_ms": hours["worked_ms"],
        "people": len(hours["people"]),
        "unended": hours["unended"],
        "on_now": [
            {
                "staff_id": s["staff_id"],
                "name": s["name"],
                "role": s["role"],
                "state": s["state"],
                "in_ms": s["in_ms"],
            }
            for s in (hours["on_now"] if today else [])
        ],
    }


def report_for(app: FastAPI, asked: str | None = None, *, recent: bool = False) -> dict[str, Any]:
    """The day's report as `GET /reports/day` answers it, reckoned now: for the day asked, else the one
    that is running. `recent` leaves the checks nobody touched for days out of `earlier`, unread, and says
    how many they are (`left_open`)."""
    hub: Needs = app.state
    store = hub.store
    now_ms = store.now_ms()
    day = the_day(asked, now_ms)
    since, until = localtime.service_day(day)
    # Every order opened before the day ended and touched since it began (the day's own, an older tab
    # paid that night), every order promised for the day (one rung earlier for it counts on it, even paid
    # and closed the day it was rung), and every order still open. The store cuts at the day's end: asked
    # only for what was touched since the day began, it handed over every order rung since, months of
    # them for a day last spring (docs/sales-report.md, "A year of history").
    entries = {e.order_id: e for e in lately(store, since, until)}
    still_open = store.index(status="open")
    left = 0
    if recent:
        # (none of them is the day's own, whatever day it is: one opened or promised that day came with the others)
        still_open, older = parted(still_open, now_ms)
        left = len(older)
    for entry in (*store.index(promised=(since, until)), *still_open):
        entries.setdefault(entry.order_id, entry)
    picked = [e for e in entries.values() if e.first_ms is not None and e.first_ms < until]
    report = day_report(
        store.views(picked),
        day,
        taxes=hub.taxes,
        rules=hub.pricing,
        defs=hub.menu.defs,
        now_ms=now_ms,
    )
    report["clock"] = clock_part(app, since, until, report["today"])
    if recent and report["today"]:
        report["left_open"] = left
    return report


def add_day_report(app: FastAPI) -> None:
    hub: Needs = app.state

    @app.get("/reports/day", dependencies=[Depends(holder("reports"))], responses=gives(DayReport))
    def read_day(
        day: str | None = Query(None, pattern=DAY, description="the day of service; the running one without it"),
        recent: bool = Query(False, description="without the checks left open for days: `left_open` counts them"),
    ) -> dict[str, Any]:
        """The day's report: sales, the money taken by how it was paid, the sales by menu and category, by
        kind of order, by who rang them in and by hour, what came off the checks, and what is still open. With
        `recent` the running day names no open check that nobody touched for three days of service
        (`pos.orders.left_open`) and says how many those are, in `left_open`."""
        return report_for(app, day, recent=recent)

    @app.post("/reports/day/print", status_code=202, responses=gives(DayPaperPrinted, 202))
    def print_day(
        grant: Annotated[Grant, Depends(holder("reports"))], body: PrintDayIn | None = None
    ) -> dict[str, Any]:
        """Prints the day's report where the location's bills print (or at `printer`); `printed_at` says
        which printer took it."""
        printing: PrintService = hub.printing
        printer = printing.bill_printer(body.printer if body is not None else None)
        if printer is None:
            raise HTTPException(409, {"error": "no_printer", "message": "No printer is set up for this location."})
        report = report_for(app, body.day if body is not None else None)
        paper = day_paper(report, head=greeting_of(app), at=localtime.now(), by=grant.name)
        job = printing.queue(paper, printer)
        return {
            "job_id": job.job_id,
            "day": report["day"],
            "printed_at": {"id": printer.id, "name": printing.head(printer)},
        }
