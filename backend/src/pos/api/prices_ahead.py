"""New prices that start on a day, on the wire (docs/prices-ahead.md). The rules are in `pos.menu.ahead`;
this is the shape of the calls. All four are for whoever may change the menu.

- `GET /admin/menu/prices-ahead`: the sets that wait for their day, the soonest day first, each with every
  price as the menu has it now and as it will be.
- `POST /admin/menu/prices-ahead` `{day, prices, revision}`: keeps new prices for a day. `prices` is a list of
  `{kind, id, price}`: a size ("size", "WINGS:6pc") or an option ("option", "addons:shrimp") and what it
  sells for, or adds, from that day. The menu is not changed. 422 with `error` and `message` for a day that is
  not after today (`bad_day`), a price that is none (`bad_price`) and a set with no new price in it
  (`nothing_new`); 409 `already_waits` where one of them waits for a new price already, and 409 `stale` where
  the menu moved since `revision`.
- `DELETE /admin/menu/prices-ahead/{id}`: takes a set back before its day. 409 `started` once its prices are
  on the menu, 404 `no_such_set`.
- `POST /admin/menu/prices-ahead/print` `{id, printer}`: a set on paper, at the printer asked for, else where
  the location's bills print. 409 `no_printer`, 404 `no_such_set` for one that waits no longer.

Nothing here changes the menu: the hub does that by itself on the day (`MenuService.refresh`). And nothing is
sent anywhere: the menu on the website and a printed menu are changed by whoever keeps them.
"""

from __future__ import annotations

from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, Field

from .. import localtime
from ..identity.tokens import Grant
from ..menu import ahead
from ..menu.defs import ReadOnlyError, StaleMenu
from ..menu.service import MenuService
from ..printing.prices import ahead_paper
from ..printing.service import PrintService
from .answers import gives
from .answers.menu_editor import PricesAhead, PricesAheadPrinted, PricesKeptAhead, PricesTakenBack
from .auth import holder
from .restaurant import greeting_of

REFUSALS = {"already_waits": 409}
"""The status of a refusal that is not 422: what was asked is in order, and something that waits is in its way."""


class KeepAheadIn(BaseModel):
    """New prices and the day they start ("2027-01-01"). `revision` is the menu's as the editor read it:
    the prices typed there were typed against that menu."""

    day: str = Field(max_length=10)
    prices: list[Annotated[dict[str, Any], Field(max_length=8)]] = Field(max_length=5000)
    revision: int | None = None


class PrintAheadIn(BaseModel):
    """The set to print (`id` as the list names it), and the printer this screen keeps for its bills (by
    id), which may be left out."""

    id: int
    printer: str | None = Field(None, max_length=64)


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    printing: PrintService


def add_prices_ahead(app: FastAPI) -> None:
    hub: Needs = app.state

    def read_only(err: ReadOnlyError) -> HTTPException:
        # a standby hub: prices are kept through the hub in charge, as the menu is saved through it
        return HTTPException(503, {"error": "read_only"})

    @app.get("/admin/menu/prices-ahead", dependencies=[Depends(holder("menu"))], responses=gives(PricesAhead))
    def read_prices_ahead() -> dict[str, Any]:
        """The prices that wait for their day, set by set, the soonest day first."""
        return {"waiting": hub.menu.prices_ahead()}

    @app.post("/admin/menu/prices-ahead", status_code=201, responses=gives(PricesKeptAhead, 201))
    def keep_prices_ahead(grant: Annotated[Grant, Depends(holder("menu"))], body: KeepAheadIn) -> dict[str, Any]:
        """Keeps new prices for a day. The menu rings as it did until then. `kept` is the new set as the
        list says it, `waiting` the whole list with it."""
        menu: MenuService = hub.menu
        try:
            kept = menu.keep_ahead(
                body.day, body.prices, actor=f"{grant.name} ({grant.staff_id})", expect=body.revision
            )
        except ahead.Refused as err:
            status = REFUSALS.get(err.code, 422)
            raise HTTPException(status, {"error": err.code, "message": err.message}) from err
        except StaleMenu as err:
            raise HTTPException(409, {"error": "stale", "revision": err.current}) from err
        except ReadOnlyError as err:
            raise read_only(err) from err
        return {"kept": kept, "waiting": menu.prices_ahead()}

    @app.delete("/admin/menu/prices-ahead/{set_id}", responses=gives(PricesTakenBack))
    def take_prices_back(grant: Annotated[Grant, Depends(holder("menu"))], set_id: int) -> dict[str, Any]:
        """Takes a set back before its day: it never starts. `waiting` is the list without it."""
        menu: MenuService = hub.menu
        try:
            outcome = menu.take_ahead_back(set_id, actor=f"{grant.name} ({grant.staff_id})")
        except ReadOnlyError as err:
            raise read_only(err) from err
        if outcome == ahead.UNKNOWN:
            raise HTTPException(404, {"error": "no_such_set", "message": "Those prices are not kept here."})
        if outcome == ahead.STARTED:
            raise HTTPException(
                409,
                {
                    "error": "started",
                    "message": "Those prices started already: they are on the menu now. "
                    "To change one, type it in its box and press Save.",
                },
            )
        return {"taken_back": set_id, "waiting": menu.prices_ahead()}

    @app.post("/admin/menu/prices-ahead/print", status_code=202, responses=gives(PricesAheadPrinted, 202))
    def print_prices_ahead(grant: Annotated[Grant, Depends(holder("menu"))], body: PrintAheadIn) -> dict[str, Any]:
        """Prints the prices of one set where the location's bills print (or at `printer`); `printed_at`
        says which printer took it."""
        printing: PrintService = hub.printing
        printer = printing.bill_printer(body.printer)
        if printer is None:
            raise HTTPException(409, {"error": "no_printer", "message": "No printer is set up for this location."})
        kept = next((one for one in hub.menu.prices_ahead() if one["id"] == body.id), None)
        if kept is None:
            raise HTTPException(404, {"error": "no_such_set", "message": "Those prices do not wait any more."})
        paper = ahead_paper(kept, head=greeting_of(app), at=localtime.now(), by=grant.name)
        job = printing.queue(paper, printer)
        return {
            "job_id": job.job_id,
            "id": kept["id"],
            "printed_at": {"id": printer.id, "name": printing.head(printer)},
        }
