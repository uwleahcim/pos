"""A dish the kitchen has that moves to another seat of its table (docs/moves.md, "Moving dishes to another
seat").

It is cooked the same whoever eats it, so nothing prints for it, with one exception: **the seat it moves to
has an allergy.** The ticket on the cook's rail names the allergy and the seat, and says that this dish is
another guest's. So its station is told, on the slip that tells of an allergy (docs/allergies.md), while the
dish can still be on the way: sent in the last `MOVED_SLIP_MS`, and not sent out by the pass.

A dish that leaves such a seat prints nothing: it was cooked with more care than it needed.
"""

from __future__ import annotations

from ..orders.seated import has_seats
from ..sync.oplog import Line, OrderState
from .reading import still_cooking
from .screen import PASS


def onto_an_allergy(before: OrderState, after: OrderState, now_ms: int) -> list[Line]:
    """The dishes the kitchen had before this batch and may still be making, that the batch put on another
    seat, one with an allergy noted. None on a check that has no seats or is not open."""
    if after.status != "open" or not has_seats(after.fields):
        return []
    noted = {told["seat"] for told in after.allergy_list() if told.get("seat")}
    moved = []
    for line in still_cooking(after, now_ms):
        was = before.lines.get(line.line_id)
        if was is None or was.fired_at is None or was.seat == line.seat:
            continue  # its own ticket says the seat it is on, or it stayed where it was
        if line.seat in noted and PASS not in line.done:
            moved.append(line)
    return moved


__all__ = ["onto_an_allergy"]
