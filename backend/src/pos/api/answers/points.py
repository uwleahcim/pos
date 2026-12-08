"""The rules of the points as whoever reads a guest's points is told them (`pos.orders.points.Points.about`,
docs/points.md): in the guest list, beside one guest read closely, and under the setting itself."""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Number

PointsSlow = TypedDict(
    "PointsSlow",
    {
        "days": list[int],  # the days of the week, Monday 0
        "times": Number,
        "from": NotRequired[str],  # with `until`: the hours of those days, "14:00"; all day without
        "until": NotRequired[str],
        "name": NotRequired[str],  # not there until somebody types one
    },
)
"""A slow time of the week that earns more: so many `times` the points a dollar."""

PointsDate = TypedDict(
    "PointsDate",
    {
        "date": str,
        "times": Number,
        "from": NotRequired[str],
        "until": NotRequired[str],
        "name": NotRequired[str],
    },
)
"""A single date that earns more."""

PointsYearly = TypedDict(
    "PointsYearly",
    {
        "month": int,
        "day": int,
        "times": Number,
        "from": NotRequired[str],
        "until": NotRequired[str],
        "name": NotRequired[str],
    },
)
"""A date that earns more every year."""


class PointsSpend(TypedDict):
    """What points are worth when spent (`pos.orders.spend`)."""

    on: bool
    worth: Number  # the dollars 100 points take off a check; "0" is off
    alcohol: bool
    pin: bool


class PointsByHandHeld(TypedDict):
    """What one change a manager makes to a guest's points by hand is held to."""

    most: int
    reason_max: int


class PointsRules(TypedDict):
    """The rules in force today."""

    on: bool
    ever: bool
    per_dollar: Number
    alcohol: bool
    dine_in: bool
    takeout: bool
    delivery: bool
    catering: bool
    first_visit: int
    slow: list[PointsSlow]
    back: int
    back_days: int
    dates: list[PointsDate]
    yearly: list[PointsYearly]
    days: int
    spend: PointsSpend
    on_bill: bool
    ask_number: bool
    rewards_on_bill: bool
    slow_on_bill: bool
    by_hand: PointsByHandHeld


__all__ = ["PointsRules"]
