"""A check that owes nothing takes no second payment (docs/voids.md, "A check that is paid already").

Amy takes the money for table A4 and closes it. Ben's screen shows A4 as it was for a moment more, or his
handheld was slow to hear of it, and he writes down the same money. Until 2026-12-28 the hub took both: the
check read as paid twice, the day's money counted twice what was in the drawer, and both screens said it was
done (the shift test of 2026-12-25). A table's payment is written down as it closes since the day before, so
that was any table two people close.

So a payment is judged by what the hub holds as it arrives, in the step that stores it (`closing` in
`pos.orders.closed`: two screens in the same instant are judged one after the other). One for a check with
nothing left to pay is refused, with who took the money, and the screen says so until somebody dismisses it.
The rest of its batch is kept: a close that came with it finds the check closed.

**What is still taken**, because the money was handed over and nobody's count may lose it:

- a payment taken while no hub answered (`offline`): the guest may have paid two people. The check then
  reads as paid over, and the day's report names it;
- a payment for more than is left, where something is: a dish went to another table as the money was taken.
  The check reads as paid over as well;
- one for a check the hub cannot reckon: an order it knows nothing of, or a dish on it that has no price yet.

A payment the check holds already, sent again, is that payment (`pos.sync.oplog.apply`).

**One of the checks a table is split into** (docs/split.md, "Paying") is paid once as well, while the table
still owes for the others. A payment that names a check the money for it was taken for already is refused in
the same way. It goes by the money that names the check: what somebody wrote down for the table as a whole
stands on its first checks, and moves on to the next as those are paid themselves.
"""

from __future__ import annotations

from decimal import Decimal
from typing import TYPE_CHECKING, Any

from ..sync.oplog import Op, OpStore, OrderState, Payment, apply
from .bags import bags_check
from .check import check_for

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .adjustments import PricingRules

HOW = {"cash": "in cash", "card": "by card", "elsewhere": "paid elsewhere"}
"""How a payment was made, after its amount."""


def paid_ops(
    taxes: TaxProfile, pricing: PricingRules, store: OpStore | PgOpStore, ops: list[Op]
) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` without the payments for a check that owes nothing any more, and what the screen is told of
    each (see the head of this file). `ops` are what the other rules left of the batch, in the order of their
    stamps; the operations before a payment in the same batch count, so an order is rung in, paid and sent
    in one. Nothing is read for a batch that holds no payment."""
    paid_on = {op.order_id for op in ops if op.kind == "pay"}
    if not paid_on:
        return ops, []
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    states = {order_id: store.state(order_id) for order_id in paid_on}
    for op in ops:
        state = states.get(op.order_id)
        if state is not None:
            if op.kind == "pay" and op.data.get("offline") is not True:
                problem = _nothing_to_pay(state, op, taxes, pricing)
                if problem is not None:
                    refused.append({"op_id": op.op_id, "error": "invalid_payment", "problems": [problem]})
                    continue
            try:
                apply(state, op)
            except (KeyError, TypeError, ValueError):
                pass  # an operation the replay cannot read changes nothing here; the store refuses or keeps it
        kept.append(op)
    return kept, refused


def _nothing_to_pay(state: OrderState, op: Op, taxes: TaxProfile, pricing: PricingRules) -> dict[str, str] | None:
    """Why this payment is not written down: None where the check owes something, or where that cannot be
    told."""
    if state.first is None or op.data.get("payment_id") in state.payments:
        return None
    check = check_for(state, taxes, pricing)
    if check["unpriced"]:
        return None
    if Decimal(check["due"]) > 0:
        return _paid_for_one(state, op, check)
    return _covered("This check", "this check", list(state.payments.values()))


def _paid_for_one(state: OrderState, op: Op, check: dict[str, Any]) -> dict[str, str] | None:
    """The same of the one check the payment names, of a table that is split into several and still owes for
    others."""
    part = next((part for part in check["checks"] if part["check"] == op.data.get("check")), None)
    if part is None:
        return None  # it names none, or one that is not there any more: it is the table's
    number = part["check"]
    own = [payment for payment in state.payments.values() if payment.check == number]
    if sum((Decimal(payment.amount or "0") for payment in own), Decimal(0)) < Decimal(part["total"]):
        return None
    even = (check["split"] or {}).get("by") == "even"
    word = "part" if even else "bag" if bags_check(check, state.fields, number) else "check"
    return _covered(f"{word.capitalize()} {number}", f"{word} {number}", own)


def _covered(called: str, inside: str, payments: list[Payment]) -> dict[str, str]:
    """What a screen is told of a payment for a check that owes nothing: `called` as its words begin, and
    `inside` a sentence."""
    if not payments:
        return {"code": "nothing_owed", "message": f"Nothing is owed on {inside}."}
    last = max(payments, key=lambda payment: str(payment.stamp or ""))
    return {"code": "paid_already", "message": f"{called} is paid already: {_words(last)}."}


def _words(payment: Payment) -> str:
    """The payment that covered the check, as the screen says it: "$6.96 in cash, taken by Amy"."""
    said = f"${payment.amount} {HOW.get(payment.method, payment.method)}"
    return f"{said}, taken by {payment.by}" if payment.by else said


__all__ = ["paid_ops"]
