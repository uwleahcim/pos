"""Voids of dishes the kitchen already has: checked by the hub before they are stored, and reported.

A dish the kitchen has not seen simply comes off the check (the log keeps it as `removed`); nothing here
asks anything for that. The hub only writes into the take-off that the kitchen did not have the dish
(`sent: false`), so that a fire a slow clock stamped before it makes no void of it on a later reading.
Once a dish has been sent, taking it off is money leaving the register after the food was
made, so the location's void rules (`settings.voids`) apply, like the pricing rules apply to a comp:

- the void names a reason from the location's list;
- unless the location lets servers void, a manager approves it on the spot: the terminal asks
  `POST /approvals` (purpose `void`) with the manager's PIN and sends the token it gets as `approval`. The
  hub swaps the token for `approved_by`, who it was; nothing a terminal says about approval itself is kept.

Changing a sent dish is not a void: the terminal voids the line and adds the changed dish in its place
(`replaces`) in one batch, and as long as what takes its place holds as many and is worth as much, nothing
is asked. Fewer of a sent dish goes the same way with a smaller quantity, and that is a void of the
difference; so is a cheaper dish in its place, at the price the hub gave it.

A void the rules refuse is left out and reported with its problems, like a refused discount; the line that
would have taken the dish's place is left out with it, so the check stays as it was.

The same rules judge every other road to a sent dish leaving a check for nothing:

- **Fewer, set on the line.** A `set_line` that leaves fewer of a sent dish is refused (`sent_fewer`): it is
  a void, and goes the way above, with its reason.
- **What took a sent dish's place.** The dish put in a sent one's place is not sent itself until its `fire`
  arrives. Until then it stands for the dish the kitchen made: it comes off, and is changed into fewer or
  into less, only by the void rules, like the dish it stands for (`counts_as_sent`). Its void says so
  (`stood_in`, the hub's word like `sent`), and reads as a void in the reports. And what is put in a sent
  dish's place covers it only if it is a new dish on the check and the batch leaves it as it was rung.
- **The whole check.** A `void_order` on a check with a dish the kitchen has, or with money taken on it,
  names a reason and is approved like the void of a dish. An empty check, or one with nothing sent and
  nothing paid, is voided with nothing asked. The hub's own (a cancelled online order, `pos.online.after`)
  never comes this way.
- **A closed check opened again.** A `reopen` of a closed check is approved the same way (a manager's PIN,
  purpose `void`, unless the location lets servers void); it names no reason. The hub opens a closed check
  again by itself, and asks nobody, when a dish lands on it (`pos.orders.closed`): that `reopen` is the
  hub's own and comes through no screen.

And a check that was voided whole takes no dish, change to a dish, payment, discount or charge after that
(`SHUT`): those are refused (`voided`), so no ticket prints and no money is recorded against a check that is
no sale.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Mapping
from dataclasses import replace
from decimal import Decimal
from typing import TYPE_CHECKING, Any

from ..cleaning import new_id
from ..identity.powers import May, standard
from ..identity.tokens import Grant, Tokens
from ..money import cents, read
from ..sync.oplog import Line, Op, OpStore, OrderState, apply
from .cent_rule import rule_on

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

ZERO = Decimal(0)
HUB_ONLY = ("approval", "approved_by", "reason_name", "sent", "stood_in", "after")
"""What a terminal's `void_line`, `void_order` or `reopen` never brings into the log itself: the token, and
what the hub writes (`after` is in the `reopen` the hub writes by itself, `pos.orders.closed`)."""
JUDGED = frozenset({"void_line", "void_order", "reopen"})
"""The kinds the void rules judge; a `set_line` that says how many is judged too."""
SHUT = frozenset({"add_line", "set_line", "pay", "discount", "charge"})
"""What a check that was voided whole no longer takes."""
SENT_FEWER = {
    "code": "sent_fewer",
    "message": "Fewer of a dish the kitchen has is a void: take them off with a reason.",
}
"""Why a number set on the line of a sent dish is refused, and what the screen is told."""
ON_A_LINE = ("void_line", "set_line")
"""What is said of one dish by its `line_id`: left out with the dish, when the dish itself is left out."""


def void_ops(
    rules: Callable[[], Mapping[str, Any]],
    tokens: Tokens,
    store: OpStore | PgOpStore,
    ops: list[Op],
    may: May = standard,
) -> tuple[list[Op], list[dict[str, Any]]]:
    """Check every new void against the location's void rules before it is stored: of a sent dish, of what
    stands in a sent dish's place, of a whole check, and the opening again of a closed one (see the head of
    this file). `rules` reads them, and is asked only when a batch holds something they judge. `may` says
    whether a role holds the power to approve one (`void`) at this location. The operations earlier in the
    same batch count: a dish added, sent and voided in one batch (a terminal back from an outage) is a sent
    dish. `ops` come in the order of their stamps, the order the log reads them in (`append_ops` sorts what
    a screen lists), so "earlier" here is earlier there. Nothing is read for a batch that holds none of
    these on a check that still stands."""
    judged = any(op.kind in JUDGED or (op.kind == "set_line" and "qty" in op.data) for op in ops)
    gone: set[str] = set()  # the checks voided whole: before this batch, and by it so far
    for order_id in {op.order_id for op in ops if op.kind in SHUT}:
        view = store.view(order_id)
        if view is not None and view.status == "void":
            gone.add(order_id)
    if not judged and not gone:
        return ops, []
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    stays: set[tuple[str, str]] = set()  # (order, line) whose void was refused: nothing takes its place
    dropped: set[tuple[str, Any]] = set()  # (order, line) of the dishes left out with a refused void
    states: dict[str, OrderState] = {}
    current: Mapping[str, Any] | None = None

    def refuse(op: Op, error: str, problems: list[dict[str, str]]) -> None:
        refused.append({"op_id": op.op_id, "error": error, "problems": problems})

    def check(order_id: str) -> OrderState:
        if order_id not in states:
            states[order_id] = store.state(order_id)
        return states[order_id]

    # What this batch puts in a dish's place. `stands_for`: (order, new line) -> the line it replaces.
    # `in_place`: (order, replaced line) -> how many the new line holds and what they come to. A line covers
    # the dish it replaces only if it is a new dish on the check (under a name the check already holds, or
    # one the batch rings twice, nothing is added), and only while the batch leaves it as it was rung:
    # taken off again or made fewer further down, it covers nothing (see the loop). Nor does one the batch
    # takes off before it rings it (`early`): the log reads a dish taken off ahead of itself as one that
    # never came (the void wins, `pos.sync.oplog.apply`), and no terminal takes off a dish it has not rung.
    rung: dict[tuple[str, Any], int] = {}
    for op in ops:
        if op.kind == "add_line":
            rung[(op.order_id, op.data.get("line_id"))] = rung.get((op.order_id, op.data.get("line_id")), 0) + 1
    stands_for: dict[tuple[str, Any], str] = {}
    in_place: dict[tuple[str, str], tuple[int, Decimal]] = {}
    early: set[tuple[str, Any]] = set()
    for op in ops:
        new = (op.order_id, op.data.get("line_id"))
        if op.kind == "void_line":
            early.add(new)
        elif op.kind == "add_line" and isinstance(op.data.get("replaces"), str):
            stands_for.setdefault(new, op.data["replaces"])
            fresh = rung[new] == 1 and isinstance(new[1], str) and new[1] not in check(op.order_id).lines
            if fresh and new not in early:
                qty = _qty(op.data.get("qty", 1))
                in_place[(op.order_id, op.data["replaces"])] = (qty, _worth(op.data.get("priced"), qty))

    for op in ops:
        if op.order_id in gone and op.kind in SHUT:
            refuse(op, "order_voided", [dict(_VOIDED)])
            continue
        named = (op.order_id, op.data.get("line_id"))
        if op.kind in ON_A_LINE and named in dropped:
            refuse(op, "invalid_line", [dict(_VOID_REFUSED)])
            continue
        if named in stands_for and (op.kind == "void_line" or (op.kind == "set_line" and "qty" in op.data)):
            # what was to stand in a dish's place is taken off, or changed in number, by this same batch:
            # it covers nothing from here on. (After the dish it replaces is voided it stands for that dish
            # and is judged like it, below; before, it comes off freely and the dish then needs its own word.)
            in_place.pop((op.order_id, stands_for[named]), None)
        state = check(op.order_id)
        if op.kind == "void_line":
            data = {k: v for k, v in op.data.items() if k not in HUB_ONLY}
            line_id = data.get("line_id")
            line = state.lines.get(line_id) if isinstance(line_id, str) else None
            sent = line is not None and line.active and counts_as_sent(state, line)
            if (
                sent
                and line is not None  # what was sent is a dish on the check, by an id in words:
                and isinstance(line_id, str)  # said again for whoever reads the types
                and not _covered(in_place.get((op.order_id, line_id)), line)
            ):
                if current is None:
                    current = rules()
                problems = _problems(current, tokens, op, data, may)
                if problems:
                    refuse(op, "invalid_void", problems)
                    stays.add((op.order_id, line_id))
                    continue
            if sent and line is not None:
                # the kitchen has this dish now, as the hub reads the check: said in the log, so the void
                # is one wherever a slow clock's stamp puts it on a later reading (`pos.sync.oplog.apply`).
                # A dish that stands in a sent one's place and was never sent itself is said to be that:
                # a void for the register and the reports, and nothing the kitchen ever had
                data["sent" if line.fired_at is not None else "stood_in"] = True
            elif line is not None and line.active:
                # and it does not have this one: said too, so a fire that a slow clock stamped before this
                # and that is stored after it does not make of a dish taken off the void of a sent one
                data["sent"] = False
            op = replace(op, data=data)
        elif op.kind == "set_line" and "qty" in op.data:
            line = state.lines.get(op.data["line_id"]) if isinstance(op.data.get("line_id"), str) else None
            if line is not None and line.active and counts_as_sent(state, line) and _qty(op.data["qty"]) < line.qty:
                refuse(op, "invalid_void", [dict(SENT_FEWER)])
                continue
        elif op.kind == "void_order":
            data = {k: v for k, v in op.data.items() if k not in HUB_ONLY}
            if state.status != "void" and _costs(state):
                if current is None:
                    current = rules()
                problems = _problems(current, tokens, op, data, may, what="a check the kitchen or the till has seen")
                if problems:
                    refuse(op, "invalid_void", problems)
                    continue
            op = replace(op, data=data)
        elif op.kind == "reopen":
            data = {k: v for k, v in op.data.items() if k not in HUB_ONLY}
            if state.status == "closed":
                if current is None:
                    current = rules()
                grant = grant_of(tokens, op, may)
                if current.get("approval", "manager") != "none" and grant is None:
                    message = "Opening a closed check again needs a manager's PIN."
                    refuse(op, "invalid_reopen", [{"code": "needs_approval", "message": message}])
                    continue
                if grant is not None:
                    data["approved_by"] = {"staff_id": grant.staff_id, "name": grant.name}
            op = replace(op, data=data)
        elif op.kind == "add_line" and (op.order_id, op.data.get("replaces")) in stays:
            refuse(op, "invalid_line", [dict(_VOID_REFUSED)])
            dropped.add(named)
            continue
        apply(state, op)
        kept.append(op)
        if state.status == "void":
            gone.add(op.order_id)
    # sent ahead of the void it goes with (no terminal of ours does): it comes out all the same, and with
    # it whatever the batch had already said of that line; so does what the batch said of a dish before
    # the dish itself was left out, so nothing stays in the log of a dish that never came
    ahead = dropped | {
        (op.order_id, op.data.get("line_id"))
        for op in kept
        if op.kind == "add_line" and (op.order_id, op.data.get("replaces")) in stays
    }
    for op in [op for op in kept if (op.order_id, op.data.get("line_id")) in ahead]:
        if op.kind == "add_line" or op.kind in ON_A_LINE:
            kept.remove(op)
            refuse(op, "invalid_line", [dict(_VOID_REFUSED)])
    return kept, refused


_VOID_REFUSED = {"code": "void_refused", "message": "the dish this one replaces could not be voided"}
_VOIDED = {"code": "voided", "message": "This check was voided: nothing more goes on it."}


def counts_as_sent(state: OrderState, line: Line) -> bool:
    """Whether taking this dish off is taking off a dish the kitchen has: it was sent, or it stands in the
    place of one that was (it replaces a dish voided after it was sent, itself or through others put in
    that dish's place and never sent). The kitchen made the dish it stands for, so until its own `fire` it is
    worth that dish to the register."""
    seen: set[str] = set()
    while line.fired_at is None:
        was = state.lines.get(line.replaces) if line.replaces else None
        if was is None or was.line_id in seen:
            return False
        if was.fired_at is not None:
            return was.status == "void"
        seen.add(line.line_id)
        line = was
    return True


def _covered(placed: tuple[int, Decimal] | None, line: Line) -> bool:
    """Whether what this batch puts in a dish's place makes taking the dish off no void: as many, and worth
    as much at the price the hub gave them."""
    if placed is None:
        return False
    qty, worth = placed
    return qty >= line.qty and worth >= _worth(line.priced, line.qty)


def _costs(state: OrderState) -> bool:
    """Whether voiding this check whole takes something off the register: a dish the kitchen has is on it,
    or money was taken on it."""
    return bool(state.payments) or any(line.active and counts_as_sent(state, line) for line in state.lines.values())


def _worth(priced: Any, qty: int) -> Decimal:
    """What `qty` of a dish come to at the price it carries; nothing for one with no price that can be read."""
    return read(priced.get("unit_price", "0")) * qty if isinstance(priced, Mapping) else ZERO


def grant_of(tokens: Tokens, op: Op, may: May) -> Grant | None:
    """The approval an operation carries, when it is one for a void on this very check by somebody who may
    approve one; None for anything else. (A check closed with money owed asks for the same one:
    `pos.orders.unpaid`.)"""
    return granted(tokens, op.data.get("approval"), op.order_id, may)


def granted(tokens: Tokens, token: Any, order_id: str, may: May) -> Grant | None:
    """Whose approval of a void on this order `token` is; None for one of another order or another purpose, of
    somebody who may not approve one, and for what is no token."""
    grant = tokens.verify(token) if isinstance(token, str) else None
    approved = grant is not None and grant.scope == f"void:{order_id}" and may(grant.role, "void")
    return grant if approved else None


def _problems(
    rules: Mapping[str, Any],
    tokens: Tokens,
    op: Op,
    data: dict[str, Any],
    may: May,
    what: str = "a sent dish",
) -> list[dict[str, str]]:
    """What stops this void of `what`; when nothing does, `data` gains what the hub adds to it: the reason's
    name as the location has it now and, when a manager approved, who."""
    problems = []
    reason = next((r for r in rules.get("reasons", ()) if r.get("id") == data.get("reason")), None)
    if reason is None:
        problems.append({"code": "unknown_reason", "message": f"a void of {what} needs a reason from the list"})
    grant = grant_of(tokens, op, may)
    if rules.get("approval", "manager") != "none" and grant is None:
        problems.append({"code": "needs_approval", "message": f"a void of {what} needs a manager's PIN"})
    if problems:
        return problems
    if reason is not None:
        data["reason_name"] = str(reason.get("name") or "")
    if grant is not None:
        data["approved_by"] = {"staff_id": grant.staff_id, "name": grant.name}
    return []


def _qty(value: Any) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def void_rows(state: OrderState, since: int = 0) -> list[dict[str, Any]]:
    """The voids of sent dishes on one order, for the report: the dish, how many of it and what they were
    worth, why, who voided and who approved, and when (`at_ms`; only those at or after `since`). Fewer of a
    dish counts the difference; a changed dish (as many sent again in its place) is not a void. A void made
    before reasons were asked has neither a reason nor an approver."""
    replaced_by: dict[str, Line] = {}
    for line in state.ordered_lines():
        if line.replaces:
            replaced_by.setdefault(line.replaces, line)
    rows = []
    for line in state.ordered_lines():
        if line.status != "void":
            continue
        again = replaced_by.get(line.line_id)
        qty = line.qty - (again.qty if again is not None else 0)
        voided = line.voided or {}
        at_ms = int(voided.get("at_ms") or 0)
        if qty <= 0 or at_ms < since:
            continue
        priced = line.priced or {}
        unit = read(priced.get("unit_price", "0"))
        rows.append(
            {
                "order_id": state.order_id,
                "table": state.fields.get("table"),
                "order_no": state.fields.get("order_no"),
                "line_id": line.line_id,
                "item": priced.get("name") or line.item,
                "qty": qty,
                "amount": str(cents(unit * qty, rule_on(state.fields))),  # as its check rounds
                "reason": voided.get("reason"),
                "reason_name": voided.get("reason_name") or "",
                "by": voided.get("by") or "",
                "by_id": voided.get("by_id"),
                "approved_by": voided.get("approved_by"),
                "at_ms": at_ms,
            }
        )
    return rows


# --- its setting, as a manager may set it -------------------------------------------------------------------------

STANDARD_VOID_REASONS = [
    {"id": "guest-changed-mind", "name": "Guest changed mind"},
    {"id": "rung-in-wrong", "name": "Rung in wrong"},
    {"id": "kitchen-error", "name": "Kitchen error"},
    {"id": "out-of-stock", "name": "Out of stock"},
]
STANDARD_UNPAID_REASONS = [
    {"id": "left", "name": "Left without paying"},
    {"id": "pays-later", "name": "Pays later"},
    {"id": "other", "name": "Other"},
]
"""Why a check is closed with money owed (`pos.orders.unpaid`), to start with. One that was paid at another
machine is no such check: that is a payment (`pay`, `elsewhere`), and dishes on the house are a comp."""
VOID_APPROVALS = ("manager", "none")
"""Who stands behind a void of a sent dish: a manager's PIN on the spot, or nobody beyond the reason."""
VOID_REASON_ID = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
VOID_REASON_NAME_MAX = 40
VOID_REASONS_MAX = 12
"""A screenful of buttons on a phone: the person voiding picks one at a glance."""
VOID_WORDS = frozenset({"void", "fewer", "changed"})
"""What a `void_line` said in place of a reason before reasons were asked, and what the void half of an edit
still says (`changed`): never a reason's id, so the reports can tell them apart."""
DEFAULT_VOIDS: dict[str, Any] = {
    "approval": "manager",
    "reasons": STANDARD_VOID_REASONS,
    "unpaid_reasons": STANDARD_UNPAID_REASONS,
}
"""The `voids` setting to start with."""


def clean_voids(data: Mapping[str, Any]) -> dict[str, Any]:
    """The void rules as the app may set them, checked: `approval` (`manager` or `none`), `reasons`, what the
    person voiding picks from, and `unpaid_reasons`, what a manager picks from when a check is closed with
    money owed (the ones to start with where nothing is said of them). Raises ValueError on a bad value."""
    approval = data.get("approval", "manager")
    if approval not in VOID_APPROVALS:
        raise ValueError("approval must be manager or none")
    unpaid = data.get("unpaid_reasons")
    return {
        "approval": approval,
        "reasons": _reasons(data.get("reasons") or [], "voids need"),
        "unpaid_reasons": _reasons(
            STANDARD_UNPAID_REASONS if unpaid is None else unpaid, "closing a check with money owed needs"
        ),
    }


def _reasons(raw: Any, needs: str) -> list[dict[str, str]]:
    """One of the lists, checked: `{id, name}` in the order the screen shows them, at least one (`needs` is who
    needs it). A reason without an id is new on the screen and gets one from its name; ids never change
    after that, since the order log carries them."""
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("reasons must be a list of {id, name}")
    if not raw:
        raise ValueError(f"{needs} at least one reason to pick from")
    if len(raw) > VOID_REASONS_MAX:
        raise ValueError(f"at most {VOID_REASONS_MAX} reasons, so they fit one screen")
    names: set[str] = set()
    taken: set[str] = set(VOID_WORDS)
    for entry in raw:
        name = str(entry.get("name") or "").strip()
        if not name:
            raise ValueError("every reason needs a name")
        if len(name) > VOID_REASON_NAME_MAX:
            raise ValueError(f"a reason is at most {VOID_REASON_NAME_MAX} characters")
        if name.casefold() in names:
            raise ValueError(f"the reason {name!r} is listed twice")
        names.add(name.casefold())
        ident = entry.get("id")
        if ident not in (None, ""):
            if not isinstance(ident, str) or not VOID_REASON_ID.match(ident):
                raise ValueError(f"a reason id is letters, digits, - or _, not {ident!r}")
            if ident in VOID_WORDS:
                raise ValueError(f"the reason id {ident!r} is taken")
            if ident in taken:
                raise ValueError(f"the reason id {ident!r} is listed twice")
            taken.add(ident)
    reasons: list[dict[str, str]] = []
    for entry in raw:
        ident = entry.get("id")
        if ident in (None, ""):
            ident = new_id(str(entry["name"]), taken, "reason")
            taken.add(ident)
        reasons.append({"id": str(ident), "name": str(entry["name"]).strip()})
    return reasons
