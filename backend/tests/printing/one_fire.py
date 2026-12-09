"""The ticket of one fire, read by itself: a handle for the tests.

A hub reads what a batch sent by holding the order before it against the order after it (`kitchen_changes`,
`PrintService.on_ops`) and makes a station's ticket of that (`ticket_for`). A test that wants the ticket of
one fire, with no hub and no printer, asks here.

This was `pos.printing.service.ticket_for_fire` until the audit of 2026-12-08 (item 17): nothing on a hub
called it, and thirteen places in the tests did. tests/printing/test_service.py holds it to the ticket a hub
makes of the same fire.
"""

from __future__ import annotations

from collections.abc import Callable

from pos.printing.service import ticket_for
from pos.printing.ticket import Ticket
from pos.sync.oplog import Op, OrderState


def ticket_for_fire(
    state: OrderState,
    op: Op,
    *,
    station: str,
    ticket_no: int,
    routes: Callable[[str | None], bool] | None = None,
) -> Ticket | None:
    """The lines one `fire` sends: active lines of the fired course (`*` = every course) that no earlier
    fire sent. `state` may be replayed with or without the fire itself."""
    course = op.data.get("course", "*")
    lines = [
        line
        for line in state.ordered_lines()
        if line.active and (course == "*" or line.course == course) and line.fired_at in (None, op.hlc)
    ]
    return ticket_for(
        state,
        lines,
        station=station,
        ticket_no=ticket_no,
        routes=routes,
        course=None if course == "*" else course,
    )
