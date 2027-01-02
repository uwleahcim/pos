"""A table tapped while it looked free gets no second check (docs/one-tap-one-check.md).

Mike, 2026-12-08: "if the hub connection isn't working and someone taps the empty table multiple times, it
results in opening multiple checks for the table". A screen stops its own repeated taps. Two screens cannot
stop each other: a floor map is as old as its last reading, and on a link that lags it shows a table free
that another screen opened a few seconds ago. A tap there made a second check at the table, and nobody had
asked for one.

The same goes for a party seated off the waitlist or out of the reservation book at a table the map showed
free (since the shift test of 2026-12-25, in which two hosts seated two parties at one table at once): their
check says `free` too, and the screen then asks whether the party joins that table.

A table may well have two checks: "New check at this table", a party seated beside another, a table moved
onto a seated one. So a `create` alone says nothing of what was meant, and the screen says it: the check it
opens by a tap on a table its map showed free carries `free: true`. That is the screen's word and not the
log's (`pos.api.operations.CreateSent`): it is read here and not kept.

The rule, `free_ops`: such a `create` is not stored when the table has an open check. It is refused with
`table_taken`, which names that check (`order_id`), and the screen opens it in place of the one it made.

Nothing rung in is lost over it, which is why the rule is narrow:

- only a `create` that comes **alone** is refused. A screen that had no hub for a while sends the check and
  its dishes together; they are stored, and the table has two checks, which the map says;
- only for a check the hub has **never heard of**. One whose dish is in the log already is that dish's;
- only a **table's** check: a to-go order is at no table, whatever it says, and a bar tab has none.

Whether the table has a check is asked and the batch is stored as one step (`seating`, held by the caller
until the store has it), so two screens that tap the same free table in the same moment are not both told
it is theirs. That holds on one hub. Two hubs that each took a tap while they could not see each other
(docs/architecture.html) both have a check for the table once they do, as before.
"""

from __future__ import annotations

from collections.abc import Sequence
from contextlib import AbstractContextManager, nullcontext
from typing import TYPE_CHECKING, Any

from ..sync.oplog import Op, OpStore, is_to_go

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

FREE = "free"
"""What a `create` carries, as true, when its screen opened it by a tap on a table it showed free."""

TAKEN = "table_taken"
"""The word such a `create` is refused with when the table has an open check; the entry names the check."""

WORDS = "This table already has an open check."


def _asks(op: Op) -> bool:
    return op.kind == "create" and op.data.get(FREE) is True


def seating(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations open a check at a table a screen saw free, and nothing otherwise: it is
    held from asking whether the table has a check until the batch is stored, so two screens cannot both be
    told the table is theirs."""
    return lock if any(_asks(op) for op in ops) else nullcontext()


def free_ops(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` without a check opened at a table that has one already, and what was refused (see the head of
    this file). Nothing is read for a batch that opens no check by a tap on a free table."""
    if not any(_asks(op) for op in ops):
        return ops, []
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        there = _stands_at(store, op, ops) if _asks(op) else None
        if there is None:
            out.append(op)
            continue
        problems = [{"code": TAKEN, "message": WORDS}]
        refused.append({"op_id": op.op_id, "error": TAKEN, "order_id": there, "problems": problems})
    return out, refused


def _stands_at(store: OpStore | PgOpStore, op: Op, ops: Sequence[Op]) -> str | None:
    """The open check at the table this `create` is for, the one opened first where there are several; None
    when the table is free, and when the rule does not ask (see the head of this file)."""
    table = op.data.get("table")
    if table in (None, "") or is_to_go(op.data):
        return None
    if sum(1 for other in ops if other.order_id == op.order_id) > 1 or store.view(op.order_id) is not None:
        return None
    # as the floor map lists a table's checks (`pos.floor.plan.table_status`): whether a check is open is read
    # off the check, which is what the log says, and the list of the open ones only says where to look
    there = [
        state
        for state in store.views(store.index(status="open"))
        if state.order_id != op.order_id and state.status == "open" and _same(state.fields.get("table"), table)
    ]
    if not there:
        return None
    # and the first opened first
    return min(there, key=lambda state: (state.first.wall_ms if state.first else 0, state.order_id)).order_id


def _same(theirs: Any, table: Any) -> bool:
    return theirs not in (None, "") and str(theirs) == str(table)


__all__ = ["FREE", "TAKEN", "WORDS", "free_ops", "seating"]
