"""A dish that is changed: one taken off and one rung in its place, both or neither (docs/voids.md, "Both or
neither").

A screen changes a dish in two steps of one batch: the old line is voided, and a new one rung in that says whose
place it takes (`replaces`). The rules of the hub judge each step by itself and may refuse either. What is left
is never half a change: with the old one gone and nothing in its place the guest eats for nothing, with the old
one there and the changed one beside it the guest pays twice and the kitchen cooks both.

- **Within a batch** `both_or_neither` sees to it, asked twice. Once when the menu has priced the dishes, before
  anybody asks for a reason or a manager's PIN for a void that comes to nothing. And once more when the numbers left
  have been weighed (`pos.orders.counts`), the last rule that refuses a dish, until nothing further follows
  (`pos.api.ops.weighed`).
- **From one call to the next** `NeverCame` does. What a screen did in an outage comes in several calls, and the
  dish the hub refused in the first of them is what the second one speaks of.
- **At two screens**: what a screen says of a dish that another one has changed meanwhile, taken off or put on
  another check is refused by `pos.orders.moves.left_ops`, with how the dish stands now.

It is one rule in all three. A dish that is rung in may be one that was there before: it takes the place of a dish
on its check, or comes from another (`rung_in`). Where it never comes, what is said of it is said of that one.
"""

from __future__ import annotations

import threading
from collections import OrderedDict
from collections.abc import Callable, Container, Iterable, Mapping
from dataclasses import replace
from typing import TYPE_CHECKING, Any

from ..sync.oplog import Line, Op, OpStore
from .voids import VOID_WORDS

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

Dish = tuple[str, str]
"""A dish by its check and its line."""

NOT_REPLACED = {
    "code": "not_replaced",
    "message": "That dish stays on the check as it was.",
}


def rung_in(ops: Iterable[Op]) -> dict[Dish, Dish | None]:
    """The dishes these operations ring in, each with the dish it is to be: the one whose place it takes
    (`replaces`), or the one that comes over from another check (`from`). None for a dish that is new."""
    return {
        (op.order_id, op.data["line_id"]): _to_be(op)
        for op in ops
        if op.kind == "add_line" and isinstance(op.data.get("line_id"), str)
    }


def _to_be(op: Op) -> Dish | None:
    came, was = op.data.get("from"), op.data.get("replaces")
    if isinstance(came, dict):
        order_id, line_id = came.get("order_id"), came.get("line_id")
        if isinstance(order_id, str) and isinstance(line_id, str):
            return order_id, line_id
    return (op.order_id, was) if isinstance(was, str) else None


def both_or_neither(
    store: OpStore | PgOpStore, rung: Mapping[Dish, Dish | None], ops: list[Op]
) -> tuple[list[Op], list[dict[str, Any]]]:
    """A changed dish is the old one taken off and the new one rung in its place (`replaces`), both or
    neither. `rung` are the dishes the batch rang in, `ops` what the rules have left of it so far. Where the
    new one was refused (its choice is sold out), the old one stays on the check as it was: its `void_line` is
    left out too and reported, before anybody asks for a reason or a manager's PIN for it. Until 2026-12-29
    the old one went all the same where a manager had approved: what the guest was eating was on no check, and
    sold out as it was it could not be rung in again. (The other way round, a void that is refused, is the
    void rules' to see to: `pos.orders.voids`.)

    A dish changed twice before the hub heard of it goes by the last of the two: where only the first was
    refused, the last takes the place of the dish the first was to replace. That one has to go for it, though:
    where a rule refused its void together with the first change (none of the new dish is left, no manager had
    approved), the last is refused as well, and never comes beside it. And where the batch takes the refused one
    off again, nothing was to be left on the check, and the old one goes. (No screen rings two dishes in the
    place of one. Where one of them is refused, the other is too.)

    Whatever else the batch says of the one that never came is said of the dish whose place it was to take: a
    comp, a seat, a hold, and the reason it was taken off for with who approved that. Until 2026-12-29 a hold was
    refused with the dish, and the fire after it cooked the one that was to wait; and a dish that was changed and
    then sent back stayed on the check, reason, PIN and all. (A hold is for `pos.orders.on_hold` to judge again
    after this: the kitchen may have the one that stays.) Another number is the one thing that is not read so where
    the kitchen has that dish: it would be a void, or more of it (`pos.orders.more`), and is refused with the dish
    that did not come (`pos.api.ops.with_their_dish`)."""
    here = rung_in(ops)
    never = rung.keys() - here.keys()
    if not never:
        return ops, []

    def whose_place(order_id: str, line_id: Any) -> Any:
        """The dish whose place this is: `line_id` itself, or what it was to replace where it never came. None
        where it was to replace none."""
        passed: set[Any] = set()  # (a batch in which two dishes each replace the other comes to an end too)
        while isinstance(line_id, str) and (order_id, line_id) in never and line_id not in passed:
            passed.add(line_id)
            was = rung[(order_id, line_id)]
            line_id = was[1] if was is not None and was[0] == order_id else None
        return line_id

    def stayed(order_id: str, line_id: str) -> str:
        was = whose_place(order_id, line_id)
        return was if isinstance(was, str) else line_id

    def stands(order_id: str, line_id: Any) -> bool:
        """Whether a dish is on the check now, or comes with this batch."""
        return (order_id, line_id) in here or (line := _line(store, order_id, line_id)) is not None and line.active

    voids = [op for op in ops if op.kind == "void_line"]
    off = {(op.order_id, op.data.get("line_id")) for op in voids}
    stays = {(dish[0], was) for dish in never - off if stands(dish[0], was := whose_place(*dish))}
    # why what never came was taken off, the last reason given: the dish it was to replace goes by that one
    word = {
        (op.order_id, whose_place(op.order_id, op.data["line_id"])): op.data
        for op in voids
        if (op.order_id, op.data.get("line_id")) in never and _reason(op)
    }
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    fired: set[str] = set()  # the checks a `fire` of this batch has gone by on
    for op in ops:
        was = None
        if op.kind == "void_line":
            was = op.data.get("line_id")
            said = word.get((op.order_id, was))
            if said is not None and said["reason"] != op.data.get("reason"):  # (else it was given it already)
                op = replace(op, data=_goes_by(op.data, said))
        elif op.kind != "set_line" or "qty" not in op.data or not _with_the_kitchen(store, op, stayed, fired):
            named = op.data.get("replaces") if op.kind == "add_line" else None
            op = _said_of(op, stayed)
            if isinstance(named, str):
                was = op.data["replaces"]
                if was != named and (op.order_id, was) not in off and stands(op.order_id, was):
                    stays.add((op.order_id, was))
        if op.kind == "fire":
            fired.add(op.order_id)
        if (op.order_id, was) in stays:
            error = "invalid_void" if op.kind == "void_line" else "invalid_line"
            refused.append({"op_id": op.op_id, "error": error, "problems": [dict(NOT_REPLACED)]})
            continue
        kept.append(op)
    return kept, refused


def _line(store: OpStore | PgOpStore, order_id: str, line_id: Any) -> Line | None:
    """This dish as the hub has it on its check now, on it or off it."""
    view = store.view(order_id) if isinstance(line_id, str) else None
    return view.lines.get(line_id) if view is not None else None


def _with_the_kitchen(
    store: OpStore | PgOpStore, op: Op, means: Callable[[str, str], str], fired: Container[str]
) -> bool:
    """Whether `op` speaks of a dish that never came, and the kitchen has the one it means, or may have it by a
    `fire` earlier in the batch (`fired`)."""
    named = op.data.get("line_id")
    if not isinstance(named, str) or (old := means(op.order_id, named)) == named:
        return False
    line = _line(store, op.order_id, old)
    return op.order_id in fired or (line is not None and line.fired_at is not None)


OF_ITS_OWN = ("line_id", "sent", "stood_in")
"""What a `void_line` says of its own dish alone: which it is, and the hub's word whether the kitchen had it."""


def _reason(op: Op) -> bool:
    """Whether a void names a reason: more than the word a screen writes into the half of a change."""
    reason = op.data.get("reason")
    return isinstance(reason, str) and reason not in VOID_WORDS


def _goes_by(void: Mapping[str, Any], word: Mapping[str, Any]) -> dict[str, Any]:
    """The `void_line` of a dish with the reason another one was given, by whom, and who approved it."""
    return {
        **{key: value for key, value in word.items() if key not in OF_ITS_OWN},
        **{key: value for key, value in void.items() if key in OF_ITS_OWN},
    }


class NeverCame:
    """The dishes that were to take another's place, or to come from another check, and never came, each with the
    dish it was to be. What a screen says of one in a later call it says of that dish.

    A screen that no hub answers shows the changed dish at once, and the next thing somebody does with it names
    that one. A call holds the steps of one check up to the next step of another, so a dish changed, a tap on
    another table and the dish changed again are two calls; and a box that was open on the changed dish closes
    after the hub has said no. The hub had never heard of the dish then: the second change came beside the dish
    it was to replace, a guest who had sent it back still paid for it, and a comp was on nothing (found on
    2026-12-29). A dish that was new, and refused, has nobody's place: changed later, it is a dish of its own.

    In memory, the newest `most`: between two calls of one screen lie seconds. A hub started in between has
    forgotten."""

    def __init__(self, most: int = 2_000) -> None:
        self._most = most
        self._place: OrderedDict[Dish, Dish] = OrderedDict()
        self._lock = threading.Lock()

    def note(self, rung: Mapping[Dish, Dish | None], stored: Iterable[Op]) -> None:
        """Of the dishes a batch rang in, the ones that did not come: `stored` is what the log took of it, or what
        the rules have left of it so far."""
        came = rung_in(stored)
        never = {dish: was for dish, was in rung.items() if was is not None and dish not in came}
        if not never:
            return
        with self._lock:
            self._place.update(never)
            while len(self._place) > self._most:
                self._place.popitem(last=False)

    def meant(self, store: OpStore | PgOpStore, dish: Dish, coming: Container[Dish] = ()) -> Dish:
        """The dish somebody means who names `dish`: that one, or what it was to be where it never came, through
        every change and every table. A dish that its check has, or that a batch rings in (`coming`), is itself: it
        came after all, or comes now (a call whose answer was lost is sent again)."""
        met: set[Dish] = set()
        while dish not in met and dish not in coming:
            met.add(dish)
            was = self._place.get(dish)
            if was is None or _line(store, *dish) is not None:
                break
            dish = was
        return dish

    def read(self, store: OpStore | PgOpStore, ops: list[Op]) -> list[Op]:
        """`ops` with every such dish read as the one that stayed on the check. One that was to come from another
        check and did not is no dish of this one: it goes on being named as it was, and what is said of it is
        answered with where that dish is (`pos.orders.moves.left_ops`)."""
        if not self._place:
            return ops
        here = rung_in(ops)

        def stayed(order_id: str, line_id: str) -> str:
            on, was = self.meant(store, (order_id, line_id), here)
            return was if on == order_id else line_id

        return [_said_of(op, stayed) for op in ops]


NAMES_A_DISH = {
    "void_line": ("line_id",),
    "set_line": ("line_id",),
    "move_line": ("line_id",),
    "discount": ("line_id",),
    "add_line": ("replaces", "more_of"),
}
"""Where a step a screen sends names a dish that is on the check already."""


def _said_of(op: Op, means: Callable[[str, str], str]) -> Op:
    """`op` with every dish it names (on a check, by its line) read by `means`: the ones of `NAMES_A_DISH`, and
    the one that comes from another check."""
    data = dict(op.data)
    for name in NAMES_A_DISH.get(op.kind, ()):
        if isinstance(data.get(name), str):
            data[name] = means(op.order_id, data[name])
    came = data.get("from")
    if op.kind == "add_line" and isinstance(came, dict):
        order_id, line_id = came.get("order_id"), came.get("line_id")
        if isinstance(order_id, str) and isinstance(line_id, str):
            data["from"] = {**came, "line_id": means(order_id, line_id)}
    return op if data == op.data else replace(op, data=data)


__all__ = ["NOT_REPLACED", "Dish", "NeverCame", "both_or_neither", "rung_in"]
