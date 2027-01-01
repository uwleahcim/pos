"""A new thing a screen names itself, so that one sent twice is made once (docs/hub-reliability.md).

A host adds a party to the waitlist, the hub takes it, and the answer is lost on the way back: a tablet
between two access points, or an app that hears nothing from the hub's first address and turns to its second
(`PosApi._send`). The screen cannot tell whether the party is on the list, so the call is sent again, and a
hub that names the party itself takes the second call for another party.

So the screen names what it adds. The body of the call carries `id`, made by the screen and shaped like the
ids the hub makes itself: 32 digits and letters a to f. The hub makes the thing under that id. A call whose
id is there already makes nothing: it is answered with what the first one made, as it stands now, whatever
the second one says and whatever was done with the thing since. A call without `id` is made as it always
was, under an id of the hub's own, which is what a screen of an older build sends.

Six calls take it: `POST /waitlist`, `POST /waitlist/{id}/text`, `POST /reservations`, `POST /notes`,
`POST /logbook` and `POST /waste`. The same holds elsewhere under names of their own: a punch at the time
clock (`punch_id`), a change of points by hand (`id`), a text (`id`) and every step of an order (`op_id`).

Only this shape is taken, and anything else is refused with the body (422) before a rule reads it. An id is
part of an address (`PUT /waitlist/{id}`), and a reservation whose id begins `gf-` is one the website made
(`pos.reservations.WEBSITE`): a screen's id can be neither a path of its own nor the website's.
"""

from __future__ import annotations

from typing import Any

from pydantic import Field

ID = r"^[0-9a-f]{32}$"
"""What a screen may name a new thing: what `uuid.uuid4().hex` gives, which is what the hub names its own."""


def named(what: str) -> Any:
    """The `id` of a body that makes `what` (a party, a note): left out, the hub makes one."""
    return Field(None, pattern=ID, description=f"what the screen calls {what}: sent twice, it is made once")
