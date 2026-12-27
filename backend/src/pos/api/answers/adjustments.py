"""`GET /reports/adjustments`: what came off the register and why (`pos.api.adjustments`): every discount
and charge on the orders, the voids of sent dishes, the dishes taken off before they were sent and the ones
sold at a typed price, each list with its totals.

A discount and a charge are the check's own rows (`check.py`), each with the check it is on. The other
three lists are read off the log. Every row calls its check by what an order's own answer would say of it
(`order.py`, `OrderFields`): its table, its number and, where the list has one, the customer's name, each
null where the order has none or a log from before the door holds something of another kind.
"""

from __future__ import annotations

from typing import Literal, TypedDict

from . import Approver, Money, Number
from .check import CheckCharge, CheckDiscount

Status = Literal["open", "closed", "void"]


class AdjustedDiscount(CheckDiscount):
    """A discount as its check says it, with the check it is on."""

    order_id: str
    table: str | int | None
    status: Status


class AdjustedCharge(CheckCharge):
    """A charge as its check says it, with the check it is on."""

    order_id: str
    table: str | int | None
    status: Status


class VoidedDish(TypedDict):
    """A dish voided after the kitchen had it, or fewer of one."""

    order_id: str
    table: str | int | None
    order_no: int | None
    status: Status
    line_id: str
    item: str  # what the check called the dish
    qty: int  # how many were voided
    amount: Money  # what they were worth
    reason: str | None  # the reason's id; null from before reasons were asked
    reason_name: str  # and the name it had then; "" where there is none
    by: str
    by_id: str | None
    approved_by: Approver | None
    at_ms: int


class TakenOffDish(TypedDict):
    """A dish taken off a check before the kitchen saw it, or fewer of one kept."""

    order_id: str
    table: str | int | None
    order_no: int | None
    customer_name: str | None
    status: Status
    line_id: str
    item: str
    qty: int
    amount: Money
    by: str  # who took it off; "" from an app that did not say
    by_id: str | None
    rung_by: str  # who had rung it in
    device: str  # the screen it came off at
    at_ms: int
    on_check_ms: int  # how long it had been on the check


class TakenOffCheck(TypedDict):
    """What came off one check before it was sent, added up."""

    order_id: str
    table: str | int | None
    order_no: int | None
    customer_name: str | None
    amount: Money
    count: int


class TypedDish(TypedDict):
    """A dish sold at a typed price: an off-menu dish, or one at market price."""

    order_id: str
    table: str | int | None
    order_no: int | None
    customer_name: str | None
    status: Status
    line_id: str
    item: str  # what it was called on the check
    menu_name: str  # what the menu calls the dish it was rung as; "" where it kept none
    named: bool  # an off-menu dish: its name was typed too
    qty: int
    unit_price: Money
    amount: Money  # "0.00" for one voided since
    voided: bool
    by: str
    by_id: str | None
    at_ms: int


class AdjustedTotal(TypedDict):
    """What the discounts under one reason or one name take off."""

    key: str
    amount: Number  # the check's own amounts added up: "0" where none of them took anything off


class AdjustedCount(TypedDict):
    """What the rows under one reason or one name were worth, and how many they are."""

    key: str
    amount: Money
    count: int


class Adjustments(TypedDict):
    typed: list[TypedDish]  # oldest first, as the two lists below
    # without the ones voided since or on a check voided whole, as the count and the totals by who rang them in
    typed_total: Money
    typed_count: int
    typed_by_staff: list[AdjustedCount]
    taken_off: list[TakenOffDish]
    taken_off_total: Money
    taken_off_count: int
    taken_off_by_staff: list[AdjustedCount]
    taken_off_by_check: list[TakenOffCheck]  # the most first
    voids: list[VoidedDish]
    void_total: Money
    void_count: int
    voids_by_reason: list[AdjustedCount]
    voids_by_staff: list[AdjustedCount]
    voids_by_approver: list[AdjustedCount]
    discounts: list[AdjustedDiscount]
    charges: list[AdjustedCharge]
    # the five totals below leave out the rows of a check voided whole (`status`): no sale, nothing given away
    discount_total: Number  # "0" where there is no discount
    charge_total: Number
    by_reason: list[AdjustedTotal]
    by_staff: list[AdjustedTotal]
    by_approver: list[AdjustedTotal]
    removed: int  # discounts taken off again: counted, not valued
    cursor: int


class DiscountRuleNow(TypedDict):
    """A reason a discount may be given for (`pos.orders.adjustments.DiscountRule`)."""

    code: str
    name: str
    kinds: list[str]  # comp | percent | amount
    scopes: list[str]  # line | check
    max_percent: Number | None
    max_amount: Number | None
    fixed_percent: Number | None
    approval: str  # none | manager
    stacks: bool  # may sit on a check with other discounts


class ChargeRuleNow(TypedDict):
    """A service charge (`pos.orders.adjustments.ChargeRule`)."""

    code: str
    name: str
    kind: str  # percent | amount
    value: Number
    tax_class: str
    gratuity: bool
    order_types: list[str]  # none: any
    min_party: int | None
    automatic: bool
    removal: str  # none | manager: who may take an automatic one off


class PricingRulesNow(TypedDict):
    """`GET /pricing/rules`: the discount reasons and service charges this location allows."""

    discounts: list[DiscountRuleNow]
    charges: list[ChargeRuleNow]


__all__ = ["Adjustments", "PricingRulesNow"]
