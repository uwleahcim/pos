"""Which order on the POS a delivery in Shipday is (`pos.shipday.match`): the check that was sent there
under that number, GloriaFood's number where Shipday carries it, the customer's phone number otherwise, and
nothing rather than a guess."""

from __future__ import annotations

from pos.shipday.match import BY_NUMBER, BY_PHONE, BY_SENT, OnPos, matched, on_pos
from pos.shipday.read import order_of
from pos.sync.oplog import OrderState

from .fake import ELM, OAK, at, order


def shipday(ident: int, number: str, **more) -> dict:
    read = order_of(order(ident, number, **more))
    assert read is not None
    return read


def delivery(order_id: str, phone: str = "7815550101", address: str = ELM, **more) -> OnPos:
    return OnPos(order_id, phone=phone, address=address, **more)


def told(found: dict) -> dict[int, tuple[str, str]]:
    return {ident: (pos.order_id, how) for ident, (pos, how) in found.items()}


def test_an_order_gloriafood_gave_both_is_matched_by_its_number():
    website = delivery("gf-1270166229", online_id="1270166229", phone="7815559999")
    for number in ("1270166229", "#1270166229", " 1270166229 ", "GF-1270166229", "Order 1270166229 (web)"):
        assert told(matched([shipday(1, number)], [website])) == {1: ("gf-1270166229", BY_NUMBER)}, number
    # a longer number that only has it inside is another number
    assert matched([shipday(1, "91270166229", phone="+1 617 555 0000")], [website]) == {}


def test_a_short_number_is_only_matched_when_it_is_the_whole_number():
    short = delivery("gf-12", online_id="12", phone="7815559999")
    assert told(matched([shipday(1, "12", phone="")], [short])) == {1: ("gf-12", BY_NUMBER)}
    assert matched([shipday(1, "Order 12", phone="")], [short]) == {}


def test_without_the_number_the_customer_s_phone_matches_however_it_is_written():
    phoned = delivery("o-7")
    for phone in ("+17815550101", "(781) 555-0101", "781.555.0101", "1 781 555 0101"):
        assert told(matched([shipday(1, "A-55", phone=phone)], [phoned])) == {1: ("o-7", BY_PHONE)}, phone
    assert matched([shipday(1, "A-55", phone="+17815550199")], [phoned]) == {}
    assert matched([shipday(1, "A-55", phone="")], [delivery("o-8", phone="")]) == {}, "no number matches nobody"


def test_a_customer_with_two_deliveries_is_told_apart_by_the_house_number_or_not_at_all():
    home, work = delivery("o-1", address=ELM), delivery("o-2", address=OAK)
    assert told(matched([shipday(1, "A", address="4 Oak Road, Winchester")], [home, work])) == {1: ("o-2", BY_PHONE)}
    assert told(matched([shipday(1, "A", address="12 ELM STREET")], [home, work])) == {1: ("o-1", BY_PHONE)}
    # both to the same door: nothing says which, so neither
    twice = [delivery("o-1"), delivery("o-3")]
    assert matched([shipday(1, "A")], twice) == {}
    assert matched([shipday(1, "A", address="somewhere else")], [home, work]) == {}


def test_a_regular_with_checks_of_two_days_has_each_delivery_on_the_check_of_the_day_it_was_placed():
    # the check of the evening before is still open (nobody ended the delivery), and they order again
    last_night = delivery("o-1", opened_ms=at(19), other_day=True)
    tonight = delivery("o-2", opened_ms=at(18, 30, day=17))
    both = [last_night, tonight]
    earlier, later = shipday(1, "A", placed=at(19, 2)), shipday(2, "B", placed=at(18, 31, day=17))
    assert told(matched([earlier], both)) == {1: ("o-1", BY_PHONE)}
    assert told(matched([later], both)) == {2: ("o-2", BY_PHONE)}
    for listed in ([earlier, later], [later, earlier]):
        assert told(matched(listed, both)) == {1: ("o-1", BY_PHONE), 2: ("o-2", BY_PHONE)}
    # placed after midnight is the evening before: the night ends at four
    assert told(matched([shipday(1, "A", placed=at(1, 30, day=17))], both)) == {1: ("o-1", BY_PHONE)}
    # two checks of the same evening to the same door are still nobody's guess
    again = delivery("o-3", opened_ms=at(20, day=17))
    assert matched([later], [tonight, again]) == {}
    assert told(matched([earlier], [last_night, tonight, again])) == {1: ("o-1", BY_PHONE)}
    # a check that does not say when it was opened tells nothing
    assert matched([earlier], [last_night, delivery("o-4")]) == {}
    # placed on a day neither is of, it is the check of the day that is running, as it always was
    assert told(matched([shipday(3, "C", placed=at(18, day=20))], both)) == {3: ("o-2", BY_PHONE)}
    # their new order is in Shipday before it is on the POS: it is not the check of the evening before
    assert matched([later], [last_night]) == {}
    # nor where Shipday does not say when it was placed, or that check when it was opened
    assert matched([{**earlier, "placed_ms": None}], [last_night]) == {}
    assert matched([earlier], [delivery("o-6", other_day=True)]) == {}
    # GloriaFood's number says it whatever the day
    old = delivery("gf-77", online_id="77", other_day=True)
    assert told(matched([shipday(6, "77", placed=at(18, day=20))], [old])) == {6: ("gf-77", BY_NUMBER)}
    # and the house number still tells where the day does not
    moved = delivery("o-5", address=OAK, opened_ms=at(20, day=17))
    assert told(matched([shipday(4, "D", address="4 Oak Road", placed=at(20, 1, day=17))], [tonight, moved])) == {
        4: ("o-5", BY_PHONE)
    }


def test_each_order_on_the_pos_is_one_delivery_and_the_number_is_looked_at_first():
    website = delivery("gf-1270166229", online_id="1270166229")
    phoned = delivery("o-9")  # the same customer rang up a second order
    found = matched([shipday(2, "A-56"), shipday(1, "1270166229")], [website, phoned])
    assert told(found) == {1: ("gf-1270166229", BY_NUMBER), 2: ("o-9", BY_PHONE)}
    # two of Shipday's for one check: the first has it
    assert told(matched([shipday(1, "A"), shipday(2, "B")], [phoned])) == {1: ("o-9", BY_PHONE)}


def test_a_check_that_was_sent_to_shipday_is_known_by_the_number_it_went_under_before_anything_else():
    # the same customer has two deliveries to the same door: the phone number alone says neither
    first, second = delivery("o-1", sent_as="14-K7QD"), delivery("o-2", sent_as="15-P3XW")
    assert matched([shipday(1, "S-1")], [first, second]) == {}
    assert told(matched([shipday(1, "15-P3XW")], [first, second])) == {1: ("o-2", BY_SENT)}
    assert told(matched([shipday(1, "14-k7qd"), shipday(2, "15-P3XW")], [first, second])) == {
        1: ("o-1", BY_SENT),
        2: ("o-2", BY_SENT),
    }, "however Shipday writes the letters"
    # by Shipday's own id where the check has it, whatever became of the number there
    kept = delivery("o-3", phone="", sent_as="16-AB2C", sent=True, sent_id=9)
    assert told(matched([shipday(9, "renamed", phone="")], [kept])) == {9: ("o-3", BY_SENT)}
    # the number goes before the phone: another customer's phone on Shipday's delivery changes nothing
    other = delivery("o-4", phone="7815550199")
    found = matched([shipday(1, "14-K7QD", phone="+17815550199")], [first, other])
    assert told(found) == {1: ("o-1", BY_SENT)}
    assert found[1][0].about(BY_SENT)["by"] == "sent"
    # a website order has no number of the POS's own to be sent under
    assert on_pos(OrderState("gf-1", fields={**WEBSITE, "order_no": 12})).sent_as == ""


def test_a_voided_check_is_the_order_only_when_none_that_stands_has_the_number():
    voided, rung_again = delivery("o-1", status="void"), delivery("o-2")
    assert told(matched([shipday(1, "A")], [voided, rung_again])) == {1: ("o-2", BY_PHONE)}
    found = matched([shipday(1, "A")], [voided])
    assert told(found) == {1: ("o-1", BY_PHONE)}
    assert found[1][0].about(BY_PHONE)["status"] == "void"


WEBSITE = {
    "order_type": "takeout",
    "handover": "delivery",
    "customer_name": "Linda Chen",
    "phone": "+1 (781) 555-0101",
    "address": ELM,
    "order_no": 12,
    "stage": "new",
    "online": {"source": "gloriafood", "id": "1270166229", "type": "delivery"},
}


def test_only_a_delivery_on_the_pos_is_looked_at():
    fields = WEBSITE
    read = on_pos(OrderState("gf-1270166229", fields=fields))
    assert read == OnPos("gf-1270166229", 12, "Linda Chen", "7815550101", ELM, "1270166229", "open", "new")
    assert read.about(BY_NUMBER) == {
        "order_id": "gf-1270166229",
        "order_no": 12,
        "status": "open",
        "stage": "new",
        "by": "number",
    }
    assert on_pos(OrderState("o-1", fields={**fields, "handover": "pickup"})) is None
    assert on_pos(OrderState("o-2", fields={**fields, "order_type": "dine_in"})) is None
    phoned = on_pos(OrderState("o-3", fields={"order_type": "takeout", "handover": "delivery"}))
    assert phoned == OnPos("o-3", sent_as="POS-KX22"), "an order with nothing on it yet is still one"
