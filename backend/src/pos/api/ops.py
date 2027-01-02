"""The order log on the wire: a batch of operations in, and the log as it was written out.

- `POST /orders/{order_id}/ops`: what a screen did to an order, as a list of operations (`OpIn`). The hub
  stores the ones it has not seen and answers 202 with `accepted`, the log's `cursor`, the `print_jobs` and
  `texts` they set off, and `refused`: the operations it would not take, each with its problems, while the
  rest of the batch goes through. 413 `too_many` past `pos.api.limits.OPS_MOST` operations, 422 for an
  operation that is not one (`unknown_kind`, `bad_stamp`, `clock_drift`), 409 `newer_op` for one of a shape
  newer than this hub reads (docs/op-versions.md), 503 `read_only` on a standby hub, 503 `not_written`
  while the log takes no write (docs/hub-reliability.md, "A write that is held up"). A closed check the
  batch put something on is named: `reopened`, or `stays_closed` for one of an earlier day (docs/voids.md).
- `GET /ops?since=&limit=` (manager token): the log operation by operation, for a person looking into a fault.

Before a batch is stored the hub judges it, in the order the log will read it, and every judge is the hub's
word and never a screen's. The ones that are about an order alone live in `pos.orders` (a dish changing
checks, a dish on hold, a void, a tax exemption, the bags, the delivery fee, the counted dishes, a guest's
points). The ones here need the menu, the rules or the numbers of the day beside the order: `price_lines`
(every dish is priced from the menu), `adjust_ops` (discounts and charges against the location's rules),
`pay_ops` (a payment names a method and an amount), `settle_ops` (a check closes with the charges of that
day) and `number_orders` (a to-go order gets its number of the day).
"""

from __future__ import annotations

import logging
import time
from collections.abc import Mapping, Sequence, Set
from contextlib import AbstractContextManager, nullcontext
from dataclasses import replace
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from ..identity.powers import May, holds, standard
from ..identity.staff import Staff
from ..identity.tokens import Tokens
from ..menu.service import MenuService, same_choices
from ..money import money
from ..oldpos.gate import old_pos_ops
from ..online.place import own_word
from ..orders.adjustments import PricingRules
from ..orders.bag import bag_ops
from ..orders.bags import names_ops
from ..orders.cent_rule import rule_ops
from ..orders.changes import Dish, NeverCame, both_or_neither, rung_in
from ..orders.check import POINTS, charge_snapshot, charges_on, closing_charges
from ..orders.closed import closing, reopen_ops
from ..orders.counts import count_ops
from ..orders.coursed import course_ops
from ..orders.delivery_fee import fee_ops
from ..orders.exempt import exempt_ops
from ..orders.free_table import free_ops, seating
from ..orders.more import more_ops
from ..orders.moves import brought_over, carried, carry_ops, emptied_ops, left_ops, let_go, moving
from ..orders.numbers import OrderNumbers
from ..orders.on_hold import hold_ops, holding
from ..orders.paid_once import paid_ops
from ..orders.points import Points
from ..orders.rewards import MOVED as REWARD_STAYS
from ..orders.rewards import WORDS as REWARD_WORDS
from ..orders.seated import seat_ops
from ..orders.spend import held as spending
from ..orders.spend import is_spend, spend_ops
from ..orders.unpaid import unpaid_ops
from ..orders.voids import void_ops
from ..shipday.follow import own_word as shipday_word
from ..sync.hlc import HLC
from ..sync.oplog import KINDS, MAX_QTY, OP_VERSION, ClockDriftError, Discount, Op, OpStore, OrderState, apply, good_qty
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.appended import Appended
from .answers.system import OpsSince
from .auth import Signing, a_manager, powers_of, signed_in, unsigned_screens
from .door import fit_ops, screens_words_off
from .kitchen import Finishing, ready_by_itself
from .limits import few_enough
from .owed import MERGES, TEXTS, TICKETS, follow
from .shipday import mark_ready

if TYPE_CHECKING:
    from collections.abc import Callable
    from threading import Lock

    from ..settings import SettingStore
    from ..tax.model import TaxProfile

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


log = logging.getLogger(__name__)

FOLLOWS = (MERGES, TICKETS, TEXTS)
"""What follows a step a screen stored (`pos.api.owed`)."""

NAMED_KINDS = frozenset({"add_line", "move_line", "set_line", "void_line", "pay", "allergy", "done"})
"""The kinds whose data says who did it (`by`, `by_id`; `pos.sync.oplog.KINDS`). A `discount` says who put it
on as `applied_by`."""

_unsigned_said: dict[str, float] = {}
UNSIGNED_SAID_EVERY = 3600.0


def signed_words(ops: list[Op], person: Staff | None) -> list[Op]:
    """The operations as they are written down: who did each is whoever signed in at the screen, where
    somebody did (`person`, the sign-in's token), and not what the operation says of itself (`by`, `by_id`,
    a discount's `applied_by`), which anybody on the network could write (docs/security.md, "Who is
    acting"). An operation of a kind that names its doer and came without a name gets theirs. A dish from
    another check keeps who rang it in there as its `by` (`pos.orders.moves`): who brought it over is its
    `moved_by`, which the check it leaves says too.

    Two are left as the screen wrote them. One stamped while no backend answered (`offline`, ADR 6): the
    hub was not there to ask who was signed in then, and whoever is signed in when the outbox drains may be
    somebody else. And every operation of a screen nobody is signed in on (a kitchen screen's `done`, an
    app not rebuilt since the sign-in's token): the hub takes it as it did, and says so in its log once an
    hour for each screen that names a person it cannot vouch for."""
    if person is None:
        for op in ops:
            if _named(op) and not unsigned_screens():
                _say_unsigned(op.device, str(op.data.get("by") or op.data.get("applied_by") or op.data.get("by_id")))
        return ops
    out: list[Op] = []
    for op in ops:
        if op.data.get("offline") is True:
            out.append(op)
        elif op.kind == "discount":
            out.append(replace(op, data={**op.data, "applied_by": person.name}) if "applied_by" in op.data else op)
        elif _named(op) or op.kind in NAMED_KINDS:
            who = {"by": person.name, "by_id": person.staff_id}
            if op.kind == "add_line" and isinstance(op.data.get("from"), dict):
                who |= {"moved_by": person.name, "moved_by_id": person.staff_id}
            out.append(replace(op, data={**op.data, **who}))
        else:
            out.append(op)
    return out


def _named(op: Op) -> bool:
    """Whether the operation says who did it."""
    return "by" in op.data or "by_id" in op.data or (op.kind == "discount" and "applied_by" in op.data)


def _say_unsigned(device: str, who: str) -> None:
    now = time.monotonic()
    if now - _unsigned_said.get(device, -UNSIGNED_SAID_EVERY) < UNSIGNED_SAID_EVERY:
        return
    if len(_unsigned_said) > 500:
        _unsigned_said.clear()
    _unsigned_said[device] = now
    log.warning(
        "screen %s sent an order's operations in %s's name with no sign-in: the name is the screen's word "
        '(rebuild its app; docs/security.md, "Who is acting")',
        device[:40],
        who[:40],
    )


class OpIn(BaseModel):
    op_id: str
    order_id: str
    hlc: str = Field(description="wall_ms-counter-node, as HLC.__str__ writes it")
    device: str
    kind: str
    data: dict[str, Any] = Field(default_factory=dict, max_length=200)
    v: int = Field(1, ge=1, le=32767, description="the version of the shape of `data`; 1 where none is said")

    def to_op(self) -> Op:
        return Op(
            op_id=self.op_id,
            order_id=self.order_id,
            hlc=HLC.parse(self.hlc),
            device=self.device,
            kind=self.kind,
            data=self.data,
            v=self.v,
        )


def op_out(op: Op) -> dict[str, Any]:
    return {
        "op_id": op.op_id,
        "order_id": op.order_id,
        "hlc": str(op.hlc),
        "device": op.device,
        "kind": op.kind,
        "data": op.data,
        "v": op.v,
    }


PAYMENT_METHODS = frozenset({"cash", "elsewhere", "card"})


NUMBER = "order_no"
"""The order field that holds an order's number of the day. Only a hub writes it."""


def number_orders(numbers: OrderNumbers, ops: Sequence[Op]) -> tuple[list[Op], Callable[[Op, Any], Op] | None]:
    """A takeout, counter or delivery order gets its number of the day when its `create` is stored (a table
    order is known by its table). The hub gives the number, never the terminal, so two counters cannot pick
    the same one.

    Whatever a step says of the number on its way in is dropped first: on the `create` of any order, a
    table's too, and on every change of an order's fields (`set_field`), which the hub never numbers. The
    rest of the step is kept. The day's count goes on from the numbers the day's orders carry
    (`pos.orders.numbers`), so a number that was anybody's to write would be everybody's next number.

    Only what comes in through here is cleared: a screen's steps (`POST /orders/{id}/ops`) and an online
    order, which the hub wrote itself and which says no number. An order of the old POS keeps the old
    POS's number and is not passed through (`pos.oldpos.place`); what a standby holds of its primary's
    orders came with the database.

    The number is taken by the order that is stored, and by nothing else. So two things come back: the
    steps without what they said of the number, and what the log is handed with them
    (`store.append(ops, number=...)`). The log asks that about each operation that is new, inside the step
    that stores it. Taken beforehand, a number went to a `create` the log then did not store: the same call
    arriving twice at once, and one refused for its clock, each left the day a number short
    (docs/counter-mode.md, "Order numbers"). It is None when the batch opens no such order: the log is asked
    for nothing then. What the count has to read first, it reads now (`OrderNumbers.taking`)."""
    out = []
    for op in ops:
        if op.kind in ("create", "set_field") and NUMBER in op.data:
            op = replace(op, data={name: value for name, value in op.data.items() if name != NUMBER})
        out.append(op)
    if not any(_numbered(op) for op in out):
        return out, None
    take = numbers.taking()

    def number(op: Op, conn: Any) -> Op:
        if _numbered(op):
            op = replace(op, data={**op.data, NUMBER: take(conn), "stage": op.data.get("stage") or "new"})
        return op

    return out, number


def _numbered(op: Op) -> bool:
    """Whether an operation opens an order that goes by a number of the day."""
    return op.kind == "create" and op.data.get("order_type", "dine_in") != "dine_in"


def settle_ops(rules: PricingRules, store: OpStore | PgOpStore, ops: list[Op]) -> list[Op]:
    """Write into every `close` the automatic charges its check closes with (`pos.orders.check`): a large
    party's gratuity as the location's list has it today. The closed check keeps them, whatever the list says
    later, so no earlier day's totals move when the owner changes a charge. What a screen says they were is
    dropped; the operations before the close in the same batch count (a party made six, then closed)."""
    if not any(op.kind == "close" for op in ops):
        return ops
    out: list[Op] = []
    states: dict[str, OrderState] = {}
    for op in ops:
        state = states.get(op.order_id)
        if state is None:
            state = states[op.order_id] = store.state(op.order_id)
        if op.kind == "close":
            op = replace(op, data={**op.data, "charges": closing_charges(state, rules)})
        apply(state, op)
        out.append(op)
    return out


def _stamped(hlc: str) -> bool:
    """Whether an operation's stamp reads as one (`wall_ms-counter-node`): one that does not is the screen's
    mistake, and is told so, where reading it later would have been the hub's fault."""
    try:
        stamp = HLC.parse(hlc)
    except ValueError:
        return False
    return 0 <= stamp.wall_ms < 2**62 and 0 <= stamp.counter < 2**31


def pay_ops(ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """A `pay` names its method and an amount above zero; cash may say what was tendered (at least the
    amount). Both are dollars and cents (`pos.money`): infinity, not-a-number and a fraction of a cent are
    no amount. A bad one is refused with its problems; the rest of the batch goes through."""
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        if op.kind != "pay":
            out.append(op)
            continue
        problems = []
        data = op.data
        if not isinstance(data.get("payment_id"), str) or not data["payment_id"]:
            problems.append({"code": "bad_request", "message": "a payment needs its id"})
        method = data.get("method", "cash")
        if not isinstance(method, str) or method not in PAYMENT_METHODS:
            problems.append({"code": "bad_method", "message": f"no payment method called {data.get('method')!r}"})
        amount = money(data.get("amount"))
        if amount is None or amount <= 0:
            problems.append({"code": "bad_value", "message": "an amount above zero, in dollars and cents, is needed"})
        elif data.get("tendered") is not None:
            tendered = money(data["tendered"])
            if tendered is None:
                problems.append({"code": "bad_value", "message": "what was tendered is no amount of money"})
            elif tendered < amount:
                problems.append({"code": "bad_value", "message": "what was tendered is less than the amount"})
        if problems:
            refused.append({"op_id": op.op_id, "error": "invalid_payment", "problems": problems})
            continue
        out.append(in_text(op, "amount", "tendered"))
    return out, refused


def in_text(op: Op, *names: str) -> Op:
    """`op` with each of its amounts that a screen wrote as a number (`10`, `2.5`) written as the log holds
    every amount, in text. It is the same amount: `pos.money` read it, and reads it again from the text."""
    read = {name: money(op.data[name]) for name in names if isinstance(op.data.get(name), int | float)}
    as_text = {name: str(amount) for name, amount in read.items() if amount is not None}
    return replace(op, data={**op.data, **as_text}) if as_text else op


def price_lines(menu: MenuService, store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """Price every new `add_line` a screen sends, and check how many of the dish it says.

    Prices come from the hub's menu, never from a screen: whatever a line says of its own price (`priced`) is
    dropped, and the line is priced from the choices it carries (`request`). A line the menu refuses (a
    required choice missing, an 86'd dish, an unknown id) is left out and reported with its problems; the
    rest of the batch is kept, so a terminal's outbox never loses good operations behind a bad one. What it
    was to take the place of stays on the check (`both_or_neither`).

    Fewer of a dish is no new sale. Two were ordered and made, one goes back, and meanwhile the dish is sold
    out or off the menu: where the menu has no price for it any more, a line that takes its place
    (`replaces`) with the same choices, and no more of it, is that dish at the price it was sold at
    (`_replaced`).

    A line with no choices is no dish of the menu's, and is refused (`no_request`): it would be on the check
    for nothing, or for whatever its screen said. Two kinds of line need none. A dish that came from another
    check (`pos.orders.moves`) keeps the price it was sold at there, whatever the menu says now: the hub
    filled it in from that check. And fewer of a dish the hub wrote itself (an online order's, read as it was
    written), which has no choices to send again. The hub's own dishes never come through here.

    How many of a dish is a whole number from 1 to `MAX_QTY`, on a new line and on a changed one
    (`set_line`); anything else is refused (`bad_qty`)."""
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    placed: dict[tuple[str, Any], dict[str, Any]] = {}  # the dishes this batch has priced so far, by check and line
    off = {(op.order_id, op.data.get("line_id")) for op in ops if op.kind == "void_line"}  # and the ones it takes off

    def refuse(op: Op, code: str, message: str) -> None:
        refused.append({"op_id": op.op_id, "error": "invalid_line", "problems": [{"code": code, "message": message}]})

    for op in ops:
        if op.kind == "set_line" and "qty" in op.data and not good_qty(op.data["qty"]):
            refuse(op, "bad_qty", QTY_WORDS)
            continue
        if op.kind == "add_line" and not carried(op):
            data = {k: v for k, v in op.data.items() if k != "priced"}
            if not good_qty(data.get("qty", 1)):
                refuse(op, "bad_qty", QTY_WORDS)
                continue
            priced, blocking = None, [dict(_NO_CHOICES)]
            if isinstance(data.get("request"), dict):
                priced, blocking = sellable(menu, data["request"], counted_out=False)
            if priced is not None:
                data |= {"priced": priced, "item": priced["name"]}
            elif (was := _replaced(store, placed, off, op)) is not None:
                data |= was
            else:
                refused.append({"op_id": op.op_id, "error": "invalid_line", "problems": blocking})
                continue
            op = replace(op, data=data)
            placed[(op.order_id, data.get("line_id"))] = data
        out.append(op)
    return out, refused


QTY_WORDS = f"How many of a dish is a whole number from 1 to {MAX_QTY}."
_NO_CHOICES = {"code": "no_request", "message": "A dish is rung in from the menu: this one names no choices."}


def _replaced(
    store: OpStore | PgOpStore,
    placed: Mapping[tuple[str, Any], Mapping[str, Any]],
    off: Set[tuple[str, Any]],
    op: Op,
) -> dict[str, Any] | None:
    """What a line the menu has no price for takes over from the dish it replaces on the same check: what it
    is called and the price it was sold at. None when it may not: the line is refused then.

    This is the one road onto a check that the menu does not judge, so it is no wider than what it is for,
    fewer of a dish that is sold already. The dish it replaces is on the check now (or was rung earlier in
    the batch), has a price and the very same choices (or none, as this line: the hub wrote it itself), is
    taken off by this same batch (`off`), and held at least as many. So nothing is ever added this way: not
    more of a dish, not another dish or the same one made another way, not a dish that is off the check
    already, not one beside the dish it names."""
    line_id = op.data.get("replaces")
    if not isinstance(line_id, str) or not line_id or (op.order_id, line_id) not in off:
        return None
    here = placed.get((op.order_id, line_id))
    if here is not None:
        item, priced, request, held = here.get("item"), here.get("priced"), here.get("request"), here.get("qty", 1)
    else:
        state = store.view(op.order_id)
        line = state.lines.get(line_id) if state is not None else None
        if line is None or not line.active:
            return None
        item, priced, request, held = line.item, line.priced, line.request, line.qty
    if not isinstance(priced, dict) or not priced or not same_choices(request, op.data.get("request")):
        return None
    if not good_qty(held) or op.data.get("qty", 1) > held:
        return None
    return {"item": priced.get("name") or item, "priced": priced}


def weighed(
    menu: MenuService, store: OpStore | PgOpStore, rung: Mapping[Dish, Dish | None], ops: list[Op]
) -> tuple[list[Op], list[dict[str, Any]], dict[str, int]]:
    """The batch weighed against the numbers left (`count_ops`), with what follows from that. A change that found
    none left, or that no manager approved, leaves the dish as it was: what the batch says of it after that is said
    of the dish that stayed (`both_or_neither`), and then that is what is weighed. So the numbers it is said to take
    are those of the steps that are stored."""
    refused: list[dict[str, Any]] = []
    while True:
        ops, short, taken = count_ops(menu, store, ops)
        left, beside = both_or_neither(store, rung, ops)
        refused += [*short, *beside]
        if not beside and all(op is said for op, said in zip(ops, left, strict=True)):  # (`==` looks at no data)
            return ops, refused, taken
        ops = hold_ops(store, left)


def with_their_dish(
    store: OpStore | PgOpStore, rung: Mapping[Dish, Dish | None], ops: list[Op]
) -> tuple[list[Op], list[dict[str, Any]]]:
    """What a batch says of a dish it rang in itself (`rung`) and a rule refused: refused with the dish, so
    nothing stays in the log of a dish that did not come. `ops` is the batch as every rule has left it. A
    change to the dish (`set_line`), a comp on it (`discount`) and its being taken off again (`void_line`) are left
    out, each reported with why; before 2026-12-25 they were stored, a change the replay passes over and a take-off
    that left a dish with no name on the check's log. A dish the check holds under that id already is no dish of
    this batch, and what is said of it stands. Nothing is read where every dish of the batch came."""
    never = rung.keys() - rung_in(ops).keys()
    if not never:
        return ops, []
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        named = (op.order_id, op.data.get("line_id"))
        if op.kind in ("set_line", "void_line", "discount") and named in never:
            view = store.view(op.order_id)
            if view is None or named[1] not in view.lines:
                error = "invalid_adjustment" if op.kind == "discount" else "invalid_line"
                refused.append({"op_id": op.op_id, "error": error, "problems": [dict(_DISH_REFUSED)]})
                continue
        kept.append(op)
    return kept, refused


_DISH_REFUSED = {"code": "dish_refused", "message": "That dish was not added to the check."}


WARNINGS: frozenset[str] = frozenset()
"""Problem codes a line may still be sold with; none yet, so every problem stops the sale."""


COUNTED_OUT = "none_left"
"""The menu's problem for a dish whose number left is at zero. It stops a new sale, but a line arriving at
the hub is not judged by it: whether one is left for that line is weighed against what the checks hold
(`pos.orders.counts`), so the last one of a dish can still be changed after it sold out."""


def sellable(
    menu: MenuService, request: dict[str, Any], *, counted_out: bool = True
) -> tuple[dict[str, Any] | None, list[dict[str, Any]]]:
    """The line as the menu prices it now, or None with the problems that stop its sale (a required choice
    missing, an 86'd dish, an id the menu does not know). With `counted_out` false a dish whose number left
    is at zero is priced all the same, and the caller weighs it (`count_ops`)."""
    try:
        priced = menu.priced(request)
        if not counted_out:
            priced["problems"] = [p for p in priced["problems"] if p["code"] != COUNTED_OUT]
        blocking = [p for p in priced["problems"] if p["code"] not in WARNINGS]
    except (KeyError, ValueError, TypeError) as err:
        return None, [{"code": "bad_request", "message": str(err)}]
    return (None, blocking) if blocking else (priced, [])


ADJUSTMENTS = frozenset({"discount", "remove_discount", "charge", "remove_charge"})


def adjusting(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations put a discount or a charge on a check or take one off, and nothing
    otherwise: it is held from reading what the check carries until the batch is stored, so two screens
    that give one check the same discount in the same moment are not both told it stands alone
    (`adjust_ops` judges stacking against the check as it reads it)."""
    return lock if any(op.kind in ADJUSTMENTS for op in ops) else nullcontext()


def adjust_ops(
    rules: PricingRules, tokens: Tokens, store: OpStore | PgOpStore, ops: list[Op], may: May = standard
) -> tuple[list[Op], list[dict[str, Any]]]:
    """Check every new discount and charge against the location's rules before it is stored. A manager's
    approval travels as a token (`approval`, from POST /approvals, good for one order) and is swapped for
    `approved_by`, who it was, so the check and the reports name the manager; nothing a terminal says about
    approval on its own is kept. `may` says whether a role holds the power to approve one (`adjust`) at this
    location: a manager and an owner always, and whoever the location handed it to. An adjustment the rules
    refuse (an unknown reason, over its cap, no manager when one is needed, a second discount on a dish that
    does not stack, a percentage charged twice) is left out and reported with its problems, like a refused
    line; the rest of the batch goes through. The line operations and the charges earlier in the same batch
    count (a terminal back from an outage sends a void and a later discount together)."""
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    active: dict[str, dict[str, dict[str, Any]]] = {}  # order -> live discounts by id, as this batch leaves them
    states: dict[str, OrderState] = {}  # order -> its state, with this batch's line operations so far
    earlier: dict[str, list[Op]] = {}  # this batch's line operations on orders whose state is not loaded yet
    for op in ops:
        # a guest's points (pos.orders.spend) were judged and filled in before this, by the rules of the
        # points and not the location's list of reasons: they go through as they are, and count for no
        # stacking, as any other operation that is none of these
        if op.kind not in ADJUSTMENTS or is_spend(op):
            out.append(op)
            if op.order_id in states:
                apply(states[op.order_id], op)
            else:
                earlier.setdefault(op.order_id, []).append(op)
            continue
        data = {k: v for k, v in op.data.items() if k not in ("approval", "approved_by")}
        grant = tokens.verify(op.data["approval"]) if isinstance(op.data.get("approval"), str) else None
        approved = grant is not None and grant.scope == f"adjust:{op.order_id}" and may(grant.role, "adjust")
        if grant is not None and approved:
            data["approved_by"] = {"staff_id": grant.staff_id, "name": grant.name}
        ident = data.get("discount_id" if op.kind.endswith("discount") else "charge_id")
        if not isinstance(ident, str) or not ident:
            problems = [{"code": "bad_request", "message": f"a {op.kind} needs its id"}]
            refused.append({"op_id": op.op_id, "error": "invalid_adjustment", "problems": problems})
            continue
        if op.order_id not in active:
            # a discount on a dish follows the dish through its edits: stacking is judged on the line that
            # stands for each discounted line now, and a discount whose dish is off the check (removed or
            # voided, nothing in its place) no longer counts
            state = states[op.order_id] = store.state(op.order_id)
            for line_op in earlier.pop(op.order_id, ()):
                apply(state, line_op)
            active[op.order_id] = {
                d.discount_id: {"reason": d.reason, "line_id": _current(state, d.line_id)}
                for d in state.discounts.values()
                if d.active and d.reason != POINTS and _standing(state, d.line_id)
            }
        state = states[op.order_id]
        live = active[op.order_id]
        if op.kind == "remove_discount":
            live.pop(ident, None)
        elif op.kind == "discount" and "from" in op.data:
            # the discount of a dish that came from another check: it was judged when it was given there, and
            # comes along as it is (its reason, what it takes off, who approved it), on that dish alone
            if _brought(state, data):
                continue  # the hub brought it over itself, with the dish, before this call came (pos.orders.moves)
            source = _came_along(store, state, data)
            if source is None or source["reason"] == POINTS:
                # a guest's points traded for the dish stay behind: on the check it came from they were that
                # check's guest's, and they are that guest's again (pos.orders.rewards)
                unknown = {"code": "unknown_source", "message": "That discount is not on the dish as it came over."}
                stays = {"code": REWARD_STAYS, "message": REWARD_WORDS[REWARD_STAYS]}
                problems = [unknown if source is None else stays]
                refused.append({"op_id": op.op_id, "error": "invalid_adjustment", "problems": problems})
                continue
            # who brought it over and whether a hub answered then are the terminal's to say (a check's history
            # tells them); the rest is read from where it comes from
            told: dict[str, Any] = {k: data[k] for k in ("by", "by_id", "offline") if k in data}
            data = {"discount_id": ident, "line_id": data["line_id"], "from": data["from"], **told, **source}
            live[ident] = {"reason": data["reason"], "line_id": data["line_id"]}
            state.discounts[ident] = Discount(discount_id=ident, line_id=data["line_id"], carried_from=data["from"])
        else:
            judged = {**data, "line_id": _current(state, data.get("line_id"))}
            # a dish voided earlier in this batch takes its discount out of the stacking too
            existing = [d for d in live.values() if _standing(state, d["line_id"])]
            if op.kind == "charge":  # (one that was sent again is on the check, and stays the one it is)
                existing = [{"code": code} for code in charges_on(state, rules)] if ident not in state.charges else []
            problems = rules.problems(op.kind, judged, approved=approved, existing=existing)
            if problems:
                refused.append({"op_id": op.op_id, "error": "invalid_adjustment", "problems": problems})
                continue
            if op.kind == "discount":
                live[ident] = {"reason": data.get("reason"), "line_id": judged["line_id"]}
            elif op.kind == "charge":
                data.update(charge_snapshot(rules.charges[str(data["code"])]))
        out.append(in_text(replace(op, data=data), "value"))
        if op.kind.endswith("charge"):
            apply(state, out[-1])  # a charge later in this batch is judged with this one on, or off
    return out, refused


def _came_along(store: OpStore | PgOpStore, state: OrderState, data: dict[str, Any]) -> dict[str, Any] | None:
    """What the discount a `discount` operation says it continues (`from`: order_id, discount_id) reads on the
    check it comes from, to be written on this one: None unless that discount stands there on the very dish
    this operation's line came from, and has not been brought over already."""
    came, line_id = data.get("from"), data.get("line_id")
    line = state.lines.get(line_id) if isinstance(line_id, str) else None
    if not isinstance(came, dict) or line is None or not line.active or line.moved_from is None:
        return None
    order_id, discount_id = came.get("order_id"), came.get("discount_id")
    if not isinstance(order_id, str) or not isinstance(discount_id, str) or order_id != line.moved_from["order_id"]:
        return None
    source = store.view(order_id)
    there = source.discounts.get(discount_id) if source is not None else None
    if source is None or there is None or not there.active or not there.line_id:
        return None
    if source.current_line(there.line_id) != line.moved_from["line_id"]:
        return None
    again = {"order_id": order_id, "discount_id": discount_id}
    if any(d.active and d.carried_from == again for d in state.discounts.values()):
        return None
    data["from"] = again
    return {
        "reason": there.reason,
        "kind": there.kind,
        "value": there.value,
        "note": there.note,
        "applied_by": there.applied_by,
        "approved_by": there.approved_by,
    }


def _brought(state: OrderState, data: dict[str, Any]) -> bool:
    """Whether the hub has brought the discount this operation says it continues over with its dish already."""
    came, line_id = data.get("from"), data.get("line_id")
    given = came.get("discount_id") if isinstance(came, dict) else None
    return isinstance(given, str) and isinstance(line_id, str) and brought_over(line_id, given) in state.discounts


def _current(state: OrderState, line_id: Any) -> str | None:
    return state.current_line(line_id) if isinstance(line_id, str) and line_id else None


def _standing(state: OrderState, line_id: Any) -> bool:
    """Whether a discount on `line_id` still counts: on the whole check, or on a dish still on the check."""
    current = _current(state, line_id)
    if current is None:
        return True
    line = state.lines.get(current)
    return line is not None and line.active


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    adjusting: Lock
    closing: Lock
    holding: Lock
    menu: MenuService
    moving: Lock
    never_came: NeverCame
    numbers: OrderNumbers
    points_of: Callable[..., Any]
    pricing: PricingRules
    seating: Lock
    settings: SettingStore
    spending: Lock
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_order_log(app: FastAPI) -> None:
    """`POST /orders/{order_id}/ops` and `GET /ops`."""
    hub: Needs = app.state
    finishing = Finishing(app)  # stamps the Ready the hub writes where the kitchen finished a to-go order

    def may(role: str, power: str) -> bool:
        """Whether a role holds a power at this location now (`pos/identity/powers.py`)."""
        return holds(powers_of(hub), role, power)

    @app.post(
        "/orders/{order_id}/ops", status_code=202, dependencies=[Depends(few_enough)], responses=gives(Appended, 202)
    )
    def append_ops(order_id: str, ops: list[OpIn]) -> dict[str, Any]:
        store: OpStore | PgOpStore = hub.store
        for op in ops:
            if op.order_id != order_id:
                raise HTTPException(400, f"op {op.op_id} belongs to order {op.order_id}")
            if op.kind not in KINDS:
                raise HTTPException(422, {"error": "unknown_kind", "op_id": op.op_id})
            if op.v > OP_VERSION:
                # a screen updated before its hub: it keeps the operation and asks again (409 is not the
                # hub's word that it can never be taken, as a 422 is), and this hub takes it once updated
                words = "This screen is newer than the hub. Update the hub; nothing rung in here is lost."
                detail = {"error": "newer_op", "op_id": op.op_id, "v": op.v, "reads": OP_VERSION, "message": words}
                raise HTTPException(409, detail)
            if not op.device or not op.hlc.endswith(f"-{op.device}") or not _stamped(op.hlc):
                raise HTTPException(422, {"error": "bad_stamp", "op_id": op.op_id})
        # a log that takes no write just now says so here (503 `not_written`), before the call holds anything
        # for its step or takes a number of the day (`pos.sync.pgstore.Turn.admit`); the log in memory has none
        admit = getattr(store, "admit", None)
        if admit is not None:
            admit()
        hub.menu.refresh()
        # a dish changing checks first: it is filled in from the check it comes from, and keeps its price
        # where an order came from online is the hub's to say (pos.online.place), and so is what Shipday
        # said of it (pos.shipday.follow): a screen's word for either is dropped
        known = {op.op_id for op in ops if op.op_id in store}  # sent again: the log has them already
        fresh = [shipday_word(own_word(op.to_op())) for op in ops if op.op_id not in known]
        # what it says of a changed dish that this hub refused in a call before is said of the dish that stayed
        fresh = hub.never_came.read(store, fresh)
        rung = rung_in(fresh)  # the dishes this batch rings in: what it says of one a rule refuses goes with it
        # each is read against what its kind declares before any rule judges it: a detail nobody can read is
        # left out, an operation whose point cannot be read is refused (pos.api.door)
        fresh, unread = fit_ops(fresh)
        # a check that came from the old DOS POS is changed and paid there, not here (pos.oldpos.gate)
        fresh, refused_old = old_pos_ops(lambda oid: store.state(oid) if store.entry(oid) is not None else None, fresh)
        unread += refused_old
        # who did each is whoever signed in at the screen, where somebody did (docs/security.md, "Who is acting")
        fresh = signed_words(fresh, signed_in(hub))
        # and a batch is judged in the order the log will read it, by its stamps: the order a screen listed
        # it in says nothing (ours list as they stamp), so a void listed ahead of the dish and the `fire` it
        # is stamped after is the void of a sent dish (docs/order-log-integrity.md)
        fresh.sort(key=lambda op: op.sort_key)
        # how a new order rounds to the cent: the location's rule as it is now, written into the `create`
        # it begins with and never changed after (pos.orders.cent_rule), before any rule below reckons a check
        fresh = rule_ops(lambda: hub.settings.get("cent_rounding"), store.state, fresh)
        # a dish goes to one check: who holds it is asked and the batch is stored as one step, so two
        # screens cannot both take it (pos.orders.moves); and whether the kitchen has a dish is asked and
        # the batch stored as one step too, so one screen's fire cannot send what another screen's hold
        # or void is being judged without (pos.orders.on_hold, `holding`)
        with moving(hub.moving, fresh), holding(hub.holding, fresh), seating(hub.seating, fresh):
            # a table one screen saw free and another has opened since gets no second check: the screen is
            # told which check the table has, and opens that one (pos.orders.free_table)
            fresh, refused_tables = free_ops(store, fresh)
            unread += refused_tables
            fresh, refused_moves = carry_ops(store, fresh)
            hub.never_came.note(rung, fresh)  # a dish that is not taken over: the batch may name it further on
            # and a screen that has not seen a dish go, or changed or taken off elsewhere, is told how it stands now
            sent_before = [op.to_op() for op in ops if op.op_id in known]
            fresh, refused_left = left_ops(store, fresh, hub.never_came, sent_before)
            unread += refused_left
            # more of a dish the kitchen has, from a screen that had not seen it sent: the extra ones are a dish
            # rung in, as on a screen that knew, and every rule below judges them as one (pos.orders.more)
            fresh, refused_more = more_ops(store, fresh)
            rung |= rung_in(fresh)
            # only a table's check is coursed: a to-go order's dish and a bar tab's carry no course, and a fire
            # there is for everything (pos.orders.coursed)
            fresh = course_ops(store, fresh)
            # and only a table's check has seats: a bar tab's dish is on none (pos.orders.seated)
            fresh = seat_ops(store, fresh)
            fresh, refused = price_lines(hub.menu, store, fresh)
            # a dish the menu refused was to take another's place: that one stays on the check as it was
            fresh, refused_halves = both_or_neither(store, rung, fresh)
            # a dish on hold: never one the kitchen already has, whatever the stamps say came first
            fresh = hold_ops(store, fresh)
            refused = unread + refused_moves + refused + refused_halves
            fresh, refused_voids = void_ops(lambda: hub.settings.get("voids"), hub.tokens, store, fresh, may)
            refused_voids = refused_more + refused_voids
            # a check marked tax exempt: a manager's PIN, the organisation and its certificate, before any money
            fresh, refused_exemptions = exempt_ops(hub.tokens, store, fresh, may)
            # what goes in the bag with a to-go order: the answer is tidied, or left out when it cannot be read
            fresh, refused_bags = bag_ops(fresh)
            # what the bags of a to-go order are called: tidied the same way
            fresh, refused_names = names_ops(fresh)
            refused_bags += refused_names
            # what a delivery costs: a screen names the band, the hub fills in what that band costs here now
            fresh, refused_fees = fee_ops(lambda: hub.settings.get("delivery_fee"), fresh)
            refused += refused_exemptions + refused_bags + refused_fees
            # The numbers left on counted dishes: weighed, stored and taken off as one step, so two screens cannot
            # both sell the last one. While no dish has a number nothing is held and nothing is read.
            # A guest's points are read and spent as one step too, so two screens cannot both spend them.
            # And a discount is judged against the check and stored as one step, so two screens cannot both
            # give a check the discount that goes on it once.
            # They are let go of before what was taken is taken off, which asks for the lock of the numbers whatever
            # was held here: a batch that came in while no dish had a number, and waited for that lock with these
            # in hand, would wait for ever for one that came in after the first number was typed and waits for these.
            with hub.menu.counting():
                with spending(hub.spending, fresh), adjusting(hub.adjusting, fresh):
                    fresh, refused_counts, taken = weighed(hub.menu, store, rung, fresh)
                    # a guest's points on a check: the hub says what they take off, by the rules of the points
                    fresh, refused_points = spend_ops(
                        lambda: Points.of(hub.settings.get("points")),
                        lambda phone: hub.points_of(phone),
                        hub.taxes,
                        hub.pricing,
                        hub.tokens,
                        store,
                        fresh,
                        may,
                    )
                    fresh, refused_adjustments = adjust_ops(hub.pricing, hub.tokens, store, fresh, may)
                    fresh, refused_payments = pay_ops(fresh)
                    # and nothing is stored of a dish of this batch that a rule above refused: what the batch
                    # said of it is refused with it, and said last, after the dish's own refusal
                    fresh, refused_with = with_their_dish(store, rung, fresh)
                    refused_payments += refused_with
                    refused += refused_voids + refused_counts + refused_points + refused_adjustments + refused_payments
                    # A closed check that takes a dish opens again by itself (the owner, 2026-12-25): whether the
                    # hub holds the check closed is asked and the batch stored as one step, with the hub's own
                    # `reopen` in it, so no dish is left on a closed check with money owed (pos.orders.closed)
                    with closing(hub.closing, fresh):
                        # A dish brought over leaves the check it comes from in this very step, so it is never on
                        # two; and a check is emptied into another only with nothing left on it (pos.orders.moves)
                        fresh, refused_late = let_go(store, fresh)
                        if refused_late:  # (nor does what was to take the place of one take any of the numbers left)
                            _, _, taken = count_ops(hub.menu, store, fresh)
                        fresh, refused_merges = emptied_ops(store, fresh)
                        refused += refused_late + refused_merges
                        # and one that owes nothing takes no second payment: two screens that take the money for
                        # one check are judged here one after the other (pos.orders.paid_once)
                        fresh, refused_paid = paid_ops(hub.taxes, hub.pricing, store, fresh)
                        refused += refused_paid
                        # a check closes with the automatic charges of this day, written down: the hub's word
                        fresh = settle_ops(hub.pricing, store, fresh)
                        # And one with money owed closes only with a manager's PIN and a reason (the owner,
                        # 2026-12-27): asked in the same step, so no dish the closing screen had not seen
                        # leaves the floor unpaid (pos.orders.unpaid)
                        fresh, refused_unpaid = unpaid_ops(
                            lambda: hub.settings.get("voids"), hub.tokens, hub.taxes, hub.pricing, store, fresh, may
                        )
                        refused += refused_unpaid
                        fresh, reopened, shut = reopen_ops(store, fresh)
                        try:
                            # A to-go order's number is the log's to take, in the step that stores the order:
                            # after every rule above and the hub's own `reopen`, and not at all for a batch the
                            # log refuses. (What the count has to read first it reads here; in the database, so
                            # a standby refuses the asking already.)
                            fresh, number = number_orders(hub.numbers, fresh)
                            accepted = store.append(screens_words_off(fresh), owes=FOLLOWS, number=number)
                            hub.never_came.note(rung, accepted)
                        except ClockDriftError as err:
                            raise HTTPException(422, {"error": "clock_drift", "op_id": err.op.op_id}) from err
                        except ReadOnlyError as err:
                            # A standby hub: the terminal moves to the next address and comes back when this one
                            # is promoted.
                            hub.numbers.forget()  # and the day's numbers are the other hub's to give meanwhile
                            raise HTTPException(503, {"error": "read_only"}) from err
                if taken:
                    hub.menu.take(taken)
        # What follows the step (pos.api.owed): two tables put together, and the party seated on the emptied
        # check sits on the one that was kept; the other screens hear of it, before the tickets print; the
        # kitchen's tickets; the text to a customer whose order is ready.
        followed = follow(app, accepted, FOLLOWS)
        # the kitchen's word that finished a to-go order marks it Ready, where the location says so: the hub's
        # own operation, stored and followed after the screen's (docs/kitchen-screens.md, "Ready by itself").
        # Asked of a mark sent again too: the call that brought it first may have failed at the Ready
        readied, also = ready_by_itself(app, finishing, [*accepted, *(op.to_op() for op in ops if op.op_id in known)])
        # a delivery marked Ready: Shipday is told now where the hub tells it
        mark_ready(app, [*accepted, *readied])
        # a step of the hub's own is not one the screen sent (a check opened again is said by itself, and only
        # where there is one; the other half of a move, and a comp that went along with its dish, need no word)
        stored, sent = {op.op_id for op in accepted}, {op.op_id for op in ops}
        reopened = [each for each in reopened if each["op_id"] in stored]
        return {
            "accepted": [op.op_id for op in accepted if op.op_id in sent],
            "cursor": store.cursor,
            "print_jobs": [j.job_id for j in (*followed.jobs, *also.jobs)],
            "texts": [m.as_json() for m in (*followed.texts, *also.texts)],
            "refused": [each for each in refused if each["op_id"] in sent],
            **({"reopened": reopened} if reopened else {}),
            **({"stays_closed": shut} if shut else {}),
        }

    @app.get("/ops", dependencies=[Depends(a_manager)], responses=gives(OpsSince))
    def pull_ops(
        since: int = Query(0, ge=0),
        limit: int = Query(500, ge=1, le=5000),
    ) -> dict[str, Any]:
        """The log as it was written, operation by operation, from a cursor on: every order, with the names,
        numbers and addresses on them. A manager's or an owner's session only (`POST /admin/session`): no
        screen reads this (the hubs copy the log through the database, a screen reads orders), it is there
        for a person checking a failover drill or looking into a fault."""
        store: OpStore | PgOpStore = hub.store
        ops = store.since(since, limit)
        return {"ops": [op_out(op) for op in ops], "cursor": since + len(ops)}
