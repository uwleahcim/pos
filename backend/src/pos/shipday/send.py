"""A delivery taken at the POS, sent to Shipday.

Until this, every delivery in Shipday got there by another road: GloriaFood hands the website's orders to
Shipday itself. A delivery rung up at the POS (a phone order, a counter order, a catering order that is
brought) was on the POS alone, and a Shipday driver could only be given it after somebody typed it into
Shipday's own app. Here the hub makes the delivery in Shipday from the check (`POST /orders`), when a person
at a terminal asked for exactly that (`pos.api.shipday`).

**It makes a real delivery.** Shipday's drivers can be given it, and Shipday tells its customer whatever the
restaurant's account has Shipday tell customers. It is the one call that carries something of the POS out of
the building: what a delivery is (`body_for`). Nothing is sent by the hub itself.

**Which check can be sent** (`cannot`): an open delivery that has dishes on it, a phone number Shipday can
take and an address, that has not left with a driver of the POS's own, was not sent before, and did not come
from the website (GloriaFood sends that one itself: sending it again would make it twice).

**Once.** A check goes to Shipday under a number of its own (`number_for`): the check's number on the POS,
which is what the bag says, and four letters and digits made from the order's id, so that no other day's
check has the same. Shipday's list is read before anything is sent, and a delivery already there under that
number is this check's: nothing is sent again, whoever sent it and whether or not the answer came back.
That it was sent is written on the check (`FIELD`, by an operation with a fixed id), so it is not offered
again once the delivery has left Shipday's list, and the check's history says who sent it.

**After it is sent** it is a delivery in Shipday like any other: the matching finds its check by the number
(`pos.shipday.match`), it can be given to a driver and marked, a check marked Ready tells Shipday it is ready
for pickup (`pos.shipday.ready`), and what Shipday says moves the check (`pos.shipday.follow`).

**What Shipday is not told afterwards.** A check that changes after it was sent (a dish more, another
address, money taken) changes nothing in Shipday: the delivery there stays as it was sent.

Shipday's page for the call ("Insert Order", read 2026-11-28) asks for a number, the customer's name, address
and phone number, and the restaurant's name and address; everything else may be left out. It does not say
what a number sent twice does, whether the customer is told, or where the new delivery stands. Its times are
said to be UTC. None of it was ever tried against Shipday itself.
"""

from __future__ import annotations

import hashlib
from collections.abc import Callable, Mapping
from datetime import UTC, datetime
from decimal import Decimal, InvalidOperation
from typing import Any

from ..sync.hlc import HLC
from ..sync.oplog import Op, OrderState, in_words, is_delivery, promised_ms
from ..twilio import e164
from .follow import BY, DEVICE
from .follow import SENT_FIELD as FIELD

# `FIELD` (`shipday_sent`) is the order field that keeps that a check was sent to Shipday, which only the
# hub writes: `{id, number, at_ms, found}`: Shipday's own id of the delivery it made (None where its answer
# named none), the number it was sent under, when, and `found`: the hub read it off Shipday's list under the
# check's number and nobody at this hub is known to have tapped it (the location's other hub sent it, or the
# hub restarted before it could write).

NOT_DELIVERY, CLOSED, ONLINE, SENT, LEFT, EMPTY, NO_PHONE, NO_ADDRESS = (
    "not_delivery",
    "closed",
    "online",
    "sent",
    "left",
    "empty",
    "no_phone",
    "no_address",
)
"""Why a check is not sent to Shipday: it is no delivery; it is closed or voided; it came from the website,
which sends it to Shipday itself; it was sent already; it has left with a driver, or was delivered; it has
no dish on it; it has no phone number Shipday can take; it has no address."""
MENDED_ON_THE_CHECK = (NO_PHONE,)
"""The reasons a person can put right on the check itself: a screen lists such a delivery and says what it
lacks."""

SOURCE = "POS"
"""Where Shipday is told the delivery came from (`orderSource`)."""
NAME_MAX, ADDRESS_MAX, NOTE_MAX, DISH_MAX, DISHES_MAX = 80, 200, 300, 80, 60
NO_NAME = "Customer"
"""What a customer is called to Shipday where the check has no name: Shipday wants one."""
_CODE = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"  # no 0 and O, no 1 and I: it is read off a phone and said aloud
_STAGES_GONE = ("out", "picked_up")


def _line(value: Any, most: int) -> str:
    return " ".join(str(value or "").split())[:most]


def _amount(value: Any) -> Decimal:
    try:
        amount = Decimal(str(value))
    except (InvalidOperation, ValueError):
        return Decimal(0)
    return amount if amount.is_finite() else Decimal(0)


def number_for(order_id: str, order_no: Any) -> str:
    """The number a check goes to Shipday under ("14-K7QD"): its number on the POS, as the bag and the
    ticket say it, and four letters and digits made from the order's id. The same check always has the same
    one, and no other check does: that is how a delivery in Shipday is known to be this check's."""
    digest = hashlib.sha256(order_id.encode()).digest()
    code = "".join(_CODE[byte % len(_CODE)] for byte in digest[:4])
    known = isinstance(order_no, int) and not isinstance(order_no, bool) and order_no > 0
    return f"{order_no}-{code}" if known else f"POS-{code}"


def sent(fields: Mapping[str, Any]) -> dict[str, Any] | None:
    """What a check says of having been sent to Shipday: `id` (Shipday's, or None), `number`, `at_ms`,
    `found`; None where it was not sent, or where what is written cannot be read."""
    said = fields.get(FIELD)
    if not isinstance(said, Mapping):
        return None
    ident, number, at = said.get("id"), said.get("number"), said.get("at_ms")
    if not isinstance(number, str) or not number or not isinstance(at, int) or isinstance(at, bool):
        return None
    if ident is not None and (not isinstance(ident, int) or isinstance(ident, bool)):
        return None
    return {"id": ident, "number": number, "at_ms": at, "found": said.get("found") is True}


def dishes(state: OrderState) -> int:
    """How many dishes are on a check, as its customer would count them."""
    return sum(max(1, int(line.qty)) for line in state.lines.values() if line.status == "active")


def cannot(state: OrderState) -> str | None:
    """Why a check is not sent to Shipday as it stands; None for one that can be."""
    fields = state.fields
    if state.first is None or not is_delivery(fields):
        return NOT_DELIVERY
    if state.status != "open":
        return CLOSED
    if isinstance(fields.get("online"), Mapping):
        return ONLINE
    if fields.get(FIELD) is not None:
        return SENT
    if str(fields.get("stage") or "new") in _STAGES_GONE:
        return LEFT
    if not any(line.status == "active" for line in state.lines.values()):
        return EMPTY
    if not _line(in_words(fields, "address"), ADDRESS_MAX):
        return NO_ADDRESS
    if e164(in_words(fields, "phone")) is None:
        return NO_PHONE
    return None


def collects(check: Mapping[str, Any]) -> Decimal:
    """What is still to pay on a check: what the driver takes at the door."""
    return max(_amount(check.get("due")), Decimal(0))


def body_for(
    state: OrderState, check: Mapping[str, Any], *, number: str, pickup_name: str, pickup_address: str
) -> dict[str, Any]:
    """What Shipday is sent to make a delivery of a check (`POST /orders`), by the names on its page.

    The customer's name, address and phone number, and the note for the driver; the restaurant's name and
    address, which is where the driver picks it up; when it is wanted at the door, where the check says
    (`promised_at`, as a day and a time of day in UTC); the dishes by name with how many and their price;
    and the money: tax, the delivery fee, what came off, the total, and how it is paid. `cash` says that
    money is still to pay on the check, which the driver takes at the door; `credit_card` that nothing is.
    Where part of it is paid, the note says how much is left to take.

    Nothing else of the check is sent: no dish's choices or notes, no allergy, nothing of who took the
    order."""
    fields = state.fields
    total, due = _amount(check.get("total")), collects(check)
    note = _line(in_words(fields, "event_note"), NOTE_MAX)
    if Decimal(0) < due < total:
        note = _line(f"Collect ${due:.2f} at the door (the rest is paid). {note}", NOTE_MAX)
    body: dict[str, Any] = {
        "orderNumber": number,
        "customerName": _line(in_words(fields, "customer_name"), NAME_MAX) or NO_NAME,
        "customerAddress": _line(in_words(fields, "address"), ADDRESS_MAX),
        "customerPhoneNumber": e164(in_words(fields, "phone")) or "",
        "restaurantName": _line(pickup_name, NAME_MAX),
        "restaurantAddress": _line(pickup_address, ADDRESS_MAX),
        "orderSource": SOURCE,
        "orderItem": [
            {
                "name": _line(row.get("name"), DISH_MAX),
                "quantity": int(row.get("qty") or 1),
                "unitPrice": _number(row.get("unit_price")),
            }
            for row in list(check.get("lines") or ())[:DISHES_MAX]
        ],
        "tax": _number(check.get("tax")),
        "totalOrderCost": _number(total),
        "paymentMethod": "cash" if due > 0 else "credit_card",
    }
    fee = next((row for row in check.get("charges") or () if isinstance(row.get("delivery"), Mapping)), None)
    if fee is not None:
        body["deliveryFee"] = _number(fee.get("amount"))
    if _amount(check.get("discount_total")) > 0:
        body["discountAmount"] = _number(check.get("discount_total"))
    if note:
        body["deliveryInstruction"] = note
    wanted = promised_ms(fields.get("promised_at"))
    if wanted is not None:
        at = datetime.fromtimestamp(wanted / 1000, UTC)
        body["expectedDeliveryDate"] = f"{at:%Y-%m-%d}"
        body["expectedDeliveryTime"] = f"{at:%H:%M:%S}"
    return body


def _number(value: Any) -> float:
    """An amount as Shipday's page wants one: a number, to the cent."""
    return float(_amount(value).quantize(Decimal("0.01")))


def op_id(order_id: str) -> str:
    """The id of the operation that writes on a check that it was sent to Shipday: one for a check, whoever
    sent it and however often the hub looks."""
    return f"{order_id}:shipday-sent"


def op_sent(
    order_id: str, ident: int | None, number: str, at_ms: int, *, by: str | None, stamp: Callable[[], HLC]
) -> Op:
    """The operation that writes it on the check. `by` is who tapped Send to Shipday; None where the hub
    read the delivery off Shipday's list and does not know who sent it, which the check's history then
    says."""
    word = {"id": None if ident is None else int(ident), "number": number, "at_ms": int(at_ms), "found": by is None}
    return Op(op_id(order_id), order_id, stamp(), DEVICE, "set_field", {FIELD: word, "by": by or BY})


__all__ = [
    "CLOSED",
    "EMPTY",
    "FIELD",
    "LEFT",
    "MENDED_ON_THE_CHECK",
    "NOT_DELIVERY",
    "NO_ADDRESS",
    "NO_PHONE",
    "ONLINE",
    "SENT",
    "body_for",
    "cannot",
    "collects",
    "dishes",
    "number_for",
    "op_id",
    "op_sent",
    "sent",
]
