"""Ready by itself (docs/kitchen-screens.md): a to-go order the kitchen has finished is marked Ready, where the
location says so.

Somebody at a POS screen marks a to-go order Ready, and that is what tells the customer (the ready text),
the pickup board and, for a delivery, Shipday. With `marks_ready` of the `kitchen_screens` setting on, the
kitchen's own last tap says it: **once nothing of the order is left to mark where its bag is packed.** The
setting is off until a manager turns it on, so a kitchen that marks its screens today texts nobody by it.

**Where the bag is packed** (`packed_at`). The takeout station, where a to-go order stands whole for the bag
(`pos.printing.screen`): a dish counts once that station's screen has it made. That is the packer's own tap
there, or the pass sending the dish out, which takes it off a station's screen too (`said_made`). A dish the
takeout station's screen never lists (the location names no takeout station, or the screen that sent the
dish prints no ticket there, `ticket_skips`) counts once the pass sent it out.

**Which order** (`finished`). One somebody could have marked Ready at the POS at that moment, as Shipday's
Ready for pickup marks one (`pos.shipday.ready.marks`): an open to-go order standing at cooking, with every
dish on it sent (one still to send, or on hold, is still to make) and none of it waiting for its time.

**When.** When a mark arrives, never by the clock: the hub that takes a screen's `done` looks at the order
once the mark is stored and writes the Ready itself (`op_ready`), a `set_field` like a screen's own, so
everything that follows a Ready follows this one. An order somebody takes back to cooking is not marked
again until the kitchen marks something of it again.

`readies` is the same question asked ahead, for the screen: whether marking the rest of a ticket there
would finish its order, so that the ticket's button can say what the tap does.
"""

from __future__ import annotations

from collections.abc import Callable, Collection, Mapping

from ..sync.hlc import HLC
from ..sync.oplog import Line, Op, OrderState
from .reading import is_to_go
from .screen import PASS, said_made

DEVICE = "kitchen"
"""The device the hub's own Ready is written under: no screen's name, and none can sign an operation with it
(a screen's operation is stamped by its own device)."""
BY = "Kitchen screen"
"""Who marked the order Ready, as the check's history says it."""


def packed_at(takeout: str | None, skip: Collection[str]) -> str:
    """Whose word finishes a dish of a to-go order: the takeout station's, or the pass's where that station's
    screen never lists the dish (`skip`: the stations the screen that sent it prints no ticket at)."""
    return takeout if takeout is not None and takeout not in skip else PASS


def finished(
    state: OrderState,
    *,
    takeout: str | None,
    skips: Callable[[str], Collection[str]] = lambda device: frozenset(),
    ticket_waits: bool = False,
    tapped: Mapping[str, Collection[str]] | None = None,
) -> bool:
    """Whether the kitchen's marks say this to-go order is made and packed, and it is one the POS's own Ready
    button is offered for.

    `takeout` is the location's takeout station (None: it has none), `skips(device)` the stations the screen
    that sent a dish prints no ticket at, and `ticket_waits` whether the order was sent ahead and its ticket
    still waits for its time (the printing's to say, `pos.printing.reading.lead_delay`). `tapped` asks it of
    the order as it would stand after more marks: for a line id, the stations that would say it is made."""
    if state.first is None or state.status != "open" or not is_to_go(state):
        return False
    if str(state.fields.get("stage") or "new") != "new" or ticket_waits:
        return False
    dishes = [line for line in state.lines.values() if line.active]
    if not dishes:
        return False
    more = tapped or {}
    return all(_packed(line, takeout, skips, more.get(line.line_id, ())) for line in dishes)


def _packed(
    line: Line, takeout: str | None, skips: Callable[[str], Collection[str]], tapped: Collection[str]
) -> bool:
    if line.fired_at is None:
        return False  # still to send, or on hold: the kitchen has not seen it
    where = packed_at(takeout, skips(line.fired_at.node))
    # (the pass's word is the later one once it is tapped, so it stands for the station's too)
    return where in tapped or PASS in tapped or said_made(line, where) is not None


def readies(
    state: OrderState,
    rows: Mapping[str, Collection[str]],
    *,
    takeout: str | None,
    skips: Callable[[str], Collection[str]] = lambda device: frozenset(),
    ticket_waits: bool = False,
) -> bool:
    """Whether a screen that marks the rest of a ticket finishes its order: `rows` is the ticket's dishes by
    line id, each with what that screen's mark names (`stations` of a line on the screen). False for an
    order that is finished already: nothing is left for a tap to say."""

    def stands(tapped: Mapping[str, Collection[str]] | None) -> bool:
        return finished(state, takeout=takeout, skips=skips, ticket_waits=ticket_waits, tapped=tapped)

    return not stands(None) and stands(rows)


def op_ready(said: Op, stamp: HLC) -> Op:
    """The Ready the hub writes for the kitchen's word `said`, the mark that finished the order. One for a
    mark, by its id: a mark that reaches the hub twice marks once, and an order taken back to cooking and
    finished again is marked again, by the later mark."""
    return Op(f"{said.op_id}:ready", said.order_id, stamp, DEVICE, "set_field", {"stage": "ready", "by": BY})


__all__ = ["BY", "DEVICE", "finished", "op_ready", "packed_at", "readies"]
