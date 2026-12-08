"""`GET /reports/sales` and `GET /reports/sales/sheet`: a span of days as `pos.orders.sales` adds it up, held
beside as many days whole weeks earlier, and the same days as a table for a spreadsheet.

A span splits its sales the way a day does, so the rows of its splits are the day's own (`day.py`). Every
amount is `Money`. The figures add up as `pos.orders.sales` says; nothing here says how, only what is
there.
"""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Money
from .day import DayCategory, DayCount, DayDiscount, DayHour, DayKind, DayMenu, DaySales, DayTaken


class SalesExempt(TypedDict):
    """The checks charged no tax, added up. Their sales are in every figure of the span."""

    count: int
    sales: Money
    tax: Money  # the tax that was not charged


class Turn(TypedDict):
    """How long a table's check stood, from opened to closed."""

    tables: int  # the closed table checks it is reckoned from
    minutes: int | None  # the middle one of their times; null where there is none


class CostOfSold(TypedDict):
    """What the dishes sold cost to make, of those a cost is known for (docs/cost-per-dish.md)."""

    cost: Money
    costed_count: int  # how many dishes that is known for
    costed_amount: Money  # and what those sold for, before comps and discounts
    left: Money  # costed_amount less cost
    cost_percent: str | None  # the cost as hundredths of what they sold for, to a tenth ("42.9"); null at nothing


class SalesDay(TypedDict):
    """One day of the span, sold on or not."""

    day: str  # YYYY-MM-DD
    checks: int
    guests: int
    gross: Money
    net: Money
    total: Money
    food_cost: NotRequired[CostOfSold]  # only where a cost is known for a dish sold that day


class SalesServer(TypedDict):
    """The span by whose check it was, and by who rang a dish in. A check that names no server is a row
    with no name."""

    staff_id: str | None
    name: str
    checks: int
    guests: int
    gross: Money
    discounts: Money
    discount_count: int
    net: Money
    per_check: Money | None  # null for somebody with no check
    per_guest: Money | None  # null where none of their checks says how many guests
    voids: DayCount  # sent dishes voided on their checks during the span
    voided_checks: DayCount
    rang: DayCount  # the dishes they rang in themselves, on anybody's check


class SalesMoney(TypedDict):
    """Every payment recorded in the span, by how it was paid, whatever check it was for."""

    taken: list[DayTaken]
    taken_total: Money


class SalesClock(TypedDict):
    """The time clock's part of a span, where the location uses it: shifts that began in those days."""

    worked_ms: int
    people: int
    unended: int  # shifts nobody clocked out of
    net_per_hour: Money | None  # net sales for each hour worked; null while nobody has worked any


class SalesSpan(TypedDict):
    """The sales of a span of days of service."""

    first: str  # YYYY-MM-DD
    last: str
    since_ms: int
    until_ms: int
    running: bool  # its last day is not over
    checks: int
    guests: int
    sales: DaySales
    tax_exempt: SalesExempt
    per_check: Money | None  # net sales for each check; null with no check
    per_guest: Money | None  # the net of the checks that say their guests, for each guest
    turn: Turn
    food_cost: NotRequired[CostOfSold]  # only where a cost is known for a dish sold
    days: list[SalesDay]  # every day of the span, in order
    hours: list[DayHour]  # in the order a night runs; this and the four after it each split `sales.gross`
    menus: list[DayMenu]
    categories: list[DayCategory]
    kinds: list[DayKind]
    discounts: list[DayDiscount]
    servers: list[SalesServer]
    money: SalesMoney
    clock: SalesClock | None  # null where the location does not use the time clock


class Sales(TypedDict):
    span: SalesSpan
    before: SalesSpan  # as many days, the fewest whole weeks earlier
    max_days: int  # the longest span the hub adds up
    now_ms: int


class SalesSheet(TypedDict):
    """A span as a table for a spreadsheet: every cell a string, amounts with two decimals."""

    first: str
    last: str
    running: bool
    columns: list[str]  # the name of each
    rows: list[list[str]]  # a line for each day of the span
    total: list[str]  # the line that adds them up
    max_days: int
    now_ms: int


__all__ = ["Sales", "SalesSheet", "SalesSpan"]
