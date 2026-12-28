"""`GET /orders/left-open` and `POST /orders/left-open/close`: the open checks nobody touched for days
(`pos.orders.left_open`)."""

from __future__ import annotations

from typing import TypedDict

from . import Money
from .day import DayCheck


class LeftOpenDay(TypedDict):
    """The checks of one day of service that are still open."""

    day: str  # YYYY-MM-DD: the day the check was opened, or the one it was for when that is later
    count: int
    unpaid: int  # how many of them owe money
    due: Money  # and how much together
    orders: list[DayCheck]  # as the day's report names an open check, the oldest first


class LeftOpen(TypedDict):
    since: str  # YYYY-MM-DD: the first day the lists of checks hold; these are older
    count: int
    unpaid: int
    due: Money
    days: list[LeftOpenDay]  # the newest first; a day with none is not there


class LeftOpenClosed(TypedDict):
    closed: int  # by this call
    left: int  # how many of those asked for are still to close: the screen asks again


__all__ = ["LeftOpen", "LeftOpenClosed", "LeftOpenDay"]
