"""The old DOS POS's order file read into orders (pos.oldpos.reader). The records here are made up in the
layout of the real file (2,384 bytes: a 512-byte head and 52 dishes of 36), which was checked against a real
day's file by hand; no real order is in the repository."""

from __future__ import annotations

import struct
from decimal import Decimal

from pos.oldpos.reader import (
    DISH,
    HEAD,
    RECORD,
    customer_phone,
    customer_remarks,
    order_phone,
    phone_digits,
    read_menu,
    read_order,
    read_orders,
    station_of,
)


def menu_dat(*rows: tuple[str, str]) -> bytes:
    out = bytearray(200)
    for code, name in rows:
        record = bytearray(200)
        record[0 : len(code)] = code.encode()
        record[6 : 6 + len(name)] = name.encode()
        out += record
    return bytes(out)


MENU = read_menu(
    menu_dat(
        ("C13", "BASIL CHICKEN"),
        ("W13", "<MAI TAI"),
        ("~07", "BRN RICE"),
        ("~11", "NO MSG"),
        ("~45", "BROCOL"),
        ("~50", "CASHEW"),
        ("~K07", "*ALASKA RL"),
        ("~40", "----------"),
    )
)


def dish(code: str, price: int, qty: int = 1, mods: tuple[str, ...] = (), sent: int = 1, earlier: int = 0, printers=9):
    """A row of an order. `earlier` is byte 32: 8 on a dish sent in an earlier round than the order's last."""
    raw = bytearray(DISH)
    struct.pack_into("<ih", raw, 0, price, qty)
    raw[6 : 6 + len(code)] = code.encode()
    for at, mod in zip((12, 18), mods, strict=False):
        raw[at : at + len(mod)] = mod.encode()
    raw[31], raw[32], raw[35] = sent, earlier, printers
    return bytes(raw)


def record(
    number: int,
    kind: int,
    dishes: list[bytes],
    *,
    table="",
    server="",
    name="",
    phone="",
    subtotal=None,
    street: str | bytes = "",
    city: str | bytes = "WINCHESTER, MA 01890",
    message: str | bytes = "",
    arrival: str | bytes = "",
):
    raw = bytearray(RECORD)
    struct.pack_into("<h", raw, 2, kind)
    total = 0
    for slot, one in enumerate(dishes):
        raw[HEAD + slot * DISH : HEAD + (slot + 1) * DISH] = one
        total += struct.unpack_from("<ih", one, 0)[0] * struct.unpack_from("<ih", one, 0)[1]
    struct.pack_into("<i", raw, 8, total if subtotal is None else subtotal)
    struct.pack_into("<i", raw, 48, len(dishes))
    struct.pack_into("<h", raw, 136, number)
    for at, text in (
        (138, name),
        (247, server),
        (259, phone),
        (448, table),
        (168, street),
        (209, city),
        (313, message),
        (240, arrival),
    ):
        said = text if isinstance(text, bytes) else text.encode()
        raw[at : at + len(said)] = said
    # what the old POS leaves past the dishes in use: an older order's dish
    raw[HEAD + len(dishes) * DISH : HEAD + (len(dishes) + 1) * DISH] = dish("ZZZ", 999)
    return bytes(raw)


def customer(phone: str, *remarks: str, name: str = "WONG") -> bytes:
    """One record of the old POS's CUSTOMER.DAT: the number's digits, the name, and its two remark lines."""
    raw = bytearray(512)
    for at, text in ((0, phone), (15, name), (86, "WINCHESTER, MA 01890"), *zip((122, 344), remarks, strict=False)):
        raw[at : at + len(text)] = text.encode()
    return bytes(raw)


def gone() -> bytes:
    """A deleted dish, as the old POS leaves it: its row blanked, in its place."""
    return dish("", 0, sent=0, earlier=8, printers=0)


def file(*records: bytes) -> bytes:
    return bytes(RECORD) + b"".join(records)


def test_the_menu_names_modifiers_and_dishes():
    assert MENU.modifiers["07"] == "BRN RICE"
    assert "40" not in MENU.modifiers  # a row of dashes
    assert MENU.dishes["W13"] == "MAI TAI"


def test_a_table_order_is_read():
    data = file(
        record(
            1,
            8,
            [dish("C13", 1995, mods=("~07", "/45")), dish("W13", 925, qty=2, printers=128)],
            table="K3",
            server="BIL",
            phone="999",
        )
    )
    reading = read_orders(data, MENU)
    assert reading.torn == ()
    (order,) = reading.orders
    assert (order.number, order.kind, order.table, order.server, order.phone) == ("1", "table", "K3", "BIL", "")
    first, second = order.lines
    assert (first.seq, first.code, first.qty, first.price) == (1, "C13", 1, Decimal("19.95"))
    assert first.mods == ("BRN RICE", "NO BROCOL")
    assert (second.qty, second.name, second.station) == (2, "MAI TAI", "bar")


def test_a_togo_order_keeps_its_name_and_number():
    data = file(record(1, 2, [dish("C13", 1995)], name="WONG", phone="7815550100"))
    (order,) = read_orders(data, MENU).orders
    assert (order.kind, order.name, order.phone, order.table) == ("togo", "WONG", "7815550100", "")


def test_the_message_is_read_to_its_first_nul_and_no_further():
    # as the live file of 13 December 2026 had them: a message typed over a longer one, and the one a
    # terminal left in an order nobody typed a message for
    typed, left = b"TESTING\0AKE!!!", b"\0O NOT MAKE!!!"
    data = file(
        record(1, 2, [dish("C13", 1995)], message=typed),
        record(2, 4, [dish("C13", 1995)], message=left),
        record(3, 8, [dish("C13", 1995)], table="A1", server="MGR", message="NUT ALLERGY"),
    )
    assert [order.message for order in read_orders(data, MENU).orders] == ["TESTING", "", "NUT ALLERGY"]


def test_the_arrival_time_is_four_digits_of_the_clock_and_nothing_else_is_one():
    # as the backup has them: `1730` for 17:30; a field cut short, or holding no time of day, names no time
    data = file(
        record(1, 2, [dish("C13", 1995)], arrival="1730"),
        record(2, 1, [dish("C13", 1995)], arrival="0905", street="12 MAIN ST"),
        record(3, 2, [dish("C13", 1995)]),
        record(4, 2, [dish("C13", 1995)], arrival="172"),
        record(5, 2, [dish("C13", 1995)], arrival=b"\x00145"),
        record(6, 2, [dish("C13", 1995)], arrival="2575"),
        record(7, 8, [dish("C13", 1995)], table="A1", arrival="1800"),
    )
    assert [order.arrival for order in read_orders(data, MENU).orders] == ["17:30", "09:05", "", "", "", "", "18:00"]


def test_a_delivery_is_one_and_only_a_street_somebody_typed_is_an_address():
    data = file(
        record(1, 1, [dish("C13", 1995)], name="WONG", phone="7815550100", street="12 MAIN ST"),
        record(2, 2, [dish("C13", 1995)], name="WONG"),  # carry out: the city is the old POS's own, on every order
        record(3, 4, [dish("C13", 1995)], street=b"\x002 MAIN ST"),  # walk in, a street left over from another
    )
    first, second, third = read_orders(data, MENU).orders
    assert (first.kind, first.address) == ("delivery", "12 MAIN ST, WINCHESTER, MA 01890")
    assert (second.kind, second.address) == ("togo", "")
    assert (third.kind, third.address) == ("togo", "")


def test_a_customers_remarks_are_read_from_their_record_by_their_number():
    one = customer("7815550100", "NUT ALLERGY", "SIDE DOOR")
    assert (customer_phone(one), customer_remarks(one)) == ("7815550100", ("NUT ALLERGY", "SIDE DOOR"))
    assert customer_remarks(customer("7815550100", "", "SIDE DOOR")) == ("SIDE DOOR",)
    assert customer_remarks(customer("7815550100")) == ()
    # the number on an order, set against it: its digits, and none for the area code the form fills in
    assert order_phone(record(1, 2, [dish("C13", 1995)], phone="7815550100")) == "7815550100"
    assert order_phone(record(1, 2, [dish("C13", 1995)], phone="781")) == ""
    assert phone_digits("(781) 555-0100") == "7815550100"


def test_a_dish_with_no_code_carries_on_the_one_before():
    data = file(record(1, 8, [dish("C13", 1995, mods=("~07", "+50")), dish("", 0, mods=("~K07",))]))
    (order,) = read_orders(data, MENU).orders
    (line,) = order.lines
    assert line.mods == ("BRN RICE", "EXTRA CASHEW", "*ALASKA RL")


def test_a_mark_with_no_code_is_nothing():
    data = file(record(1, 8, [dish("C13", 1995, mods=("~\x007", "~\x008"))]))
    assert read_orders(data, MENU).orders[0].lines[0].mods == ()


def test_a_dish_not_sent_yet_is_read_as_not_sent_and_a_deleted_dish_is_gone():
    data = file(record(1, 8, [dish("C13", 1995), dish("C13", 1995, sent=0), gone()]), record(2, 4, []))
    first, second = read_orders(data, MENU).orders
    assert [(line.seq, line.sent) for line in first.lines] == [(1, True), (2, False)]
    assert second.lines == ()


def test_a_dish_of_an_earlier_round_is_a_dish_like_any_other():
    """13 December 2026, order 9 on the live file: the dishes of the rounds before the last carry 8 in byte
    32, their rows of modifiers too, and the old POS shows and charges every one. A blanked row between them
    is a deleted dish, and the rows after it keep their numbers."""
    menu = read_menu(menu_dat(("C13", "BASIL CHICKEN"), ("801", "MISO SOUP"), ("~11", "NO MSG"), ("~12", "CRISPY")))
    rows = [
        dish("C13", 1995, mods=("~11",), earlier=8),
        dish("", 0, mods=("~12", "~11"), earlier=8),  # two more modifiers for the dish before it
        gone(),
        dish("801", 350, earlier=8),
        dish("C13", 1995),
        dish("", 0, mods=("~12",)),
    ]
    order = read_order(record(9, 4, rows, subtotal=1995), 9, menu, by_subtotal=False)
    assert order is not None
    assert [(line.seq, line.code, line.mods, line.void) for line in order.lines] == [
        (1, "C13", ("NO MSG", "CRISPY", "NO MSG"), False),
        (4, "801", (), False),
        (5, "C13", ("CRISPY",), False),
    ]
    assert read_order(record(9, 4, rows), 9, menu) is not None  # every row counts in the subtotal


def test_a_record_caught_half_written_is_left_for_the_next_copy():
    good = record(1, 8, [dish("C13", 1995)])
    torn = record(2, 8, [dish("C13", 1995)], subtotal=5)
    misplaced = record(7, 8, [dish("C13", 1995)])
    reading = read_orders(file(good, torn, misplaced) + record(4, 8, [dish("C13", 1995)])[:900], MENU)
    assert [order.number for order in reading.orders] == ["1"]
    assert reading.torn == (2, 3, 4)


def test_where_the_old_pos_printed_a_dish():
    assert station_of(9) == "wok1"  # chef and takeout
    assert station_of(14) == "sushi"  # appetizers, sushi and takeout
    assert station_of(10) == "fryer"
    assert station_of(136) == "bar"
    assert station_of(8) == "takeout"
    assert station_of(0) is None


def test_an_open_order_whose_subtotal_lags_is_read_when_the_reader_is_told_it_is_whole():
    menu = read_menu(menu_dat(("C13", "BASIL CHICKEN")))
    lagging = record(6, 2, [dish("C13", 1995), dish("801", 350)], subtotal=1995)
    assert read_order(lagging, 6, menu) is None
    assert read_order(lagging, 6, menu, by_subtotal=False) is not None
