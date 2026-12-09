"""The food cost the location aims for: a setting (`food_cost`, docs/food-cost-aim.md).

`aim_percent`, the hundredths of its price a dish may cost to make, and the categories and the dishes that
aim for one of their own. With an aim, the menu editor's page of every cost and Dishes sold mark what is
over it and say the price that would meet it (`pos.orders.sales.over_aim`, `aim_price`). It changes no
price, no sale and no other figure. `pos.settings` keeps it; this checks what a manager may set
(`clean_food_cost`) and reads it for the reports (`food_cost_aims`, `food_cost_dishes`).
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

AIM_LEAST, AIM_MOST = 1, 99
"""The food cost to aim for, in whole hundredths of the price: a dish that may cost nothing, or all it sells
for, is no aim."""
AIM_CATEGORIES_MAX = 500
"""More categories with a food cost of their own than any menu has categories."""
AIM_CATEGORY_CODE_MAX = 200
AIM_DISHES_MAX = 5000
"""More dishes with a food cost of their own than any menu has dishes."""
AIM_DISH_CODE_MAX = 200
DEFAULT_FOOD_COST: dict[str, Any] = {"aim_percent": None, "categories": {}, "dishes": {}}
"""The `food_cost` setting to start with. None until a manager types one: what a dish may cost is the owner's to
say, and nothing is marked before. No category has one of its own until a manager types it: each goes by the
location's."""


def _aim_percent(aim: Any) -> int:
    """A food cost to aim for, checked: a whole number from `AIM_LEAST` to `AIM_MOST`."""
    if isinstance(aim, bool) or not isinstance(aim, int | float):
        raise ValueError("the food cost to aim for is a whole number of percent")
    if not AIM_LEAST <= aim <= AIM_MOST:  # (first: what is no number at all, or without end, is not in it)
        raise ValueError(f"the food cost to aim for is {AIM_LEAST} to {AIM_MOST} percent")
    if aim != int(aim):
        raise ValueError("the food cost to aim for is a whole number of percent")
    return int(aim)


def _own_aims(said: Any, what: str, many: str, most: int, code_most: int) -> dict[str, int]:
    """The categories, or the dishes, with a food cost of their own, checked: each by its code with a whole
    percent (`_aim_percent`). One sent with null has none of its own and is left out. `what` and `many` name
    them where one is refused."""
    if said is None:
        return {}
    if not isinstance(said, Mapping):
        raise ValueError(f"the food cost of each {what} is a table: the {what}'s code and its percent")
    if len(said) > most:
        raise ValueError(f"at most {most} {many} have a food cost of their own")
    own: dict[str, int] = {}
    for code, percent in said.items():
        if not isinstance(code, str) or not code or code != code.strip() or len(code) > code_most:
            raise ValueError(f"a {what} is named by its code")
        if percent is not None:
            own[code] = _aim_percent(percent)
    return dict(sorted(own.items()))


def clean_food_cost(data: Mapping[str, Any]) -> dict[str, Any]:
    """The food cost to aim for, as the app may set it, checked: `aim_percent`, a whole number from
    `AIM_LEAST` to `AIM_MOST`, or null (or left out) for no aim; `categories`, the categories with one of
    their own, each by its code with such a number; and `dishes`, the dishes with one of their own, in the
    same way. A category or a dish sent with null has none of its own and is left out; whether the menu has
    one of that code is not looked up (one the menu loses is held against nothing, and says nothing).
    Raises ValueError on a bad value."""
    aim = data.get("aim_percent")
    return {
        "aim_percent": None if aim is None else _aim_percent(aim),
        "categories": _own_aims(
            data.get("categories"), "category", "categories", AIM_CATEGORIES_MAX, AIM_CATEGORY_CODE_MAX
        ),
        "dishes": _own_aims(data.get("dishes"), "dish", "dishes", AIM_DISHES_MAX, AIM_DISH_CODE_MAX),
    }


def _food_cost(settings: Any) -> dict[str, Any]:
    """The food cost to aim for as the settings have it, no further trusted than `clean_food_cost` would
    take it: nothing set where there are no settings at all (a test's app, a laptop) or what is stored is
    not what the hub takes."""
    nothing: dict[str, Any] = {"aim_percent": None, "categories": {}, "dishes": {}}
    if settings is None:
        return nothing
    try:
        return clean_food_cost(settings.get("food_cost"))
    except ValueError:
        return nothing


def food_cost_aims(settings: Any) -> tuple[int | None, dict[str, int]]:
    """The food cost the location aims for as its settings have it, and the categories that aim for one of
    their own, by code. `(None, {})` where none is set, or (a test's app, a laptop) there are no settings at
    all. What was stored is not trusted further than `clean_food_cost` would take it."""
    cleaned = _food_cost(settings)
    return cleaned["aim_percent"], cleaned["categories"]


def food_cost_dishes(settings: Any) -> dict[str, int]:
    """The dishes that aim for a food cost of their own as the settings have them, by code (`food_cost_aims`
    says the location's and the categories'). None where none is set."""
    dishes: dict[str, int] = _food_cost(settings)["dishes"]
    return dishes
