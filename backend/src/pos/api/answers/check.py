"""`GET /orders/{order_id}/check`: what the table owes, as `pos.orders.check.check_for` works it out and
`pos.orders.split.split_checks` shares it between the checks of a table that pays on several."""

from __future__ import annotations

from typing import Literal, NotRequired, TypedDict

from . import Approver, Money, Number


class CheckModifier(TypedDict):
    """A choice under a dish that is not the dish's default."""

    label: str
    price: Money  # what one of it adds
    amount: Money  # what it adds to the line, for the line's quantity
    depth: int  # 1: a choice of a choice (the sauce on a roll of the maki combination)


class CheckLine(TypedDict):
    """A dish on the check. Dishes taken off or voided are not on it."""

    line_id: str
    name: str
    qty: int
    seat: int | None
    course: str | None
    unit_price: Number  # as the menu priced it; "0" for a dish with no price
    total: Money  # unit_price times qty
    discount: Money  # what came off this dish itself
    modifiers: list[CheckModifier]
    tax_class: str | None  # null: a dish with no price (`unpriced`)
    net: Money  # what it is worth after its own discounts and its part of the check's


class CheckDiscount(TypedDict):
    """A discount that takes something off the check as it stands. One whose dish left the check has no row."""

    discount_id: str
    reason: str  # a reason of the location's list, or "points"
    name: str
    kind: str  # percent | amount | comp
    value: str  # the percentage or the amount, as it was typed
    line_id: str | None  # the dish it is on; null: on the whole check
    note: str
    amount: Number  # what it takes off, to the cent; "0" where nothing was left for it to take off
    applied_by: str
    approved_by: Approver | None
    points: NotRequired[int]  # only on one that spends a guest's points: how many it holds
    reward: NotRequired[str]  # only on points traded for this dish: which reward
    not_on: NotRequired[list[str]]  # the tax classes it takes nothing off, where it leaves any out


class FeeBand(TypedDict):
    """Which band of the delivery fee was picked when the order was taken (docs/delivery.md)."""

    by: str | None  # miles | minutes | custom | online; null: an order from before the fee went by distance
    up_to: str | None


class CheckCharge(TypedDict):
    """A service charge, a gratuity or a delivery's fee."""

    charge_id: str
    name: str
    kind: str  # percent | amount
    value: str
    amount: Money
    gratuity: bool
    automatic: bool  # put on by the location's rules, not by a person
    taxed: bool  # whether this check is charged tax on it
    tax_class: str | None  # null: never taxed
    applied_by: NotRequired[str]  # on one a person put on
    delivery: NotRequired[FeeBand]  # on the delivery fee


class OwnCharge(TypedDict):
    """A charge the location's list puts on a check of this kind by itself, and where it stands on this one. A
    screen works its own estimate from these while no hub answers, as from the tax table, and offers one that
    waits for somebody to count the party in the place where it will stand (`pos.orders.party`)."""

    charge_id: str
    name: str
    kind: str  # percent | amount
    value: str
    gratuity: bool
    taxed: bool
    tax_class: str
    min_party: int | None  # from how many guests on; null: whatever the party
    stands: Literal["on", "off", "waits", "few"]  # off: taken off; few: it is for a larger party


class TaxLine(TypedDict):
    """One rate's tax on this check. An empty check names its lines too, at 0.00."""

    component: str
    name: str
    jurisdiction: str
    rate_pct: Number
    base: Money
    amount: Money


class TaxRate(TypedDict):
    component: str
    name: str
    jurisdiction: str
    rate_pct: Number


class TaxTable(TypedDict):
    """What a screen works its own estimate from while no hub answers (docs/offline-totals.md): the rates in
    force on the check's day, which of them tax each class of thing sold, and how the cents are rounded."""

    rounding: Literal["check", "line"]
    rates: list[TaxRate]
    classes: dict[str, list[str]]  # a tax class: the components that tax it (none: exempt)


class TaxExemption(TypedDict):
    """On a check a manager marked tax exempt (docs/tax-exempt.md): for whom, and the tax not charged."""

    organisation: str
    certificate: str
    approved_by: str  # the manager's name
    approved_by_id: str
    by: str
    at_ms: int | None
    tax: Money


class CheckPayment(TypedDict):
    """Money taken on the order."""

    payment_id: str
    method: str  # cash | card | elsewhere
    amount: Money
    tendered: str | None  # cash handed over; the change is tendered less amount
    note: str
    by: str
    check: NotRequired[int]  # only on a payment that names one of a split table's checks


class CheckSplit(TypedDict):
    """How a table that pays on several checks is split."""

    by: str  # seat | dish | even
    ways: NotRequired[int]  # of an even split: into how many


class PartLine(TypedDict):
    """A dish on one check of a split table, or that check's part of a shared one."""

    line_id: str
    name: str
    qty: int
    seat: int | None
    shared: list[int]  # the other checks it is shared with
    of: Money  # what the whole dish comes to
    total: Money  # this check's part of it
    discount: Money
    modifiers: list[CheckModifier]


class PartDiscount(TypedDict):
    discount_id: str
    name: str
    line_id: str | None
    amount: Money  # this check's part of it


class PartCharge(TypedDict):
    charge_id: str
    name: str
    amount: Money  # this check's part of it


class CheckPart(TypedDict):
    """One check of a table that pays on several. An even split's checks say only what each comes to and
    what was paid on it: they hold no dish of their own."""

    check: int
    lines: list[PartLine]
    subtotal: NotRequired[Money]
    discounts: NotRequired[list[PartDiscount]]
    discount_total: NotRequired[Money]
    charges: NotRequired[list[PartCharge]]
    charge_total: NotRequired[Money]
    tax: NotRequired[Money]
    total: Money
    payments: list[CheckPayment]
    paid: Money
    due: Money


class Check(TypedDict):
    """What the table owes: priced dishes, discounts, charges, subtotal, tax by jurisdiction, total, what was
    paid and what is still due. Worked out from the order's log on every read, and never stored."""

    order_id: str
    status: Literal["open", "closed", "void"]
    order_type: str  # dine_in | takeout | delivery
    lines: list[CheckLine]
    subtotal: Money
    discounts: list[CheckDiscount]
    discount_total: Money
    charges: list[CheckCharge]
    charge_total: Money
    charge_table: NotRequired[list[OwnCharge]]  # while the check is open
    tax_lines: list[TaxLine]
    tax: Money
    tax_exempt: NotRequired[TaxExemption]
    tax_rate_pct: Number  # every rate added up: customers see one tax line
    tax_table: TaxTable
    # the rule a part of a cent is rounded by on this check, since it was opened (docs/rounding.md)
    cent_rule: Literal[
        "half_up", "half_down", "half_away_from_zero", "half_toward_zero", "half_even", "ceiling", "floor"
    ]
    total: Money
    payments: list[CheckPayment]
    paid: Money
    due: Money
    unpriced: list[str]  # the dishes with no price on them: each counts as nothing
    split: CheckSplit | None  # null while the table is one check
    checks: list[CheckPart]  # empty while the table is one check; they add up to this check to the cent
    # what this hub can do, so a screen may offer it: pass a dish to another check, mark a check tax exempt,
    # keep the bags of a to-go order, hold a dish back from a fire
    moves: bool
    exempts: bool
    bags: bool
    on_hold: bool


__all__ = ["Check"]
