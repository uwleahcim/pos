"""A closed check that takes a dish opens again by itself (docs/voids.md, "A closed check that takes a dish").

Amy takes the money and closes table A4. Ben still has A4's check on his screen, or his handheld was out of
reach of the hub, and rings in a dessert and sends it. The hub takes the dessert, as it takes everything a
screen did (docs/outbox.md), and the kitchen cooks it. Until 2026-12-25 the check then stayed closed with
the dessert on it and money owed: on no floor map and in no list of open checks, and nobody was told (the
shift test of that day: four testers found it). The owner chose what the hub does (2026-12-25): it opens
the check again by itself, so the check is back on the floor showing what is owed, and no dish is lost.

**What opens a closed check again** is what puts something on it to be paid for or cooked:

- a dish (`add_line`): rung in, put in the place of a dish that was edited, or brought over from another check;
- more of a dish (`set_line` with a larger `qty`);
- a `fire` that sends at least one dish to the kitchen;
- a `charge`;
- a discount taken off (`remove_discount`).

**What does not:** a payment (the check is paid further and stays closed), a discount, a dish taken off or
voided, fewer of a dish, a charge taken off, a note, the guests, a seat, an allergy, a station's word that
a dish is made, a `fire` that sends nothing, a dish the check already holds. These are stored as before,
and the check stays closed. A check that was voided whole takes none of the first list at all
(`pos.orders.voids`, `SHUT`) and is never opened.

**It goes by what the hub holds when the step arrives, not by the step's stamp.** A handheld out of reach
sends a dish stamped before the close that arrives after it: the log reads that dish ahead of the close,
and by the stamps alone nothing would be wrong with the check. So the question asked here is "does the hub
hold this check closed now, and does this batch put something on it", and the answer is written into the
log as an operation of its own, never worked out again from the stamps.

**How it is written down.** The hub adds a `reopen` of its own to the batch: from `hub`, by `Hub`, stamped
by the hub's clock and after every `close` the check holds, so every replay opens the check at that point,
on this hub after a restart and on a hub that took over. It says what it came after (`after`: the step, the
screen, who, the dish), which is the hub's word: a screen's `reopen` never carries one
(`pos.orders.voids`, `HUB_ONLY`). The replay itself is not changed (`pos.sync.oplog.apply` reads this
`reopen` like a manager's), and no stamp-based rule opens a check: what the log says is what happened.

**Whoever closes a check with the dish in view has closed it.** A `close` in the same batch as the dish
and stamped after it stands (a handheld out of reach on which a dish was rung in and the check then
closed). So does a `close` that arrives after the dish and is stamped after it.

**A close that arrives late** is the same fault the other way round: the handheld that closed the check
was the one out of reach, and a dish was rung in meanwhile at a screen that showed the check open. When
that `close` arrives and the check holds something from the list above that another screen stamped after
it, with no `close` stamped later still, whoever closed it could not have seen that: the check is opened
again the same way. What the closing screen rang in itself does not count: a screen has what it took.

Two steps for one check that arrive in the same instant (the `close` and the dish, or two dishes) are
judged and stored one after the other: `closing` is held from reading whether the check is closed until
the batch is stored, like the other locks of `pos.api.ops` (`pos.orders.on_hold.holding`).
"""

from __future__ import annotations

import logging
from collections.abc import Sequence
from contextlib import AbstractContextManager, nullcontext
from typing import TYPE_CHECKING, Any

from ..sync.hlc import HLC
from ..sync.oplog import MAX_DRIFT_MS, Op, OpStore, OrderState, apply
from .history import dish_name

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

log = logging.getLogger(__name__)

DEVICE = "hub"
"""The screen a `reopen` of the hub's own comes from, in the log and in a check's history."""
BY = "Hub"
"""And who did it."""

ARRIVED_CLOSED = "This check was closed when this reached the hub. It is open again, with what is owed."
CLOSED_LATE = "Something was put on this check after it was closed here. It is open again, with what is owed."
"""What the screen that sent the batch is told (`reopened` in the answer): the one whose dish landed on a
closed check, and the one whose `close` came after a dish it could not have seen."""


def _may_land(op: Op) -> bool:
    """Whether an operation is of a kind that can put something on a check to be paid for or cooked."""
    return op.kind in ("add_line", "fire", "charge", "remove_discount") or (op.kind == "set_line" and "qty" in op.data)


def closing(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations close a check or could open a closed one again, and nothing otherwise:
    it is held from reading whether the check is closed until the batch is stored, so a dish cannot land in
    between on a check that is being closed, and two dishes for one closed check open it once."""
    return lock if any(op.kind == "close" or _may_land(op) for op in ops) else nullcontext()


def reopen_ops(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` with the hub's own `reopen` for every check they would leave closed with something new on it
    (see the head of this file), and what the screen is told of each: `order_id`, `op_id` (the hub's
    `reopen`), `after` (the step it came after) and `message`. `ops` are what the other rules left of the
    batch, in the order of their stamps. Nothing is read for a batch that neither closes a check nor could
    put anything on one, and one index row is all that is read for a check that is open and stays so."""
    if not any(op.kind == "close" or _may_land(op) for op in ops):
        return ops, []
    out = list(ops)
    told: list[dict[str, Any]] = []
    for order_id in dict.fromkeys(op.order_id for op in ops):
        made = _reopening(store, order_id, [op for op in ops if op.order_id == order_id])
        if made is not None:
            out.append(made[0])
            told.append({"order_id": order_id, "op_id": made[0].op_id, "after": made[1], "message": made[2]})
    return out, told


def _reopening(store: OpStore | PgOpStore, order_id: str, batch: list[Op]) -> tuple[Op, str, str] | None:
    """The hub's `reopen` for one check, the id of the step it comes after and the words for the screen;
    None where the batch leaves the check as it should be."""
    closes = any(op.kind == "close" for op in batch)
    if not closes and not any(_may_land(op) for op in batch):
        return None
    entry = store.entry(order_id)
    held_status = entry.status if entry is not None else "open"
    if held_status == "void" or (held_status == "open" and not closes):
        return None
    held = store.for_order(order_id) if entry is not None else []
    have = {op.op_id for op in held}
    new = {op.op_id for op in batch if op.op_id not in have}  # (sent twice in the same instant: stored by now)
    if not new:
        return None

    # The check as the log will read it with this batch, step by step in the order of the stamps.
    state = OrderState(order_id=order_id)
    arrived: list[tuple[Op, dict[str, Any]]] = []  # what this batch puts on it that no close of the batch comes after
    since: list[tuple[Op, dict[str, Any]]] = []  # what was put on it after the close that stands, by the stamps
    last_close: HLC | None = None
    for op in sorted({op.op_id: op for op in [*held, *batch]}.values(), key=lambda op: op.sort_key):
        try:
            landed = _lands(state, op)
        except (KeyError, TypeError, ValueError):
            continue  # an operation the replay cannot read puts nothing on a check
        if op.kind == "close":
            last_close = op.hlc
            since = []  # whoever closed it then had before them what the stamps put ahead of the close
            if op.op_id in new:
                arrived = []
        elif state.status != "closed":
            since = []
        elif landed is not None:
            since.append((op, landed))
        if landed is not None and op.op_id in new:
            arrived.append((op, landed))
    if state.status != "closed" or last_close is None:
        return None
    # (what the closing screen rang in itself it had before it, whatever its stamps say)
    closers = {op.device for op in batch if op.kind == "close" and op.op_id in new}
    unseen = [each for each in since if each[0].device not in closers]
    if arrived:
        (trigger, landed), words = arrived[0], ARRIVED_CLOSED
    elif held_status == "open" and unseen:
        (trigger, landed), words = unseen[0], CLOSED_LATE
    else:
        return None

    now = store.now_ms()
    seen = max([last_close, *(op.hlc for op in [*held, *batch] if op.hlc.wall_ms <= now)])
    stamp = HLC(now, 0, DEVICE) if now > seen.wall_ms else HLC(seen.wall_ms, seen.counter + 1, DEVICE)
    if stamp.wall_ms > now + MAX_DRIFT_MS:
        # the check was closed at a time this hub's clock no longer reaches (its clock was put back): a
        # stamp after that close is one the log takes from nobody, the hub neither
        log.warning(
            "check %s took %s %s while closed and stays closed: it was closed %d s ahead of this hub's clock",
            order_id[:60],
            trigger.kind,
            trigger.op_id[:60],
            (last_close.wall_ms - now) // 1000,
        )
        return None
    after = {"op_id": trigger.op_id, "device": trigger.device, **_who(trigger), **landed}
    op_id = f"{order_id}:hub-reopen-{len(have) + len(new)}"
    return Op(op_id, order_id, stamp, DEVICE, "reopen", {"by": BY, "after": after}), trigger.op_id, words


def _lands(state: OrderState, op: Op) -> dict[str, Any] | None:
    """Apply `op` to the check, and say what it put on it to be paid for or cooked, in the words of a
    check's history (`what`, and the `dish` and how many where it is one dish): None for an operation that
    put nothing on it."""
    data, kind = op.data, op.kind
    if not _may_land(op):
        apply(state, op)
        return None
    line_id = data.get("line_id")
    line = state.lines.get(line_id) if isinstance(line_id, str) else None
    if kind == "add_line":
        new = line is None or line.added_at is None
        apply(state, op)
        added = state.lines.get(line_id) if isinstance(line_id, str) else None
        if not new or added is None or added.added_at is None or not added.active:
            return None  # the same dish twice is one dish, and one a void reached first never came
        what = "moved_in" if added.moved_from is not None else "added"
        return {"what": what, "dish": dish_name(added), "qty": added.qty}
    if kind == "set_line":
        was = line.qty if line is not None and line.active else None
        apply(state, op)
        if line is None or was is None or line.qty <= was:
            return None
        return {"what": "changed", "dish": dish_name(line), "qty": line.qty}
    if kind == "fire":
        unsent = [each for each in state.lines.values() if each.active and each.fired_at is None]
        apply(state, op)
        return {"what": "sent"} if any(each.fired_at is not None for each in unsent) else None
    if kind == "charge":
        charge_id = data.get("charge_id")
        new = isinstance(charge_id, str) and charge_id not in state.charges
        apply(state, op)
        return {"what": "charge"} if new and charge_id in state.charges else None
    discount = state.discounts.get(str(data.get("discount_id")))
    stood = discount is not None and discount.active
    apply(state, op)
    return {"what": "discount_removed"} if stood else None


def _who(op: Op) -> dict[str, Any]:
    """Who did a step, as a check's history says it (`pos.orders.history`)."""
    data = op.data
    by, by_id = data.get("by") or data.get("applied_by"), data.get("by_id")
    if op.kind == "add_line" and isinstance(data.get("from"), dict):
        by, by_id = data.get("moved_by"), data.get("moved_by_id")
    return {"by": str(by or ""), "by_id": by_id if isinstance(by_id, str) and by_id else None}


__all__ = ["BY", "DEVICE", "closing", "reopen_ops"]
