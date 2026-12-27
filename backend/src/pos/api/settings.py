"""The location's settings on the wire: every terminal reads them, a manager sets them. What each may hold is
`pos.settings` (`clean_*`); these are the calls, a `GET` and a `PUT` under `/settings/` for each:

`quotes` (with `PUT /settings/rush`, for whoever holds the power `rush`), `coursing`, `seats`, `pin_entry`,
`food_cost` (read by whoever may change the menu or read the reports; `PUT /settings/food_cost/dish` gives one
dish its own and `PUT /settings/food_cost/category` one category, and neither says anything of the rest),
`text_previews`, `table_timers`, `voids`, `time_clock`, `bag`,
`kitchen_notes`, `cent_rounding` and `powers`.

A `PUT` wants a manager's token (`pos.api.auth.manager_from`), answers 422 `bad_value` with the reason for
something that cannot be, and 503 `read_only` on a standby hub; the screens are told a setting changed
(`write_setting`). A setting's `GET` and its `PUT` answer alike, and name one declared answer
(`pos.api.answers.settings`, docs/answers.md).

The settings of one part of the restaurant are with that part: the floor plan in `pos.api.floor`, the bill in
`pos.api.bills`, the delivery fee and the map services in `pos.api.delivery`, the desk phones in
`pos.api.phones`, the printers and their tickets in `pos.api.printing`; and the ones that came with a
feature in that feature's own module (`pos.api.waste`, `pos.api.guests` and the rest).
"""

from __future__ import annotations

import time
from collections.abc import Callable, Mapping
from typing import TYPE_CHECKING, Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, Field

from .. import localtime
from ..floor.plan import clean_table_timers
from ..identity.powers import clean_powers, table
from ..identity.sign_in import clean_pin_entry
from ..identity.tokens import Grant
from ..money import ROUNDINGS, STANDARD, clean_cent_rounding
from ..orders.bag import clean_bag
from ..orders.coursed import clean_coursing
from ..orders.food_cost import clean_food_cost, food_cost_aims, food_cost_dishes
from ..orders.kitchen_notes import clean_kitchen_notes
from ..orders.quotes import clean_quotes, clean_rush, rush_now
from ..orders.seated import clean_seats
from ..orders.voids import clean_voids
from ..settings import SettingStore
from ..sync.pgstore import ReadOnlyError
from ..text_links import clean_text_previews
from ..timeclock import clean_time_clock
from .answers import gives
from .answers.floor import TableTimers
from .answers.settings import (
    BagKept,
    CentRoundingKept,
    CoursingKept,
    FoodCostKept,
    KitchenNotesKept,
    PinEntryKept,
    PowersKept,
    QuotesKept,
    SeatsKept,
    TextPreviewsKept,
    TimeClockKept,
    VoidsKept,
)
from .auth import a_manager, holder, holder_of, powers_of

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from .feed import ChangeFeed


class QuotesIn(BaseModel):
    """How many minutes each channel promises a takeout order, and which channels may pay at pickup."""

    minutes: dict[str, int] = Field(default_factory=dict, max_length=50)
    pay_at_pickup: list[str] = Field(default_factory=list, max_length=50)
    big_orders: dict[str, int] | None = Field(
        None,
        max_length=50,
        description="dishes and minutes; left out (an app from before the rule) keeps what is stored",
    )
    presets: list[int] | None = Field(
        None,
        max_length=20,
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
    courses: list[CourseIn] = Field(default_factory=list, max_length=50)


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
    categories: dict[str, int | None] | None = Field(None, max_length=1000)
    dishes: dict[str, int | None] | None = Field(None, max_length=10000)


class DishFoodCostIn(BaseModel):
    """One dish's own food cost to aim for: the dish's code, and whole hundredths of its price, or null (or
    left out) for none of its own. Nothing is said of the location's number, of a category's or of any other
    dish's, and they stay what they are."""

    dish: str
    aim_percent: int | None = None


class CategoryFoodCostIn(BaseModel):
    """One category's own food cost to aim for: the category's code, and whole hundredths of the price of
    its dishes, or null (or left out) for none of its own. Nothing is said of the location's number, of another
    category's or of any dish's, and they stay what they are."""

    category: str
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

    roles: dict[str, Annotated[list[str], Field(max_length=100)]] = Field(default_factory=dict, max_length=20)


class KitchenNotesIn(BaseModel):
    """The one-tap notes to the kitchen: short words, in the order the buttons show."""

    notes: list[str] = Field(default_factory=list, max_length=200)


class CentRoundingIn(BaseModel):
    """How an amount that falls between two cents is rounded on a check (docs/rounding.md)."""

    rule: str = Field(STANDARD, description=f"one of {', '.join(ROUNDINGS)}", max_length=40)


class BagIn(BaseModel):
    """The one question asked before a to-go order is sent: whether it is asked, its words and its choices."""

    enabled: bool = True
    question: str = Field("", description="the question's words; the standard ones when left empty")
    choices: list[BagChoiceIn] = Field(default_factory=list, max_length=50)


class VoidsIn(BaseModel):
    """What voiding a dish the kitchen already has takes: a manager's PIN or not, and the reasons to pick from.
    And the reasons a manager picks from when a check is closed with money owed."""

    approval: str = Field("manager", description="manager: a manager's PIN on the spot; none: the reason alone")
    reasons: list[VoidReasonIn] = Field(default_factory=list, max_length=100)
    unpaid_reasons: list[VoidReasonIn] | None = Field(
        None, max_length=100, description="left out by an app from before them: they stay as they are"
    )


class StageTimesIn(BaseModel):
    warn: int = Field(0, description="minutes until the ring warns; 0 for never")
    late: int = Field(0, description="minutes until it is overdue; 0 for never")


class TableTimersIn(BaseModel):
    """The timer ring around each table on the floor map: whether it is drawn, and when each stage a table can
    be waiting on (sat, unsent, held, fired) warns and is overdue. A stage left out keeps the default."""

    enabled: bool = True
    stages: dict[str, StageTimesIn] = Field(default_factory=dict, max_length=20)


class TimeClockIn(BaseModel):
    """The time clock's setting; a key left out keeps its stored value."""

    enabled: bool | None = None
    breaks_paid: bool | None = None
    week_starts: str | None = None


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    feed: ChangeFeed
    menu: MenuService
    settings: SettingStore


def write_setting(
    app: FastAPI, key: str, data: Mapping[str, Any], clean: Callable[[Mapping[str, Any]], dict[str, Any]]
) -> dict[str, Any]:
    """Stores one of the location's settings on the hub `app`, as `clean` leaves it, and tells the screens a
    setting changed. 422 `bad_value` with the reason for something that cannot be, 503 `read_only` on a
    standby hub. Whoever calls has already asked for the manager's token. Every module that has a setting of
    its own to save writes it through here."""
    hub: Needs = app.state
    try:
        cleaned = clean(data)
    except ValueError as err:
        raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
    settings: SettingStore = hub.settings
    try:
        saved = settings.put(key, cleaned)
    except ReadOnlyError as err:
        raise HTTPException(503, {"error": "read_only"}) from err
    hub.feed.changed("settings")  # the floor carries the courses, the order screen the quotes
    return saved


def add_settings(app: FastAPI) -> None:
    """The settings that belong to no one part of the restaurant: a `GET` and a `PUT` for each."""
    hub: Needs = app.state

    def quotes_now() -> dict[str, Any]:
        settings: SettingStore = hub.settings
        rush = rush_now(settings.get("rush"), int(time.time() * 1000))
        # `delivers`: this hub marks an order that is brought to the customer on its tickets and its bill
        # (docs/delivery.md), so a form may offer Delivery on any to-go order.
        # `emails`: it keeps the email address typed on a to-go order (docs/order-details.md), so the
        # order's details may ask for one.
        return {**settings.get("quotes"), "rush": rush, "delivers": True, "emails": True}

    @app.get("/settings/quotes", responses=gives(QuotesKept))
    def read_quotes() -> dict[str, Any]:
        """Minutes each channel promises a takeout order, which channels may pay at pickup, the minutes a big
        order adds (`big_orders`), the time buttons a to-go order offers between ASAP and Later (`presets`,
        minutes from now), and `rush`: the minutes a manager added to every new quote for tonight,
        with when that ends and who set it; null while there is none. `delivers` is true: an order taken by
        hand may be a delivery (it is quoted the minutes of `delivery`), and this hub prints it as one."""
        return quotes_now()

    @app.put("/settings/quotes", dependencies=[Depends(a_manager)], responses=gives(QuotesKept))
    def write_quotes(body: QuotesIn) -> dict[str, Any]:
        """A manager sets the quote times by hand; kitchen pacing takes over in phase 2."""
        data = body.model_dump()
        stored = hub.settings.get("quotes")
        for key in ("big_orders", "presets"):
            if data[key] is None:
                data[key] = stored[key]
        write_setting(app, "quotes", data, clean_quotes)
        return quotes_now()

    @app.put("/settings/rush", responses=gives(QuotesKept))
    def write_rush(body: RushIn, manager: Annotated[Grant, Depends(holder("rush"))]) -> dict[str, Any]:
        """A manager, or whoever holds the power `rush`, says the kitchen is behind: `minutes` more on every
        quote made from now on, on every terminal, until the night is over (four in the morning, the
        location's time); 0 takes it off. Orders already promised keep their time. Answers with the quotes as
        `GET /settings/quotes` now gives them."""
        until = int(localtime.night_end().timestamp() * 1000)
        write_setting(
            app, "rush", body.model_dump(), lambda data: {**clean_rush(data), "until": until, "by": manager.name}
        )
        return quotes_now()

    def with_the_menu(coursing: dict[str, Any]) -> dict[str, Any]:
        """The coursing as a screen is told it: what is kept, and `by_dish`, which is the menu's to say
        (docs/own-course.md). True while coursing is on and the menu serves a dish that is on sale in one
        of the courses listed: a table's check then opens with no course picked, and each dish goes to its
        own. False while no category and no dish names one of them, and everything is as it was."""
        menu: MenuService = hub.menu
        listed = [str(course["id"]) for course in coursing["courses"]] if coursing["enabled"] else []
        return {**coursing, "by_dish": menu.courses_dishes(listed)}

    @app.get("/settings/coursing", responses=gives(CoursingKept))
    def read_coursing() -> dict[str, Any]:
        """Whether dishes are coursed, the courses by name in kitchen order, which one a new dish goes to,
        and whether the menu sends dishes to courses of their own (`by_dish`)."""
        settings: SettingStore = hub.settings
        return with_the_menu(settings.get("coursing"))

    @app.put("/settings/coursing", dependencies=[Depends(a_manager)], responses=gives(CoursingKept))
    def write_coursing(body: CoursingIn) -> dict[str, Any]:
        """A manager turns coursing on or off and names the courses, as many as the kitchen serves. A course
        sent without an id is new and gets one from its name; the rest keep theirs, since order lines carry
        them. Every terminal follows on its next order."""
        return with_the_menu(write_setting(app, "coursing", body.model_dump(), clean_coursing))

    @app.get("/settings/seats", responses=gives(SeatsKept))
    def read_seats() -> dict[str, Any]:
        """Whether a table's dishes are rung in on seats (`enabled`): on unless a manager turned it off."""
        settings: SettingStore = hub.settings
        return settings.get("seats")

    @app.put("/settings/seats", dependencies=[Depends(a_manager)], responses=gives(SeatsKept))
    def write_seats(body: SeatsIn) -> dict[str, Any]:
        """A manager turns the seats of a table's order on or off. Off, the order screen offers none: a dish
        is the table's, and the party's size is still set there. Every terminal follows on its next order;
        a dish already on a seat keeps it."""
        return write_setting(app, "seats", body.model_dump(), clean_seats)

    @app.get("/settings/pin_entry", responses=gives(PinEntryKept))
    def read_pin_entry() -> dict[str, Any]:
        """How a PIN is taken wherever a screen asks for one: `auto_confirm`, on unless a manager turned it
        off. Any terminal reads it, signed in or not: the sign-in pad follows it too."""
        settings: SettingStore = hub.settings
        return settings.get("pin_entry")

    @app.put("/settings/pin_entry", dependencies=[Depends(a_manager)], responses=gives(PinEntryKept))
    def write_pin_entry(body: PinEntryIn) -> dict[str, Any]:
        """A manager says whether a PIN is sent the moment its fourth digit is typed (`auto_confirm`), or
        waits for OK. Every terminal follows at once. Nothing changes in how the hub checks a PIN."""
        return write_setting(app, "pin_entry", body.model_dump(), clean_pin_entry)

    @app.get(
        "/settings/food_cost", dependencies=[Depends(holder_of(("menu", "reports")))], responses=gives(FoodCostKept)
    )
    def read_food_cost() -> dict[str, Any]:
        """The food cost the location aims for (docs/food-cost-aim.md): `aim_percent`, the hundredths of its
        price a dish may cost to make, or null where nobody set one; `categories`: the categories that aim
        for one of their own, by code; and `dishes`: the dishes that do, by code. For whoever may change the
        menu or read the reports: the menu editor holds each size against it. No ordering screen asks, and
        none is told."""
        settings: SettingStore = hub.settings
        return settings.get("food_cost")

    @app.put("/settings/food_cost", dependencies=[Depends(a_manager)], responses=gives(FoodCostKept))
    def write_food_cost(body: FoodCostIn) -> dict[str, Any]:
        """A manager says what food cost the location aims for (`aim_percent`, 1 to 99), or takes the aim away
        (null), which categories aim for one of their own (`categories`, by code; all of them each time,
        and `{}` for none), and which dishes do (`dishes`, in the same way). The menu editor's page of every
        cost and Dishes sold then mark what is over it and say the price that would meet it. No price, no
        sale and no other figure changes."""
        asked = body.model_dump()
        settings: SettingStore = hub.settings
        for own in ("categories", "dishes"):
            if asked[own] is None:  # said by an app from before a category, or a dish, had its own: they stay
                asked[own] = settings.get("food_cost").get(own) or {}
        return write_setting(app, "food_cost", asked, clean_food_cost)

    def one_own(whose: str, code: str, percent: int | None) -> dict[str, Any]:
        """Gives the one category or dish of that `code` (`whose`: `categories` or `dishes`) the number
        `percent`, or with None takes its own away, in what is kept, and writes that: every other number stays
        what the hub has, whatever a screen read before. The answer is all that is kept."""
        settings: SettingStore = hub.settings
        # (what is kept, trusted no further than the reports trust it)
        aim, categories = food_cost_aims(settings)
        own = {"categories": dict(categories), "dishes": dict(food_cost_dishes(settings))}
        if percent is None:
            own[whose].pop(code, None)
        else:
            own[whose][code] = percent
        return write_setting(app, "food_cost", {"aim_percent": aim, **own}, clean_food_cost)

    @app.put("/settings/food_cost/dish", dependencies=[Depends(a_manager)], responses=gives(FoodCostKept))
    def write_dish_food_cost(body: DishFoodCostIn) -> dict[str, Any]:
        """A manager gives one dish a food cost of its own to aim for (`dish`, its code; `aim_percent`, 1 to
        99), or takes the dish's own away (null). It is what Dishes sold sends from under a dish
        (docs/food-cost-aim.md, "A dish's number from Dishes sold"): nothing is said of the location's
        number, of a category's or of another dish's, and none of them changes, whatever was saved elsewhere
        since the screen was read. The answer is all that is kept, as `GET /settings/food_cost` says it.
        Whether the menu has a dish of that code is not looked up, as for `PUT /settings/food_cost`."""
        return one_own("dishes", body.dish, body.aim_percent)

    @app.put("/settings/food_cost/category", dependencies=[Depends(a_manager)], responses=gives(FoodCostKept))
    def write_category_food_cost(body: CategoryFoodCostIn) -> dict[str, Any]:
        """A manager gives one category a food cost of its own to aim for (`category`, its code;
        `aim_percent`, 1 to 99), or takes the category's own away (null). It is what Dishes sold sends from
        over the dishes of a category (docs/food-cost-aim.md, "A category's number from Dishes sold"):
        nothing is said of the location's number, of another category's or of a dish's, and none of them
        changes, whatever was saved elsewhere since the screen was read. The answer is all that is kept, as
        `GET /settings/food_cost` says it. Whether the menu has a category of that code is not looked up, as
        for `PUT /settings/food_cost`."""
        return one_own("categories", body.category, body.aim_percent)

    @app.get("/settings/text_previews", responses=gives(TextPreviewsKept))
    def read_text_previews() -> dict[str, Any]:
        """Whether the hub looks at the links in a text for a preview (`links`) and draws a small map for a
        place (`maps`). Both on unless a manager turned them off."""
        settings: SettingStore = hub.settings
        return settings.get("text_previews")

    @app.put("/settings/text_previews", dependencies=[Depends(a_manager)], responses=gives(TextPreviewsKept))
    def write_text_previews(body: TextPreviewsIn) -> dict[str, Any]:
        """A manager says whether the hub looks at the links in a text, and whether it draws a place's small
        map. Every Texts screen follows the next time a conversation is opened."""
        return write_setting(app, "text_previews", body.model_dump(), clean_text_previews)

    @app.get("/settings/table_timers", responses=gives(TableTimers))
    def read_table_timers() -> dict[str, Any]:
        """The timer rings on the floor map: `enabled`, and per stage (`sat`, `unsent`, `held`, `fired`) the
        minutes until the ring warns and until it is overdue (0 for never). `GET /floor` carries the same."""
        settings: SettingStore = hub.settings
        return settings.get("table_timers")

    @app.put("/settings/table_timers", dependencies=[Depends(a_manager)], responses=gives(TableTimers))
    def write_table_timers(body: TableTimersIn) -> dict[str, Any]:
        """A manager sets when a table's ring warns and when it is overdue, or turns the rings off. Every
        floor map follows at once (the change feed tells them a setting changed)."""
        return write_setting(app, "table_timers", body.model_dump(exclude_unset=True), clean_table_timers)

    @app.get("/settings/voids", responses=gives(VoidsKept))
    def read_voids() -> dict[str, Any]:
        """What voiding a dish the kitchen already has takes: `approval` (`manager` for a manager's PIN on the
        spot, `none` for the reason alone) and `reasons`, the list the person voiding picks from. And
        `unpaid_reasons`, the list for a check closed with money owed (docs/voids.md)."""
        settings: SettingStore = hub.settings
        return settings.get("voids")

    @app.put("/settings/voids", dependencies=[Depends(a_manager)], responses=gives(VoidsKept))
    def write_voids(body: VoidsIn) -> dict[str, Any]:
        """A manager says whether a void of a sent dish needs a manager, and names the reasons. A reason sent
        without an id is new and gets one from its name; the rest keep theirs, since voids in the order log
        carry them. The hub holds every void to this from the next one on."""
        said = body.model_dump()
        if said["unpaid_reasons"] is None:
            said["unpaid_reasons"] = hub.settings.get("voids")["unpaid_reasons"]
        return write_setting(app, "voids", said, clean_voids)

    @app.get("/settings/time_clock", responses=gives(TimeClockKept))
    def read_time_clock() -> dict[str, Any]:
        """The time clock: `enabled`, whether the location uses it (off to start: the sign-in pad shows no
        clock until a manager turns it on); `breaks_paid`, whether a break counts as time worked (off: a
        break is the meal break, off the clock); `week_starts`, the day the pay week starts on (`mon` or
        `sun`)."""
        settings: SettingStore = hub.settings
        return settings.get("time_clock")

    @app.put("/settings/time_clock", dependencies=[Depends(a_manager)], responses=gives(TimeClockKept))
    def write_time_clock(body: TimeClockIn) -> dict[str, Any]:
        """A manager turns the clock on or off and says how breaks and the pay week count. A key left out
        keeps what it was. Hours already on the clock are not touched: `breaks_paid` only changes how they
        are added up."""
        settings: SettingStore = hub.settings
        asked = body.model_dump(exclude_none=True)
        return write_setting(app, "time_clock", {**settings.get("time_clock"), **asked}, clean_time_clock)

    @app.get("/settings/bag", responses=gives(BagKept))
    def read_bag() -> dict[str, Any]:
        """The one question asked before a to-go order is first sent: `enabled`, whether it is asked;
        `question`, its words; `choices`, what the customer may want in the bag, each `{id, name}` in the
        order the buttons show. "Nothing" is always an answer. The answer is the order's `bag` field
        (`pos.orders.bag`), and the takeout station's ticket lists it."""
        settings: SettingStore = hub.settings
        return settings.get("bag")

    @app.put("/settings/bag", dependencies=[Depends(a_manager)], responses=gives(BagKept))
    def write_bag(body: BagIn) -> dict[str, Any]:
        """A manager turns the question on or off, words it and lists its choices. A choice sent without an id
        is new and gets one from its name; the rest keep theirs, since answers on orders carry them. Every
        screen asks by it from its next to-go order."""
        return write_setting(app, "bag", body.model_dump(), clean_bag)

    def cent_rounding_now() -> dict[str, Any]:
        settings: SettingStore = hub.settings
        return {**settings.get("cent_rounding"), "rules": list(ROUNDINGS), "standard": STANDARD}

    @app.get("/settings/cent_rounding", responses=gives(CentRoundingKept))
    def read_cent_rounding() -> dict[str, Any]:
        """How an amount that falls between two cents is rounded on a check (docs/rounding.md): `rule`, the
        one a new order is opened under; `rules`, every rule this hub knows, in the order a screen lists
        them; `standard`, the one every check went by before there was a choice, and the one this starts
        as. A percentage off, a percentage charged, the sales tax and the tips a bill suggests are rounded
        by it. A check keeps the rule it was opened under and says which (`cent_rule` on the check)."""
        return cent_rounding_now()

    @app.put("/settings/cent_rounding", dependencies=[Depends(a_manager)], responses=gives(CentRoundingKept))
    def write_cent_rounding(body: CentRoundingIn) -> dict[str, Any]:
        """A manager picks the rule. Every order opened from now on rounds by it; a check that is already
        open keeps the rule it was opened under, and so does every closed one, so no total that anybody was
        shown changes. The sales tax is rounded by it too, and the state may say how tax is rounded."""
        write_setting(app, "cent_rounding", body.model_dump(), clean_cent_rounding)
        return cent_rounding_now()

    @app.get("/settings/kitchen_notes", responses=gives(KitchenNotesKept))
    def read_kitchen_notes() -> dict[str, Any]:
        """The one-tap notes to the kitchen: `notes`, short words in the order the dish's sheet shows them as
        buttons ("Rush", "Split for 2"). A tap puts the words in the dish's note, which prints under the dish
        as a typed note does."""
        settings: SettingStore = hub.settings
        return settings.get("kitchen_notes")

    @app.put("/settings/kitchen_notes", dependencies=[Depends(a_manager)], responses=gives(KitchenNotesKept))
    def write_kitchen_notes(body: KitchenNotesIn) -> dict[str, Any]:
        """A manager lists the one-tap notes. Orders carry the words themselves, so a note reworded or dropped
        changes nothing on a dish already rung in. An empty list offers none."""
        return write_setting(app, "kitchen_notes", body.model_dump(), clean_kitchen_notes)

    @app.get("/settings/powers", responses=gives(PowersKept))
    def read_powers() -> dict[str, Any]:
        """Who may do what: `roles`, for each power the roles it is handed to; the `powers` in order with what
        each is for; the roles a power can be `handed` to; and the ones that `always` hold every power (the
        managers and the owners, whom no setting takes one from). Open like the other settings: a screen reads
        it to show each person what they may open."""
        return table(powers_of(hub))

    @app.put("/settings/powers", dependencies=[Depends(a_manager)], responses=gives(PowersKept))
    def write_powers(body: PowersIn) -> dict[str, Any]:
        """A manager or an owner hands powers to the other roles, or takes them back. Only they change this
        table, whatever it says. It holds from the next call on: a session or an approval already given is
        weighed against the table as it stands when it is used."""
        current = hub.settings.get("powers")["roles"]
        return table(write_setting(app, "powers", {"roles": {**current, **body.roles}}, clean_powers))
