"""The location's settings on the wire: every terminal reads them, a manager sets them. What each may hold is
`pos.settings` (`clean_*`); these are the calls, a `GET` and a `PUT` under `/settings/` for each:

`quotes` (with `PUT /settings/rush`, for whoever holds the power `rush`), `coursing`, `seats`, `pin_entry`,
`food_cost` (read by whoever may change the menu or read the reports; `PUT /settings/food_cost/dish` gives one
dish its own and says nothing of the rest), `text_previews`, `table_timers`, `voids`, `time_clock`, `bag`,
`kitchen_notes` and `powers`.

A `PUT` wants a manager's token (`pos.api.auth.manager_from`), answers 422 `bad_value` with the reason for
something that cannot be, and 503 `read_only` on a standby hub; the screens are told a setting changed
(`write_setting`).

The settings of one part of the restaurant are with that part: the floor plan in `pos.api.floor`, the bill in
`pos.api.bills`, the delivery fee and the map services in `pos.api.delivery`, the desk phones in
`pos.api.phones`, the printers and their tickets in `pos.api.printing`; and the ones that came with a
feature in that feature's own module (`pos.api.waste`, `pos.api.guests` and the rest).
"""

from __future__ import annotations

import time
from collections.abc import Callable, Mapping
from typing import Any

from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

from .. import localtime
from ..identity.powers import clean_powers, table
from ..settings import (
    SettingStore,
    clean_bag,
    clean_coursing,
    clean_food_cost,
    clean_kitchen_notes,
    clean_pin_entry,
    clean_quotes,
    clean_rush,
    clean_seats,
    clean_table_timers,
    clean_text_previews,
    clean_time_clock,
    clean_voids,
    food_cost_aims,
    food_cost_dishes,
    rush_now,
)
from ..sync.pgstore import ReadOnlyError
from .auth import holder_from, holder_of_any, manager_from, powers_of


class QuotesIn(BaseModel):
    """How many minutes each channel promises a takeout order, and which channels may pay at pickup."""

    minutes: dict[str, int] = Field(default_factory=dict)
    pay_at_pickup: list[str] = Field(default_factory=list)
    big_orders: dict[str, int] | None = Field(
        None, description="dishes and minutes; left out (an app from before the rule) keeps what is stored"
    )
    presets: list[int] | None = Field(
        None,
        description="the time buttons of a to-go order, minutes from now; left out (an app from before "
        "them) keeps what is stored",
    )


class RushIn(BaseModel):
    """The kitchen is behind: minutes added to every new quote until the night is over. 0 takes it off."""

    minutes: int = 0


class CourseIn(BaseModel):
    id: str | None = Field(None, description="left out for a course new on the screen: the hub names it from the name")
    name: str


class CoursingIn(BaseModel):
    """Whether dishes are coursed, the courses in kitchen order (any number), and where a new dish goes."""

    enabled: bool = True
    default: str | None = Field(None, description="the course a new dish goes to; the first one when left out")
    courses: list[CourseIn] = Field(default_factory=list)


class SeatsIn(BaseModel):
    """Whether a table's dishes are rung in on seats."""

    enabled: bool


class PinEntryIn(BaseModel):
    """Whether a screen sends a PIN the moment its last digit is typed."""

    auto_confirm: bool


class FoodCostIn(BaseModel):
    """The food cost the location aims for, in whole hundredths of the price; null or left out for none.
    `categories`: the categories with one of their own, by code (null for a category: none of its own). Left
    out, the categories keep what they have: an app from before they had any says nothing of them.
    `dishes`: the dishes with one of their own, by code, in the same way; left out, the dishes keep theirs."""

    aim_percent: int | None = None
    categories: dict[str, int | None] | None = None
    dishes: dict[str, int | None] | None = None


class DishFoodCostIn(BaseModel):
    """One dish's own food cost to aim for: the dish's code, and whole hundredths of its price, or null (or
    left out) for none of its own. Nothing is said of the location's number, of a category's or of any other
    dish's, and they stay what they are."""

    dish: str
    aim_percent: int | None = None


class TextPreviewsIn(BaseModel):
    """Whether the hub looks at the links in a text, and whether it draws a place's small map."""

    links: bool
    maps: bool


class VoidReasonIn(BaseModel):
    id: str | None = Field(None, description="left out for a reason new on the screen: the hub names it from the name")
    name: str


class BagChoiceIn(BaseModel):
    id: str | None = Field(None, description="left out for a choice new on the screen: the hub names it from the name")
    name: str


class PowersIn(BaseModel):
    """Who may do what: for each power named, the roles it is handed to besides the managers and the owners.
    A power left out stays as it is."""

    roles: dict[str, list[str]] = Field(default_factory=dict)


class KitchenNotesIn(BaseModel):
    """The one-tap notes to the kitchen: short words, in the order the buttons show."""

    notes: list[str] = Field(default_factory=list)


class BagIn(BaseModel):
    """The one question asked before a to-go order is sent: whether it is asked, its words and its choices."""

    enabled: bool = True
    question: str = Field("", description="the question's words; the standard ones when left empty")
    choices: list[BagChoiceIn] = Field(default_factory=list)


class VoidsIn(BaseModel):
    """What voiding a dish the kitchen already has takes: a manager's PIN or not, and the reasons to pick from."""

    approval: str = Field("manager", description="manager: a manager's PIN on the spot; none: the reason alone")
    reasons: list[VoidReasonIn] = Field(default_factory=list)


class StageTimesIn(BaseModel):
    warn: int = Field(0, description="minutes until the ring warns; 0 for never")
    late: int = Field(0, description="minutes until it is overdue; 0 for never")


class TableTimersIn(BaseModel):
    """The timer ring around each table on the floor map: whether it is drawn, and when each stage a table can
    be waiting on (sat, unsent, held, fired) warns and is overdue. A stage left out keeps the default."""

    enabled: bool = True
    stages: dict[str, StageTimesIn] = Field(default_factory=dict)


class TimeClockIn(BaseModel):
    """The time clock's setting; a key left out keeps its stored value."""

    enabled: bool | None = None
    breaks_paid: bool | None = None
    week_starts: str | None = None


def write_setting(
    app: FastAPI, key: str, data: Mapping[str, Any], clean: Callable[[Mapping[str, Any]], dict[str, Any]]
) -> Any:
    """Stores one of the location's settings on the hub `app`, as `clean` leaves it, and tells the screens a
    setting changed. 422 `bad_value` with the reason for something that cannot be, 503 `read_only` on a
    standby hub. Whoever calls has already asked for the manager's token. Every module that has a setting of
    its own to save writes it through here."""
    try:
        cleaned = clean(data)
    except ValueError as err:
        raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
    settings: SettingStore = app.state.settings
    try:
        saved = settings.put(key, cleaned)
    except ReadOnlyError as err:
        raise HTTPException(503, {"error": "read_only"}) from err
    app.state.feed.changed("settings")  # the floor carries the courses, the order screen the quotes
    return saved


def add_settings(app: FastAPI) -> None:
    """The settings that belong to no one part of the restaurant: a `GET` and a `PUT` for each."""

    def quotes_now() -> dict[str, Any]:
        settings: SettingStore = app.state.settings
        rush = rush_now(settings.get("rush"), int(time.time() * 1000))
        # `delivers`: this hub marks an order that is brought to the customer on its tickets and its bill
        # (docs/delivery.md), so a form may offer Delivery on any to-go order.
        # `emails`: it keeps the email address typed on a to-go order (docs/order-details.md), so the
        # order's details may ask for one.
        return {**settings.get("quotes"), "rush": rush, "delivers": True, "emails": True}

    @app.get("/settings/quotes")
    def read_quotes() -> dict[str, Any]:
        """Minutes each channel promises a takeout order, which channels may pay at pickup, the minutes a big
        order adds (`big_orders`), the time buttons a to-go order offers between ASAP and Later (`presets`,
        minutes from now), and `rush`: the minutes a manager added to every new quote for tonight,
        with when that ends and who set it; null while there is none. `delivers` is true: an order taken by
        hand may be a delivery (it is quoted the minutes of `delivery`), and this hub prints it as one."""
        return quotes_now()

    @app.put("/settings/quotes")
    def write_quotes(body: QuotesIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager sets the quote times by hand; kitchen pacing takes over in phase 2."""
        manager_from(app.state.tokens, authorization)
        data = body.model_dump()
        stored = app.state.settings.get("quotes")
        for key in ("big_orders", "presets"):
            if data[key] is None:
                data[key] = stored[key]
        write_setting(app, "quotes", data, clean_quotes)
        return quotes_now()

    @app.put("/settings/rush")
    def write_rush(body: RushIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager, or whoever holds the power `rush`, says the kitchen is behind: `minutes` more on every
        quote made from now on, on every terminal, until the night is over (four in the morning, the
        location's time); 0 takes it off. Orders already promised keep their time. Answers with the quotes as
        `GET /settings/quotes` now gives them."""
        manager = holder_from(app.state, authorization, "rush")
        until = int(localtime.night_end().timestamp() * 1000)
        write_setting(
            app, "rush", body.model_dump(), lambda data: {**clean_rush(data), "until": until, "by": manager.name}
        )
        return quotes_now()

    @app.get("/settings/coursing")
    def read_coursing() -> dict[str, Any]:
        """Whether dishes are coursed, the courses by name in kitchen order, and which one a new dish goes to."""
        settings: SettingStore = app.state.settings
        return settings.get("coursing")

    @app.put("/settings/coursing")
    def write_coursing(body: CoursingIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager turns coursing on or off and names the courses, as many as the kitchen serves. A course
        sent without an id is new and gets one from its name; the rest keep theirs, since order lines carry
        them. Every terminal follows on its next order."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "coursing", body.model_dump(), clean_coursing)

    @app.get("/settings/seats")
    def read_seats() -> dict[str, Any]:
        """Whether a table's dishes are rung in on seats (`enabled`): on unless a manager turned it off."""
        settings: SettingStore = app.state.settings
        return settings.get("seats")

    @app.put("/settings/seats")
    def write_seats(body: SeatsIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager turns the seats of a table's order on or off. Off, the order screen offers none: a dish
        is the table's, and the party's size is still set there. Every terminal follows on its next order;
        a dish already on a seat keeps it."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "seats", body.model_dump(), clean_seats)

    @app.get("/settings/pin_entry")
    def read_pin_entry() -> dict[str, Any]:
        """How a PIN is taken wherever a screen asks for one: `auto_confirm`, on unless a manager turned it
        off. Any terminal reads it, signed in or not: the sign-in pad follows it too."""
        settings: SettingStore = app.state.settings
        return settings.get("pin_entry")

    @app.put("/settings/pin_entry")
    def write_pin_entry(body: PinEntryIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager says whether a PIN is sent the moment its fourth digit is typed (`auto_confirm`), or
        waits for OK. Every terminal follows at once. Nothing changes in how the hub checks a PIN."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "pin_entry", body.model_dump(), clean_pin_entry)

    @app.get("/settings/food_cost")
    def read_food_cost(authorization: str | None = Header(None)) -> dict[str, Any]:
        """The food cost the location aims for (docs/food-cost-aim.md): `aim_percent`, the hundredths of its
        price a dish may cost to make, or null where nobody set one; `categories`: the categories that aim
        for one of their own, by code; and `dishes`: the dishes that do, by code. For whoever may change the
        menu or read the reports: the menu editor holds each size against it. No ordering screen asks, and
        none is told."""
        holder_of_any(app.state, authorization, ("menu", "reports"))
        settings: SettingStore = app.state.settings
        return settings.get("food_cost")

    @app.put("/settings/food_cost")
    def write_food_cost(body: FoodCostIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager says what food cost the location aims for (`aim_percent`, 1 to 99), or takes the aim away
        (null), which categories aim for one of their own (`categories`, by code; all of them each time,
        and `{}` for none), and which dishes do (`dishes`, in the same way). The menu editor's page of every
        cost and Dishes sold then mark what is over it and say the price that would meet it. No price, no
        sale and no other figure changes."""
        manager_from(app.state.tokens, authorization)
        asked = body.model_dump()
        settings: SettingStore = app.state.settings
        for own in ("categories", "dishes"):
            if asked[own] is None:  # said by an app from before a category, or a dish, had its own: they stay
                asked[own] = settings.get("food_cost").get(own) or {}
        return write_setting(app, "food_cost", asked, clean_food_cost)

    @app.put("/settings/food_cost/dish")
    def write_dish_food_cost(body: DishFoodCostIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager gives one dish a food cost of its own to aim for (`dish`, its code; `aim_percent`, 1 to
        99), or takes the dish's own away (null). It is what Dishes sold sends from under a dish
        (docs/food-cost-aim.md, "A dish's number from Dishes sold"): nothing is said of the location's
        number, of a category's or of another dish's, and none of them changes, whatever was saved elsewhere
        since the screen was read. The answer is all that is kept, as `GET /settings/food_cost` says it.
        Whether the menu has a dish of that code is not looked up, as for `PUT /settings/food_cost`."""
        manager_from(app.state.tokens, authorization)
        settings: SettingStore = app.state.settings
        # (what is kept, trusted no further than the reports trust it)
        aim, categories = food_cost_aims(settings)
        dishes = dict(food_cost_dishes(settings))
        if body.aim_percent is None:
            dishes.pop(body.dish, None)
        else:
            dishes[body.dish] = body.aim_percent
        asked = {"aim_percent": aim, "categories": categories, "dishes": dishes}
        return write_setting(app, "food_cost", asked, clean_food_cost)

    @app.get("/settings/text_previews")
    def read_text_previews() -> dict[str, Any]:
        """Whether the hub looks at the links in a text for a preview (`links`) and draws a small map for a
        place (`maps`). Both on unless a manager turned them off."""
        settings: SettingStore = app.state.settings
        return settings.get("text_previews")

    @app.put("/settings/text_previews")
    def write_text_previews(body: TextPreviewsIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager says whether the hub looks at the links in a text, and whether it draws a place's small
        map. Every Texts screen follows the next time a conversation is opened."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "text_previews", body.model_dump(), clean_text_previews)

    @app.get("/settings/table_timers")
    def read_table_timers() -> dict[str, Any]:
        """The timer rings on the floor map: `enabled`, and per stage (`sat`, `unsent`, `held`, `fired`) the
        minutes until the ring warns and until it is overdue (0 for never). `GET /floor` carries the same."""
        settings: SettingStore = app.state.settings
        return settings.get("table_timers")

    @app.put("/settings/table_timers")
    def write_table_timers(body: TableTimersIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager sets when a table's ring warns and when it is overdue, or turns the rings off. Every
        floor map follows at once (the change feed tells them a setting changed)."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "table_timers", body.model_dump(exclude_unset=True), clean_table_timers)

    @app.get("/settings/voids")
    def read_voids() -> dict[str, Any]:
        """What voiding a dish the kitchen already has takes: `approval` (`manager` for a manager's PIN on the
        spot, `none` for the reason alone) and `reasons`, the list the person voiding picks from."""
        settings: SettingStore = app.state.settings
        return settings.get("voids")

    @app.put("/settings/voids")
    def write_voids(body: VoidsIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager says whether a void of a sent dish needs a manager, and names the reasons. A reason sent
        without an id is new and gets one from its name; the rest keep theirs, since voids in the order log
        carry them. The hub holds every void to this from the next one on."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "voids", body.model_dump(), clean_voids)

    @app.get("/settings/time_clock")
    def read_time_clock() -> dict[str, Any]:
        """The time clock: `enabled`, whether the location uses it (off to start: the sign-in pad shows no
        clock until a manager turns it on); `breaks_paid`, whether a break counts as time worked (off: a
        break is the meal break, off the clock); `week_starts`, the day the pay week starts on (`mon` or
        `sun`)."""
        settings: SettingStore = app.state.settings
        return settings.get("time_clock")

    @app.put("/settings/time_clock")
    def write_time_clock(body: TimeClockIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager turns the clock on or off and says how breaks and the pay week count. A key left out
        keeps what it was. Hours already on the clock are not touched: `breaks_paid` only changes how they
        are added up."""
        manager_from(app.state.tokens, authorization)
        settings: SettingStore = app.state.settings
        asked = body.model_dump(exclude_none=True)
        return write_setting(app, "time_clock", {**settings.get("time_clock"), **asked}, clean_time_clock)

    @app.get("/settings/bag")
    def read_bag() -> dict[str, Any]:
        """The one question asked before a to-go order is first sent: `enabled`, whether it is asked;
        `question`, its words; `choices`, what the customer may want in the bag, each `{id, name}` in the
        order the buttons show. "Nothing" is always an answer. The answer is the order's `bag` field
        (`pos.orders.bag`), and the takeout station's ticket lists it."""
        settings: SettingStore = app.state.settings
        return settings.get("bag")

    @app.put("/settings/bag")
    def write_bag(body: BagIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager turns the question on or off, words it and lists its choices. A choice sent without an id
        is new and gets one from its name; the rest keep theirs, since answers on orders carry them. Every
        screen asks by it from its next to-go order."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "bag", body.model_dump(), clean_bag)

    @app.get("/settings/kitchen_notes")
    def read_kitchen_notes() -> dict[str, Any]:
        """The one-tap notes to the kitchen: `notes`, short words in the order the dish's sheet shows them as
        buttons ("Rush", "Split for 2"). A tap puts the words in the dish's note, which prints under the dish
        as a typed note does."""
        settings: SettingStore = app.state.settings
        return settings.get("kitchen_notes")

    @app.put("/settings/kitchen_notes")
    def write_kitchen_notes(body: KitchenNotesIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager lists the one-tap notes. Orders carry the words themselves, so a note reworded or dropped
        changes nothing on a dish already rung in. An empty list offers none."""
        manager_from(app.state.tokens, authorization)
        return write_setting(app, "kitchen_notes", body.model_dump(), clean_kitchen_notes)

    @app.get("/settings/powers")
    def read_powers() -> dict[str, Any]:
        """Who may do what: `roles`, for each power the roles it is handed to; the `powers` in order with what
        each is for; the roles a power can be `handed` to; and the ones that `always` hold every power (the
        managers and the owners, whom no setting takes one from). Open like the other settings: a screen reads
        it to show each person what they may open."""
        return table(powers_of(app.state))

    @app.put("/settings/powers")
    def write_powers(body: PowersIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager or an owner hands powers to the other roles, or takes them back. Only they change this
        table, whatever it says. It holds from the next call on: a session or an approval already given is
        weighed against the table as it stands when it is used."""
        manager_from(app.state.tokens, authorization)
        current = app.state.settings.get("powers")["roles"]
        return table(write_setting(app, "powers", {"roles": {**current, **body.roles}}, clean_powers))
