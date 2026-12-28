"""The bags of a to-go order: which bag each dish goes in, and what a bag is called.

One customer orders for two houses, or for the office and for home: it is one order, with one number, one
total and one payment, and it leaves in bags that go to different places. Whoever takes the order says which
dish goes in which bag, the way a table's dish is rung in on a seat, and whoever packs it reads the dishes
under a bar for each bag.

So a to-go order has no seats and needs none, and its lines' `seat` is the bag: `seat: 2` on a dish of an
order that leaves in bags is "Bag 2". Nothing else of the log changes for it. A table's dish is on a seat and
never in a bag; a to-go dish with no `seat` was put in no bag (an order nobody split is all of those, and
prints as it always did). What a bag is called is an order field, `bag_names`: `{"1": "Mom", "2": "Office"}`,
a name for whichever bags were given one. The names are optional, and a bag without one is its number.

A dish changes bags with a `set_line`. The cooks hear nothing of that (`pos.sync.oplog`: the bag of a to-go
dish is not one of the fields that mark a sent dish changed): a dish is cooked the same whichever bag it
leaves in. The takeout station, where the bags are packed, gets a slip with the order by bag as it stands
(`pos.printing.service`) once its ticket is out of date.

Splitting the money is something else (`pos.orders.split`): a check for each bag is that split "by seat",
for the customer who wants each bag paid apart.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Mapping
from dataclasses import replace
from typing import Any

from ..sync.oplog import ORDER_FIELDS, Line, Op, OrderState, is_to_go

FIELD = "bag_names"
BAGS_MOST = 20
"""The most bags one order leaves in: as many as the checks a table splits into (`MAX_CHECKS`), so a check
for each bag is always possible."""
NAME_MAX = 20
"""How long a bag's name may be: a chip on a phone, and a bar of the ticket in big letters."""


def bag_number(line: Line) -> int | None:
    """The bag a to-go order's dish goes in, by number; None for a dish put in no bag. Only for the lines of
    a to-go order: a table's dish carries a seat there."""
    bag = line.seat
    return bag if isinstance(bag, int) and not isinstance(bag, bool) and 1 <= bag <= BAGS_MOST else None


def in_bags(state: OrderState) -> bool:
    """Whether this order leaves in bags somebody named dishes for: a to-go order with a dish in a bag."""
    return is_to_go(state.fields) and any(line.active and bag_number(line) is not None for line in state.lines.values())


def bags_of(state: OrderState) -> list[int]:
    """The bags of the order that hold a dish, lowest first; none for a table's order."""
    if not is_to_go(state.fields):
        return []
    return sorted({bag for line in state.lines.values() if line.active and (bag := bag_number(line)) is not None})


def bag_names(fields: Mapping[str, Any]) -> dict[int, str]:
    """What the order's bags are called, by number, as far as anyone named them. Read whatever the field
    holds: a name is one line of at most `NAME_MAX` letters, and anything else is no name."""
    names, _ = _names(fields.get(FIELD))
    return names


def bag_title(bag: int | None, names: Mapping[int, str]) -> str:
    """A bag as paper heads it: "BAG 2", "BAG 2  MOM"; "ANY BAG" over the dishes put in none."""
    if bag is None:
        return "ANY BAG"
    name = names.get(bag, "")
    return f"BAG {bag}  {name.upper()}" if name else f"BAG {bag}"


def bag_words(bag: int, names: Mapping[int, str]) -> str:
    """A bag in a sentence: "bag 2", "bag 2 (Mom)"."""
    name = names.get(bag, "")
    return f"bag {bag} ({name})" if name else f"bag {bag}"


def bags_check(check: Mapping[str, Any], fields: Mapping[str, Any], number: Any) -> bool:
    """Whether check `number` of this order (`check` is the order's, as the hub reckons it) is a bag's: a to-go
    order split "by seat", where a dish's seat is the bag it leaves in, and a bag by that number (one a dish is
    in, or one that was given a name). A check somebody made by hand beside the bags' is a number like any
    other."""
    if (check.get("split") or {}).get("by") != "seat" or not is_to_go(fields):
        return False
    return number in bag_names(fields) or any(row.get("seat") == number for row in check.get("lines") or ())


def by_bag[T](lines: Iterable[T], bag: Callable[[T], int | None]) -> list[tuple[int | None, list[T]]]:
    """The lines under their bags, lowest bag first and the ones in no bag last, each group in the order the
    lines came. `bag(line)` says a line's bag."""
    groups: dict[int | None, list[T]] = {}
    for line in lines:
        groups.setdefault(bag(line), []).append(line)
    numbered = sorted(key for key in groups if key is not None)
    return [(key, groups[key]) for key in [*numbered, *([None] if None in groups else [])]]


def names_ops(ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """Tidy the names of an order's bags before they are stored. Names the hub cannot read are left out and
    reported with what is wrong with them; whatever else their operation says of the order goes through."""
    if not any(_names_bags(op) for op in ops):
        return ops, []
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        if _names_bags(op):
            data = dict(op.data)
            names, problem = _names(data[FIELD])
            if problem:
                refused.append({"op_id": op.op_id, "error": "invalid_bag_names", "message": problem})
                del data[FIELD]
                if op.kind != "create" and not any(name in ORDER_FIELDS for name in data):
                    continue  # it said nothing else of the order
            else:
                # by number as words: the log is JSON, where a key is always one
                data[FIELD] = {str(bag): names[bag] for bag in sorted(names)} or None
            op = replace(op, data=data)
        kept.append(op)
    return kept, refused


def _names_bags(op: Op) -> bool:
    return op.kind in ("create", "set_field") and FIELD in op.data


def _names(value: Any) -> tuple[dict[int, str], str | None]:
    """The names as a field holds them, tidied, or what is wrong with them. Nothing at all is no names."""
    if value is None or value is False:
        return {}, None
    if not isinstance(value, Mapping):
        return {}, "the names of the bags are given by bag: {1: Mom, 2: Office}"
    names: dict[int, str] = {}
    for key, said in value.items():
        try:
            bag = int(key) if not isinstance(key, bool) else 0
        except (TypeError, ValueError):
            bag = 0
        if not 1 <= bag <= BAGS_MOST:
            return {}, f"a bag is a number from 1 to {BAGS_MOST}, not {key!r}"
        if said is None:
            continue
        if not isinstance(said, str):
            return {}, "a bag's name is words"
        name = " ".join(said.split())
        if len(name) > NAME_MAX:
            return {}, f"a bag's name takes {NAME_MAX} letters"
        if name:
            names[bag] = name
    return names, None


__all__ = [
    "BAGS_MOST",
    "FIELD",
    "NAME_MAX",
    "bag_names",
    "bag_number",
    "bag_title",
    "bag_words",
    "bags_of",
    "by_bag",
    "in_bags",
    "names_ops",
]
