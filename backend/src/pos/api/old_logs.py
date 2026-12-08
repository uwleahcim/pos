"""An order whose log is older than the door is answered as declared all the same
(docs/operations.md, "A log from before the door").

Since the door (`pos.api.door`) nothing of another kind than its operation declares gets into a log. A log
written before it may hold a note that is a number, a table that is a list, an approver that is a word. The
replay copies such a value into the order as it always did, and the hub goes by it there: a delivery whose
word of having been sent to Shipday nobody can read is still not sent a second time, and an order promised
for no time that can be read is still an order somebody named a time for. So the order as the hub holds it
is left alone, and what a screen is answered is made to fit here, on the way out:

- **A field of another kind** than `answers.order.OrderFields` declares is left out of `fields`, as a field
  nothing wrote is.
- **A dish's note** that is not words is "", **the reason it was voided for** null, and **what it was asked
  for as** (`request`) null unless it is a thing.
- **Who approved** a void, a discount or a charge is who by `staff_id` and `name`, both in words, or nobody.
- **A payment's amount on the check** is said to the cent, as the check declares money. The log keeps the
  words it was given in ("7"), and the check counts them as it always did.

Kind, not shape: a thing with keys of its own is not read inside. An older hub wrote less into some of them
than is declared today, and which of that a screen can do without is not for this module to guess.

The kind of each field is read off `OrderFields` once, when the hub starts. Fitting an order is then a
look-up for each field and a glance at each dish, which is nothing beside writing the answer out
(`pos.api.conditional.polled`). Nothing here validates an answer: `pos.api.answers` says why not.
"""

from __future__ import annotations

from types import NoneType, UnionType
from typing import Annotated, Any, Union, get_args, get_origin, get_type_hints, is_typeddict

from ..money import ZERO, cents, number
from ..sync.oplog import OrderState
from .answers.order import OrderFields


def _kinds(hint: Any) -> frozenset[type] | None:
    """The kinds of value a declared type takes at its top: words, a whole number, yes or no, a thing,
    nothing. None for a type that takes anything."""
    if hint is Any:
        return None
    if get_origin(hint) is Annotated:
        return _kinds(get_args(hint)[0])
    if get_origin(hint) in (Union, UnionType):
        each = [_kinds(one) for one in get_args(hint)]
        return None if None in each else frozenset().union(*(kinds for kinds in each if kinds is not None))
    if hint is NoneType:
        return frozenset({NoneType})
    if is_typeddict(hint) or get_origin(hint) is dict:
        return frozenset({dict})
    if hint in (str, int, bool):
        return frozenset({hint})
    raise TypeError(f"A field of an order is declared as {hint!r}: say in pos.api.old_logs what kind that is.")


FIELD_KINDS: dict[str, frozenset[type]] = {
    name: kinds for name, hint in get_type_hints(OrderFields).items() if (kinds := _kinds(hint)) is not None
}
"""What kind each field of an order is, as `OrderFields` declares it: `str` for words, `int` for a whole
number, `bool` for yes or no, `dict` for a thing with keys of its own, and the type of `None` where a screen
may clear the field that way. A field declared to take anything (`ticket_no`) is not here.

A value is of a kind when that is its very type: yes or no is not a whole number, and a number with a
fraction is not one either. A field declared in a way `_kinds` has no word for stops the hub from starting,
in every test, so a new one cannot slip by unread."""


def approver(value: Any) -> dict[str, str] | None:
    """The manager who approved something, as the hub wrote it into the operation: who by staff id and by
    name, both in words. None for anything else: nobody that can be read approved it."""
    if isinstance(value, dict) and isinstance(value.get("staff_id"), str) and isinstance(value.get("name"), str):
        return {"staff_id": value["staff_id"], "name": value["name"]}
    return None


def field(state: OrderState, name: str) -> Any:
    """One field of `state` as `order_answer` says it: what the log holds where that is of the kind
    `OrderFields` declares, and None where it is of another, as for a field nothing wrote. For a report that
    calls a check by its table, its number or its customer."""
    value = state.fields.get(name)
    return value if type(value) in FIELD_KINDS.get(name, (type(value),)) else None


def order_answer(state: OrderState) -> dict[str, Any]:
    """`state` as a screen is answered it (`answers.order.Order`): its snapshot, with what is of another
    kind than declared left out. The state itself is not touched."""
    order = state.snapshot()
    fields = order["fields"]
    for name in [name for name, value in fields.items() if type(value) not in FIELD_KINDS.get(name, (type(value),))]:
        del fields[name]
    for line in order["lines"].values():
        if not isinstance(line["note"], str):
            line["note"] = ""
        if not isinstance(line["void_reason"], str):
            line["void_reason"] = None
        voided = line["voided"]
        if voided is not None:  # the state's own: read into a new one
            reason = voided.get("reason")
            line["voided"] = {
                **voided,
                "reason": reason if isinstance(reason, str) else None,
                "approved_by": approver(voided.get("approved_by")),
            }
        if not isinstance(line["request"], dict):
            line["request"] = None
    for adjustment in (*order["discounts"].values(), *order["charges"].values()):
        adjustment["approved_by"] = approver(adjustment["approved_by"])
    return order


def check_answer(check: dict[str, Any]) -> dict[str, Any]:
    """A check as `pos.orders.check.check_for` just reckoned it, as a screen is answered it
    (`answers.check.Check`). Fitted where it stands and handed back: who approved each discount, and each
    payment's amount to the cent, on the table's check and on each check of a split one."""
    for discount in check["discounts"]:
        discount["approved_by"] = approver(discount["approved_by"])
    for payments in (check["payments"], *(one["payments"] for one in check["checks"])):
        for payment in payments:
            payment["amount"] = str(cents(number(payment["amount"]) or ZERO))
    return check
