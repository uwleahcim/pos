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


PointsEarlier = TypedDict(
    "PointsEarlier",
    {
        "from": str,
        "until": str,  # its last day
        "by": str,
        "per_dollar": Number,
        "alcohol": bool,
        "dine_in": bool,
        "takeout": bool,
        "delivery": bool,
        "catering": bool,
        "first_visit": NotRequired[int],  # each of these not there until somebody set one
        "slow": NotRequired[list[PointsSlow]],
        "back": NotRequired[int],
        "back_days": NotRequired[int],
        "dates": NotRequired[list[PointsDate]],
        "yearly": NotRequired[list[PointsYearly]],
    },
)
"""A version of the rules from before today's, as it was kept (`pos.orders.points.Rule.stored`)."""


class PointsReward(TypedDict):
    """A dish that can be had for points, as the menu calls it today (`pos.orders.rewards.named`)."""

    id: str
    item: str
    variant: str
    points: int
    name: str
    size: str
    gone: bool  # it left the menu
    barred: bool  # an alcoholic drink, which points do not pay for as the rules stand


_PointsFrom = TypedDict("_PointsFrom", {"from": str | None})


class PointsKept(PointsRules, _PointsFrom):
    """`GET` and `PUT /settings/points`: the rules in force today, since when (`from`) and who set them,
    the versions before, the dishes to be had for points, and what a save is held to (every `_most` and
    `_least`)."""

    by: str
    since: str | None  # since when anything earned at all
    earlier: list[PointsEarlier]  # the newest first
    today: str
    per_dollar_most: Number
    days_least: int
    days_most: int
    spend_by: str
    spend_since: str | None
    worth_most: Number
    rewards: list[PointsReward]
    rewards_most: int
    reward_points_most: int
    first_visit_most: int
    slow_most: int
    times_most: Number
    back_most: int
    back_days_least: int
    back_days_most: int
    dates_most: int
    dates_ahead: int
    yearly_most: int
    yearly_bill_days: int
    date_name_most: int
    slow_name_most: int


__all__ = ["PointsKept", "PointsRules"]
