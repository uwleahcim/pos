"""`GET /deliveries/runs`: a day's deliveries by who took them out, as `pos.orders.runs.runs_report` reads
them off the orders' logs (docs/delivery.md). No amount of money is in it.
"""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict


class RunBag(TypedDict):
    """One order on one trip, and what became of it."""

    order_id: str
    order_no: int | None  # the hub's number for the order; null where it has none
    customer_name: str
    address: str
    left_ms: int
    outcome: Literal["delivered", "back", "out", "handed", "void"]
    at_ms: int | None  # when that was marked; null while it is out
    minutes: int | None  # from leaving until then
    to: NotRequired[str]  # only on one handed on along the way: who took it over


class DriverRun(TypedDict):
    """The bags a driver left with in one go."""

    left_ms: int
    ended_ms: int | None  # when its last bag was marked; null while one is out
    minutes: int | None
    bags: list[RunBag]


class DriverRuns(TypedDict):
    driver_id: str  # "" for one a screen named without an id
    driver: str  # as last named
    runs: int
    delivered: int  # bags
    back: int
    out: int
    list: list[DriverRun]  # in the order they left


class Runs(TypedDict):
    day: str  # "2026-11-16"
    since_ms: int
    until_ms: int
    runs: int  # of every driver, as the three below
    delivered: int
    back: int
    out: int
    no_driver: int  # deliveries marked delivered that day with nobody having taken them out
    drivers: list[DriverRuns]  # the one whose first run left earliest first


__all__ = ["Runs"]
