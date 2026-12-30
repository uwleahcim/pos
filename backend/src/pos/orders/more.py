"""More of a dish the kitchen already has is a dish of its own, which waits to be sent (docs/voids.md, "More
of a dish the kitchen has").

A dish nobody has sent holds as many as its line says: a screen that makes one beer three sends `set_line`
with `qty: 3`, and the next send tells the bar three. Once it is sent the ticket on paper says one, so the
screen rings the other two in by themselves (`apps/pos_app/lib/line_ops.dart`), and they wait for a send like
any dish just added. A screen goes by what it shows, though. Where another screen sent the dish a moment
before, or this one was out of reach, the hub got a `set_line` for a dish the kitchen has and wrote it down
as it came: the check charged three, the ticket had said one, and nothing printed for the other two (the
shift test of 2026-12-25).

So the hub reads the number the way the screen would have sent it had it known (`more_ops`). The dish that
was sent stays as it is, and the operation, under its own id and stamp, becomes the `add_line` of the extra
ones: the same choices on the same seat and under the same course, by whoever asked for them. That comes
before every rule that judges a dish rung in, so the menu says whether it is still sold and at what price,
and the numbers left are weighed, as for the screen that knew.

The extra ones name the dish they are more of (`more_of`, which a screen that knows says too), since the
number on a screen that has not caught up is always the whole one: three taps on the plus say two, three and
four, and that is four beers, not ten. The next word of such a screen changes how many of the extra ones
wait, or takes them off again; fewer than the kitchen already has is a void, refused as it always is
(`pos.orders.voids`).

Stamped before the send (a handheld that was out of reach), the extra ones read as sent with it, as they
would have been, and their ticket prints as they arrive.
"""

from __future__ import annotations

from dataclasses import replace
from typing import TYPE_CHECKING, Any

from ..sync.oplog import LINE_FIELDS, Line, Op, OpStore, OrderState, apply, good_qty
from .voids import SENT_FEWER

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


def more_ops(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` with every number said of a dish the kitchen has read as the head of this file tells, and the
    ones refused because they ask for fewer than it has. `ops` come in the order of their stamps, and the
    ones earlier in the batch count. Whether a dish is sent is asked while no other screen's send is stored
    (`pos.orders.on_hold.holding`). Nothing is read for a batch that says no number."""
    asked = {op.order_id for op in ops if _says_how_many(op)}
    if not asked:
        return ops, []
    states = {order_id: store.state(order_id) for order_id in asked}
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        state = states.get(op.order_id)
        if state is not None:
            if _says_how_many(op):
                read = _read(state, op)
                if read is None:
                    refused.append({"op_id": op.op_id, "error": "invalid_void", "problems": [dict(SENT_FEWER)]})
                    continue
                op = read
            try:
                apply(state, op)
            except (KeyError, TypeError, ValueError):
                pass  # an operation the replay cannot read changes nothing here either
        kept.append(op)
    return kept, refused


def _says_how_many(op: Op) -> bool:
    """A number that is none (`good_qty`) is refused by the rule of the numbers, whatever the dish."""
    return op.kind == "set_line" and good_qty(op.data.get("qty"))


def _read(state: OrderState, op: Op) -> Op | None:
    """The operation as a screen that knew would have sent it; None where it asks for fewer than the kitchen
    has. A dish that is not sent, or not on the check, is not for this rule; nor is an operation that says
    something of the dish beside how many, which no screen sends."""
    line_id = op.data.get("line_id")
    line = state.lines.get(line_id) if isinstance(line_id, str) else None
    if line is None or not line.active or line.fired_at is None or LINE_FIELDS & op.data.keys() != {"qty"}:
        return op
    more = [each for each in state.lines.values() if each.active and _is_more_of(state, each, line.line_id)]
    waits = next((each for each in more if each.fired_at is None), None)
    want = op.data["qty"] - line.qty - sum(each.qty for each in more if each is not waits)
    if want < 0:
        return None
    who = {key: value for key, value in op.data.items() if key not in ("line_id", "qty")}
    if waits is not None:
        if want == 0:  # nobody has sent them, so they just come off
            return replace(op, kind="void_line", data={**who, "line_id": waits.line_id})
        return replace(op, data={**who, "line_id": waits.line_id, "qty": want})
    if want == 0:  # as many as there are: the dish holds what it held
        return replace(op, data={**op.data, "qty": line.qty})
    rung = {**_same(line), **who, "line_id": op.op_id, "qty": want, "more_of": line.line_id}
    return replace(op, kind="add_line", data=rung)


def _is_more_of(state: OrderState, line: Line, line_id: str) -> bool:
    """Whether `line` was rung in as more of the dish `line_id`, or as more of one that was."""
    met: set[str] = set()
    of = line.more_of
    while of is not None and of not in met:
        if of == line_id:
            return True
        met.add(of)
        before = state.lines.get(of)
        of = before.more_of if before is not None else None
    return False


def _same(line: Line) -> dict[str, Any]:
    """What makes a dish rung in beside `line` the same dish, on the same check of a split table. What it
    costs is the menu's to say, as of any dish rung in."""
    said = {name: getattr(line, name) for name in ("seat", "course", "note", "request", "checks")}
    return {"item": line.item, **{name: value for name, value in said.items() if value not in (None, "")}}


__all__ = ["more_ops"]
