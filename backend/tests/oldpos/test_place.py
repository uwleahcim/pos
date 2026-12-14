"""An old DOS POS order turned into this POS's operations (pos.oldpos.place), against the restaurant's own menu:
dishes by the old POS's codes, modifiers by its kitchen labels, its prices, and a second read that adds only
what changed."""

from __future__ import annotations

from datetime import UTC, datetime
from decimal import Decimal
from functools import cache

from pos.menu.gloriafood import load_restaurant_menu
from pos.menu.service import MenuService
from pos.oldpos.place import (
    BY,
    DEVICE,
    VOIDED,
    OldLine,
    OldOrder,
    arrival_ms,
    line_id_for,
    ops_for,
    order_id_for,
)
from pos.orders.ahead import is_ahead
from pos.sync.hlc import HLC, Clock
from pos.sync.oplog import Op, OrderState, is_delivery, replay

DAY = "2026-12-10"
NOW = 1_765_400_000_000


@cache
def menu() -> MenuService:
    return MenuService(load_restaurant_menu()[0])


def read(old: OldOrder, held: OrderState | None = None, now: int = NOW):
    clock = Clock(DEVICE, lambda: now)
    return ops_for(old, held, menu(), day=DAY, stamp=clock.now)


def kinds(ops: tuple[Op, ...]) -> list[str]:
    return [op.kind for op in ops]


def table(*lines: OldLine, **fields) -> OldOrder:
    return OldOrder(number="1042", kind="table", table="12", guests=2, server="AMY", lines=lines, **fields)


def test_a_table_order_goes_on_and_is_sent():
    changed = read(table(OldLine(1, "C13", price=Decimal("19.95")), OldLine(2, "801")))
    assert kinds(changed.ops) == ["create", "add_line", "add_line", "fire"]
    create = changed.ops[0].data
    assert create["order_type"] == "dine_in"
    assert create["table"] == "12"
    assert create["old_pos"] == {"number": "1042", "day": DAY}
    line = changed.ops[1].data
    assert line["line_id"] == line_id_for(order_id_for("1042", DAY), 1)
    assert line["priced"]["unit_price"] == "19.95"
    assert line["by"] == BY
    assert changed.as_written == ()


def test_the_old_price_wins_and_the_menu_price_is_kept():
    changed = read(table(OldLine(1, "C13", price=Decimal("18.00"))))
    priced = changed.ops[1].data["priced"]
    assert priced["unit_price"] == "18.00"
    assert priced["old_pos"]["menu_price"] != "18.00"


def test_modifiers_are_found_by_their_kitchen_labels():
    changed = read(table(OldLine(1, "C13", mods=("XXXhot", "NO MSG", "NO BROCOL", "WAVE TO CHEF"))))
    add = changed.ops[1].data
    chosen = {(s["option_id"], s.get("prefix")) for s in add["request"]["selections"]}
    # NO MSG is an option of its own; NO BROCOL is broccoli with the one-tap NO in front
    assert chosen == {("spice:extra_hot", None), ("preparation:no_msg", None), ("ingredients:broccoli", "no")}
    # WAVE TO CHEF is no choice of the dish's: it is on the dish as written, on a line of its own after the
    # dish's choices, for the cook and on the check
    assert add["priced"]["kitchen"][0]["labels"] == ["XXXhot", "NO MSG", "NO BROCOL", "WAVE TO CHEF"]
    assert add["priced"]["kitchen"][0]["text"].endswith("NO BROCOL · WAVE TO CHEF")
    assert len(add["priced"]["kitchen"][0]["depths"]) == 4
    written = add["priced"]["modifiers"][-1]
    assert (written["label"], written["option_id"], written["price"]) == ("WAVE TO CHEF", None, "0.00")
    assert "note" not in add


def test_each_modifier_the_dish_does_not_offer_is_a_line_of_its_own():
    # fried rice has no soup to choose here: the old POS's cashier typed three all the same
    changed = read(table(OldLine(1, "N01", mods=("MISO SOUP", "WONTON SP", "BRN RICE"))))
    add = changed.ops[1].data
    assert [row["label"] for row in add["priced"]["modifiers"]] == ["MISO SOUP", "WONTON SP", "BRN RICE"]
    assert "note" not in add
    for part in add["priced"]["kitchen"]:
        assert part["labels"][-3:] == ["MISO SOUP", "WONTON SP", "BRN RICE"]
        assert len(part["depths"]) == len(part["labels"])
        assert len(part.get("hidden", part["labels"])) == len(part["labels"])
        for told in part.get("alone", {}).values():
            assert len(told.get("labels", part["labels"])) == len(part["labels"])


def test_a_dish_the_menu_lacks_goes_on_as_written():
    changed = read(table(OldLine(1, "ZZ9", name="MYSTERY DISH", price=Decimal("5.00"), mods=("XTRA HOT",))))
    priced = changed.ops[1].data["priced"]
    assert priced["name"] == "MYSTERY DISH"
    assert priced["unit_price"] == "5.00"
    assert priced["kitchen"][0]["labels"] == ["XTRA HOT"]
    assert changed.as_written == ("MYSTERY DISH",)


def test_reading_the_same_order_again_changes_nothing():
    old = table(OldLine(1, "C13"), OldLine(2, "801"))
    first = read(old)
    held = replay(list(first.ops), first.order_id)
    assert read(old, held, now=NOW + 5000).ops == ()


def test_a_dish_rung_later_is_added_and_sent_by_itself():
    first = read(table(OldLine(1, "C13")))
    held = replay(list(first.ops), first.order_id)
    later = read(table(OldLine(1, "C13"), OldLine(2, "801")), held, now=NOW + 60_000)
    assert kinds(later.ops) == ["add_line", "fire"]
    assert later.ops[0].data["line_id"].endswith("-2")


def test_a_dish_voided_or_gone_on_the_old_pos_is_voided():
    first = read(table(OldLine(1, "C13"), OldLine(2, "801"), OldLine(3, "802")))
    held = replay(list(first.ops), first.order_id)
    later = read(table(OldLine(1, "C13"), OldLine(2, "801", void=True)), held, now=NOW + 60_000)
    assert kinds(later.ops) == ["void_line", "void_line"]
    assert {op.data["line_id"][-2:] for op in later.ops} == {"-2", "-3"}
    assert all(op.data["reason"] == VOIDED for op in later.ops)
    after = replay([*first.ops, *later.ops], first.order_id)
    assert read(table(OldLine(1, "C13"), OldLine(2, "801", void=True)), after, now=NOW + 90_000).ops == ()


def test_a_moved_table_and_a_voided_order():
    first = read(table(OldLine(1, "C13")))
    held = replay(list(first.ops), first.order_id)
    moved = read(OldOrder("1042", table="14", guests=2, server="AMY", lines=(OldLine(1, "C13"),)), held, now=NOW + 1)
    assert kinds(moved.ops) == ["set_field"]
    assert moved.ops[0].data == {"table": "14"}
    voided = read(table(OldLine(1, "C13"), void=True), held, now=NOW + 2)
    assert kinds(voided.ops) == ["void_order"]


def test_a_togo_order_and_one_with_nothing_to_cook():
    togo = read(OldOrder("77", kind="togo", name="Wong", phone="617-555-0100", lines=(OldLine(1, "801"),)))
    create = togo.ops[0].data
    assert create["order_type"] == "takeout"
    assert create["customer_name"] == "Wong"
    assert create["phone"] == "+16175550100"  # as an order here carries a number: a text starts from it
    assert (create["order_no"], create["stage"]) == (77, "new")  # the old POS's number is the one called
    assert read(OldOrder("78", kind="togo")).ops == ()


def test_a_number_goes_on_with_its_country_and_one_already_on_a_check_comes_to():
    old = OldOrder("77", kind="togo", name="Wong", phone="7815550100", lines=(OldLine(1, "801"),))
    first = read(old)
    assert first.ops[0].data["phone"] == "+17815550100"
    # a check made before, with the ten digits as the old POS keeps them
    was = Op(
        f"{first.order_id}:was", first.order_id, HLC(NOW + 1, 0, DEVICE), DEVICE, "set_field", {"phone": "7815550100"}
    )
    held = replay([*first.ops, was], first.order_id)
    later = read(old, held, NOW + 2)
    assert [(op.kind, op.data) for op in later.ops] == [("set_field", {"phone": "+17815550100"})]
    # what is no whole number stays as the old POS has it
    odd = read(OldOrder("78", kind="togo", phone="0000000000", lines=(OldLine(1, "801"),)))
    assert odd.ops[0].data["phone"] == "0000000000"


def test_the_old_message_is_the_orders_note_and_follows_it():
    first = read(OldOrder("77", kind="togo", name="Wong", message="NUT ALLERGY", lines=(OldLine(1, "801"),)))
    assert first.ops[0].data["note"] == "NUT ALLERGY"
    held = replay(list(first.ops), first.order_id)
    # another message, and then none: the note here says what the old POS says
    other = read(OldOrder("77", kind="togo", name="Wong", message="5:30", lines=(OldLine(1, "801"),)), held, NOW + 1)
    assert [(op.kind, op.data) for op in other.ops] == [("set_field", {"note": "5:30"})]
    held = replay([*first.ops, *other.ops], first.order_id)
    none = read(OldOrder("77", kind="togo", name="Wong", lines=(OldLine(1, "801"),)), held, NOW + 2)
    assert [(op.kind, op.data) for op in none.ops] == [("set_field", {"note": ""})]
    after = replay([*first.ops, *other.ops, *none.ops], first.order_id)
    assert not after.fields.get("note")
    assert after.fields["customer_name"] == "Wong"  # what the old POS no longer says of the rest stays
    assert read(OldOrder("77", kind="togo", lines=(OldLine(1, "801"),)), after, NOW + 3).ops == ()


def test_the_customers_remarks_stand_in_the_note_after_the_message():
    lines = (OldLine(1, "801"),)
    both = read(OldOrder("77", kind="togo", message="5:30", remarks=("NUT ALLERGY", "SIDE DOOR"), lines=lines))
    assert both.ops[0].data["note"] == "5:30 · NUT ALLERGY · SIDE DOOR"
    alone = read(OldOrder("77", kind="togo", remarks=("NUT ALLERGY",), lines=lines))
    assert alone.ops[0].data["note"] == "NUT ALLERGY"
    # a remark typed later, on an order that is here already
    held = replay(list(alone.ops), alone.order_id)
    later = read(OldOrder("77", kind="togo", remarks=("NUT ALLERGY", "SIDE DOOR"), lines=lines), held, NOW + 1)
    assert [(op.kind, op.data) for op in later.ops] == [("set_field", {"note": "NUT ALLERGY · SIDE DOOR"})]


def test_a_check_whose_note_was_the_city_comes_to_say_the_message_or_nothing():
    # as the checks of 13 December 2026 were made: the note was the address, which on every order is at
    # least the old POS's own town
    for message in ("TESTING", ""):
        old = OldOrder("11", kind="togo", name="Wong", lines=(OldLine(1, "801"),))
        first = read(old)
        was = Op(
            f"{first.order_id}:was", first.order_id, HLC(NOW + 1, 0, DEVICE), DEVICE, "set_field", {"note": "TOWN, MA"}
        )
        held = replay([*first.ops, was], first.order_id)
        assert held.fields["note"] == "TOWN, MA"
        later = read(
            OldOrder("11", kind="togo", name="Wong", message=message, lines=(OldLine(1, "801"),)), held, NOW + 2
        )
        assert [(op.kind, op.data) for op in later.ops] == [("set_field", {"note": message})]
        assert (replay([*first.ops, was, *later.ops], first.order_id).fields.get("note") or "") == message


def test_the_arrival_time_is_the_time_the_order_is_for_and_follows_the_old_pos():
    def wong(**more) -> OldOrder:
        return OldOrder("77", kind="togo", name="Wong", lines=(OldLine(1, "801"),), **more)

    # half past five on the day of the old POS's file, by the restaurant's clock (EST in December)
    half_past_five = int(datetime(2026, 12, 10, 22, 30, tzinfo=UTC).timestamp() * 1000)
    assert arrival_ms("17:30", DAY) == half_past_five
    assert arrival_ms("", DAY) is None
    first = read(wong(arrival="17:30"))
    create = first.ops[0].data
    assert (create["promised_at"], create["for_later"]) == (half_past_five, True)
    held = replay(list(first.ops), first.order_id)
    assert is_ahead(held, NOW)  # on the list of orders ahead, like one taken here for later
    assert read(wong(arrival="17:30"), held, NOW + 1).ops == ()
    # another time on the old POS is another time here
    moved = read(wong(arrival="18:00"), held, NOW + 1)
    assert [(op.kind, op.data) for op in moved.ops] == [("set_field", {"promised_at": half_past_five + 30 * 60_000})]
    held = replay([*first.ops, *moved.ops], first.order_id)
    # the time taken away there: the order is for now, as a screen here takes a time away
    none = read(wong(), held, NOW + 2)
    assert [(op.kind, op.data) for op in none.ops] == [("set_field", {"for_later": False})]
    held = replay([*first.ops, *moved.ops, *none.ops], first.order_id)
    assert not is_ahead(held, NOW)
    assert read(wong(), held, NOW + 3).ops == ()
    # and named again
    again = read(wong(arrival="18:15"), held, NOW + 3)
    assert again.ops[0].data == {"for_later": True, "promised_at": half_past_five + 45 * 60_000}

    # an order with no arrival time says nothing of one, and a table's order has none whatever its record says
    plain = read(OldOrder("78", kind="togo", lines=(OldLine(1, "801"),))).ops[0].data
    assert "promised_at" not in plain and "for_later" not in plain
    seated = read(table(OldLine(1, "801"), arrival="18:00")).ops[0].data
    assert "promised_at" not in seated and "for_later" not in seated
    assert seated["guests"] == 2


def test_a_delivery_is_a_delivery_with_its_address():
    old = OldOrder(
        "14",
        kind="delivery",
        name="Wong",
        phone="617-555-0100",
        address="12 MAIN ST, WINCHESTER, MA 01890",
        message="RING BELL",
        lines=(OldLine(1, "801"),),
    )
    create = read(old).ops[0].data
    assert (create["order_type"], create["handover"]) == ("takeout", "delivery")
    assert create["address"] == "12 MAIN ST, WINCHESTER, MA 01890"
    assert create["note"] == "RING BELL"  # the note is the message, never the address
    assert is_delivery(replay(list(read(old).ops), read(old).order_id).fields)
    togo = read(OldOrder("77", kind="togo", name="Wong", lines=(OldLine(1, "801"),))).ops[0].data
    assert "handover" not in togo and "address" not in togo and "note" not in togo


def test_the_rice_and_soup_of_the_website_menu_are_found_by_the_old_labels():
    changed = read(table(OldLine(1, "C03", mods=("BRN RICE",))))
    add = changed.ops[1].data
    assert "note" not in add
    assert [m["label"] for m in add["priced"]["modifiers"] if "rice" in m["label"].lower()] == ["Brown Rice"]


def test_a_dish_the_menu_lacks_prints_where_the_old_pos_printed_it():
    changed = read(table(OldLine(1, "W13", name="MAI TAI", price=Decimal("9.25"), station="bar")))
    kitchen = changed.ops[1].data["priced"]["kitchen"][0]
    assert (kitchen["label"], kitchen["station"]) == ("MAI TAI", "bar")
