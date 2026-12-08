"""`GET /reports/dishes` and `GET /reports/dishes/weeks`: the dishes sold in a span of days beside the days
before, and the food cost week after week, as `pos.orders.dishes` reckons them. And what Today says of a
week's food cost (`food_cost` of `GET /reports/today`), which is this report's own figures in a few words.

A good deal here is said only where there is something to say: what a dish cost only where a cost is known,
whether it is over a food cost only where one is aimed for. Such keys are `NotRequired`, and the ones that
come together are named together. Every amount is `Money`; a food cost is a string of hundredths to a tenth
("31.9"). How the figures add up is in `pos.orders.dishes`; nothing here says how, only what is there.
"""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from . import Money


class _Counts(TypedDict):
    """How many and for how much, in the span and in the days before."""

    count: int
    amount: Money  # before comps and discounts, the options in it
    before_count: int
    before_amount: Money


class _Cost(TypedDict):
    """What some dishes cost to make (docs/cost-per-dish.md): all five keys, or none where a cost is known
    for none of them."""

    cost: NotRequired[Money]
    costed_count: NotRequired[int]  # how many a cost is known for
    costed_amount: NotRequired[Money]  # and what those sold for
    left: NotRequired[Money]  # costed_amount less cost
    cost_percent: NotRequired[str | None]  # the food cost, "31.9"; null where they sold for nothing


class _Costs(_Cost):
    """The same for the days before: all ten keys, or none where a cost is known in neither."""

    before_cost: NotRequired[Money]
    before_costed_count: NotRequired[int]
    before_costed_amount: NotRequired[Money]
    before_left: NotRequired[Money]
    before_cost_percent: NotRequired[str | None]


class _Aimed(TypedDict):
    """On a dish or a size whose food cost in the span is over the one it is held to
    (docs/food-cost-aim.md): the first three keys together, and none on one that is within it."""

    over_aim: NotRequired[Literal[True]]
    aim_each: NotRequired[Money]  # what one would have to sell for to meet it
    sold_each: NotRequired[Money]  # beside what one did sell for
    aim_percent: NotRequired[int]  # the number it was held to, where that is not the location's


class SoldSize(_Counts, _Costs, _Aimed):
    """One size of a dish. The sizes add up to the dish."""

    name: str
    variant: NotRequired[str]  # only in a dish read week after week, where every week lists the same sizes
    each: NotRequired[Money]  # there too: what one of this size sold for in the week, where any sold


class SoldTyped(TypedDict):
    """A name typed for an off-menu dish, in the span."""

    name: str
    count: int
    amount: Money


class SoldOption(_Counts):
    """A choice made on a dish: how many of it went out, and what it added to its dishes."""

    group: str  # the group it belongs to; a choice of a choice under the choice above it, then its group
    name: str


Advice = Literal["keep", "raise_price", "promote", "rethink"]
NoAdvice = Literal["typed", "no_price", "no_cost", "nothing_beside"]


class SoldDish(_Counts, _Costs, _Aimed):
    """A dish: every one the menu shows, sold or not, and every one sold that the menu has no more."""

    item: str | None  # its code; null for one the menu no longer has
    name: str
    menu: str  # the first menu it stands on today; "" for a dish that has left the menu
    menu_name: str
    category: str
    category_name: str
    on_menu: bool
    aim_own: NotRequired[int]  # the food cost this dish aims for by itself
    sizes: list[SoldSize]  # none for a dish of one size
    typed: list[SoldTyped]
    options: list[SoldOption]
    # Which of four the dish is beside the others of its category (docs/dishes-sold.md): `advice` with
    # `often`, `much` and `left_each`, or `advice_why` where it cannot be held against anything. Neither
    # where no dish of any category can be.
    advice: NotRequired[Advice]
    often: NotRequired[bool]
    much: NotRequired[bool]
    left_each: NotRequired[Money]  # what one of it leaves after its cost
    advice_why: NotRequired[NoAdvice]
    each: NotRequired[Money]  # only week after week: what one sold for in the week, where any sold


class SoldRest(_Counts, _Costs):
    """A category's dishes that go by the category's number: all but the ones that aim for their own."""


class OverDish(TypedDict):
    """A dish that puts its category over the number its dishes are held to."""

    item: str
    name: str
    over_by: Money


class HeldWhole(TypedDict):
    """A category's dishes together against the food cost they are held to."""

    aim_percent: int
    over_by: NotRequired[Money]  # what they cost more than that many hundredths of their sales; only when over
    place: int  # among the categories held, from 1: the furthest over its number first
    over_from: NotRequired[list[OverDish]]  # the dishes that put it over, the most money first, three at most
    over_more: NotRequired[int]  # and how many more are over


class SoldCategory(_Counts, _Costs):
    menu: str
    menu_name: str
    code: str
    name: str
    aim_percent: NotRequired[int]  # the number its dishes are held to, where that is not the location's
    aim_own: NotRequired[int]  # its own number, as it is kept
    aim_above: NotRequired[int]  # the number of the nearest category above it that has one
    apart: NotRequired[int]  # how many of its dishes aim for their own and are left out of `whole`
    rest: NotRequired[SoldRest]  # with `apart`: what the others came to, which is what was held
    whole: NotRequired[HeldWhole]  # only where it is held to a number and sold something with a cost
    dishes: int  # how many dishes it has in the list
    often_from: NotRequired[int]  # the two lines its dishes were held against for their advice
    left_each_from: NotRequired[Money]


class SoldSpan(_Cost):
    """The days, and what all their dishes come to."""

    first: str  # YYYY-MM-DD
    last: str
    since_ms: int
    until_ms: int
    running: bool
    count: int
    amount: Money


class DishesSold(TypedDict):
    aim_percent: NotRequired[int]  # the food cost the location aims for, where it set one
    span: SoldSpan
    before: SoldSpan
    dishes: list[SoldDish]  # the most sold first
    categories: list[SoldCategory]  # as the menu lists them
    max_days: int
    now_ms: int


class FoodCostWeek(TypedDict):
    """Seven whole days as Dishes sold reads them beside the seven before."""

    aim_percent: NotRequired[int]
    span: SoldSpan
    before: SoldSpan
    categories: list[SoldCategory]
    dishes: NotRequired[list[SoldDish]]  # only where one dish was asked for: its row, or none that week


class SizeTold(TypedDict):
    variant: str
    name: str


class FoodCostWeeks(TypedDict):
    weeks: list[FoodCostWeek]  # the newest first
    dish: NotRequired[str]  # the dish asked for, said back
    sizes: NotRequired[list[SizeTold]]  # with `dish`: the sizes every week tells apart; none for one size
    now_ms: int


class OverCategory(TypedDict):
    """A category over its number, as Today names it."""

    menu: str
    code: str
    name: str
    over_by: Money
    aim_percent: NotRequired[int]
    cost_percent: NotRequired[str]  # of what was held to that number, in the days read
    before_cost_percent: NotRequired[str]  # and in the days before, where anything with a cost sold in them


class WeekFoodCost(TypedDict):
    """The food cost of some whole days against what is aimed for (`pos.orders.dishes.food_cost_of`)."""

    first: str  # YYYY-MM-DD
    last: str
    cost_percent: str | None  # of all the dishes sold in them that have a cost
    before_cost_percent: NotRequired[str]
    aim_percent: NotRequired[int]  # the one number, only where every dish goes by it
    held: int  # how many categories were held to a number
    over_count: int  # and how many of those are over theirs
    over: list[OverCategory]  # the furthest over first, three at most
    over_more: NotRequired[int]


__all__ = ["DishesSold", "FoodCostWeeks", "WeekFoodCost"]
