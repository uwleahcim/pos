"""The rule a check rounds to the cent by: the one the location had when the order began.

The location picks how an amount that falls between two cents is rounded (the setting `cent_rounding`,
`pos.money.ROUNDINGS`). A check does not follow that setting from one reading to the next: the hub writes
the rule of the moment into the order's `create` (`cent_rule`), as it writes a to-go order's number, and
every reading of the check rounds by that (`rule_on`). So a manager who changes the rule changes no check
that is already open, a closed check adds up to what it did on its day, and a guest is shown one total from
the first bill to the payment.

An order from before the location could pick carries no rule, and is rounded as every check was then
(`pos.money.STANDARD`). So is one whose rule nobody can read.

Only the hub says which rule, and it says so once: what a screen writes under `cent_rule` is dropped, and
the hub's own word goes into the `create` an order begins with and into nothing after it (`rule_ops`).
docs/rounding.md has the whole of it.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import replace
from typing import Any

from ..money import rule_of
from ..sync.oplog import CENT_RULE, Op, OrderState

FIELD = CENT_RULE
"""The order field the rule is kept in. The order log names it (`pos.sync.oplog`)."""


def rule_on(fields: Mapping[str, Any]) -> str:
    """The rule the order with these fields rounds by (one of `pos.money.ROUNDINGS`): the one written into
    it when it began, and the standard one where none was or it cannot be read."""
    return rule_of(fields.get(FIELD))


def rule_ops(
    setting: Callable[[], Mapping[str, Any]], state_of: Callable[[str], OrderState], ops: list[Op]
) -> list[Op]:
    """`ops` with the hub's word on how each new order rounds, and nobody else's.

    The `create` an order begins with carries the location's rule as it is now. Nothing else carries one: a
    screen's own word under `cent_rule` is dropped from a `create` and from a `set_field` alike, and a
    second `create` of an order that has begun leaves its rule as it is. An order has begun once anything
    is known of it as a whole (a table, a kind, a name: any field), in the log or by a `create` earlier
    among `ops`, which come in the order of their stamps. So an order that began before there was a choice
    stays without a rule, whatever is sent for it afterwards.

    `setting` reads the location's `cent_rounding` and is asked only when an order begins; `state_of` reads
    an order's log (`OpStore.state`)."""
    rule: str | None = None
    begun: set[str] = set()
    out: list[Op] = []
    for op in ops:
        if op.kind in ("create", "set_field") and FIELD in op.data:
            op = replace(op, data={name: value for name, value in op.data.items() if name != FIELD})
        if op.kind == "create" and op.order_id not in begun:
            begun.add(op.order_id)
            if not state_of(op.order_id).fields:
                if rule is None:
                    rule = rule_of(setting().get("rule"))
                op = replace(op, data={**op.data, FIELD: rule})
        out.append(op)
    return out
