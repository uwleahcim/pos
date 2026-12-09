"""Spending points: a guest's points take money off their check (docs/points.md, "Spending points").

A guest earns points on the checks they pay (`pos.orders.points`). Where the owner set what points are worth
(Location › Points; nobody spends until then), they can be spent: so many points take so many dollars off a
check, as a discount. It is a discount in every sense: a row of its own on the check and the bill ("Points"),
in the check's history with who put it on and who approved it, in the day's report, the sales and the
adjustments report by that name, and off the taxed amount like any discount. No sale is hidden by it.

Whose points: the guest whose number is on the check. A to-go order carries its customer's number; at a
table or on a bar tab somebody types it (Guest). The points of a party the host seated are spent the same
way: their number is typed on the check, so nobody's points are spent on the word of a name alone. The
discount counts while that number is the one on the check: with another number on it, or none, it takes
nothing and the points are the guest's again (`pos.orders.check`).

What it is, on the wire: a `discount` operation with the reason `points`. A screen says how many points
(`points`) and nothing else; the hub judges it and fills in the rest (`spend_ops`, before the operation is
stored), so nothing a screen says about the money is kept:

- spending is on, the check is open and carries a number, and no other discount on it spends points as
  money (a dish had for points is another matter, below);
- a manager's PIN where the owner asks for one (`approval`, the token of `POST /approvals` for a discount
  on this order, swapped for `approved_by`): whoever holds the power to approve a discount;
- the guest has that many points now (`balance`, read off their checks: `pos.orders.points.tally`);
- `value` is what those points take off, in dollars, and `points` how many that costs: both trimmed to what
  on the check points can pay for as it stands (after every other discount, and nothing of the alcoholic
  drinks unless the owner said they count: `not_on`), so no point is spent on nothing;
- `worth` (what 100 points were worth then) and `guest` (the digits of the number) are kept with it, so
  the check reads the same whatever the owner sets later.

It is taken off like any discount (`remove_discount`), and the points are the guest's again. So they are
when the check is voided.

Held while the check is open, settled when it is closed. An open check holds every point the discount was
given, whatever it takes off now: were the points of a dish that left the check free at once, they could
be spent on another check and then again on this one, when the dish is rung in again. When the check is
closed the discount spends the fewest points that pay what it took off, and the rest are the guest's
again (`pos.orders.check`). For the same reason the number stays on a check that spends its points: a
`set_field` that would change it or take it off is refused (`HELD`) until the points are taken off.

It neither stacks nor is stacked on: any other discount may be on the check with it, and points always
come off last (`pos.orders.check`), so a percentage is a percentage of the dishes.

A dish for points (`pos.orders.rewards`) is the other way to spend them: the owner lists dishes and what
each costs in points, and a guest trades that many for one of the dish. It is the same kind of operation
(the reason `points`, and `reward` and `line_id` where this one says `points`), judged here in the same
step by the rules of that file, and a discount on its dish. Both may stand on one check: the dish first,
like every discount on a dish, and the money of the points off what is left. A check holds the points of
both, so the number stays on it for either.

Like every discount it needs a hub: a screen with none in reach does not offer it.
"""

from __future__ import annotations

import copy
from collections.abc import Callable, Sequence
from contextlib import AbstractContextManager, nullcontext
from dataclasses import replace
from decimal import Decimal
from typing import Any

from ..customers import SHORTEST
from ..identity.powers import May, standard
from ..identity.tokens import Tokens
from ..sync.oplog import Discount, Op, OrderState, apply, phone_digits
from ..tax import TaxProfile
from .adjustments import PricingRules
from .check import POINTS, check_for
from .points import Points, Spend, rate_text
from .rewards import is_trade, trade
from .sales import ALCOHOL_CLASS

ZERO = Decimal(0)
_TRIAL = "\x00points"
"""The id of the discount `fits` tries on a check: no screen can send it."""

OFF = "off"
CLOSED = "closed"
NO_GUEST = "no_guest"
NO_POINTS = "no_points"
NOTHING = "nothing"
SPENT = "spent"
"""Why no points can be spent on a check now, for the screen to say: the owner set no worth; the check is
closed; no number is on it; the guest has no points; nothing on it can be paid with points; or points are
spent on it already."""

HELD = "spends_points"
"""Why a number is not changed or taken off a check: the check spends that guest's points."""

WORDS = {
    OFF: "Points cannot be spent yet. Set what they are worth under Location › Points.",
    CLOSED: "This check is closed. Reopen it to spend points.",
    NO_GUEST: "Type the guest's phone number on the check first, with Guest.",
    NO_POINTS: "This guest has no points.",
    NOTHING: "Nothing on this check can be paid with points.",
    SPENT: "This check already spends points. Take them off to spend another amount.",
    HELD: (
        "This check spends this guest's points. Take the points off first (tap the Points row on the "
        "check), then change the number."
    ),
}


def is_spend(op: Op) -> bool:
    """Whether this operation puts a guest's points on a check."""
    return op.kind == "discount" and op.data.get("reason") == POINTS


def changes_number(op: Op) -> bool:
    """Whether this operation says what number is on a check (it may say the one that is on it already)."""
    return op.kind == "set_field" and "phone" in op.data


def held(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations spend points, and nothing otherwise: it is held from reading a
    guest's points until the discount that spends them is stored, so two screens cannot both spend the
    same points."""
    return lock if any(is_spend(op) for op in ops) else nullcontext()


def not_on(spend: Spend) -> tuple[str, ...]:
    """The tax classes points take nothing off under these rules."""
    return () if spend.alcohol else (ALCOHOL_CLASS,)


def spent_here(state: OrderState, taxes: TaxProfile, rules: PricingRules | None) -> dict[str, Any] | None:
    """The discount that spends points as money on this check as it stands (its row of the check), or
    None. A dish had for points is none: any number of those may stand beside it."""
    rows: list[dict[str, Any]] = check_for(state, taxes, rules)["discounts"]
    for row in rows:
        if row["reason"] == POINTS and not row.get("reward"):
            return row
    return None


def fits(
    state: OrderState, taxes: TaxProfile, rules: PricingRules | None, spend: Spend, digits: str, points: int
) -> tuple[int, Decimal]:
    """What spending `points` of the guest at `digits` would take off this check as it stands, and how many
    points that costs: both trimmed to what on the check points can pay for (after every other discount,
    and nothing of what they take nothing off). The check is not changed: the discount is tried on a copy."""
    if points <= 0 or not spend.on:
        return 0, ZERO
    trial = copy.copy(state)
    trial.discounts = {
        **state.discounts,
        _TRIAL: Discount(
            discount_id=_TRIAL,
            reason=POINTS,
            kind="amount",
            value=str(spend.amount_of(points)),
            points=points,
            worth=rate_text(spend.worth),
            guest=digits,
            not_on=not_on(spend),
        ),
    }
    for row in check_for(trial, taxes, rules)["discounts"]:
        if row["discount_id"] == _TRIAL:
            amount = Decimal(row["amount"])
            return min(points, spend.points_for(amount)), amount  # the fewest that pay it
    return 0, ZERO


def can_spend(
    state: OrderState | None,
    taxes: TaxProfile,
    rules: PricingRules | None,
    spend: Spend,
    balance: Callable[[str], int | None],
) -> dict[str, Any]:
    """What a screen is told before it offers to spend points on a check (`GET /orders/{id}/points`):
    whether spending is `on`, what 100 points are `worth`, whether drinks count (`alcohol`) and a PIN is
    asked for (`pin`); whether the check carries a number (`guest`) and how many `points` that guest has;
    the `most` that can be spent on it now (`points`, and the `amount` they take off); what is `spent` on
    it already (`discount_id`, `points`, `amount`); and `why` nothing can be spent, where nothing can (a
    word of this file, empty where something can)."""
    out: dict[str, Any] = {
        **spend.about(),
        "guest": False,
        "points": None,
        "most": {"points": 0, "amount": "0.00"},
        "spent": None,
        "why": OFF,
    }
    if state is None:
        return out
    digits = phone_digits(state.fields.get("phone"))
    out["guest"] = len(digits) >= SHORTEST
    here = spent_here(state, taxes, rules)
    if here is not None:
        out["spent"] = {"discount_id": here["discount_id"], "points": here["points"], "amount": here["amount"]}
    if not spend.on:
        return out
    if not out["guest"]:
        return {**out, "why": NO_GUEST}
    have = balance(digits) or 0
    out["points"] = have
    if here is not None:
        return {**out, "why": SPENT}
    if state.status != "open":
        return {**out, "why": CLOSED}
    if have <= 0:
        return {**out, "why": NO_POINTS}
    points, amount = fits(state, taxes, rules, spend, digits, have)
    if points <= 0:
        return {**out, "why": NOTHING}
    return {**out, "most": {"points": points, "amount": str(amount)}, "why": ""}


def spend_ops(
    points: Callable[[], Points],
    balance: Callable[[str], int | None],
    taxes: TaxProfile,
    rules: PricingRules | None,
    tokens: Tokens,
    store: Any,
    ops: list[Op],
    may: May = standard,
) -> tuple[list[Op], list[dict[str, Any]]]:
    """Judge every new discount that spends points before it is stored, and fill in what it takes off (see
    the head of this file). `points` reads the rules, `balance` a number's points as they stand now. One
    the rules refuse is left out and reported with its problem, like a refused discount; the rest of the
    batch goes through. The operations earlier in the same batch count (a number typed and its points
    spent in one go), and so do the points they spent: two in one batch cannot both pass on the same
    points. One that trades points for a dish is judged by `pos.orders.rewards.trade`.

    A `set_field` that would change the number of a check that spends that number's points, or take it
    off, is refused too (`HELD`): the points are taken off first."""
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    states: dict[str, OrderState] = {}
    earlier: dict[str, list[Op]] = {}
    held_rules: Points | None = None
    taken: dict[str, int] = {}  # a number -> the points this batch spent of it so far

    def refuse(op: Op, code: str, message: str) -> None:
        problems = [{"code": code, "message": message}]
        refused.append({"op_id": op.op_id, "error": "invalid_adjustment", "problems": problems})

    def state_of(order_id: str) -> OrderState:
        """The check as it stands with the operations before this one in the batch."""
        if order_id not in states:
            state = states[order_id] = store.state(order_id)
            for before in earlier.pop(order_id, ()):
                apply(state, before)
        return states[order_id]

    for op in ops:
        if not is_spend(op):
            if changes_number(op):
                state = state_of(op.order_id)
                digits = phone_digits(state.fields.get("phone"))
                spends = any(d.active and d.reason == POINTS and d.guest == digits for d in state.discounts.values())
                if digits and spends and phone_digits(op.data.get("phone")) != digits:
                    refuse(op, HELD, WORDS[HELD])
                    continue
            out.append(op)
            if op.order_id in states:
                apply(states[op.order_id], op)
            else:
                earlier.setdefault(op.order_id, []).append(op)
            continue
        if held_rules is None:
            held_rules = points()
        if is_trade(op):
            state = state_of(op.order_id)
            digits = phone_digits(state.fields.get("phone"))
            have = (balance(digits) or 0) - taken.get(digits, 0) if len(digits) >= SHORTEST else 0
            traded, problem = trade(op, state, held_rules, have, taxes, rules, tokens, may)
            if traded is None:
                refuse(op, *(problem or ("bad_request", "That dish cannot be had for points.")))
                continue
            judged = replace(op, data=traded)
            apply(state, judged)
            out.append(judged)
            taken[digits] = taken.get(digits, 0) + traded["points"]
            continue
        ident = op.data.get("discount_id")
        if not isinstance(ident, str) or not ident:
            refuse(op, "bad_request", "a discount needs its id")
            continue
        spend = held_rules.spend
        if not spend.on:
            refuse(op, OFF, WORDS[OFF])
            continue
        state = state_of(op.order_id)
        if state.status != "open":
            refuse(op, CLOSED, WORDS[CLOSED])
            continue
        digits = phone_digits(state.fields.get("phone"))
        if len(digits) < SHORTEST:
            refuse(op, NO_GUEST, WORDS[NO_GUEST])
            continue
        if any(
            d.active and d.reason == POINTS and not d.reward and d.guest == digits for d in state.discounts.values()
        ):
            refuse(op, SPENT, WORDS[SPENT])
            continue
        wanted = op.data.get("points")
        if isinstance(wanted, bool) or not isinstance(wanted, int) or wanted <= 0:
            refuse(op, "bad_value", "Say how many points to spend.")
            continue
        grant = tokens.verify(op.data["approval"]) if isinstance(op.data.get("approval"), str) else None
        approved = grant is not None and grant.scope == f"adjust:{op.order_id}" and may(grant.role, "adjust")
        if spend.pin and not approved:
            refuse(op, "needs_approval", "Spending points needs a manager's PIN.")
            continue
        have = (balance(digits) or 0) - taken.get(digits, 0)
        if have <= 0:
            refuse(op, NO_POINTS, WORDS[NO_POINTS])
            continue
        if wanted > have:
            refuse(op, "not_enough", f"This guest has {have:,} {'point' if have == 1 else 'points'}, not {wanted:,}.")
            continue
        spent, amount = fits(state, rules=rules, taxes=taxes, spend=spend, digits=digits, points=wanted)
        if spent <= 0 or amount <= ZERO:
            dry = "" if spend.alcohol else " Points take nothing off alcoholic drinks."
            refuse(op, NOTHING, WORDS[NOTHING] + dry)
            continue
        data: dict[str, Any] = {
            "discount_id": ident,
            "reason": POINTS,
            "kind": "amount",
            "value": str(amount),
            "points": spent,
            "worth": rate_text(spend.worth),
            "guest": digits,
            # who put it on, and whether a hub answered then, are the screen's to say; the rest is the hub's
            **{key: op.data[key] for key in ("applied_by", "by", "by_id") if isinstance(op.data.get(key), str)},
        }
        if not_on(spend):
            data["not_on"] = list(not_on(spend))
        if grant is not None and approved:
            data["approved_by"] = {"staff_id": grant.staff_id, "name": grant.name}
        judged = replace(op, data=data)
        apply(state, judged)
        out.append(judged)
        taken[digits] = taken.get(digits, 0) + spent
    return out, refused


__all__ = [
    "CLOSED",
    "HELD",
    "NOTHING",
    "NO_GUEST",
    "NO_POINTS",
    "OFF",
    "SPENT",
    "WORDS",
    "can_spend",
    "changes_number",
    "fits",
    "held",
    "is_spend",
    "not_on",
    "spend_ops",
    "spent_here",
]
