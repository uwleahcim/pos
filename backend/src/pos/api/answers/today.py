"""`GET /reports/today`: the day that is running beside the same weekday a week ago (`pos.api.today`).

Its `day` is the day's report (`day.py`), its `before` a span of the sales report (`sales.py`) and its
`food_cost` Dishes sold's own figures (`dishes.py`), each with what this call adds. Every amount is `Money`.
"""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Money
from .day import DayClock, DayFigures
from .dishes import WeekFoodCost
from .sales import SalesSpan


class TodayClock(DayClock):
    net_per_hour: Money | None  # net sales for each hour worked; null while nobody has worked any


class TodaysReport(DayFigures):
    clock: TodayClock | None


class HourBeside(TypedDict):
    hour: int | None
    now: Money
    before: Money


class OpenNow(TypedDict):
    """The checks open at this moment, tonight's and any left open from an earlier day, added up."""

    count: int
    total: Money
    due: Money


class Pace(TypedDict):
    """The dishes rung in by this time of day, today and a week ago."""

    now: Money
    before: Money
    before_ms: int  # the moment a week ago they are held against


class Today(TypedDict):
    now_ms: int
    day: TodaysReport
    before: SalesSpan  # the same weekday a week earlier, the whole of it, as `GET /reports/sales` answers a span
    # the food cost of the seven whole days before today, as Dishes sold reckons it: only where the location
    # or a category of it aims for one and something sold in those days has a cost
    food_cost: NotRequired[WeekFoodCost]
    per_check: Money | None  # today's net sales for each check; null before the first
    hours: list[HourBeside]  # in the order a night runs
    open: OpenNow
    pace: Pace


__all__ = ["Today"]
