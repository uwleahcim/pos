"""A check that came from the old DOS POS is the old POS's: screens here look at it and do not change it.

Mike chose this on 13 December 2026: the old POS stays the one place its orders are changed and paid, so the
two can never disagree, and the check here closes as paid when the old POS marks the order paid
(`pos.api.oldpos`). A screen's operation on such a check is refused, with what to do instead, but for the
kitchen's own word that it made a dish (`done`) and the to-go stage (`set_field` of `stage` alone, the pickup
board's Ready), which change no dish and no money. An operation that says it is the old POS's own (`device`
`oldpos`) is never a screen's to send.
"""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

from ..sync.oplog import Op, OrderState
from .place import DEVICE

WORDS = "This order is the old DOS POS's: change it and take its payment there. It shows here as it is there."
KITCHEN = frozenset({"done"})
STAGE_ONLY = frozenset({"stage"})


def from_old_pos(state: OrderState | None) -> bool:
    return state is not None and bool(state.fields.get("old_pos"))


def old_pos_ops(state_of: Callable[[str], OrderState | None], ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """The screens' operations less those on a check of the old POS's, and the refusal of each of those."""
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    states: dict[str, OrderState | None] = {}
    for op in ops:
        if op.order_id not in states:
            states[op.order_id] = state_of(op.order_id)
        theirs = op.device == DEVICE or from_old_pos(states[op.order_id]) or bool(op.data.get("old_pos"))
        allowed = op.kind in KITCHEN or (op.kind == "set_field" and set(op.data) <= STAGE_ONLY | {"by", "by_id"})
        if theirs and not (allowed and op.device != DEVICE):
            refused.append({"op_id": op.op_id, "error": "invalid_operation", "message": WORDS})
            continue
        kept.append(op)
    return kept, refused


__all__ = ["WORDS", "from_old_pos", "old_pos_ops"]
