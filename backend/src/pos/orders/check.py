"""A check: the order's priced lines, its discounts and charges, subtotal, tax lines and total.

Computed from the operation log on every read and never stored, so a late void or a merged offline edit
is always reflected. Lines carry the price they were sold at (`priced`, set by the hub when the line was
added); a line without one (the phase 0 demo screen) counts as zero and is flagged.

Order of operations (architecture section 9): line discounts, then check discounts spread over the lines
in proportion (a guest's points last of them, and off the dishes points pay for only: pos.orders.spend),
then charges on the discounted subtotal (and a delivery's fee, pos.orders.delivery_fee), then
tax on whatever each class taxes. A check a
manager marked tax exempt (pos.orders.exempt) is charged no tax: `tax_exempt` says for whom, and how much
tax that was.

A table that pays on several checks is still one order and one check here: `checks` then says what each
of them comes to (pos.orders.split), and they add up to this check to the cent.

Whatever is worked out and falls between two cents (a percentage off, a percentage charged, a tax) is
rounded by the rule the order was opened under (pos.orders.cent_rule), which the check names (`cent_rule`)
for whatever works on from its amounts: a screen's own estimate, the tips a bill suggests.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace
from datetime import date
from decimal import Decimal
from typing import Any

from .. import localtime
from ..money import cents, read
from ..sync.oplog import UNTAXED, Discount, OrderState, phone_digits, promised_ms, whole_number
from ..tax import TaxableLine, TaxProfile
from .adjustments import ChargeRule, PricingRules
from .cent_rule import rule_on
from .delivery_fee import CHARGE_ID as FEE_ID
from .delivery_fee import CHARGE_NAME as FEE_NAME
from .delivery_fee import TAX_CLASS as FEE_TAX_CLASS
from .delivery_fee import fee_charged
from .exempt import exemption_of
from .party import counted
from .points import points_for
from .split import split_checks, split_of

ZERO = Decimal(0)
CENT = Decimal("0.01")
POINTS = "points"
"""The reason of a discount that spends a guest's points (pos.orders.spend). It is no reason of the
location's list: the hub alone puts it on a check, and the rules of the points say how."""
POINTS_NAME = "Points"


def day_of(state: OrderState) -> date | None:
    """The day of service a check counts on: the one it was opened in, or the one it is promised for when
    that is later. None for an order with nothing in its log."""
    if state.first is None:
        return None
    return counted_on(state.first.wall_ms, promised_ms(state.fields.get("promised_at")))


def counted_on(opened_ms: int, for_ms: int | None) -> date:
    """`day_of`, for a check opened at this moment and promised for that one (None: for none), as the index's
    row of it says both."""
    opened = localtime.service_day_of(opened_ms)
    return opened if for_ms is None else max(opened, localtime.service_day_of(for_ms))


def check_for(
    state: OrderState, taxes: TaxProfile, rules: PricingRules | None = None, on: date | None = None
) -> dict[str, Any]:
    order_type = str(state.fields.get("order_type") or "dine_in")
    rules = rules or PricingRules()
    # taxed by the rates of its own day of service, whenever it is read: a rate that changes later rewrites
    # no earlier day (today's rates only for an order with nothing in its log)
    on = on or day_of(state)
    rule = rule_on(state.fields)  # how this check rounds to the cent, since it was opened
    exempt = exemption_of(state.fields)
    lines: list[dict[str, Any]] = []
    net: dict[str, Decimal] = {}  # what each line is worth after discounts
    tax_classes: dict[str, str] = {}
    subtotal = ZERO
    unpriced = []
    for line in state.ordered_lines():  # as the check shows them, so the receipt reads the same
        if line.status != "active":
            continue
        priced = line.priced or {}
        unit = read(priced.get("unit_price", "0"))
        total = cents(unit * line.qty, rule)
        if not priced:
            unpriced.append(line.line_id)
        subtotal += total
        net[line.line_id] = total
        tax_classes[line.line_id] = priced.get("tax_class", "prepared_food")
        lines.append(
            {
                "line_id": line.line_id,
                "name": priced.get("name") or line.item,
                "qty": line.qty,
                "seat": line.seat,
                "course": line.course,
                "unit_price": str(unit),
                "total": str(total),
                "discount": "0.00",  # what came off this line itself, filled in below
                # each choice that is not the dish's default, with what it adds to the line for its quantity;
                # `depth` 1 is a choice of a choice (the sauce on a roll of the maki combination)
                "modifiers": [
                    {
                        "label": m["label"],
                        "price": str(read(m.get("price"))),
                        "amount": str(cents(read(m.get("price")) * line.qty, rule)),
                        "depth": int(m.get("depth") or 0),
                    }
                    for m in shown_modifiers(priced.get("modifiers", ()))
                ],
                "tax_class": priced.get("tax_class"),
            }
        )

    # Discounts: on a line first, then on the check, each capped at what is left to take off. A discount on
    # a dish follows the dish through its edits (each one voids the line and adds the changed one), and comes
    # off the check with the dish when it is removed or voided with nothing in its place: no row, nothing
    # off the total. The log keeps the discount as it was approved either way.
    #
    # A guest's points (`POINTS`) come off last, whenever they were put on, so a percentage is a percentage
    # of the dishes and the points pay what is left; off the dishes they pay for only (`not_on`: nothing off
    # alcoholic drinks unless the owner said so); and while the number whose points they are is the one on
    # the check: with another number on it, or none, they are no row and take nothing, so the points are
    # that guest's again. (The hub does not let a screen change the number of a check that spends points,
    # `pos.orders.spend`; this is for a number that changed where no hub judged it.)
    discount_rows: list[dict[str, Any]] = []
    taken: list[dict[str, Decimal]] = []  # beside each row: what it took off each line
    discount_total = ZERO
    active = sorted(
        (d for d in state.discounts.values() if d.active),
        key=lambda d: (d.line_id is None, d.reason == POINTS, d.stamp is not None, d.stamp),
    )
    guest = phone_digits(state.fields.get("phone"))
    for discount in active:
        line_id = None if discount.line_id is None else state.current_line(discount.line_id)
        if line_id is not None and line_id not in net:
            continue  # its dish is off the check
        if discount.guest and discount.guest != guest:
            continue  # the points of a guest who is not on the check any more
        if line_id is None and discount.not_on:
            # off the dishes it may come off: their part of the check is what there is to take from
            part = {lid: worth for lid, worth in net.items() if tax_classes[lid] not in discount.not_on}
            amount = _discount_amount(discount, part, None, rule)
            taken.append(_spread(amount, part))
            net.update(part)
        else:
            amount = _discount_amount(discount, net, line_id, rule)
            if line_id is not None:
                if discount.reward:
                    # points traded for a dish pay for one of it, as it stands after what else came off it
                    amount = min(amount, cents(net[line_id] / max(state.lines[line_id].qty, 1), rule))
                if amount > ZERO:
                    net[line_id] -= amount
                    for row in lines:
                        if row["line_id"] == line_id:
                            row["discount"] = str(Decimal(row["discount"]) + amount)
                taken.append({line_id: amount})
            else:
                taken.append(_spread(amount, net))
        discount_total += amount
        named = rules.discounts[discount.reason].name if discount.reason in rules.discounts else discount.reason
        discount_rows.append(
            {
                "discount_id": discount.discount_id,
                "reason": discount.reason,
                "name": POINTS_NAME if discount.reason == POINTS else named,
                "kind": discount.kind,
                "value": discount.value,
                "line_id": line_id,
                "note": discount.note,
                "amount": str(amount),
                "applied_by": discount.applied_by,
                "approved_by": discount.approved_by,
                # only on one that spends points: how many of the guest's points it holds as the check stands
                **({"points": _points_held(discount, amount, state.status)} if discount.reason == POINTS else {}),
                # and on one that trades them for this dish (`pos.orders.rewards`): which reward
                **({"reward": discount.reward} if discount.reason == POINTS and discount.reward else {}),
                # the classes it takes nothing off (a guest's points and alcoholic drinks), for a screen's own
                # estimate: only on one that leaves any out
                **({"not_on": list(discount.not_on)} if discount.not_on else {}),
            }
        )
    discounted = sum(net.values(), ZERO)
    for row in lines:  # what each dish is worth after everything that came off it and its part of the check's
        row["net"] = str(net[row["line_id"]])

    # Charges on the discounted subtotal: the rules' automatic ones unless taken off, plus the ones staff put on.
    charge_rows: list[dict[str, Any]] = []
    charge_classes: list[str | None] = []  # beside each row: the class it is taxed as (None: it is not taxed)
    charge_total = ZERO
    taxable = [TaxableLine(line_id, tax_classes[line_id], amount) for line_id, amount in net.items()]
    fee = fee_charged(state.fields)
    for listed in _automatic(state, rules, order_type):
        placeholder = state.charges.get(listed.code)
        if placeholder is not None and not placeholder.active:
            continue  # taken off, with whatever approval the rule asked for
        amount = _charge_amount(listed.kind, listed.value, discounted, rule)
        charge_total += amount
        taxable.append(TaxableLine(f"charge:{listed.code}", listed.tax_class, amount))
        row = _charge_row(listed.code, listed.name, listed.kind, str(listed.value), amount, listed.gratuity, True)
        row["taxed"] = exempt is None and _taxed(taxes, listed.tax_class, order_type, on)
        row["tax_class"] = listed.tax_class
        charge_rows.append(row)
        charge_classes.append(listed.tax_class)
    for charge in state.charges.values():
        if not charge.active or charge.charge_id in rules.charges:
            continue
        amount = _charge_amount(charge.kind, read(charge.value or "0"), discounted, rule)
        charge_total += amount
        charge_class = None if charge.tax_class == UNTAXED else charge.tax_class
        if charge_class is not None:
            taxable.append(TaxableLine(f"charge:{charge.charge_id}", charge_class, amount))
        row = _charge_row(charge.charge_id, charge.name, charge.kind, charge.value, amount, charge.gratuity, False)
        row["taxed"] = exempt is None and charge_class is not None and _taxed(taxes, charge_class, order_type, on)
        row["tax_class"] = charge_class
        row["applied_by"] = charge.applied_by
        charge_rows.append(row)
        charge_classes.append(charge_class)
    # What a delivery costs, as it was picked when the order was taken (pos.orders.delivery_fee): a charge of
    # its own, last, taxed only when the location says its fee is. `delivery` says which band it was.
    if fee is not None:
        amount = cents(Decimal(fee["amount"]), rule)
        fee_class = FEE_TAX_CLASS if fee["taxed"] and _taxed(taxes, FEE_TAX_CLASS, order_type, on) else None
        charge_total += amount
        if fee_class is not None:
            taxable.append(TaxableLine(f"charge:{FEE_ID}", fee_class, amount))
        row = _charge_row(FEE_ID, FEE_NAME, "amount", fee["amount"], amount, False, False)
        row["taxed"] = exempt is None and fee_class is not None
        row["tax_class"] = fee_class
        row["delivery"] = {"by": fee["by"], "up_to": fee["up_to"]}
        charge_rows.append(row)
        charge_classes.append(fee_class)

    # While the check is open: which charges go on it by themselves, from how many guests on, and where each
    # stands. A terminal works its own estimate from these as from the tax table.
    own = _charge_table(state, rules, order_type, lambda kind: exempt is None and _taxed(taxes, kind, order_type, on))

    # An empty check still names its tax lines (at 0.00), so a terminal knows the rates for its own estimate.
    tax_lines = taxes.compute(taxable or [TaxableLine("", "default", ZERO)], order_type, on, rule)
    if exempt is not None:
        # The lines stay, at nothing, so a terminal still knows the rates; what the tax would have been is
        # kept beside who the check is for, for the reports.
        exempt["tax"] = str(cents(sum((t.amount for t in tax_lines), ZERO), rule))
        tax_lines = [replace(t, base=cents(ZERO), amount=cents(ZERO)) for t in tax_lines]
    tax = sum((t.amount for t in tax_lines), ZERO)
    total = cents(discounted + charge_total + tax, rule)
    paid = sum((read(p.amount or "0") for p in state.payments.values()), ZERO)
    split = split_of(state.fields)
    checks = split_checks(
        state,
        split,
        lines=lines,
        taken=list(zip(discount_rows, taken, strict=True)),
        charges=list(zip(charge_rows, charge_classes, strict=True)),
        tax_classes=tax_classes,
        tax_lines=tax_lines,
        taxes=taxes,
        order_type=order_type,
        on=on,
        total=total,
    )
    return {
        "order_id": state.order_id,
        "status": state.status,
        "order_type": order_type,
        "lines": lines,
        "subtotal": str(cents(subtotal, rule)),
        "discounts": discount_rows,
        "discount_total": str(cents(discount_total, rule)),
        "charges": charge_rows,
        "charge_total": str(cents(charge_total, rule)),
        **({"charge_table": own} if own is not None else {}),
        "tax_lines": [t.as_json() for t in tax_lines],
        "tax": str(cents(tax, rule)),
        # only on a check a manager marked exempt: organisation, certificate, approved_by, by, at_ms, and
        # `tax`, what was not charged
        **({"tax_exempt": exempt} if exempt is not None else {}),
        # customers see one tax line; the split by jurisdiction is for the back office
        "tax_rate_pct": str(sum((t.rate_pct for t in tax_lines), ZERO)),
        # which rates tax which class of dish on this check, and how the cents are rounded: what a screen
        # works its own estimate from while no hub answers (each line and each charge says its `tax_class`)
        "tax_table": taxes.table(order_type, on),
        # and the rule a part of a cent is rounded by on this check, since it was opened (`pos.money.ROUNDINGS`)
        "cent_rule": rule,
        "total": str(total),
        # Counter mode pays before the kitchen sees the order; `due` is what is still owed at pickup.
        "payments": [
            {"payment_id": pid, **p.as_json()}
            for pid, p in sorted(state.payments.items(), key=lambda kv: kv[1].stamp or "")
        ],
        "paid": str(cents(paid, rule)),
        "due": str(cents(max(total - paid, ZERO), rule)),
        "unpriced": unpriced,
        # A table that pays on several checks: how it is split, and what each check comes to. They add up
        # to the totals above. `checks` is empty while the table is one check, whatever `split` asks for
        # (by seat with every dish on one seat is still one check).
        "split": split.as_json() if checks else None,
        "checks": checks,
    }


def shown_modifiers(rows: Any) -> list[dict[str, Any]]:
    """The choices a check lists under a dish: those that are not the dish's defaults, and a default whose
    own choices (one level deeper) differ, so a changed sauce reads under the roll it is on, not on its own."""
    rows = [dict(m) for m in rows]
    shown: list[dict[str, Any]] = []
    for i, m in enumerate(rows):
        if not m.get("defaulted"):
            shown.append(m)
            continue
        depth = int(m.get("depth") or 0)
        for later in rows[i + 1 :]:
            if int(later.get("depth") or 0) <= depth:
                break
            if not later.get("defaulted"):
                shown.append(m)
                break
    return shown


def _discount_amount(discount: Discount, net: dict[str, Decimal], line_id: str | None, rule: str) -> Decimal:
    """What this discount takes off, given what is left on its line (`line_id`, the one standing for the
    line it was put on) or on the whole check, to the cent by the check's `rule`."""
    if line_id is not None:
        base = net.get(line_id, ZERO)
    else:
        base = sum(net.values(), ZERO)
    if base <= ZERO:
        return ZERO
    if discount.kind == "comp":
        return base
    value = read(discount.value)  # a value nobody can read takes nothing off
    amount = cents(base * value / 100, rule) if discount.kind == "percent" else cents(value, rule)
    return min(max(amount, ZERO), base)


def _points_held(discount: Discount, amount: Decimal, status: str) -> int:
    """How many of the guest's points a discount that spends points holds, taking `amount` off.

    While the check is open: every point it was given, whatever it takes off now. A dish that leaves the
    check frees no point, or the points could be spent on another check and then again here, when the dish
    is rung in again. To free them somebody takes the discount off.

    Once the check is closed (or voided): the fewest that pay what it took off at the worth it was given
    at, and never more than it was given. The rest are the guest's again, so no point pays for nothing.

    Points traded for a dish (`reward`, `pos.orders.rewards`) are a price in points and no money's worth:
    the dish costs them all while the trade takes anything off it, open or closed, and none once it takes
    nothing (the dish was comped some other way). A dish that left the check has no row at all."""
    if discount.reward:
        return discount.points if amount > ZERO else 0
    if status == "open":
        return discount.points
    try:
        worth = Decimal(discount.worth or "0")
    except ArithmeticError:
        return 0
    return min(discount.points, points_for(amount, worth))


def _spread(amount: Decimal, net: dict[str, Decimal]) -> dict[str, Decimal]:
    """Takes a check discount off every line in proportion to what it is worth, so each line's tax base is
    right; the odd cent lands on the largest line. Returns what came off each line.

    This shares out an amount that is already to the cent, and rounds none: each line's part is the nearest
    cent whatever rule the check rounds by, so the parts stay as near to in proportion as cents allow. (By
    a rule that only ever goes up or down, every part would lean the same way and the largest line would be
    left to make up a cent for each of the others.)"""
    base = sum(net.values(), ZERO)
    if amount <= ZERO or base <= ZERO:
        return {}
    shares = {line_id: cents(amount * worth / base) for line_id, worth in net.items()}
    off_by = amount - sum(shares.values(), ZERO)
    if off_by:
        largest = max(net, key=lambda line_id: (net[line_id], line_id))
        shares[largest] += off_by
    for line_id, share in shares.items():
        net[line_id] -= share
    return shares


def _charge_amount(kind: str, value: Decimal, discounted: Decimal, rule: str) -> Decimal:
    return cents(discounted * value / 100, rule) if kind == "percent" else cents(value, rule)


def _taxed(taxes: TaxProfile, tax_class: str, order_type: str, on: date | None) -> bool:
    """Whether this class is taxed here at all, so a terminal's own estimate taxes the charge or not."""
    return bool(taxes.compute([TaxableLine("probe", tax_class, Decimal(100))], order_type, on))


def _charge_row(
    charge_id: str, name: str, kind: str, value: str, amount: Decimal, gratuity: bool, automatic: bool
) -> dict[str, Any]:
    return {
        "charge_id": charge_id,
        "name": name,
        "kind": kind,
        "value": value,
        "amount": str(amount),
        "gratuity": gratuity,
        "automatic": automatic,
    }


def _automatic(state: OrderState, rules: PricingRules, order_type: str) -> list[ChargeRule]:
    """The charges that go on this check by themselves: the ones it was closed with, when the hub wrote them
    down then (`closing_charges`), and otherwise the ones of the location's list whose conditions hold now."""
    if state.settled is not None:
        kept = []
        for row in state.settled:
            try:
                kept.append(ChargeRule.from_json({**row, "automatic": True}))
            except (ValueError, KeyError, TypeError):
                continue  # a row nobody can read charges nothing
        return kept
    return _listed(state, rules, order_type, counted(state))


def _taken_off(state: OrderState) -> set[str]:
    """The charges taken off this check, an automatic one by its rule's code."""
    return {charge.charge_id for charge in state.charges.values() if not charge.active}


def _by_hand(state: OrderState) -> set[str]:
    """The charges of the location's list that somebody put on this check, by their rule's code: the hub adds
    none of them by itself as well."""
    return {charge.code for charge in state.charges.values() if charge.active and charge.charge_id != charge.code}


def charges_on(state: OrderState, rules: PricingRules) -> set[str]:
    """The charges of the location's list that are on this check now, by their rule's code, whoever put them
    on."""
    order_type = str(state.fields.get("order_type") or "dine_in")
    return _by_hand(state) | ({rule.code for rule in _automatic(state, rules, order_type)} - _taken_off(state))


def _charge_table(
    state: OrderState, rules: PricingRules, order_type: str, taxed: Callable[[str], bool]
) -> list[dict[str, Any]] | None:
    """The automatic charges of the location's list for a check of this kind, and where each stands on this
    open one: `on`; `off`, taken off, or put on by hand, so the hub adds none; `waits`, for as many guests as
    the check says it has, and nobody counted them (`pos.orders.party`); or `few`, for a larger party. The
    list's fixed fee for deliveries is not among them: which fee an order has goes by how it was picked
    (`_listed`). None on a check that is not open: what it is charged does not change any more."""
    if state.status != "open" or state.settled is not None:
        return None
    party, said = counted(state), whole_number(state.fields, "guests")
    off = _taken_off(state) | _by_hand(state)

    def stands(rule: ChargeRule) -> str:
        if rule.code in off:
            return "off"
        if rule.applies(order_type, party):
            return "on"
        return "waits" if rule.applies(order_type, said) else "few"

    return [
        {
            "charge_id": rule.code,
            "name": rule.name,
            "kind": rule.kind,
            "value": str(rule.value),
            "gratuity": rule.gratuity,
            "taxed": taxed(rule.tax_class),
            "tax_class": rule.tax_class,
            "min_party": rule.min_party,
            "stands": stands(rule),
        }
        for rule in rules.charges.values()
        if rule.automatic
        and (not rule.order_types or order_type in rule.order_types)
        and set(rule.order_types) != {"delivery"}
    ]


def _listed(state: OrderState, rules: PricingRules, order_type: str, party: int | None) -> list[ChargeRule]:
    """The automatic charges of the location's list whose conditions hold on this check now, with `party`
    guests at it.

    The list's own fixed fee for deliveries (a charge for deliveries alone) is from before the fee went by
    how far it is: an order that carries the fee picked for it is charged that one, once, so the fixed one
    is not among these. It is left out here, where the check is read and where its close is written down
    (`closing_charges`), so a closed check never gets it back. Nor is one that somebody put on by hand: a
    gratuity a small party agreed to does not come a second time when two more sit down."""
    picked, by_hand = fee_charged(state.fields) is not None, _by_hand(state)
    return [
        rule
        for rule in rules.charges.values()
        if rule.applies(order_type, party)
        and rule.code not in by_hand
        and not (picked and rule.order_types and set(rule.order_types) <= {"delivery"})
    ]


def closing_charges(state: OrderState, rules: PricingRules | None) -> list[dict[str, Any]]:
    """The automatic charges a check closes with, as the hub writes them into its `close`: each with what it
    is called and what it charges on this day. A closed check is charged these and no others, so a gratuity
    the owner changes next month changes no check that was closed with the old one."""
    rules = rules if rules is not None else PricingRules()
    order_type = str(state.fields.get("order_type") or "dine_in")
    return [{"code": rule.code, **charge_snapshot(rule)} for rule in _listed(state, rules, order_type, counted(state))]


def charge_snapshot(rule: ChargeRule) -> dict[str, Any]:
    """What the hub writes into a `charge` operation so the check keeps the charge as it was when added."""
    return {
        "name": rule.name,
        "kind": rule.kind,
        "value": str(rule.value),
        "tax_class": rule.tax_class,
        "gratuity": rule.gratuity,
    }


__all__ = [
    "POINTS",
    "POINTS_NAME",
    "UNTAXED",
    "charge_snapshot",
    "charges_on",
    "check_for",
    "closing_charges",
    "day_of",
]
