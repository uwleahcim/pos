"""A dish going from one check to another: checked by the hub before it is stored.

Tables merge, a guest joins another party, a drink was rung in on the wrong table. The dish is not voided
and rung in again: it goes over as it is, and the log of both checks says so.

A move is two operations, one on each check:

1. the check that takes the dish: an `add_line` that names where the dish comes from
   (`from: {order_id, line_id}`). The hub fills in the dish itself from the check it comes from: what it is,
   how many, its choices, its note, its course, the price it was sold at and who rang it in. A terminal
   says only where it goes (seat, place on the check). A dish the kitchen already has arrives as sent
   (`sent`, the stamp it went at), so no fire sends it a second time and nothing prints for it;
2. the check that lets it go: a `move_line` that names where the dish went (`to: {order_id, line_id}`).

**The dish is on one check at every moment.** The hub writes the second itself, in the step that stores the
first (`let_go`): by whoever moved the dish, at the same stamp. Until 2026-12-28 it waited for the terminal's
own `move_line`, which comes in a call of its own, and between the two the dish was on both checks. A course
fired on the old check in that moment cooked it twice, taken off there it stayed on the new one, and two
checks each merged into the other were both closed with nobody charged (the shift test of 2026-12-25). The
terminals still send theirs, for a hub from before and for what they show themselves meanwhile: where the hub
has done it already there is nothing to store. In a log from before, where only the first half was stored,
it is stored as it always was, and only when the dish is on the other check, come from this very line.

So a dish never leaves a check without arriving on another: it cannot be made to vanish by moving it. One
that is no longer on the check it was to come from (someone voided it meanwhile) is not taken over, nor is one
whose check was paid and closed while the step was on its way.

**A screen that has not seen it go** still shows the dish on the old check. What it says of it there (taken
off, more of it, a note, a comp, changed for another) reached nothing that anybody pays for or cooks, and
nobody was told. It is refused with where the dish is now (`left_ops`).

**A check is emptied into another when nothing is left on it** (`emptied_ops`). A merge is every dish of a
check moved, then `merged_into` and a `close`. With a dish still on the check (rung in meanwhile, or come
from the other check, which was merged into this one in the same moment) both are refused: it stays open and
on the map, with that dish.

A comp or a discount on the dish comes along: a `discount` on the new line that names the one it continues
(`from: {order_id, discount_id}`), see `pos.api.ops.adjust_ops`. The terminal says those it knew of, the hub any
that another screen gave a moment before (`_what_is_on_it`). The number left of a counted dish
(`pos.orders.counts`) does not move: the dish was sold once.

The kitchen is told nothing by these two operations. What it does hear, when food on its way changes table,
is the MOVED slip (`pos.printing.service`).
"""

from __future__ import annotations

from collections.abc import Sequence
from contextlib import AbstractContextManager, nullcontext
from dataclasses import replace
from typing import TYPE_CHECKING, Any

from ..sync.oplog import LINE_FIELDS, Line, Op, OpStore, OrderState, apply, table_in_words, whole_number
from .check import POINTS
from .history import dish_name
from .voids import counts_as_sent

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

CARRIED = ("item", "qty", "note", "course", "request", "priced", "by", "by_id", "went_with")
"""What a dish keeps when it changes checks, read from the check it comes from, never from the terminal."""


def carried(op: Op) -> bool:
    """Whether this operation only passes a dish (or its discount) from one check to another: an `add_line`
    or a `discount` the hub has checked against where it comes from, or a `move_line`."""
    return op.kind == "move_line" or (op.kind in ("add_line", "discount") and isinstance(op.data.get("from"), dict))


def carry_ops(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """Check every dish changing checks in a batch. An `add_line` that names where it comes from is filled
    in from there; one that names a check or dish this hub does not know, or a dish no longer on its check,
    is left out and reported, like a line the menu refuses. A `move_line` is left out and reported unless
    its dish is on the other check. The rest of the batch goes through.

    A dish goes to one check. The caller holds one lock from here until the batch is stored (`moving`), so of
    two screens asking in the same moment one is told that it is no longer there (`gone`). In a log from
    before 2026-12-28 a dish may be on both checks, half way through a move: a second check that asks for it
    then is told it is taken (`taken`), as is one that asks for it twice in a batch. And a check that is closed
    or voided gives up no dish (`not_open`): what was paid for stays where it was paid. Nor does a dish
    that stands in the place of a sent one leave before it is sent itself (`not_sent`, `pos.orders.voids`)."""
    if not any(op.kind == "move_line" or "from" in op.data for op in ops):
        return ops, []
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    seen: dict[str, OrderState | None] = {}
    arriving: set[tuple[str, str, str, str]] = set()  # (to order, to line, from order, from line) in this batch
    took: set[tuple[str, str]] = set()  # the dishes (order, line) this batch has taken from their checks

    def order(order_id: str) -> OrderState | None:
        if order_id not in seen:
            seen[order_id] = store.view(order_id)  # shared: read, never changed
        return seen[order_id]

    def refuse(op: Op, error: str, code: str, message: str) -> None:
        refused.append({"op_id": op.op_id, "error": error, "problems": [{"code": code, "message": message}]})

    told = {_along(op) for op in ops}  # the comps and discounts the terminal brings over itself
    for op in ops:
        if op.kind == "add_line" and "from" in op.data:
            came = _where(op.data.get("from"))
            source = order(came[0]) if came is not None and came[0] != op.order_id else None
            line = source.lines.get(came[1]) if source is not None and came is not None else None
            if came is None or source is None or line is None or line.added_at is None:
                refuse(op, "invalid_line", "unknown_source", "The check that dish was to come from is not known here.")
                continue
            here = (op.order_id, str(op.data.get("line_id")))
            if _where(line.moved_to) == here:
                continue  # it is there by this very step: the same call twice, in the same instant
            if (stays := _stays(source, line)) is not None:
                refuse(op, "invalid_line", *stays)
                continue
            if line.fired_at is None and counts_as_sent(source, line):
                # it stands in the place of a dish the kitchen made and has not been sent itself: on
                # another check nothing would say so, and it would come off there with nothing asked
                refuse(op, "invalid_line", "not_sent", "Send that dish to the kitchen before it changes checks.")
                continue
            if came in took or _holders(store, came, line) - {here}:
                refuse(op, "invalid_line", "taken", "That dish is already going to another check.")
                continue
            took.add(came)
            data = {k: v for k, v in op.data.items() if k not in CARRIED and k not in ("sent", "done")}
            data.update({name: getattr(line, name) for name in CARRIED})
            table = source.fields.get("table")
            data["from"] = {
                "order_id": came[0],
                "line_id": came[1],
                **({"table": str(table)} if table else {}),
                # a bar tab has no table: its dishes say whose tab they were rung in on
                **({"tab": source.tab_name} if source.is_tab else {}),
            }
            if line.fired_at is not None:
                data["sent"] = str(line.fired_at)
                if line.done:
                    data["done"] = dict(line.done)  # what its stations had made stays made
            arriving.add((op.order_id, str(op.data.get("line_id")), *came))
            out.append(replace(op, data=data))
            out.extend(each for each in _what_is_on_it(source, came, op) if _along(each) not in told)
            continue
        elif op.kind == "move_line":
            to = _where(op.data.get("to"))
            line_id = op.data.get("line_id")
            here_too = order(op.order_id)
            left = here_too.lines.get(line_id) if here_too is not None and isinstance(line_id, str) else None
            if to is not None and left is not None and _where(left.moved_to) == to:
                continue  # the hub let it go when the other check took it (`let_go`)
            there = None
            if to is not None and isinstance(line_id, str):
                other = order(to[0])
                there = other.lines.get(to[1]) if other is not None else None
                origin = there.moved_from if there is not None else None
                arrived = origin is not None and (origin["order_id"], origin["line_id"]) == (op.order_id, line_id)
                if not arrived and (*to, op.order_id, line_id) not in arriving:
                    to = None
            if to is None or not isinstance(line_id, str):
                refuse(
                    op,
                    "invalid_move",
                    "not_arrived",
                    "The dish did not reach the other check, so it stays on this one.",
                )
                continue
        out.append(op)
    return out, refused


def _what_is_on_it(source: OrderState, came: tuple[str, str], op: Op) -> list[Op]:
    """The comps and discounts on a dish that goes to another check, as the hub brings them over itself: each a
    `discount` that names the one it continues, by whoever moves the dish, for `pos.api.ops.adjust_ops` to fill in.
    A terminal says them too, those it knew of. One that another screen gave a moment before is on the dish all the
    same. A guest's points stay behind (`pos.orders.rewards`)."""
    return [
        Op(
            f"{op.op_id}:{given.discount_id}",
            op.order_id,
            op.hlc,
            op.device,
            "discount",
            {
                "discount_id": brought_over(str(op.data["line_id"]), given.discount_id),
                "line_id": op.data["line_id"],
                "from": {"order_id": came[0], "discount_id": given.discount_id},
                **_mover(op),
            },
        )
        for given in source.discounts.values()
        if given.active and given.line_id and given.reason != POINTS and source.current_line(given.line_id) == came[1]
    ]


def brought_over(line_id: str, discount_id: str) -> str:
    """The id a discount has on the check it comes to when the hub brings it over with its dish."""
    return f"{line_id}:{discount_id}"


def _along(op: Op) -> tuple[str, ...] | None:
    """The discount this operation brings over from another check (the dish it goes on here, its check there and its
    id); None for any other step."""
    came = op.data.get("from") if op.kind == "discount" else None
    if not isinstance(came, dict):
        return None
    return str(op.data.get("line_id")), str(came.get("order_id")), str(came.get("discount_id"))


def _mover(op: Op) -> dict[str, Any]:
    """Who moved the dish this `add_line` brings, as the hub's own steps beside it say it."""
    who = {"by": op.data.get("moved_by"), "by_id": op.data.get("moved_by_id"), "offline": op.data.get("offline")}
    return {key: value for key, value in who.items() if value is not None}


def _stays(source: OrderState, line: Line) -> tuple[str, str] | None:
    """Why a dish cannot leave this check as it stands now (a code, and the words for the screen); None when it
    can."""
    if not line.active:
        return "gone", "That dish is no longer on the check it was to come from."
    if source.status != "open":
        return "not_open", "That check is closed: its dishes stay on it."
    return None


ABOUT_A_DISH = {
    "set_line": "line_id",
    "void_line": "line_id",
    "add_line": "replaces",
    "discount": "line_id",
    "remove_discount": "discount_id",
}
"""The steps that say something of a dish on the check already, and what each names it by (a discount that is
taken off names itself: the dish is the one it was given on)."""


def left_ops(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` without what a screen says of a dish that has left the check for another: taken off, changed in
    any way, comped or its comp taken off (what the other check's guest pays goes by that check), or changed
    for another dish (`replaces`), which would be cooked and charged beside it. Each is refused with where the
    dish is now. Its place in the list alone (`rank`) is passed over: a drag moves the lines around it down,
    and that one is not among them."""
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    views: dict[str, OrderState | None] = {}  # each check as the hub holds it, read once
    for op in ops:
        about = op.data.get(ABOUT_A_DISH[op.kind]) if op.kind in ABOUT_A_DISH else None
        if not isinstance(about, str) or (op.kind == "set_line" and LINE_FIELDS & op.data.keys() == {"rank"}):
            kept.append(op)
            continue
        if op.order_id not in views:
            views[op.order_id] = store.view(op.order_id)
        view = views[op.order_id]
        line = _spoken_of(view, op.kind, about) if view is not None else None
        if line is None or not line.moved:
            kept.append(op)
            continue
        problem = {"code": "moved_away", "message": f"That dish went to {_whereabouts(store, line)}. Change it there."}
        error = "invalid_adjustment" if op.kind.endswith("discount") else "invalid_line"
        refused.append({"op_id": op.op_id, "error": error, "problems": [problem]})
    return kept, refused


def _spoken_of(view: OrderState, kind: str, name: str) -> Line | None:
    """The dish a step of `ABOUT_A_DISH` is about. A discount goes with its dish through every change to it."""
    if kind == "remove_discount":
        given = view.discounts.get(name)
        name = given.line_id if given is not None and given.line_id else ""
    return view.lines.get(view.current_line(name) if kind.endswith("discount") else name)


def _whereabouts(store: OpStore | PgOpStore, line: Line) -> str:
    """The check a dish is on now, in the words a screen calls it by, through as many moves as it made."""
    met: set[tuple[str, str]] = set()
    where = _where(line.moved_to)
    state: OrderState | None = None
    while where is not None and where not in met:
        met.add(where)
        state = store.view(where[0])
        there = state.lines.get(where[1]) if state is not None else None
        where = _where(there.moved_to) if there is not None else None
    if state is None:
        return "another check"
    if table := table_in_words(state.fields):
        return f"table {table}"
    if state.tab_name:
        return f"{state.tab_name}'s tab"
    number = whole_number(state.fields, "order_no")
    return f"order #{number}" if number is not None else "another check"


def let_go(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` with the other half of every dish they bring over: the hub's own `move_line` on the check the dish
    comes from, by whoever moved it and at the stamp of the half it belongs to. `ops` are what every other rule
    left of the batch, in the order of their stamps.

    A dish leaves only as it arrives. One whose check was closed since `carry_ops` read it (`pos.orders.closed`,
    `closing`, is held from here until the batch is stored) stays there, paid for, and so does one the new check
    does not get: it has a dish under that name already, or had it taken off before it came. It is refused, and
    with it what the batch says of the dish. Nothing is read for a batch that brings none."""
    if not any(_takes(op) for op in ops):
        return ops, []
    out: list[Op] = []
    refused: list[dict[str, Any]] = []
    states: dict[str, OrderState] = {}
    never: set[tuple[str, Any]] = set()  # the dishes that do not come after all

    def refuse(op: Op, code: str, message: str) -> None:
        refused.append({"op_id": op.op_id, "error": "invalid_line", "problems": [{"code": code, "message": message}]})

    for op in ops:
        state = states.get(op.order_id)
        if state is None:
            state = states[op.order_id] = store.state(op.order_id)
        named = (op.order_id, op.data.get("line_id"))
        if named in never and op.kind in ("set_line", "void_line", "discount"):
            refuse(op, "dish_refused", "That dish was not added to the check.")
            continue
        came = _where(op.data.get("from")) if _takes(op) else None
        if came is None:
            _read(state, op)
            out.append(op)
            continue
        source = store.view(came[0])
        line = source.lines.get(came[1]) if source is not None else None
        stays = _stays(source, line) if source is not None and line is not None else None
        if stays is None:
            _read(state, op)
            there = state.lines.get(op.data["line_id"])
            if there is None or not there.active or there.added_at != op.hlc or _where(there.moved_from) != came:
                stays = "not_arrived", "The dish did not reach the other check, so it stays on this one."
        if stays is not None:
            never.add(named)
            refuse(op, *stays)
            continue
        out.append(op)
        data = {"line_id": came[1], "to": {"order_id": op.order_id, "line_id": op.data["line_id"]}, **_mover(op)}
        out.append(Op(f"{op.op_id}:let-go", came[0], op.hlc, op.device, "move_line", data))
    return out, refused


def emptied_ops(store: OpStore | PgOpStore, ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` without the end of a merge (`merged_into`, and the `close` beside it) on a check that still has a
    dish on it when the batch is done. It stays open with that dish, and the screen is told which. The caller
    holds `closing` (`pos.orders.closed`) from here until the batch is stored, so no dish comes in between."""
    merging = {op.order_id for op in ops if op.kind == "set_field" and op.data.get("merged_into")}
    left: dict[str, str] = {}
    for order_id in merging:
        state = store.state(order_id)
        for op in ops:
            if op.order_id == order_id:
                _read(state, op)
        names = [dish_name(line) for line in state.ordered_lines() if line.active]
        if names:
            more = f" and {len(names) - 1} more" if len(names) > 1 else ""
            left[order_id] = f"{names[0]}{more} is still on this check, so it stays open. Put them together again."
    if not left:
        return ops, []
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        if op.order_id in left and (op.kind == "close" or (op.kind == "set_field" and op.data.get("merged_into"))):
            problem = {"code": "dishes_left", "message": left[op.order_id]}
            refused.append({"op_id": op.op_id, "error": "invalid_move", "problems": [problem]})
        else:
            kept.append(op)
    return kept, refused


def _takes(op: Op) -> bool:
    """Whether this operation brings a dish over from another check."""
    return op.kind == "add_line" and isinstance(op.data.get("from"), dict)


def _read(state: OrderState, op: Op) -> None:
    try:
        apply(state, op)
    except (KeyError, TypeError, ValueError):
        pass  # an operation the replay cannot read changes nothing here either


DAY_MS = 24 * 60 * 60 * 1000


def _holders(store: OpStore | PgOpStore, came: tuple[str, str], line: Line) -> set[tuple[str, str]]:
    """The checks' lines (order, line) that hold the dish `came` names now: active lines that say they came
    from it, on a check that is not voided. Only a check that changed since the dish was rung in can hold
    it (a day is allowed for a screen whose clock runs slow), so the search stays the size of a shift."""
    since = (line.added_at.wall_ms if line.added_at is not None else 0) - DAY_MS
    holders: set[tuple[str, str]] = set()
    for state in store.views(store.index(active_since=max(since, 0))):
        if state.status == "void":
            continue
        for other in state.lines.values():
            origin = other.moved_from
            if other.active and origin is not None and (origin["order_id"], origin["line_id"]) == came:
                holders.add((state.order_id, other.line_id))
    return holders


def moving(lock: AbstractContextManager[Any], ops: Sequence[Op]) -> AbstractContextManager[Any]:
    """`lock` where these operations bring a dish over from another check, or say something of a dish that may be
    on its way to one, and nothing otherwise: it is held from asking where the dish is until the batch is stored.
    So two checks cannot both take it, and what another screen says of it in that moment goes along with it or is
    answered with where it went (`left_ops`)."""
    held = any((op.kind == "add_line" and "from" in op.data) or ABOUT_A_DISH.get(op.kind) in op.data for op in ops)
    return lock if held else nullcontext()


def _where(value: Any) -> tuple[str, str] | None:
    """The check and the dish on it an operation names (`order_id`, `line_id`), or None when it names none."""
    if not isinstance(value, dict):
        return None
    order_id, line_id = value.get("order_id"), value.get("line_id")
    if not isinstance(order_id, str) or not order_id or not isinstance(line_id, str) or not line_id:
        return None
    return order_id, line_id


__all__ = ["CARRIED", "brought_over", "carried", "carry_ops", "emptied_ops", "left_ops", "let_go", "moving"]
