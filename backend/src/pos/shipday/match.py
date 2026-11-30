"""Which order on the POS a delivery in Shipday is.

The same delivery is in two places: GloriaFood hands an accepted order to the POS (`pos.online`) and to
Shipday, each by its own road, and neither tells the other. A screen that shows Shipday's deliveries wants
to say "this is check #12" beside one and open it, so the two are put together here, by what both carry:

1. **GloriaFood's number for the order.** The POS keeps it (`online.id`). Where the number Shipday knows
   the order by (`orderNumber`) is that number, or has it in it as a whole run of digits ("#1270166229"),
   it is the same order. Whether Shipday's GloriaFood link numbers its orders that way is not written
   anywhere that could be read: this is the hopeful case, and the next one is what carries the matching
   if it does not.
2. **The customer's phone number**, among the day's deliveries on the POS that the first rule left over.
   One delivery on the POS with that number is the order. Several (a customer who ordered twice) are told
   apart by the house number of the address; when that does not single one out, nothing is matched: a
   wrong check beside a delivery is worse than none.

Before either, **a delivery the POS itself sent to Shipday** (`pos.shipday.send`) is known by the number it
was sent under, which only that check has: nothing is guessed about it.

An order on the POS is matched to one delivery at most, and a delivery to one order at most. A delivery
that matches nothing is simply not on the POS as far as the hub can tell (an order taken in Shipday by
hand, or one from another day), and a screen says so.

Only deliveries are looked at on the POS side (`pos.sync.oplog.is_delivery`): those of the day of service
that is running, voided ones too (a delivery still out in Shipday whose check was voided on the POS is worth
seeing), and every one that is still open from another day (`OnPos.other_day`). A delivery nobody ended in
Shipday and nobody closed on the POS is still on the Deliveries screen the morning after, and it is still
that check: looked at only among the day's, it was on none once the night had ended, and the screen showed
the check and Shipday's own card beside it. By the phone number, a check of another day is a delivery only
where it was opened on the day of service the delivery was placed on (a regular's new order is in Shipday
before it is on the POS, and is not the check of the evening before), and of checks of several days with
the same number a delivery is the one of its own day.
"""

from __future__ import annotations

import re
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from datetime import date
from typing import Any

from .. import localtime
from ..sync.oplog import OrderState, is_delivery, phone_digits, promised_ms
from .ready import told as told_ready
from .send import dishes, number_for
from .send import sent as sent_to_shipday

BY_NUMBER, BY_PHONE, BY_SENT = "number", "phone", "sent"
ONLINE_ID_MIN = 6
"""A number of GloriaFood's shorter than this is not looked for inside Shipday's: "12" is in everything."""
PHONE_MIN = 7
_DIGITS = re.compile(r"\d+")
_HOUSE = re.compile(r"\s*#?\s*(\d+)")


@dataclass(frozen=True)
class OnPos:
    """A delivery on the POS, as far as the matching and a screen need it."""

    order_id: str
    order_no: int | None = None
    name: str = ""
    phone: str = ""  # digits only, as `phone_digits` gives them
    address: str = ""
    online_id: str = ""  # GloriaFood's number for it; empty for an order rung up at the POS
    status: str = "open"
    stage: str = ""
    # What the check says Shipday was told (`pos.shipday.ready`): Shipday's id of the delivery that was said
    # to be ready for pickup, and when. The board reads it; a screen is told it on the delivery (`ready_ms`).
    told_id: int | None = None
    told_ms: int | None = None
    # The number this check goes to Shipday under where the POS sends it (`pos.shipday.send`): empty for one
    # from the website, which GloriaFood sends. Whether the check says it was sent, and Shipday's id of the
    # delivery it then is, where the check knows it.
    sent_as: str = ""
    sent: bool = False
    sent_id: int | None = None
    dishes: int = 0
    promised_ms: int | None = None
    # When the check was opened (wall-clock ms), and whether it is one of another day of service than the one
    # that is running, still open: such a check is looked at by the matching, and the hub does nothing to
    # Shipday about it by itself and does not offer to send it there.
    opened_ms: int | None = None
    other_day: bool = False

    def about(self, how: str) -> dict[str, Any]:
        """What a screen is told of the check a delivery is: enough to name it and open it."""
        return {
            "order_id": self.order_id,
            "order_no": self.order_no,
            "status": self.status,
            "stage": self.stage,
            "by": how,
        }


def on_pos(state: OrderState, *, other_day: bool = False) -> OnPos | None:
    """An order of the POS's as the matching sees it; None for one that is not brought to the customer.
    `other_day`: it is not of the day of service that is running (and is looked at because it is open)."""
    fields = state.fields
    if not is_delivery(fields):
        return None
    online = fields.get("online")
    number = fields.get("order_no")
    told = told_ready(fields)
    went = sent_to_shipday(fields)
    from_website = isinstance(online, Mapping)
    wanted = promised_ms(fields.get("promised_at"))
    return OnPos(
        order_id=state.order_id,
        order_no=number if isinstance(number, int) and not isinstance(number, bool) else None,
        name=str(fields.get("customer_name") or ""),
        phone=phone_digits(fields.get("phone")),
        address=str(fields.get("address") or ""),
        online_id=str(online.get("id") or "").strip() if isinstance(online, Mapping) else "",
        status=state.status,
        stage=str(fields.get("stage") or ""),
        told_id=told[0] if told is not None else None,
        told_ms=told[1] if told is not None else None,
        sent_as=went["number"] if went is not None else "" if from_website else number_for(state.order_id, number),
        sent=went is not None,
        sent_id=went["id"] if went is not None else None,
        dishes=dishes(state),
        promised_ms=wanted,
        opened_ms=state.first.wall_ms if state.first is not None else None,
        other_day=other_day,
    )


def _same_number(number: str, online_id: str) -> bool:
    if not online_id:
        return False
    bare = number.strip().lstrip("#").strip().casefold()
    if bare == online_id.casefold():
        return True
    return len(online_id) >= ONLINE_ID_MIN and online_id.isdigit() and online_id in _DIGITS.findall(number)


def _house(address: str) -> str:
    found = _HOUSE.match(address)
    return found.group(1) if found else ""


def _day_placed(order: Mapping[str, Any]) -> date | None:
    """The day of service a delivery was placed on, as Shipday says when; None where it does not."""
    placed = order.get("placed_ms")
    if isinstance(placed, bool) or not isinstance(placed, int):
        return None
    return localtime.service_day_of(placed)


def _day_opened(delivery: OnPos) -> date | None:
    """The day of service a check was opened on; None where it does not say when."""
    return None if delivery.opened_ms is None else localtime.service_day_of(delivery.opened_ms)


def _of_its_day(placed: date | None, same: list[OnPos]) -> list[OnPos]:
    """Of several checks that could be a delivery, the ones opened on the day of service it was placed on.
    All of them where that cannot be told (a time is missing) or leaves none: the house number is next."""
    if placed is None or any(d.opened_ms is None for d in same):
        return same
    return [d for d in same if _day_opened(d) == placed] or same


def matched(orders: Sequence[Mapping[str, Any]], deliveries: Sequence[OnPos]) -> dict[int, tuple[OnPos, str]]:
    """For each of Shipday's orders (as `pos.shipday.read.order_of` gives them) that is on the POS: the
    delivery it is there and how that was told (`sent`, `number` or `phone`), by Shipday's id."""
    found: dict[int, tuple[OnPos, str]] = {}
    taken: set[str] = set()
    for order in orders:
        # one the POS sent: Shipday's id as the check wrote it down, or the number only that check goes by
        number = str(order.get("number") or "").strip().casefold()
        same = [
            d
            for d in deliveries
            if d.order_id not in taken
            and ((d.sent_id is not None and d.sent_id == order["id"]) or (number and d.sent_as.casefold() == number))
        ]
        if len(same) == 1:
            found[int(order["id"])] = (same[0], BY_SENT)
            taken.add(same[0].order_id)
    for order in orders:
        number = str(order.get("number") or "")
        if not number or int(order["id"]) in found:
            continue
        same = [d for d in deliveries if d.order_id not in taken and _same_number(number, d.online_id)]
        if len(same) == 1:
            found[int(order["id"])] = (same[0], BY_NUMBER)
            taken.add(same[0].order_id)
    for order in orders:
        if int(order["id"]) in found:
            continue
        phone = phone_digits(order.get("phone"))
        if len(phone) < PHONE_MIN:
            continue
        # a voided check is the order only when nothing that still stands has the number
        same = [d for d in deliveries if d.order_id not in taken and d.phone == phone]
        # a check left open from another day is the order only where it was opened on the day the order was
        # placed: a regular's new order is in Shipday before it is on the POS, and is not last night's check
        placed = _day_placed(order)
        same = [d for d in same if not d.other_day or (placed is not None and _day_opened(d) == placed)]
        standing = [d for d in same if d.status != "void"]
        same = standing or same
        if len(same) > 1:
            same = _of_its_day(placed, same)
        if len(same) > 1:
            house = _house(str(order.get("address") or ""))
            same = [d for d in same if house and _house(d.address) == house]
        if len(same) == 1:
            found[int(order["id"])] = (same[0], BY_PHONE)
            taken.add(same[0].order_id)
    return found


__all__ = ["BY_NUMBER", "BY_PHONE", "BY_SENT", "OnPos", "matched", "on_pos"]
