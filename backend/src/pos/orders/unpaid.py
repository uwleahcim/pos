"""A check with money owed closes only with a manager's PIN and a reason (docs/voids.md, "Closing a check
with money owed").

Close was one tap for anybody, whatever was owed: the check left the floor map and nobody was told. The
shift test of 2026-12-25 showed the everyday way there: Ben's dessert for A4 reaches the hub, and Amy taps
Close a moment later without having seen it. The owner chose what the hub does (2026-12-27): it asks for a
manager's PIN.

So a screen that closes a check says one of two things with it:

- `nothing_due`: what it showed when Close was tapped, a payment in the same batch counted. The hub, which
  knows of every dish, takes the close if that is so; if money is owed it is refused with how much, and the
  check stays open. The log does not keep the word.
- that nobody paid, as the void of a sent dish is said (`pos.orders.voids`): the `reason`, one of the
  location's own list for this (`unpaid_reasons` in the setting `voids`), and the token a PIN gave
  (`approval`, `POST /approvals` with purpose `void` for that check). The hub writes who approved it, the
  reason's name as it reads now, and what was owed (`owed`). One that lacks either is refused the same way.

The rest of a batch is kept: a payment that did not cover the check is still a payment.

A location that lets servers void a sent dish on their own word ("A manager approves each void", off) is
asked for a manager here all the same: the owner's word was about this by itself. Whoever holds the power
to approve a void (`pos/identity/powers.py`) counts as one here.

**What is asked nothing**, and closes as it always did:

- a check that owes nothing, and one that is closed or voided already;
- a to-go order that has left (`stage` is `picked_up`): it was handed over to be paid later, or paid
  somewhere else, and the app asked about the money then (docs/counter-mode.md);
- a check whose dishes all went to another check (`merged_into`): what is owed is owed there;
- a close that says neither: it comes from an app of before 2026-12-27, which has no way to say that a table
  paid and nowhere to pick a reason. Refused, no table could be closed at that screen until its app is
  rebuilt. The day's report lists such a check as closed and not paid in full, as it always did.

**It goes by what the hub holds.** What is owed is worked out here, with the closing charges of that day, and
the batch is stored as one step with it (`closing` in `pos.orders.closed`). A screen that had not seen the
last dish cannot close the check over it, and a dish that comes a moment after the close opens it again.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Mapping
from dataclasses import replace
from decimal import Decimal
from typing import TYPE_CHECKING, Any

from ..identity.powers import May, standard
from ..identity.tokens import Tokens
from ..sync.oplog import Op, OpStore, OrderState, apply
from .check import check_for
from .voids import grant_of

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from .adjustments import PricingRules

HUB_ONLY = ("nothing_due", "approval", "approved_by", "reason", "reason_name", "owed")
"""What a screen's `close` never brings into the log by itself: its word, the token, and what stands there only where
money was owed (the `reason` too: on a check that owed nothing it would say something that was not so)."""

ASKED = ("nothing_due", "reason", "approval")
"""What says that the screen knows of all this: a close with any of them is held to it."""

MONEY = re.compile(r"\d+\.\d\d")
"""An amount as the hub writes it into `owed`."""


def unpaid_ops(
    rules: Callable[[], Mapping[str, Any]],
    tokens: Tokens,
    taxes: TaxProfile,
    pricing: PricingRules,
    store: OpStore | PgOpStore,
    ops: list[Op],
    may: May = standard,
) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` without the closes that leave money owed and have no manager and no reason behind them, and
    what the screen is told of each (see the head of this file). `ops` are what the other rules left of the
    batch, in the order of their stamps, each `close` with its closing charges written in. The operations
    before the close in the same batch count: a payment pays. `rules` reads the setting `voids`, and is
    asked only where money is owed. Nothing is read for a batch that closes no check."""
    if not any(op.kind == "close" for op in ops):
        return ops, []
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    states: dict[str, OrderState] = {}
    for op in ops:
        state = states.get(op.order_id)
        if state is None:
            state = states[op.order_id] = store.state(op.order_id)
        if op.kind == "close":
            said = op
            op = replace(op, data={key: value for key, value in op.data.items() if key not in HUB_ONLY})
            owed = _owed(state, op, taxes, pricing) if any(key in said.data for key in ASKED) else None
            if owed is not None:
                problem, word = _word(rules, tokens, said, owed, may)
                if problem is not None:
                    refused.append({"op_id": op.op_id, "error": "invalid_close", "problems": [problem]})
                    continue
                op = replace(op, data={**op.data, **word})
        try:
            apply(state, op)
        except (KeyError, TypeError, ValueError):
            pass  # an operation the replay cannot read changes nothing here; the store refuses or keeps it
        kept.append(op)
    return kept, refused


def closed_with(data: Mapping[str, Any] | None) -> dict[str, str] | None:
    """What a `close` as the log holds it says of money owed: how much, why, who closed the check and which
    manager approved it. None for a close nobody was asked about (a to-go order handed over to be paid later,
    a check closed before the hub asked), and where the log holds no amount that can be read."""
    if data is None or not isinstance(owed := data.get("owed"), str) or not MONEY.fullmatch(owed):
        return None
    approved = data.get("approved_by")
    by = {"by": data.get("by"), "approved_by": approved.get("name") if isinstance(approved, Mapping) else None}
    said = {"reason": data.get("reason_name"), **by}
    return {"owed": owed, **{key: value if isinstance(value, str) else "" for key, value in said.items()}}


def _owed(state: OrderState, op: Op, taxes: TaxProfile, pricing: PricingRules) -> str | None:
    """What this `close` would leave unpaid on the check, in dollars and cents; None where it leaves nothing,
    and where it is not for this rule to ask."""
    if state.status != "open":
        return None
    fields = state.fields
    if str(fields.get("order_type") or "dine_in") != "dine_in" and fields.get("stage") == "picked_up":
        return None
    if fields.get("merged_into") and not any(line.active for line in state.lines.values()):
        return None
    due = str(check_for(state, taxes, pricing)["due"])
    return due if Decimal(due) > 0 else None


def _word(
    rules: Callable[[], Mapping[str, Any]], tokens: Tokens, op: Op, owed: str, may: May
) -> tuple[dict[str, str] | None, dict[str, Any]]:
    """What stops this close, or else what the hub writes into it."""
    said = f"${Decimal(owed):,} is still owed on this check."
    grant = grant_of(tokens, op, may)
    if grant is None:
        message = f"{said} Take the payment, or close it with a manager's PIN."
        return {"code": "needs_approval", "message": message}, {}
    listed = rules().get("unpaid_reasons", ())
    reason = next((each for each in listed if each.get("id") == op.data.get("reason")), None)
    if reason is None:
        message = f"{said} Pick a reason from the list to close it."
        return {"code": "unknown_reason", "message": message}, {}
    return None, {
        "owed": owed,
        "reason": reason["id"],
        "reason_name": str(reason.get("name") or ""),
        "approved_by": {"staff_id": grant.staff_id, "name": grant.name},
    }


__all__ = ["closed_with", "unpaid_ops"]
