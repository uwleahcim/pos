"""`GET /reports/today`: the day that is running beside the same weekday a week ago (`pos.api.today`).

Its `day` is the day's report (`day.py`) and its `before` a span of the sales report (`sales.py`), each
with what this call adds. Every amount is `Money`.
"""

from __future__ import annotations

from typing import Any, NotRequired, TypedDict

from . import Money
from .day import DayClock, DayFigures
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
    # The week's food cost, as Dishes sold reckons it. It is that report's own and is declared with it:
    # until then, anything.
    food_cost: NotRequired[dict[str, Any]]  # only where the location aims for a food cost
    per_check: Money | None  # today's net sales for each check; null before the first
    hours: list[HourBeside]  # in the order a night runs
    open: OpenNow
    pace: Pace


__all__ = ["Today"]
