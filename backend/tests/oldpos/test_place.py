"""An old DOS POS order turned into this POS's operations (pos.oldpos.place), against the restaurant's own menu:
dishes by the old POS's codes, modifiers by its kitchen labels, its prices, and a second read that adds only
what changed."""

from __future__ import annotations

from decimal import Decimal
from functools import cache

from pos.menu.gloriafood import load_restaurant_menu
from pos.menu.service import MenuService
from pos.oldpos.place import BY, DEVICE, VOIDED, OldLine, OldOrder, line_id_for, ops_for, order_id_for
from pos.sync.hlc import Clock
from pos.sync.oplog import Op, OrderState, replay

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
    assert add["priced"]["kitchen"][0]["labels"] == ["XXXhot", "NO MSG", "NO BROCOL"]
    assert add["note"] == "WAVE TO CHEF"  # no choice of the dish's: the cook still reads it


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
    assert (create["order_no"], create["stage"]) == (77, "new")  # the old POS's number is the one called
    assert read(OldOrder("78", kind="togo")).ops == ()


def test_the_rice_and_soup_of_the_website_menu_are_found_by_the_old_labels():
    changed = read(table(OldLine(1, "C03", mods=("BRN RICE",))))
    add = changed.ops[1].data
    assert "note" not in add
    assert [m["label"] for m in add["priced"]["modifiers"] if "rice" in m["label"].lower()] == ["Brown Rice"]


def test_a_dish_the_menu_lacks_prints_where_the_old_pos_printed_it():
    changed = read(table(OldLine(1, "W13", name="MAI TAI", price=Decimal("9.25"), station="bar")))
    kitchen = changed.ops[1].data["priced"]["kitchen"][0]
    assert (kitchen["label"], kitchen["station"]) == ("MAI TAI", "bar")
