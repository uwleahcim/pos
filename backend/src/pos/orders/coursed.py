"""Which checks are coursed: a table's, and no other (docs/location-settings.md, "Coursing on the order
screen").

Mike, 2026-12-01: "no coursing for to go orders and tab orders. Only for dinning in". A to-go order leaves
whole, for its bag, and a bar tab is a round of drinks at a time: neither has a first course and a second.
So on those two a dish belongs to no course, a fire sends everything that was not sent, and no ticket and no
kitchen screen says a course. A bar tab that sits down is its table's check from then on (`is_tab`), and is
coursed like any other from then on.

This is about the kind of check alone. Whether the location courses its tables at all is its own switch
(`pos.settings`, `coursing`), which the screens read.

Two things keep the rule, and both are needed:

- **What is written** (`course_ops`). Before a batch is stored, an `add_line` or a `set_line` for a check
  that is not coursed loses its `course`, and a `fire` there is for everything (`*`), whatever a screen
  said. A screen that was not rebuilt still offers the courses on a tab; what it sends is kept without
  them. The fire is changed with the dishes, never one without the other: a screen changes how many of a
  sent dish with "void it, add the rest, fire its course", and a dish that lost its course would never go
  with a fire that still named one.
- **What is read** (`is_coursed`). A to-go order or a tab that was open when this came, or whose dishes came
  from a table's check, has lines that carry a course in the log. Nothing is rewritten there (the log only
  grows): the ticket and the kitchen screen leave the course out for such a check, and the order screen
  lists it as one group.
"""

from __future__ import annotations

from collections.abc import Iterator, Mapping
from dataclasses import replace
from typing import TYPE_CHECKING, Any

from ..sync.oplog import Op, OpStore, OrderState, apply, is_tab, is_to_go

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore

EVERYTHING = "*"
"""The course a `fire` names when it is for every course."""


def is_coursed(fields: Mapping[str, Any]) -> bool:
    """Whether the check with these fields is coursed: one that is eaten in and is no bar tab. A to-go order
    never is, and neither is a tab until it sits down at a table."""
    return not is_to_go(fields) and not is_tab(fields)


def _names_course(op: Op) -> bool:
    if op.kind in ("add_line", "set_line"):
        return "course" in op.data
    return op.kind == "fire" and op.data.get("course", EVERYTHING) != EVERYTHING


def as_they_stand(store: OpStore | PgOpStore, ops: list[Op]) -> Iterator[tuple[Op, Mapping[str, Any]]]:
    """Each of these operations with the fields of its check as they stand when it comes: what the hub
    holds of the check, and what the operations earlier in the same batch said (a new to-go order comes as
    one batch: its `create`, then its dishes). So `ops` come in the order of their stamps (`append_ops`
    sorts what a screen lists). A check the hub has never heard of, in a batch that does not open it, has no
    fields. For a rule that goes by the kind of check (this one, `pos.orders.seated`): the fields are to
    read, never to change."""
    kinds: dict[str, OrderState] = {}
    for op in ops:
        state = kinds.get(op.order_id)
        if state is None:
            # only its fields, and when each was last said: the three that tell what kind of check it is
            held = store.view(op.order_id)
            state = kinds[op.order_id] = OrderState(
                order_id=op.order_id,
                fields=dict(held.fields) if held is not None else {},
                stamps=dict(held.stamps) if held is not None else {},
            )
        if op.kind in ("create", "set_field"):
            apply(state, op)
        yield op, state.fields


def _not_coursed(op: Op) -> Op:
    if op.kind == "fire":
        return replace(op, data={**op.data, "course": EVERYTHING})
    return replace(op, data={k: v for k, v in op.data.items() if k != "course"})


def course_ops(store: OpStore | PgOpStore, ops: list[Op]) -> list[Op]:
    """These operations as the log may keep them (see the head of this file): for a check that is not
    coursed, a dish's `course` is left out and a `fire` is for everything. What kind of check it is, is read
    as the operation comes (`as_they_stand`). A check the hub has never heard of, in a batch that does not
    open it, is left as it is. Nothing is read for a batch that names no course."""
    if not any(_names_course(op) for op in ops):
        return ops
    return [
        _not_coursed(op) if _names_course(op) and not is_coursed(fields) else op
        for op, fields in as_they_stand(store, ops)
    ]


__all__ = ["as_they_stand", "course_ops", "is_coursed"]
