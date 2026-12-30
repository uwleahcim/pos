"""New prices that start on a day, on the wire (docs/prices-ahead.md). The rules are in `pos.menu.ahead`;
this is the shape of the calls. All nine are for whoever may change the menu.

- `GET /admin/menu/prices-ahead`: the sets that wait for their day (`waiting`), the soonest day first, each
  with every price as the menu has it now and as it will be. With them the sets that were kept for a stretch
  of days and whose days are over (`ran`), the latest first and no more than twelve, each as what keeping it
  again would do to the menu now (`was` the menu's price, `now` the price of those days, `of` how many prices
  it had then), and the menu's `revision` both were reckoned against. To keep one of `ran` again for new
  days, its prices are sent to the call below with that revision: no call of its own. `kinds` says what this
  hub can keep a price of: a screen asks an older hub, which says none, for sizes and options alone.
- `POST /admin/menu/prices-ahead` `{day, last, name, prices, revision}`: keeps new prices for a day. `prices`
  is a list of `{kind, id, price}`: a size ("size", "WINGS:6pc"), the price a menu has of its own for one
  ("menu", "lunch:WINGS@WINGS:6pc": the dish's place on that menu, and the size) or an option ("option",
  "addons:shrimp") and what it sells for, or adds, from that day. The first price a menu is given for a size
  is saved, not kept for a day: until it has one there is none to change. With `last` (a day, the first or
  one after it) they are kept for the days up to that one: the prices the menu has when they start come back
  by themselves the day after it. Left out, they stay until somebody changes them. With `name` ("New Year's
  Eve", 40 letters at the most) every list says it beside their days; left out or empty, they have none. The
  menu is not changed. 422 with `error` and `message` for a day that is not after today or a last day before
  the first (`bad_day`), a name that is too long (`bad_name`), a price that is none (`bad_price`) and a set
  with no new price in it (`nothing_new`); 409 `already_waits` where one of them waits for a new price
  already, and 409 `stale` where the menu moved since `revision`.
- `PUT /admin/menu/prices-ahead/{id}` `{day, last, prices}`: changes a set that waits. `day` is the day it is
  to start instead (left out: the day stays); `last` its last day from now on, or "none" for none, so that its
  prices stay (left out: as it was; a set of prices that come back has none of its own); `prices` a list of
  `{kind, id, price}` for what the set has a price for: the price that is to wait from now on, or no price
  (null) to take that one out of the set. The menu is not changed. What changes nothing is answered as what
  was done: the set as it stands. 422 `bad_day` (also a day past a last day that stays, and a last day for
  prices that come back), `bad_price` (also a price of something the set has none for) and
  `nothing_new` (the set would be left with no price: it is taken back whole); 409 `started` once its prices
  are on the menu, 404 `no_such_set` for one that was taken back.
- `POST /admin/menu/prices-ahead/{id}/prices` `{revision, day, last, prices}`: adds new prices to a set that
  waits for its first day, in place of keeping them as a second set for the same day. `prices` is as the
  call that keeps new prices takes it, and `revision` the menu's as the editor read it: the prices were
  typed against that menu. `day` and `last` are the set's first and last day as the screen that asks
  showed them (`last` left out or null: it has none). The menu is not changed: the new prices wait, and
  start and end with the others of the set. Answered with `added` (the set as the list says it afterwards)
  and `waiting`. 409 `changed` where the set has other days by now (nothing is added; read the list
  again), 409 `comes_back` for a set of prices that come back, 409 `already_waits` where one of them waits
  for a new price already, in this set or another, 409 `stale` where the menu moved since `revision`, 409
  `started` once the set's prices are on the menu, 404 `no_such_set`, and 422 `bad_price` and `nothing_new`
  as the call that keeps answers them.
- `PUT /admin/menu/prices-ahead/{id}/name` `{name}`: names a set, or with no name (null, or nothing but
  room) takes its name away. For a set that waits, one that runs and one whose days are over alike: a name
  is a label. No price and no day is another for it, the menu is not changed, and the set does not count as
  changed while it waited. The prices that come back after a stretch are called what the stretch is called,
  so naming either names both. Answered as the read is, with `named` (the id) and `name` (as it is kept).
  422 `bad_name` for more than 40 letters, 404 `no_such_set` for a set that was taken back or never was.
- `DELETE /admin/menu/prices-ahead/{id}`: takes a set back before its day. 409 `started` once its prices are
  on the menu, 404 `no_such_set`.
- `POST /admin/menu/prices-ahead/{id}/now` `{revision, prices}`: ends a stretch of days now, before its last
  day. `id` is the set of the prices that come back after it: they are put on the menu then and there, as a
  save in the name of whoever asked. It is the one call here that changes the menu, and it changes nothing
  that was not seen first: `prices` is what the screen showed of the set (a list of `{kind, id, price}`, each
  line of it with the price that comes back) and `revision` the menu's as the list said it, and both are
  asked for. Answered as the read is, with `ended` (the id): the set waits no longer, and the stretch is
  among what ran. 409 `stale` where the menu was saved since `revision` or the set is another than was
  shown (nothing is changed; read the list again), 409 `started` once the prices are on the menu, 409
  `not_running` for a set that is no prices that come back, 422 `nothing_new` where the menu has those prices
  already, 422 `bad_price` for a list that does not read, 404 `no_such_set`, and 409 `cannot_start` where
  the menu's tables would not take them.
- `POST /admin/menu/prices-ahead/{id}/start` `{revision, prices}`: starts prices that wait for their first
  day now, before that day. They are put on the menu then and there, as a save in the name of whoever
  asked, and like the call above it changes nothing that was not seen first: `prices` is what the screen
  showed of the set (each line of it with the price it starts at) and `revision` the menu's as the list
  said it, and both are asked for. A set kept with a last day leaves the prices that come back behind, as
  it does on its day, and keeps that last day. Answered as the read is, with `started` (the id). 409
  `comes_back` for a set of prices that come back (that is an end, asked for with the call above), and
  everything else as the call above answers it: 409 `stale`, 409 `started`, 422 `nothing_new`, 422
  `bad_price`, 404 `no_such_set`, 409 `cannot_start`.
- `POST /admin/menu/prices-ahead/print` `{id, printer}`: a set on paper, at the printer asked for, else where
  the location's bills print. 409 `no_printer`, 404 `no_such_set` for one that waits no longer.

A set kept with a last day leaves a second one behind when it starts, which the hub keeps by itself: the
prices from before, for the day after the last (`back_from` says the day of the prices it ends). It is in the
list like every set, and is changed, printed and taken back by the same calls: taken back, the prices of the
stretch stay.

Nothing else here changes the menu: the hub does that by itself on the day (`MenuService.refresh`). And
nothing is sent anywhere: the menu on the website and a printed menu are changed by whoever keeps them.

A set that was kept, changed, added to, named, taken back, or started or ended early is told to the screens
on the change feed (`prices_ahead`), so a list of what waits that is up at another terminal marks its "Read
again" at once. For the first five the menu did not change, and `menu` is not told: no screen reads the menu
again for it. The day's start is a save, told as `menu`, and so is a start or an end at a press.
"""

from __future__ import annotations

from collections.abc import Callable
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
from .answers.menu_editor import (
    PricesAddedAhead,
    PricesAhead,
    PricesAheadChanged,
    PricesAheadNamed,
    PricesAheadPrinted,
    PricesEndedNow,
    PricesKeptAhead,
    PricesStartedNow,
    PricesTakenBack,
)
from .auth import holder
from .feed import ChangeFeed
from .restaurant import greeting_of

REFUSALS = {"already_waits": 409, "changed": 409, "comes_back": 409, "not_running": 409}
"""The status of a refusal that is not 422: what was asked is in order, and something that waits is in its
way, or the set it names is not one it can be asked of."""


class KeepAheadIn(BaseModel):
    """New prices and the day they start ("2027-01-01"), and where they are for a stretch of days the last
    of them (`last`; left out, they stay). `name` is what they are called ("New Year's Eve"; left out, they
    have no name). `revision` is the menu's as the editor read it: the prices typed there were typed
    against that menu."""

    day: str = Field(max_length=10)
    last: str | None = Field(None, max_length=10)
    # (longer than a name may be, so that one too long is refused in words by the rule: `ahead.name_asked`)
    name: str | None = Field(None, max_length=400)
    prices: list[Annotated[dict[str, Any], Field(max_length=8)]] = Field(max_length=5000)
    revision: int | None = None


class ChangeAheadIn(BaseModel):
    """What is to be another in a set that waits: the day it starts ("2027-01-02"; left out, the day stays),
    its last day (a day, or "none" for none; left out, as it was), and the prices of what it has a price for,
    each `{kind, id, price}` with no price (null) for one that is taken out of the set."""

    day: str | None = Field(None, max_length=10)
    last: str | None = Field(None, max_length=10)
    prices: list[Annotated[dict[str, Any], Field(max_length=8)]] = Field(default_factory=list, max_length=5000)


class AddAheadIn(BaseModel):
    """New prices for a set that waits, and what the screen that asks showed: the menu's revision as the
    editor read it (the prices were typed against that menu) and the set's first and last day ("2026-12-31";
    no last day: left out or null). The revision, the day and the prices are always sent."""

    revision: int
    day: str = Field(max_length=10)
    last: str | None = Field(None, max_length=10)
    prices: list[Annotated[dict[str, Any], Field(max_length=8)]] = Field(max_length=5000)


class NameAheadIn(BaseModel):
    """What a set is to be called from now on ("New Year's Eve"); no name (null, or nothing but room) takes
    away the one it has. It is always said, one way or the other: a body that says nothing of a name is
    refused, and takes no name away."""

    name: str | None = Field(max_length=400)


class EndNowIn(BaseModel):
    """What the screen showed before the press that ends a stretch now: the menu's revision as its list
    said it, and every line of the set with the price it would have (`{kind, id, price}`). Both are always
    sent: a body without either is refused, and changes nothing."""

    revision: int
    prices: list[Annotated[dict[str, Any], Field(max_length=8)]] = Field(max_length=5000)


class StartNowIn(EndNowIn):
    """The same of the press that starts prices that wait for their first day: what the screen showed."""


class PrintAheadIn(BaseModel):
    """The set to print (`id` as the list names it), and the printer this screen keeps for its bills (by
    id), which may be left out."""

    id: int
    printer: str | None = Field(None, max_length=64)


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    printing: PrintService
    feed: ChangeFeed


def add_prices_ahead(app: FastAPI) -> None:
    hub: Needs = app.state

    def read_only(err: ReadOnlyError) -> HTTPException:
        # a standby hub: prices are kept through the hub in charge, as the menu is saved through it
        return HTTPException(503, {"error": "read_only"})

    @app.get("/admin/menu/prices-ahead", dependencies=[Depends(holder("menu"))], responses=gives(PricesAhead))
    def read_prices_ahead() -> dict[str, Any]:
        """The prices that wait for their day, set by set, the soonest day first; the prices that ran for
        a stretch of days that is over, the latest first, to be kept again; and the menu's revision."""
        return hub.menu.prices_ahead_read()

    @app.post("/admin/menu/prices-ahead", status_code=201, responses=gives(PricesKeptAhead, 201))
    def keep_prices_ahead(grant: Annotated[Grant, Depends(holder("menu"))], body: KeepAheadIn) -> dict[str, Any]:
        """Keeps new prices for a day. The menu rings as it did until then. `kept` is the new set as the
        list says it, `waiting` the whole list with it."""
        menu: MenuService = hub.menu
        try:
            kept = menu.keep_ahead(
                body.day,
                body.prices,
                last=body.last,
                name=body.name,
                actor=f"{grant.name} ({grant.staff_id})",
                expect=body.revision,
            )
        except ahead.Refused as err:
            status = REFUSALS.get(err.code, 422)
            raise HTTPException(status, {"error": err.code, "message": err.message}) from err
        except StaleMenu as err:
            raise HTTPException(409, {"error": "stale", "revision": err.current}) from err
        except ReadOnlyError as err:
            raise read_only(err) from err
        hub.feed.changed("prices_ahead")
        return {"kept": kept, "waiting": menu.prices_ahead()}

    def started() -> HTTPException:
        # the day has come: what was kept is the menu's now, and is changed as the menu is
        return HTTPException(
            409,
            {
                "error": "started",
                "message": "Those prices started already: they are on the menu now. "
                "To change one, type it in its box and press Save.",
            },
        )

    @app.put("/admin/menu/prices-ahead/{set_id}", responses=gives(PricesAheadChanged))
    def change_prices_ahead(
        grant: Annotated[Grant, Depends(holder("menu"))], set_id: int, body: ChangeAheadIn
    ) -> dict[str, Any]:
        """Changes a set that waits: its day, a price of it, or a price taken out of it. The menu rings as
        it did. `changed` is the set as the list says it afterwards, `waiting` the whole list."""
        menu: MenuService = hub.menu
        try:
            after = menu.change_ahead(
                set_id, day=body.day, last=body.last, prices=body.prices, actor=f"{grant.name} ({grant.staff_id})"
            )
        except ahead.Refused as err:
            status = REFUSALS.get(err.code, 422)
            raise HTTPException(status, {"error": err.code, "message": err.message}) from err
        except ReadOnlyError as err:
            raise read_only(err) from err
        if after == ahead.UNKNOWN:
            raise HTTPException(404, {"error": "no_such_set", "message": "Those prices do not wait any more."})
        if after == ahead.STARTED:
            raise started()
        hub.feed.changed("prices_ahead")  # (also where nothing was another: the list read again says the same)
        return {"changed": after, "waiting": menu.prices_ahead()}

    @app.post("/admin/menu/prices-ahead/{set_id}/prices", responses=gives(PricesAddedAhead))
    def add_prices_ahead(
        grant: Annotated[Grant, Depends(holder("menu"))], set_id: int, body: AddAheadIn
    ) -> dict[str, Any]:
        """Adds new prices to a set that waits for its first day: they start and end with it. The menu
        rings as it did. `added` is the set as the list says it afterwards, `waiting` the whole list."""
        menu: MenuService = hub.menu
        try:
            after = menu.add_ahead(
                set_id,
                body.prices,
                day=body.day,
                last=body.last,
                expect=body.revision,
                actor=f"{grant.name} ({grant.staff_id})",
            )
        except ahead.Refused as err:
            status = REFUSALS.get(err.code, 422)
            raise HTTPException(status, {"error": err.code, "message": err.message}) from err
        except StaleMenu as err:
            raise HTTPException(409, {"error": "stale", "revision": err.current}) from err
        except ReadOnlyError as err:
            raise read_only(err) from err
        if after == ahead.UNKNOWN:
            raise HTTPException(404, {"error": "no_such_set", "message": "Those prices do not wait any more."})
        if after == ahead.STARTED:
            raise started()
        hub.feed.changed("prices_ahead")
        return {"added": after, "waiting": menu.prices_ahead()}

    @app.put(
        "/admin/menu/prices-ahead/{set_id}/name",
        dependencies=[Depends(holder("menu"))],
        responses=gives(PricesAheadNamed),
    )
    def name_prices_ahead(set_id: int, body: NameAheadIn) -> dict[str, Any]:
        """Names a set of prices kept for a day, or takes its name away: a label beside its days. No price
        and no day changes. `named` is the set, `name` its name as it is kept, and `waiting`, `ran` and
        `revision` are what the read answers, with the name in them."""
        menu: MenuService = hub.menu
        try:
            named = menu.name_ahead(set_id, body.name)
        except ahead.Refused as err:
            raise HTTPException(422, {"error": err.code, "message": err.message}) from err
        except ReadOnlyError as err:
            raise read_only(err) from err
        if named is None:
            raise HTTPException(404, {"error": "no_such_set", "message": "Those prices are not kept here."})
        hub.feed.changed("prices_ahead")
        return named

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
            raise started()
        hub.feed.changed("prices_ahead")
        return {"taken_back": set_id, "waiting": menu.prices_ahead()}

    @app.post("/admin/menu/prices-ahead/{set_id}/now", responses=gives(PricesEndedNow))
    def end_prices_now(grant: Annotated[Grant, Depends(holder("menu"))], set_id: int, body: EndNowIn) -> dict[str, Any]:
        """Ends a stretch of days now: the prices that come back after it are put on the menu at once, as
        a save by whoever asked, where they are exactly the ones their screen showed. `ended` is the set,
        and `waiting`, `ran` and `revision` are what the read answers afterwards."""
        return now(hub.menu.end_ahead, grant, set_id, body)

    @app.post("/admin/menu/prices-ahead/{set_id}/start", responses=gives(PricesStartedNow))
    def start_prices_now(
        grant: Annotated[Grant, Depends(holder("menu"))], set_id: int, body: StartNowIn
    ) -> dict[str, Any]:
        """Starts prices that wait for their first day now: they are put on the menu at once, as a save by
        whoever asked, where they are exactly the ones their screen showed. `started` is the set, and
        `waiting`, `ran` and `revision` are what the read answers afterwards."""
        return now(hub.menu.start_ahead, grant, set_id, body)

    def now(press: Callable[..., dict[str, Any] | str], grant: Grant, set_id: int, body: EndNowIn) -> dict[str, Any]:
        """A set started at a press (`MenuService.end_ahead`, `start_ahead`), and what each way of
        starting nothing is answered as."""
        menu: MenuService = hub.menu
        try:
            done = press(set_id, shown=body.prices, expect=body.revision, actor=f"{grant.name} ({grant.staff_id})")
        except ahead.Refused as err:
            status = REFUSALS.get(err.code, 422)
            raise HTTPException(status, {"error": err.code, "message": err.message}) from err
        except (StaleMenu, ahead.NotAsShown) as err:
            # the menu was saved since, or the set was changed: what was shown is not what would be put on
            raise HTTPException(409, {"error": "stale", "revision": menu.revision}) from err
        except ahead.CannotStart as err:
            raise HTTPException(
                409,
                {
                    "error": "cannot_start",
                    "message": "The hub could not put those prices on the menu, so nothing was changed. "
                    "Type the prices you want in their boxes and press Save.",
                },
            ) from err
        except ReadOnlyError as err:
            raise read_only(err) from err
        if done == ahead.UNKNOWN:
            raise HTTPException(404, {"error": "no_such_set", "message": "Those prices do not wait any more."})
        if done == ahead.STARTED:
            raise started()
        hub.feed.changed("prices_ahead")
        assert not isinstance(done, str)
        return done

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
