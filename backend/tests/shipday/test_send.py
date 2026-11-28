"""A delivery taken at the POS, as it is sent to Shipday (`pos.shipday.send`): which check can be sent, the
number it goes under, what Shipday is told of it and what it is not, and what is written on the check."""

from __future__ import annotations

import itertools
from datetime import UTC, datetime
from typing import Any

from pos.shipday.follow import BY, DEVICE
from pos.shipday.send import (
    CLOSED,
    EMPTY,
    FIELD,
    LEFT,
    NO_ADDRESS,
    NO_PHONE,
    NOT_DELIVERY,
    ONLINE,
    SENT,
    body_for,
    cannot,
    collects,
    dishes,
    number_for,
    op_id,
    op_sent,
    sent,
)
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, OrderState, replay

from .fake import OAK, at

NOW = at(18, 40)
_n = itertools.count(1)


def op(kind: str, /, **data: Any) -> Op:
    n = next(_n)
    return Op(f"o-7:{n}", "o-7", HLC(NOW - 600_000 + n, 0, "t1"), "t1", kind, data)


def phoned(*more: Op, dish: bool = True, **fields: Any) -> OrderState:
    """A delivery somebody rang up at the POS: Raj Patel's, with one dish on it unless said."""
    said = {
        "order_type": "takeout",
        "handover": "delivery",
        "order_no": 14,
        "customer_name": "Raj Patel",
        "phone": "781 555 0102",
        "address": OAK,
        **fields,
    }
    ops = [op("create", **said), *([op("add_line", line_id="L1", item="Tea", qty=2)] if dish else []), *more]
    return replay(ops, "o-7")


def bill(**more: Any) -> dict[str, Any]:
    """The check of it, as the hub works it out: nothing paid."""
    return {
        "lines": [{"name": "Tea", "qty": 2, "unit_price": "3.00"}],
        "charges": [],
        "discount_total": "0.00",
        "tax": "0.42",
        "total": "6.42",
        "due": "6.42",
        **more,
    }


def body(state: OrderState, check: dict[str, Any]) -> dict[str, Any]:
    return body_for(state, check, number="14-K7QD", pickup_name="China Sky", pickup_address="1 Main St, Winchester")


def test_a_check_has_one_number_for_shipday_that_no_other_check_has():
    assert number_for("o-7", 1) == "1-NCMA"
    assert number_for("o-7", 1) == number_for("o-7", 1), "always the same for the same check"
    assert number_for("o-8", 1) != number_for("o-7", 1), "another day's check #1 is another number"
    for unknown in (None, 0, -3, True, "14"):
        assert number_for("o-7", unknown) == "POS-NCMA", unknown
    # letters and digits that are not mistaken for each other when read off a phone
    codes = {number_for(f"o-{n}", n).split("-")[1] for n in range(1, 400)}
    assert all(len(code) == 4 and not set(code) & set("01IO") for code in codes)


def test_only_an_open_delivery_of_the_pos_s_own_with_dishes_a_phone_and_an_address_can_be_sent():
    assert cannot(phoned()) is None
    assert cannot(OrderState("o-9")) == NOT_DELIVERY, "no such check"
    assert cannot(phoned(handover="pickup")) == NOT_DELIVERY
    assert cannot(phoned(order_type="dine_in")) == NOT_DELIVERY
    assert cannot(phoned(op("close"))) == CLOSED
    assert cannot(phoned(op("void_order", reason="rung twice"))) == CLOSED
    assert cannot(phoned(online={"id": "1270166229"})) == ONLINE, "GloriaFood sends the website's orders itself"
    for stage in ("out", "picked_up"):
        assert cannot(phoned(stage=stage)) == LEFT, stage
    for stage in ("new", "cooking", "ready"):
        assert cannot(phoned(stage=stage)) is None, stage
    assert cannot(phoned(dish=False)) == EMPTY
    assert cannot(phoned(op("void_line", line_id="L1"))) == EMPTY, "a dish that was taken off is no dish"
    assert cannot(phoned(address="  ")) == NO_ADDRESS
    for phone in ("", "555 0102", "call the front desk"):
        assert cannot(phoned(phone=phone)) == NO_PHONE, phone
    assert dishes(phoned()) == 2 and dishes(phoned(dish=False)) == 0


def test_a_check_that_says_it_was_sent_is_not_sent_again():
    word = {"id": 7101, "number": "14-K7QD", "at_ms": NOW, "found": False}
    state = phoned(op("set_field", **{FIELD: word}))
    assert cannot(state) == SENT
    assert sent(state.fields) == word
    assert sent(phoned().fields) is None
    # Shipday's answer named no id: it was sent all the same
    assert sent({FIELD: {"id": None, "number": "14-K7QD", "at_ms": NOW}}) == {**word, "id": None}
    # what cannot be read says nothing, and still is not sent a second time
    for odd in ("yes", {"number": "", "at_ms": NOW}, {"number": "14-K7QD", "at_ms": "now"}, {"id": "x"}):
        assert sent({FIELD: odd}) is None, odd
        assert cannot(phoned(op("set_field", **{FIELD: odd}))) == SENT, odd


def test_shipday_is_told_who_where_what_and_the_money_and_nothing_else():
    state = phoned(
        op("set_line", line_id="L1", note="no sugar", modifiers=[{"name": "Large"}]),
        op("allergy", allergies=["peanut"]),
        event_note="Side   door,\nring twice",
        opened_by="Amy",
        table="",
    )
    assert body(state, bill()) == {
        "orderNumber": "14-K7QD",
        "customerName": "Raj Patel",
        "customerAddress": OAK,
        "customerPhoneNumber": "+17815550102",
        "restaurantName": "China Sky",
        "restaurantAddress": "1 Main St, Winchester",
        "orderSource": "POS",
        "orderItem": [{"name": "Tea", "quantity": 2, "unitPrice": 3.0}],
        "tax": 0.42,
        "totalOrderCost": 6.42,
        "paymentMethod": "cash",
        "deliveryInstruction": "Side door, ring twice",
    }
    # a check without a name still has one for Shipday, which wants one
    assert body(phoned(customer_name=" "), bill())["customerName"] == "Customer"


def test_the_money_says_what_the_driver_takes_at_the_door():
    unpaid, paid = bill(), bill(due="0.00")
    assert (collects(unpaid), body(phoned(), unpaid)["paymentMethod"]) == (collects({"due": "6.42"}), "cash")
    assert (float(collects(paid)), body(phoned(), paid)["paymentMethod"]) == (0.0, "credit_card")
    assert "deliveryInstruction" not in body(phoned(), paid)
    # part of it is paid: the note says how much is left, before whatever the note said
    part = body(phoned(event_note="Side door"), bill(due="2.00"))
    assert part["paymentMethod"] == "cash"
    assert part["deliveryInstruction"] == "Collect $2.00 at the door (the rest is paid). Side door"
    assert body(phoned(), bill(due="2.00"))["deliveryInstruction"] == "Collect $2.00 at the door (the rest is paid)."
    # overpaid, or a number that is none: nothing is to collect
    for odd in ("-1.00", "NaN", None, "a lot"):
        assert body(phoned(), bill(due=odd))["paymentMethod"] == "credit_card", odd


def test_the_delivery_fee_what_came_off_and_the_time_it_is_wanted_are_said_where_the_check_has_them():
    plain = body(phoned(), bill())
    assert not {"deliveryFee", "discountAmount", "expectedDeliveryDate", "expectedDeliveryTime"} & set(plain)
    wanted = int(datetime(2026, 11, 29, 0, 15, tzinfo=UTC).timestamp() * 1000)  # 7:15 PM in Winchester
    said = body(
        phoned(promised_at=wanted),
        bill(
            charges=[
                {"name": "Bag", "amount": "0.10"},
                {"name": "Delivery", "amount": "4.00", "delivery": {"miles": 2}},
            ],
            discount_total="1.50",
        ),
    )
    assert (said["deliveryFee"], said["discountAmount"]) == (4.0, 1.5)
    assert (said["expectedDeliveryDate"], said["expectedDeliveryTime"]) == ("2026-11-29", "00:15:00"), "in UTC"
    assert "expectedDeliveryDate" not in body(phoned(promised_at="soon"), bill())


def test_what_is_long_is_cut_and_a_check_with_many_dishes_sends_the_first_sixty():
    long = body(
        phoned(customer_name="R" * 200, address="4 Oak Road " * 40, event_note="ring " * 100),
        bill(lines=[{"name": f"Dish {n} " + "x" * 100, "qty": 1, "unit_price": "1.00"} for n in range(80)]),
    )
    assert len(long["customerName"]) == 80 and len(long["customerAddress"]) <= 200
    assert len(long["deliveryInstruction"]) <= 300
    assert len(long["orderItem"]) == 60 and all(len(row["name"]) <= 80 for row in long["orderItem"])


def test_that_it_was_sent_is_written_once_by_the_hub_and_says_who():
    stamp = lambda: HLC(NOW, 0, DEVICE)  # noqa: E731
    tapped = op_sent("o-7", 7101, "14-K7QD", NOW, by="Amy", stamp=stamp)
    assert (tapped.op_id, tapped.order_id, tapped.device, tapped.kind) == (op_id("o-7"), "o-7", DEVICE, "set_field")
    assert op_id("o-7") == "o-7:shipday-sent"
    assert tapped.data == {FIELD: {"id": 7101, "number": "14-K7QD", "at_ms": NOW, "found": False}, "by": "Amy"}
    # read off Shipday's list: nobody at this hub is known to have sent it
    found = op_sent("o-7", None, "14-K7QD", NOW, by=None, stamp=stamp)
    assert found.data == {FIELD: {"id": None, "number": "14-K7QD", "at_ms": NOW, "found": True}, "by": BY}
    assert found.op_id == tapped.op_id == op_id("o-7"), "one operation for a check, whoever sent it"
