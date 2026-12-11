"""The prices that saves of the menu changed, on the wire (docs/price-changes.md). The list is made in
`pos.menu.price_changes` from the log the hub keeps of every save; this is the shape of the calls.

- `GET /admin/menu/price-changes?saves=20` (whoever may change the menu): the last saves that changed what a
  size sells for or what an option adds, newest first, each with when and by whom and every such price
  before and after, in menu order. No saves on a hub that keeps its menu in no database.
- `POST /admin/menu/price-changes/print` `{save, printer}`: one of those saves on paper, at the printer asked
  for, else where the location's bills print. 409 `no_printer` when the location has none, 404
  `no_such_save` for a save that is not among the last `PRINTABLE`.

Reading the list changes nothing, and nothing is sent anywhere: it is for whoever has to say the same prices
on the website's menu and on a printed one, which the POS changes neither of.
"""

from __future__ import annotations

from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from .. import localtime
from ..identity.tokens import Grant
from ..menu.service import MenuService
from ..printing.prices import price_paper
from ..printing.service import PrintService
from .answers import gives
from .answers.menu_editor import PriceChanges, PricePaperPrinted
from .auth import holder
from .restaurant import greeting_of

PRINTABLE = 100
"""How far back a save may be and still be printed: as many saves as the list gives at most."""


class PrintPricesIn(BaseModel):
    """The save to print (`save` as the list names it), and the printer this screen keeps for its bills (by
    id), which may be left out."""

    save: int
    printer: str | None = Field(None, max_length=64)


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    printing: PrintService


def add_price_changes(app: FastAPI) -> None:
    hub: Needs = app.state

    @app.get("/admin/menu/price-changes", dependencies=[Depends(holder("menu"))], responses=gives(PriceChanges))
    def read_price_changes(saves: int = Query(20, ge=1, le=PRINTABLE)) -> dict[str, Any]:
        """The last `saves` saves of the menu that changed a price, newest first, with each price they
        changed, before and after."""
        return {"saves": hub.menu.price_changes(saves)}

    @app.post("/admin/menu/price-changes/print", status_code=202, responses=gives(PricePaperPrinted, 202))
    def print_price_changes(grant: Annotated[Grant, Depends(holder("menu"))], body: PrintPricesIn) -> dict[str, Any]:
        """Prints the prices one save changed where the location's bills print (or at `printer`);
        `printed_at` says which printer took it."""
        printing: PrintService = hub.printing
        printer = printing.bill_printer(body.printer)
        if printer is None:
            raise HTTPException(409, {"error": "no_printer", "message": "No printer is set up for this location."})
        save = next((one for one in hub.menu.price_changes(PRINTABLE) if one["save"] == body.save), None)
        if save is None:
            raise HTTPException(404, {"error": "no_such_save", "message": "That save is not in the list any more."})
        paper = price_paper(save, head=greeting_of(app), at=localtime.now(), by=grant.name)
        job = printing.queue(paper, printer)
        return {
            "job_id": job.job_id,
            "save": save["save"],
            "printed_at": {"id": printer.id, "name": printing.head(printer)},
        }
