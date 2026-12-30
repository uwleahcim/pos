"""The prices that saves of the menu changed, on the wire (docs/price-changes.md). The list is made in
`pos.menu.price_changes` from the log the hub keeps of every save; this is the shape of the calls.

- `GET /admin/menu/price-changes?saves=20` (whoever may change the menu): the last saves that changed what a
  size sells for, as usual or at a menu's own price, or what an option adds, newest first, each with when
  and by whom and every such price before and after, in menu order: the menus' own after the sizes, by menu,
  each saying which (`menu`). No saves on a hub that keeps its menu in no database.
- `POST /admin/menu/price-changes/print` `{save, printer}`: one of those saves on paper, at the printer asked
  for, else where the location's bills print. 409 `no_printer` when the location has none, 404
  `no_such_save` for a save that is not among the last `PRINTABLE`.
- `POST /admin/menu/price-changes/{save}/back` `{revision, prices}`: the old prices of one of those saves
  put back on the menu, as one save by whoever asked ("Put the old prices back"; the rules are
  `pos.menu.put_back`). `prices` is what the page showed would go back (`{kind, id, price}`: the lines of
  the save that say `back`, a line that says a `menu` as the kind "menu") and `revision` the one the read
  gave. 409 `stale` where the menu was saved since or what would go back is another than was shown, 409
  `ends_by_itself` for the start of a stretch of days whose end still waits, 422 `nothing_new` where no price
  would go back, 422 `bad_price` for what cannot be read, 404 `no_such_save`, 503 `read_only` on a standby.
  Nothing is changed in any of these.

Reading the list changes nothing, and nothing is sent anywhere: it is for whoever has to say the same prices
on the website's menu and on a printed one, which the POS changes neither of. Putting prices back changes
the menu of the POS, like a save, and nothing else.
"""

from __future__ import annotations

from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from .. import localtime
from ..identity.tokens import Grant
from ..menu import ahead
from ..menu.defs import ReadOnlyError, StaleMenu
from ..menu.service import MenuService
from ..printing.prices import price_paper
from ..printing.service import PrintService
from .answers import gives
from .answers.menu_editor import PriceChanges, PricePaperPrinted, PricesPutBack
from .auth import holder
from .restaurant import greeting_of

PRINTABLE = 100
"""How far back a save may be and still be printed: as many saves as the list gives at most."""


class PrintPricesIn(BaseModel):
    """The save to print (`save` as the list names it), and the printer this screen keeps for its bills (by
    id), which may be left out."""

    save: int
    printer: str | None = Field(None, max_length=64)


class PutBackIn(BaseModel):
    """What the page showed before the press that puts a save's old prices back: the menu's revision as
    its list said it, and every line that would go back with the price it would have (`{kind, id, price}`).
    Both are always sent: a body without either is refused, and changes nothing."""

    revision: int
    prices: list[Annotated[dict[str, Any], Field(max_length=8)]] = Field(max_length=5000)


REFUSALS = {"ends_by_itself": 409}
"""The status a refusal of the rules is answered with, where it is not 422 (`pos.menu.put_back.held`)."""


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    printing: PrintService


def add_price_changes(app: FastAPI) -> None:
    hub: Needs = app.state

    @app.get("/admin/menu/price-changes", dependencies=[Depends(holder("menu"))], responses=gives(PriceChanges))
    def read_price_changes(saves: int = Query(20, ge=1, le=PRINTABLE)) -> dict[str, Any]:
        """The last `saves` saves of the menu that changed a price, newest first, with each price they
        changed, before and after, and what putting it back would do; `revision` is the menu's."""
        return hub.menu.price_changes_read(saves)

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

    @app.post("/admin/menu/price-changes/{save}/back", responses=gives(PricesPutBack))
    def put_prices_back(grant: Annotated[Grant, Depends(holder("menu"))], save: int, body: PutBackIn) -> dict[str, Any]:
        """Puts the old prices of one save back on the menu, as a save by whoever asked, where they are
        exactly the ones their page showed. `put_back` is the save, `prices` how many went back, and
        `saves` and `revision` are what the read answers afterwards."""
        menu: MenuService = hub.menu
        try:
            done = menu.put_back(
                save,
                shown=body.prices,
                expect=body.revision,
                actor=f"{grant.name} ({grant.staff_id})",
                among=PRINTABLE,
            )
        except ahead.Refused as err:
            status = REFUSALS.get(err.code, 422)
            raise HTTPException(status, {"error": err.code, "message": err.message}) from err
        except (StaleMenu, ahead.NotAsShown) as err:
            # the menu was saved since: what was shown is not what would be put on it
            raise HTTPException(409, {"error": "stale", "revision": menu.revision}) from err
        except ReadOnlyError as err:
            # a standby hub: prices are put back through the hub in charge, as the menu is saved through it
            raise HTTPException(503, {"error": "read_only"}) from err
        if done is None:
            raise HTTPException(404, {"error": "no_such_save", "message": "That save is not in the list any more."})
        return done
