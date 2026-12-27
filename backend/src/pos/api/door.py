"""What a screen sends is read against what its kind declares, before any rule judges it
(docs/operations.md, "At the door").

A screen's operation is kept for good, and a screen that is told 500 asks again for as long as it takes,
with everything rung in on it since waiting behind. So nothing a screen sends may make the hub fall over,
and nothing odd may get into the log, where every later reading would meet it. Yet a tap is not thrown
away over a detail: a dish with a seat nobody can read still goes to the kitchen.

`fit_ops` reads each operation key by key against the type of its kind as a screen sends it
(`pos.api.operations.SENT`), and each key is one of four things:

- **A key the kind does not declare** is left as it came. A newer screen may say more than this hub knows,
  and the replay passes over it.
- **A key one of the hub's rules judges** (`RULED`) is left for that rule, which refuses it in its own
  words: how many of a dish, the amount of a payment and its id, whether a dish is on hold.
- **A key the operation is about** (`POINT`, and every other key that is always there): where it cannot be
  read the operation is refused, and the screen is told. A dish with no `line_id` is no dish. And leaving
  such a key out would do something else than what was asked: a `fire` with no course sends everything, a
  discount with no dish is on the whole check, an allergy with nothing in it takes the allergy off.
- **Any other key is a detail**: where it cannot be read it is left out, and the rest of the operation goes
  through. The hub's log says so, once an hour for a screen that keeps doing it.

"Cannot be read" is: not of the declared kind. A string where a number is declared, a list where a string
is, `null` where none is allowed. A number is never read out of a string, nor a whole number out of
`2.0`: the app sends neither (`apps/pos_app/test/operations.dart` holds it to the same types).

After this every declared key an operation carries, but the ruled ones, is of its declared kind: the rules
that follow, the log and the replay read no value of another.
"""

from __future__ import annotations

import logging
import time
from dataclasses import replace
from typing import Any, NotRequired, Required, get_args, get_origin, get_type_hints

from pydantic import TypeAdapter, ValidationError

from ..sync.oplog import OP_VERSION, Op
from .operations import DECLARED, SENT

log = logging.getLogger(__name__)

_FIELDS_RULED = frozenset({"delivery_fee", "tax_exempt", "bag", "bag_names"})

RULED: dict[str, frozenset[str]] = {
    "create": _FIELDS_RULED,
    "set_field": _FIELDS_RULED | {"approval"},
    "add_line": frozenset({"qty", "request", "from"}),
    "move_line": frozenset({"to"}),
    "set_line": frozenset({"qty", "on_hold"}),
    "void_line": frozenset({"approval"}),
    "close": frozenset({"approval", "nothing_due", "reason"}),
    "reopen": frozenset({"approval"}),
    "void_order": frozenset({"approval"}),
    "discount": frozenset({"discount_id", "reason", "kind", "value", "from", "approval"}),
    "remove_discount": frozenset({"discount_id"}),
    "charge": frozenset({"charge_id", "code", "approval"}),
    "remove_charge": frozenset({"charge_id", "approval"}),
    "pay": frozenset({"payment_id", "method", "amount", "tendered"}),
}
"""For each kind, the keys a rule of the hub judges by itself and refuses in its own words, whether they are
odd or not there at all. They are passed on as they came: `pos.api.ops` (`price_lines`, `adjust_ops`,
`pay_ops`) and `pos.orders` (`voids`, `moves`, `on_hold`, `exempt`, `bag`, `bags`, `delivery_fee`, `spend`, `unpaid`).
A discount, a charge and a payment are refused by theirs for want of an id (`bad_request`), a dish that
goes nowhere by the rule of moves (`not_arrived`)."""

POINT: dict[str, frozenset[str]] = {
    "fire": frozenset({"course"}),  # with no course it sends everything
    "discount": frozenset({"line_id"}),  # with no dish it is on the whole check
    "allergy": frozenset({"seat", "allergens", "note"}),  # with nothing in it, it takes the allergy off
    "done": frozenset({"station", "line_ids", "done"}),
}
"""For each kind, the keys the operation is about beside the ones that are always there (the `line_id` of a
dish that is rung in, changed, voided or moved): one that cannot be read refuses the operation, since
leaving it out would do something else than what was asked."""

WORDS = (
    "The hub could not read this ({key}), so it was not done. Try again; if it happens again, this screen needs a look."
)

SAID_EVERY = 3600.0
_said: dict[tuple[str, str, str], float] = {}

_readers: dict[str, tuple[frozenset[str], dict[str, TypeAdapter[Any]]]] = {}


def _reader(kind: str) -> tuple[frozenset[str], dict[str, TypeAdapter[Any]]]:
    """The keys an operation of `kind` always has, and for each key it declares what reads its value."""
    made = _readers.get(kind)
    if made is None:
        always: set[str] = set()
        reads: dict[str, TypeAdapter[Any]] = {}
        for key, hint in get_type_hints(SENT[kind], include_extras=True).items():
            if get_origin(hint) is Required:
                always.add(key)
            if get_origin(hint) in (Required, NotRequired):
                hint = get_args(hint)[0]
            reads[key] = TypeAdapter(hint)
        made = _readers[kind] = (frozenset(always), reads)
    return made


def _fits(reads: TypeAdapter[Any], value: Any) -> bool:
    try:
        # strict: no "2" for 2 and no 2 for "2". A key the type does not name, further in, is left alone.
        reads.validate_python(value, strict=True)
    except ValidationError:
        return False
    return True


def fit_ops(ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """`ops` as the rules may judge them, and the ones refused. Of each operation: a detail that cannot be
    read is left out, and one that lacks a key it is about, or carries it in a way nobody can read, is
    refused with `invalid_operation`. An operation of an older shape is passed on: it is read through its
    upgrade (docs/op-versions.md)."""
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        if op.kind not in SENT or op.v != OP_VERSION:
            kept.append(op)
            continue
        always, reads = _reader(op.kind)
        ruled, point = RULED.get(op.kind, frozenset()), POINT.get(op.kind, frozenset()) | always
        odd = [
            key for key, value in op.data.items() if key in reads and key not in ruled and not _fits(reads[key], value)
        ]
        unread = sorted(point.intersection(odd) | (always - ruled - op.data.keys()))
        if unread:
            problems = [{"code": "unreadable", "message": WORDS.format(key=key)} for key in unread]
            refused.append({"op_id": op.op_id, "error": "invalid_operation", "problems": problems})
            _say(op, unread, "refused")
            continue
        if odd:
            _say(op, odd, "left out")
            op = replace(op, data={key: value for key, value in op.data.items() if key not in odd})
        kept.append(op)
    return kept, refused


def _say(op: Op, keys: list[str], what: str) -> None:
    """A line in the hub's log for what a screen sent that could not be read: once an hour for a screen, a
    kind and a key, so a build that does it with every tap does not fill the log."""
    now = time.monotonic()
    for key in keys:
        which = (op.device, op.kind, key)
        if now - _said.get(which, -SAID_EVERY) < SAID_EVERY:
            continue
        if len(_said) > 2000:
            _said.clear()
        _said[which] = now
        log.warning(
            'screen %s sent a %s whose %s could not be read (%.80r): %s (docs/operations.md, "At the door")',
            op.device[:40],
            op.kind,
            key,
            op.data.get(key, "nothing"),
            what,
        )


def screens_words_off(ops: list[Op]) -> list[Op]:
    """`ops` as the log may hold them: without what only a screen says (a manager's `approval`). The rule
    it was for has swapped it for the hub's word by now; one sent with an operation no rule asked it of (a
    note changed, with a token beside it) goes no further than this."""
    kept: list[Op] = []
    for op in ops:
        own = _SCREENS.get(op.kind, frozenset()) & op.data.keys()
        kept.append(replace(op, data={key: value for key, value in op.data.items() if key not in own}) if own else op)
    return kept


_SCREENS = {
    kind: frozenset(sent.__annotations__) - frozenset(DECLARED[kind].__annotations__) for kind, sent in SENT.items()
}
