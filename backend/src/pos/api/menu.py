"""The menu as the screens read it, the 86 board, and the price of a line before it is rung in. The menu itself
is `pos.menu`; editing it is `pos.api.menu_admin`.

- `GET /menu?channel=&locale=`: the menus open now. `GET /menu/revision`: what moves when the menu is edited.
- `GET /menu/items`: every dish with its sizes and choices, in one read. `GET /menu/items/{item_id}`: one.
- `GET /menu/allergens`, `GET /menu/search?q=`.
- `GET /menu/86`: what the kitchen is out of, and every dish with a number left. `POST /menu/86`
  `{target_id, also, status, until, by, reason, remaining}`: 86 a size or an option (and the same thing
  elsewhere) for tonight or until it is brought back, bring it back, or put a number on it. 503 `read_only`
  on a standby hub.
- `POST /menu/price`: a configured line as the menu prices it, so a screen can show the price before adding
  it. The price that counts is the hub's own, when the line arrives (`pos.api.ops.price_lines`).
"""

from __future__ import annotations

from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Request, Response
from pydantic import BaseModel, Field

from ..menu.defs import ReadOnlyError as MenuReadOnly
from ..menu.service import MenuService
from ..sync.oplog import without_cost
from .answers import gives
from .answers.menu import AllergensListed, Dish, DishesOnMenu, EightySixBoard, MenuHits, MenuRevision, Menus
from .answers.order import Priced
from .auth import Signing, acting_name, somebody
from .conditional import answered, polled, written
from .ops import COUNTED_OUT


class AvailabilityIn(BaseModel):
    target_id: str = Field(description="a variant id (one size) or an option id")
    also: list[str] = Field(
        default_factory=list,
        max_length=100,
        description="marked the same at the same moment: the dish's other sizes, the same choice in other groups",
    )
    status: str = Field(pattern="^(available|sold_out)$")
    until: str | None = Field(
        None,
        pattern="^tonight$",
        description="with `sold_out`: on sale again by itself when the night is over; else when it is brought back",
    )
    by: str | None = None
    reason: str | None = None
    remaining: int | None = Field(
        None, ge=1, le=999, description="with `available`, for a size: how many are left to sell tonight"
    )


class PriceIn(BaseModel):
    variant_id: str
    entry_id: str | None = None
    selections: list[Annotated[dict[str, Any], Field(max_length=50)]] = Field(default_factory=list, max_length=200)
    components: list[Annotated[dict[str, Any], Field(max_length=50)]] = Field(default_factory=list, max_length=200)
    notes: str | None = None
    price: str | None = Field(None, description="typed when rung, for a dish that asks its price")
    name: str | None = Field(None, description="typed when rung, for an off-menu dish")


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService


def add_menu(app: FastAPI) -> None:
    """`GET /menu` and what hangs under it, the 86 board and `POST /menu/price`."""
    hub: Needs = app.state

    # Menu: the apps show it and send choices back; prices and tax come from here --------------------------
    @app.get("/menu", responses=gives(Menus))
    def read_menu(channel: str = "pos", locale: str = "en") -> Response:
        """The menus open now for a channel, and the choices their dishes ask for that are only words
        (`choices`), which a screen marks sold out where they are picked. `revision` moves whenever the menu
        is edited. Every screen with a menu open reads this at once when the feed says the menu changed (a
        save, an 86), so it is written straight to JSON like the reads the screens poll."""
        menu: MenuService = hub.menu
        menu.refresh()
        return polled(
            {"menus": menu.menus(channel, locale), "choices": menu.word_choices(locale), "revision": menu.revision}
        )

    @app.get("/menu/revision", responses=gives(MenuRevision))
    def menu_revision() -> dict[str, Any]:
        """What a terminal polls to know when to reload its menu: the revision moves on every save."""
        menu: MenuService = hub.menu
        menu.refresh()
        return {"revision": menu.revision}

    @app.get("/menu/allergens", responses=gives(AllergensListed))
    def read_allergens(locale: str = "en") -> dict[str, Any]:
        """The allergens the menu lists, in its order: what a server picks from when a guest tells of an
        allergy (an `allergy` operation on the order names them by `code`)."""
        menu: MenuService = hub.menu
        menu.refresh()
        listed = sorted(menu.defs.allergens.values(), key=lambda a: (a.sort, a.code))
        return {"allergens": [{"code": a.code, "name": menu.defs.localizer.text(a.names, locale)} for a in listed]}

    @app.get("/menu/items", responses=gives(DishesOnMenu))
    def read_items(request: Request, channel: str = "pos", locale: str = "en") -> Response:
        """Every dish on the menus open now with its sizes and choices, in one read. A terminal saves them
        with the menu, so it can still take orders when no backend answers (ADR 6, capture-only mode).

        Every screen asks for this in the instant it hears that the menu was saved, and for this
        restaurant's menu it is half a second's work and over nine megabytes: worked out and written once
        for all of them (`MenuService.once`), with the revision of the menu the dishes are of."""
        menu: MenuService = hub.menu
        menu.refresh()
        dishes = menu.once(
            ("items", channel, locale),
            lambda still: written({"revision": still.revision, "items": still.details(channel, locale)}),
        )
        return answered(request, dishes)

    @app.get("/menu/items/{item_id}", responses=gives(Dish))
    def read_item(item_id: str, entry: str | None = None, locale: str = "en") -> dict[str, Any]:
        menu: MenuService = hub.menu
        menu.refresh()
        if item_id not in menu.defs.items:
            raise HTTPException(404, "no such item")
        try:
            return menu.item(item_id, entry, locale)
        except KeyError:  # taken off the menu by a save that landed between the look above and this one
            raise HTTPException(404, "no such item") from None

    @app.get("/menu/search", responses=gives(MenuHits))
    def search_menu(q: str, channel: str = "pos", locale: str = "en") -> dict[str, Any]:
        menu: MenuService = hub.menu
        return {"hits": menu.search(q, channel, locale)}

    @app.get("/menu/86", responses=gives(EightySixBoard))
    def eighty_sixed() -> dict[str, Any]:
        """The 86 board: what the kitchen is out of right now (`status` sold_out), and every dish with a
        number left (`left` of the `total` typed; `status` available while any is left), the ones that are
        out first, then the fewest left."""
        menu: MenuService = hub.menu
        return {"items": menu.eighty_sixed()}

    @app.post("/menu/86", dependencies=[Depends(somebody)], responses=gives(EightySixBoard))
    def set_86(body: AvailabilityIn) -> dict[str, Any]:
        """86 a size or an option (`sold_out`), or bring it back (`available`). Stored with the menu, so a
        restart keeps the board. With `until` "tonight" it is on sale again by itself when the night is over
        (4 AM); without, when somebody brings it back. `also` are marked the same in the same moment, all of
        them or none: the dish's other sizes, or the same choice where it stands in other groups.

        `available` with `remaining` puts a number left on a size instead: every one sold takes it down, one
        removed or voided gives it back, at zero the dish is sold out, and the count clears when the night
        is over. Setting it again starts from the new number; `available` without it takes the count off."""
        by = acting_name(hub, body.by)  # whoever signed in at the screen
        menu: MenuService = hub.menu
        for target in (body.target_id, *body.also):
            if target not in menu.defs.variants and target not in menu.defs.options:
                message = "That is not on the menu any more."  # taken off it while a screen had its box open
                raise HTTPException(404, {"error": "unknown_id", "id": target, "message": message})
        one_size = body.target_id in menu.defs.variants and not body.also
        if body.remaining is not None and (body.status != "available" or not one_size):
            # a number left is for a dish that is on sale, one size at a time; a choice that is only a word has none
            raise HTTPException(422, {"error": "bad_count", "id": body.target_id})
        try:
            menu.set_availability(
                body.target_id,
                body.status,
                reason=body.reason,
                by=by,
                remaining=body.remaining,
                tonight=body.until == "tonight",
                also=body.also,
            )
        except MenuReadOnly as err:
            # A standby hub: the screen moves to the next address, as it does with an order (and this hub's
            # own board is as it was).
            raise HTTPException(503, {"error": "read_only"}) from err
        return {"items": menu.eighty_sixed()}

    @app.post("/menu/price", responses=gives(Priced))
    def price_line(body: PriceIn) -> dict[str, Any]:
        """A preview of one configured line, so the screen can show the price before adding it. It does
        not say that a counted dish has none left: the dish being previewed may be the last one, already on
        a check and now being changed, and that is settled when the line arrives (`count_ops`)."""
        menu: MenuService = hub.menu
        menu.refresh()
        try:
            # what it costs to make is not a screen's
            priced: dict[str, Any] = without_cost(menu.priced(body.model_dump()))
            priced["problems"] = [p for p in priced["problems"] if p["code"] != COUNTED_OUT]
            return priced
        except KeyError as err:
            raise HTTPException(404, {"error": "unknown_id", "id": str(err)}) from err
