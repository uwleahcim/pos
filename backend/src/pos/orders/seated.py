"""Which checks have seats: a table's, and no other (docs/location-settings.md, "Guests and seats").

Mike, 2026-12-01, the evening he said the same of courses (`pos.orders.coursed`): "This also applies to
seats (i.e. no seats for to go and bar tab)". A table has seats, and a dish is rung in on one. A to-go order
has none and never had: where a table has seats it has bags, and its lines' `seat` is the bag the dish
leaves in (`pos.orders.bags`). A bar tab has neither: it is a name at the bar, with no chair that is
anybody's until the party sits down at a table. A tab that sat down is its table's check from then on
(`is_tab`), and has that table's seats.

This is about the kind of check alone. Whether the location's tables have seats at all is its own switch
(`pos.settings`, `seats`), which the screens read.

Two things keep the rule, as they do for the courses:

- **What is written** (`seat_ops`). Before a batch is stored, an `add_line` or a `set_line` for a bar tab
  loses its `seat`, whatever a screen said. A to-go order's is kept: it is the dish's bag.
- **What is read** (`says_seat`). A tab whose dish carries a seat all the same (rung in before this, or on
  a hub that did not have it) is not rewritten (the log only grows): the kitchen ticket and the kitchen
  screen leave the seat out for a tab.

An allergy is never touched, on any check: what was told for a seat is said as it was told.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import replace
from typing import TYPE_CHECKING, Any

from ..sync.oplog import Op, OpStore, is_tab, is_to_go
from .coursed import as_they_stand

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


def has_seats(fields: Mapping[str, Any]) -> bool:
    """Whether the check with these fields has seats: one that is eaten in and is no bar tab, the checks that
    are coursed (`is_coursed`). A to-go order never has, and neither has a tab until it sits down at a
    table."""
    return not is_to_go(fields) and not is_tab(fields)


def says_seat(fields: Mapping[str, Any]) -> bool:
    """Whether a dish's `seat` says anything on the check with these fields: the seat at a table, the bag of
    a to-go order (`pos.orders.bags`). On a bar tab it says nothing, and nothing reads it there."""
    return not is_tab(fields)


def _names_seat(op: Op) -> bool:
    return op.kind in ("add_line", "set_line") and op.data.get("seat") is not None


def seat_ops(store: OpStore | PgOpStore, ops: list[Op]) -> list[Op]:
    """These operations as the log may keep them (see the head of this file): a dish of a bar tab is on no
    seat. What kind of check it is, is read as the operation comes (`as_they_stand`), so a tab's dish rung
    in before it sat down, in the same batch, is on none either. A check the hub has never heard of, in a
    batch that does not open it, is left as it is. Nothing is read for a batch that names no seat."""
    if not any(_names_seat(op) for op in ops):
        return ops
    return [
        replace(op, data={k: v for k, v in op.data.items() if k != "seat"})
        if _names_seat(op) and not says_seat(fields)
        else op
        for op, fields in as_they_stand(store, ops)
    ]


# --- its setting, as a manager may set it -------------------------------------------------------------------------

DEFAULT_SEATS: dict[str, Any] = {"enabled": True}
"""The `seats` setting to start with. On, as before a location could say: turning seats off is for a house that
rings dishes for the table."""


def clean_seats(data: Mapping[str, Any]) -> dict[str, Any]:
    """The seats setting as the app may set it, checked: `enabled`, whether a table's dishes are rung in on
    seats. Raises ValueError on a bad value."""
    enabled = data.get("enabled", DEFAULT_SEATS["enabled"])
    if not isinstance(enabled, bool):
        raise ValueError("enabled must be true or false")
    return {"enabled": enabled}


__all__ = ["DEFAULT_SEATS", "clean_seats", "has_seats", "says_seat", "seat_ops"]
