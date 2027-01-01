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

**Nor what is gone again by the time it arrives.** A handheld out of reach on which a dish was rung in by
mistake and taken off again, or two of a dish made three and then two again, sends all of it at once when
it comes back. Those steps are stored like any others, and nothing of them is on the check once they have
been read: nothing is owed and nothing is cooked, so the check stays closed (`_Landed.stands`). Until this
was looked at, a paid check came back onto the floor map for them with nothing owed (the review of
2026-12-25).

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

**A check that was closed on an earlier day stays closed** (`over`). A handheld that was switched off with a
dish not sent, and is switched on three days later, opened Thursday's check on Sunday's floor map, at a table
where another party sits, and the kitchen had a ticket for guests who went home on Thursday (the shift test
of 2026-12-25). Now what arrives is on the check, as everything a screen did is; the check stays closed and
stands in its own day's report as not fully paid (`pos.orders.day`); nothing of it is cooked
(`PrintService.on_ops` asks `over` too); and the screen that sent it is told so (`stays_closed` in the answer).
A day ends at four in the morning (`pos.localtime`), so ten to twelve and ten past are one evening. An order
for today or for a day to come is still to be made, however long ago somebody closed it, and opens again. So
does a check the hub held open until now, whose `close` is what came late.

Two steps for one check that arrive in the same instant (the `close` and the dish, or two dishes) are
judged and stored one after the other: `closing` is held from reading whether the check is closed until
the batch is stored, like the other locks of `pos.api.ops` (`pos.orders.on_hold.holding`).
"""

from __future__ import annotations

from collections.abc import Sequence
from contextlib import AbstractContextManager, nullcontext
from dataclasses import dataclass
from typing import TYPE_CHECKING, Any

from ..localtime import service_day, service_day_of
from ..sync.hlc import HLC
from ..sync.oplog import Op, OpStore, OrderState, apply, promised_ms
from .history import dish_name

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

DEVICE = "hub"
"""The screen a `reopen` of the hub's own comes from, in the log and in a check's history."""
BY = "Hub"
"""And who did it."""

ARRIVED_CLOSED = "This check was already closed. It is open again, with what is owed."
CLOSED_LATE = "Something was added at another screen meanwhile. This check is open again, with what is owed."
"""What the screen that sent the batch is told (`reopened` in the answer): the one whose dish landed on a
closed check, and the one whose `close` came after a dish it could not have seen."""
STAYS_CLOSED = (
    "This check was closed on {day}, and stays closed. What was added is on it and in that day's report. "
    "Nothing went to the kitchen."
)
"""And what it is told of a check that was closed on an earlier day (`stays_closed` in the answer)."""


def over(state: OrderState, now_ms: int) -> bool:
    """Whether a check is closed and done with: it was closed before the service of the day it is now began
    (four in the morning, `pos.localtime.service_day`), and it is no order for today or a day to come."""
    done_with = over_from(state)
    return done_with is not None and done_with <= now_ms


def over_from(state: OrderState) -> int | None:
    """From what moment on a closed check is done with (`over`): when the service of the day it was closed on
    ends, or of the day it is wanted for, whichever is later. None for a check that is not closed."""
    if state.status != "closed" or state.closed_at is None:
        return None
    last = max(state.closed_at.wall_ms, promised_ms(state.fields.get("promised_at")) or 0)
    _, ends = service_day(service_day_of(last))
    return ends


def seen_closed(state: OrderState) -> HLC | None:
    """When somebody closed this check: a party got up from its table, a bag was handed over. None for one that is
    not closed, and for one the hub closed on a manager's word with the others nobody had closed for days
    (`pos.orders.left_open`), which says nothing of either."""
    closed = state.closed_at if state.status == "closed" else None
    return closed if closed is not None and closed.node != DEVICE else None


@dataclass(frozen=True)
class _Landed:
    """What one step put on a check to be paid for or cooked: `said`, in the words of a check's history
    (`what`, and the `dish` and how many where it is one dish), and what on the check shows whether it is
    still there once the whole batch has been read (`stands`)."""

    said: dict[str, Any]
    lines: tuple[str, ...] = ()  # the dishes it rang in, made more of, or sent
    more_than: int | None = None  # of more of a dish: how many the dish held before
    charge: str | None = None

    def stands(self, state: OrderState) -> bool:
        """Whether the check as it reads now still holds it: the dish was not taken off or moved away
        again, the dish still holds more than it did, a dish that was sent is still on the check, the
        charge was not taken off. A discount that was taken off stays off."""
        if self.charge is not None:
            charge = state.charges.get(self.charge)
            return charge is not None and charge.active
        if not self.lines:
            return True
        held = [state.lines[line_id] for line_id in self.lines if line_id in state.lines]
        return any(line.active and (self.more_than is None or line.qty > self.more_than) for line in held)


def _may_land(op: Op) -> bool:
    """Whether an operation is of a kind that can put something on a check to be paid for or cooked."""
    return op.kind in ("add_line", "fire", "charge", "remove_discount") or (op.kind == "set_line" and "qty" in op.data)


def closing(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations pay a check, close it or could open a closed one again, and nothing
    otherwise: it is held from reading how the check stands until the batch is stored, so a dish cannot land
    in between on a check that is being closed, two dishes for one closed check open it once, and two screens
    cannot both take the money for one check (`pos.orders.paid_once`)."""
    return lock if any(op.kind in ("close", "pay") or _may_land(op) for op in ops) else nullcontext()


def reopen_ops(
    store: OpStore | PgOpStore, ops: list[Op]
) -> tuple[list[Op], list[dict[str, Any]], list[dict[str, Any]]]:
    """`ops` with the hub's own `reopen` for every check they would leave closed with something new on it
    (see the head of this file), and what the screen is told: of each check that opens again `order_id`,
    `op_id` (the hub's `reopen`), `after` (the step it came after) and `message`, and of each that was closed
    on an earlier day and stays closed the same without `op_id`. `ops` are what the other rules left of the
    batch, in the order of their stamps. Nothing is read for a batch that neither closes a check nor could
    put anything on one, and one index row is all that is read for a check that is open and stays so."""
    if not any(op.kind == "close" or _may_land(op) for op in ops):
        return ops, [], []
    out = list(ops)
    reopened: list[dict[str, Any]] = []
    stay: list[dict[str, Any]] = []
    for order_id in dict.fromkeys(op.order_id for op in ops):
        judged = _reopening(store, order_id, [op for op in ops if op.order_id == order_id])
        if judged is None:
            continue
        opening, after, message = judged
        if opening is None:
            stay.append({"order_id": order_id, "after": after, "message": message})
        else:
            out.append(opening)
            reopened.append({"order_id": order_id, "op_id": opening.op_id, "after": after, "message": message})
    return out, reopened, stay


def _reopening(store: OpStore | PgOpStore, order_id: str, batch: list[Op]) -> tuple[Op | None, str, str] | None:
    """The hub's `reopen` for one check, the id of the step it comes after and the words for the screen; no
    `reopen` for a check that was closed on an earlier day (`over`). None where the batch leaves the check as
    it should be."""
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
    arrived: list[tuple[Op, _Landed]] = []  # what this batch puts on it that no close of the batch comes after
    since: list[tuple[Op, _Landed]] = []  # what was put on it after the close that stands, by the stamps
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
    # what was taken off again by the end of it (a dish rung in by mistake on a handheld out of reach) is
    # not on the check: nothing is owed for it, and it opens nothing
    arrived = [each for each in arrived if each[1].stands(state)]
    # (what the closing screen rang in itself it had before it, whatever its stamps say)
    closers = {op.device for op in batch if op.kind == "close" and op.op_id in new}
    unseen = [each for each in since if each[0].device not in closers and each[1].stands(state)]
    if arrived:
        (trigger, landed), words = arrived[0], ARRIVED_CLOSED
    elif held_status == "open" and unseen:
        (trigger, landed), words = unseen[0], CLOSED_LATE
    else:
        return None

    now = store.now_ms()
    if held_status == "closed" and state.closed_at is not None and over(state, now):
        day = service_day_of(state.closed_at.wall_ms)
        return None, trigger.op_id, STAYS_CLOSED.format(day=f"{day:%A}, {day:%B} {day.day}")
    seen = max([last_close, *(op.hlc for op in [*held, *batch] if op.hlc.wall_ms <= now)])
    # A check closed at a time this hub's clock no longer reaches (its clock was put back) is opened all the
    # same. The stamp is then that close's millisecond, counted up, and the log takes a stamp no later than
    # one it holds (`pos.sync.oplog.ahead`): a close it holds vouches for this one, and a close of this very
    # batch is judged by the log before it, so the hub's step is never what a batch is refused for.
    stamp = HLC(now, 0, DEVICE) if now > seen.wall_ms else HLC(seen.wall_ms, seen.counter + 1, DEVICE)
    after = {"op_id": trigger.op_id, "device": trigger.device, **_who(trigger), **landed.said}
    op_id = f"{order_id}:hub-reopen-{len(have) + len(new)}"
    return Op(op_id, order_id, stamp, DEVICE, "reopen", {"by": BY, "after": after}), trigger.op_id, words


def _lands(state: OrderState, op: Op) -> _Landed | None:
    """Apply `op` to the check, and say what it put on it to be paid for or cooked (`_Landed`): None for an
    operation that put nothing on it."""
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
        return _Landed({"what": what, "dish": dish_name(added), "qty": added.qty}, (added.line_id,))
    if kind == "set_line":
        was = line.qty if line is not None and line.active else None
        apply(state, op)
        if line is None or was is None or line.qty <= was:
            return None
        return _Landed({"what": "changed", "dish": dish_name(line), "qty": line.qty}, (line.line_id,), was)
    if kind == "fire":
        unsent = [each for each in state.lines.values() if each.active and each.fired_at is None]
        apply(state, op)
        went = tuple(each.line_id for each in unsent if each.fired_at is not None)
        return _Landed({"what": "sent"}, went) if went else None
    if kind == "charge":
        charge_id = data.get("charge_id")
        new = isinstance(charge_id, str) and charge_id not in state.charges
        apply(state, op)
        return _Landed({"what": "charge"}, charge=charge_id) if new and charge_id in state.charges else None
    discount = state.discounts.get(str(data.get("discount_id")))
    stood = discount is not None and discount.active
    apply(state, op)
    return _Landed({"what": "discount_removed"}) if stood else None


def _who(op: Op) -> dict[str, Any]:
    """Who did a step, as a check's history says it (`pos.orders.history`)."""
    data = op.data
    by, by_id = data.get("by") or data.get("applied_by"), data.get("by_id")
    if op.kind == "add_line" and isinstance(data.get("from"), dict):
        by, by_id = data.get("moved_by"), data.get("moved_by_id")
    return {"by": str(by or ""), "by_id": by_id if isinstance(by_id, str) and by_id else None}


__all__ = ["BY", "DEVICE", "closing", "over", "reopen_ops", "seen_closed"]
