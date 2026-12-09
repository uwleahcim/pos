"""The guest's bill on the wire: its setting, printing one, and the sample. What a bill says is `pos.printing.bill`.

- `POST /orders/{order_id}/bill` `{printer, check}`: prints the bill of an order, one for each check of a
  split table. 409 `nothing_on_check`, `no_such_check`, `no_printer`.
- `GET /settings/bill`: where bills print and the lines at their foot, with the printers to pick from.
- `PUT /settings/bill` (manager token): sets them.
- `POST /print/bill-sample` (manager token): a made-up bill under the lines given, to read them on paper.

The top of the bill is what the restaurant says of itself (`pos.api.restaurant`): `bill_head` is those lines,
and the guest display shows the same ones (`pos.api.guest_display`).
"""

from __future__ import annotations

import logging
from collections.abc import Mapping
from dataclasses import replace
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, Field

from .. import localtime
from ..orders.check import check_for
from ..printing.bill import SAMPLE, bill_for, clean_bill
from ..printing.printers import Printer
from ..printing.service import PrintService
from ..settings import SettingStore
from ..sync.oplog import OpStore
from .answers import gives
from .answers.printing import BillKept
from .answers.prints import BillPrinted, SamplePrinted
from .auth import a_manager
from .printing import job_out
from .restaurant import restaurant_of
from .settings import write_setting

if TYPE_CHECKING:
    from collections.abc import Callable

    from ..orders.adjustments import PricingRules
    from ..tax.model import TaxProfile

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

log = logging.getLogger(__name__)


class PrintBillIn(BaseModel):
    """A guest's bill for an order. `printer` is the one this screen keeps for its bills, by id; without it
    the bill prints where the location's bills do. `check` asks for one of a split table's bills, by the
    check's number; without it every check of the table prints."""

    printer: str | None = Field(None, max_length=64)
    check: int | None = Field(None, ge=1)


class BillIn(BaseModel):
    """The guest's bill as a manager sets it. One left out stays as it is; `printer` null is the usual one."""

    printer: str | None = Field(None, description="the id of the printer bills print at")
    header: list[str] | None = Field(
        None,
        max_length=20,
        description="the lines at the top from before the restaurant's details had a page of their own "
        "(`PUT /settings/restaurant`); they head the bill only until those are saved once",
    )
    footer: list[str] | None = Field(None, max_length=20, description="the lines that close the bill")


NO_NAME = "the restaurant"
"""What a location is called in a text to a customer until `POS_LOCATION` names it; never printed on a bill."""


def bill_head(app: FastAPI, setting: Mapping[str, Any]) -> tuple[str, ...]:
    """The top of the bill: the restaurant's name, its address and its phone number, a line each
    (`restaurant_of`). Until a manager has saved the restaurant's details, the lines once typed at the top of
    the bill (`setting`, the `bill` setting), or the location's name where none were."""
    return restaurant_of(app, setting).head()


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    bill_points: Callable[..., Any]
    bill_points_sample: Callable[..., Any]
    pricing: PricingRules
    printing: PrintService
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_bills(app: FastAPI) -> None:
    """`POST /orders/{order_id}/bill`, `GET` and `PUT /settings/bill`, and `POST /print/bill-sample`."""
    hub: Needs = app.state

    @app.post("/orders/{order_id}/bill", status_code=202, responses=gives(BillPrinted, 202))
    def print_bill(order_id: str, body: PrintBillIn | None = None) -> dict[str, Any]:
        """Prints the guest's bill for the order: its check as `GET /orders/{id}/check` reckons it at this
        moment, under the location's own lines. It prints at the printer asked for, else where the location's
        bills print; `printed_at` says which (its id and name). An order of any status prints (a closed one
        is a copy for the guest). A table that pays on several checks gets a bill for each (`bills` says how
        many, `jobs` lists them), or the one asked for by `check`. 409 `nothing_on_check` for a check with
        no dish, `no_such_check` for a number the table has no check for, `no_printer` when the location
        has none."""
        store: OpStore | PgOpStore = hub.store
        state = store.view(order_id)
        if state is None:
            raise HTTPException(404, "no such order")
        check = check_for(state, hub.taxes, hub.pricing)
        if not check["lines"]:
            raise HTTPException(409, {"error": "nothing_on_check", "message": "There is nothing on this check yet."})
        printing: PrintService = hub.printing
        printer = printing.bill_printer(body.printer if body is not None else None)
        if printer is None:
            raise HTTPException(409, {"error": "no_printer", "message": "No printer is set up for this location."})
        numbers: list[int | None] = [part["check"] for part in check["checks"]]
        asked = body.check if body is not None else None
        if asked is not None and asked not in numbers:
            raise HTTPException(409, {"error": "no_such_check", "message": f"There is no check {asked} here."})
        setting = hub.settings.get("bill")
        place, foot, at = restaurant_of(app, setting), tuple(setting["footer"]), localtime.now()
        try:  # the guest's points, where the location's bills say them (`pos.api.guests`)
            points = hub.bill_points(state, check)
        except Exception:  # noqa: BLE001 - a bill prints whether or not the guest's points can be read
            log.exception("a guest's points could not be read for the bill")
            points = ()
        jobs = [
            job_out(
                printing.queue(
                    bill_for(check, state.fields, place=place, foot=foot, at=at, number=n, points=points), printer
                )
            )
            for n in ([asked] if asked is not None else numbers or [None])
        ]
        return {**jobs[0], "jobs": jobs, "bills": len(jobs), "printed_at": printer_out(printer)}

    def printer_out(printer: Printer) -> dict[str, str]:
        return {"id": printer.id, "name": hub.printing.head(printer)}

    def bill_setting() -> dict[str, Any]:
        printing: PrintService = hub.printing
        now, usual = printing.bill_printer(), printing.bill_printer(location=False)
        return {
            **hub.settings.get("bill"),
            "printers": [printer_out(p) for p in printing.printers],
            "prints_at": now.id if now is not None else None,
            "usual": usual.id if usual is not None else None,
        }

    @app.get("/settings/bill", responses=gives(BillKept))
    def read_bill() -> dict[str, Any]:
        """The guest's bill: `printer`, the id of the printer the location's bills print at (null: the takeout
        station's, else the first), and `footer`, the lines at its foot (`header`: the lines once typed for
        its top, which `GET /settings/restaurant` carries over). With them, for
        the screens: `printers`, every printer by id and the name that heads its tickets; `prints_at`, the id
        of the printer a bill comes out of when a screen asks for none (null with no printer at all); and
        `usual`, the one it would come out of if the location named none."""
        return bill_setting()

    @app.put("/settings/bill", dependencies=[Depends(a_manager)], responses=gives(BillKept))
    def write_bill(body: BillIn) -> dict[str, Any]:
        """A manager sets where bills print and what stands at their top and foot; one left out of the call
        stays as it is. The next bill prints by it."""
        settings: SettingStore = hub.settings
        write_setting(app, "bill", {**settings.get("bill"), **body.model_dump(exclude_unset=True)}, clean_bill)
        return bill_setting()

    @app.post(
        "/print/bill-sample", status_code=202, dependencies=[Depends(a_manager)], responses=gives(SamplePrinted, 202)
    )
    def print_bill_sample(body: BillIn) -> dict[str, Any]:
        """A made-up bill under the lines given (the saved ones for any left out), at the printer given: what
        the bill settings' sample button prints, so a manager reads the heading on paper before saving it."""
        printing: PrintService = hub.printing
        try:
            tried = clean_bill({**hub.settings.get("bill"), **body.model_dump(exclude_unset=True)})
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        printer = printing.bill_printer(tried["printer"], location=False)
        if printer is None:
            raise HTTPException(409, {"error": "no_printer", "message": "No printer is set up for this location."})
        place = restaurant_of(app, tried)
        sample = replace(
            SAMPLE,
            head=place.head(),
            place=place,
            foot=tuple(tried["footer"]),
            at=localtime.now(),
            points=hub.bill_points_sample(),  # as a real bill would say them, where bills say points
        )
        job = printing.queue(sample, printer, title="Sample bill")
        return {**job_out(job), "printed_at": printer_out(printer)}
