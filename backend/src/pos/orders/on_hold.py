"""A dish on hold: kept back by hand, so that a fire leaves it on the check (docs/hold.md).

A screen puts a dish that was not sent on hold with a `set_line` that says `on_hold: true`, and takes the
hold off with one that says `false`. The log does the rest (`pos.sync.oplog.apply`): a `fire` sends the
dishes of its course that are not on hold, and once it sent a dish every hold on the check is over (Mike,
2026-12-01: "The hold is removed once other items are fired", and at any fire, whichever course it was
for). A fire that sent nothing leaves the holds as they are.

What the hub looks at before such a `set_line` is stored (`hold_ops`):

- **The word itself.** `on_hold` is true or false. Anything else is no word about a hold, and is left out
  of the operation; the rest of the operation is kept.
- **A dish the kitchen already has is never put on hold.** The log reads its operations in the order of
  their stamps, not in the order they came. A hold that was stamped before the fire that sent the dish (a
  screen that was away from the hub, or whose clock runs behind) would be read ahead of that fire, and the
  dish would count as kept back and not sent, with its ticket long on paper: the next fire would print it
  a second time. So where the hub has the dish as sent when the hold comes, the hold is left out of the
  operation. Nothing is refused: the screen reads the check again and sees the dish sent.

Not the same thing, and named apart in the code: a course that waits its turn (a floor map calls it held,
`pos.floor.plan.check_timer`), and an order sent ahead of its time, whose tickets wait on the hub
(`pos.printing.held`).
"""

from __future__ import annotations

from collections.abc import Sequence
from contextlib import AbstractContextManager, nullcontext
from dataclasses import replace
from typing import TYPE_CHECKING, Any

from ..sync.oplog import ON_HOLD, Op, OpStore, OrderState, apply

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


def holding(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations fire, or ask whether the kitchen has a dish, and nothing otherwise: it
    is held from that question until the batch is stored, so a fire cannot send the dish in between.

    A hold asks it: sent in between, the hold would stay in the log and read as if it had come first. And
    so does everything the rules of a void judge by it (`pos.orders.voids`): a dish taken off, fewer of a
    dish, the void of a whole check. Sent in between, the dish came off with no reason and no manager while
    its ticket printed, and a check was voided whole with a dish at the wok (the shift test of 2026-12-25:
    two screens on one check in the same moment, 10 of 60 dishes and 49 of 60 checks).

    And so does a dish that goes to another check (`pos.orders.moves`): it arrives there as sent or not, and
    sent in between it would arrive as not sent, and be cooked again from there."""
    held = any(
        op.kind in ("fire", "void_line", "void_order")
        or (op.kind == "set_line" and (op.data.get(ON_HOLD) is True or "qty" in op.data))
        or (op.kind == "add_line" and "from" in op.data)
        for op in ops
    )
    return lock if held else nullcontext()


def hold_ops(store: OpStore | PgOpStore, ops: list[Op]) -> list[Op]:
    """Every `set_line` that says something of a hold, as the log may keep it (see the head of this file):
    a word that is neither true nor false is left out of it, and so is a hold on a dish the kitchen
    already has, by what the hub holds of the check and by the operations earlier in the same batch. `ops`
    come in the order of their stamps (`append_ops` sorts what a screen lists). Nothing is read for a
    batch that puts no dish on hold."""
    if not any(op.kind == "set_line" and ON_HOLD in op.data for op in ops):
        return ops
    asks = {op.order_id for op in ops if op.kind == "set_line" and op.data.get(ON_HOLD) is True}
    states: dict[str, OrderState] = {order_id: store.state(order_id) for order_id in asks}
    kept: list[Op] = []
    for op in ops:
        if op.kind == "set_line" and ON_HOLD in op.data:
            word = op.data[ON_HOLD]
            state, line_id = states.get(op.order_id), op.data.get("line_id")
            line = state.lines.get(line_id) if state is not None and isinstance(line_id, str) else None
            sent = word is True and line is not None and line.fired_at is not None
            if not isinstance(word, bool) or sent:
                op = replace(op, data={k: v for k, v in op.data.items() if k != ON_HOLD})
        if op.order_id in states:
            try:
                apply(states[op.order_id], op)
            except (KeyError, TypeError, ValueError):
                pass  # an operation the replay cannot read changes nothing here either
        kept.append(op)
    return kept


__all__ = ["hold_ops", "holding"]
