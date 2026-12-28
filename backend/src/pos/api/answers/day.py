"""`GET /reports/day`: a day of service as `pos.orders.day.day_report` reckons it. The day so far holds the
same figures for the day that is running (`today.py`), and a span of days splits its sales into the same
rows (`sales.py`).

Every amount is `Money`. The figures add up as `pos.orders.day` says; nothing here says how, only what is
there.
"""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from . import Money


class DaySales(TypedDict):
    gross: Money  # every dish on the day's checks at the price it was sold at
    discounts: Money
    net: Money  # gross less discounts
    charges: Money
    gratuity: Money
    tax: Money
    total: Money  # what the day's checks come to


class DayMenu(TypedDict):
    menu: str  # its code; "" for the dishes that have left the menu since
    name: str
    count: int
    amount: Money


class DayCategory(TypedDict):
    menu: str
    code: str
    name: str
    count: int
    amount: Money


class DayKind(TypedDict):
    kind: str  # how it was eaten: dine_in, takeout and so on, `tab` for the bar's, `delivery` for what is brought
    guests: int
    count: int
    amount: Money


class DayStaff(TypedDict):
    """What one person rang in. Dishes nobody is named for stand together under no name."""

    name: str
    staff_id: str | None
    count: int
    amount: Money


class DayHour(TypedDict):
    hour: int | None  # of the restaurant's clock; null: the dishes that say no time
    count: int
    amount: Money


class DayDiscount(TypedDict):
    name: str
    count: int
    amount: Money


class DayCount(TypedDict):
    """How many of something, and what they came to."""

    count: int
    amount: Money


class DayTaken(TypedDict):
    method: str  # cash, card, online (what the website took), elsewhere; any other by its own name
    count: int
    amount: Money


class DayMoney(TypedDict):
    """The money taken during the day, and how the day's own checks are settled."""

    taken: list[DayTaken]
    taken_total: Money
    for_other_days: Money  # of what was taken: for checks that count on another day
    on_voided: Money  # and on checks voided whole
    paid_this_day: Money
    paid_other_days: Money
    due: Money
    over: Money  # paid above what a check comes to


class DayCheck(TypedDict):
    """A check as the day's lists of open and unpaid ones name it."""

    order_id: str
    table: str | None
    order_no: int | None
    customer_name: str | None
    tab: NotRequired[Literal[True]]  # only on a bar tab, which is called by its name
    server: str | None
    order_type: str
    status: Literal["open", "closed"]
    total: Money
    paid: Money
    due: Money
    unsent: int  # dishes on it nobody sent to the kitchen
    opened_ms: int | None


class ClosedWith(TypedDict):
    """What stands behind a check that was closed with money owed (pos.orders.unpaid)."""

    owed: Money  # when it was closed
    reason: str
    by: str  # "" where nobody was signed in
    approved_by: str


class UnpaidCheck(DayCheck):
    """A closed check with something still due."""

    closed_with: ClosedWith | None  # null where the hub asked nobody


class PaidOverCheck(DayCheck):
    """A check more was paid on than it comes to, open or closed."""

    over: Money  # by how much


class EarlierCheck(DayCheck):
    """A check still open from a day before this one."""

    day: str  # the day it counts on, YYYY-MM-DD


class ExemptCheck(DayCheck):
    """A check a manager marked tax exempt, with for whom."""

    organisation: str
    certificate: str
    approved_by: str
    by: str
    tax: Money  # the tax that was not charged


class DayExempt(TypedDict):
    """The checks charged no tax. Their sales are in every figure of the day."""

    count: int
    sales: Money
    tax: Money
    checks: list[ExemptCheck]


class OnTheClock(TypedDict):
    staff_id: str
    name: str
    role: str
    state: str  # working | on_break
    in_ms: int


class DayClock(TypedDict):
    """The time clock's part of a day, where the location uses it."""

    worked_ms: int
    people: int
    unended: int  # shifts nobody clocked out of
    on_now: list[OnTheClock]  # for the day that is running; none for any other


class DayFigures(TypedDict):
    """A day of service, all but the time clock's part of it."""

    day: str  # YYYY-MM-DD
    since_ms: int
    until_ms: int
    now_ms: int
    today: bool  # it is the day that is running
    checks: int
    guests: int
    sales: DaySales
    menus: list[DayMenu]  # each of these five splits `sales.gross`, the most first
    categories: list[DayCategory]
    kinds: list[DayKind]
    staff: list[DayStaff]
    hours: list[DayHour]  # in the order the day ran
    discounts: list[DayDiscount]
    voids: DayCount  # dishes voided during the day, whatever day their check counts on
    taken_off: DayCount
    typed: DayCount  # dishes sold at a price somebody typed
    voided_checks: DayCount
    later: DayCount  # rung in during the day for a later one: that day's sale
    money: DayMoney
    tax_exempt: DayExempt
    open: list[DayCheck]  # the oldest first, like the three lists after it
    unpaid: list[UnpaidCheck]  # closed with something still due
    paid_over: list[PaidOverCheck]
    earlier: list[EarlierCheck]  # only for the day that is running
    # the running day, `recent`: how many open checks are older than those (`pos.orders.left_open`)
    left_open: NotRequired[int]
    unsent: int  # dishes nobody sent to the kitchen, on the open checks named here


class DayReport(DayFigures):
    clock: DayClock | None  # null where the location does not use the time clock


__all__ = ["DayFigures", "DayReport"]
