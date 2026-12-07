"""The location's settings as the hub says them (`pos.api.settings`): the ones whose calls declare an answer."""

from __future__ import annotations

from typing import TypedDict


class FoodCostKept(TypedDict):
    """The food cost to aim for, all that the hub keeps of it (docs/food-cost-aim.md): what `GET
    /settings/food_cost` answers, and every call that changes any of it."""

    aim_percent: int | None  # the hundredths of its price a dish may cost to make; null where nobody set one
    categories: dict[str, int]  # the categories that aim for one of their own, by code
    dishes: dict[str, int]  # the dishes that do, by code
