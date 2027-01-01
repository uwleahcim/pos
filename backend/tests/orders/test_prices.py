"""Prices come from the hub and from nowhere else, and a quantity is a whole number of dishes.

A screen says which dish and which choices (`request`); the hub prices it from its menu. Whatever a screen says
of the price itself (`priced`) is dropped, with choices or without: a dish that names no choices is not on the
menu at all as far as the hub can tell, and is refused. The one dish that needs none of its own is the one
that takes another's place on the same check (`replaces`): it is that dish, at that price. (So is fewer of a
dish the menu has stopped selling: test_fewer_of_a_dish_that_is_gone.py.) The hub's own
dishes (an online order's, `pos.online.place`) never pass this way: they are written straight into the log.

How many of a dish is 1 to `MAX_QTY`, a whole number, on a new dish and on a changed one. And whatever a log
already holds, replaying it never fails on a quantity: what cannot be read is one, and nothing is fewer than
none or more than the most.
"""

from __future__ import annotations

from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.orders.check import check_for
from pos.printing.service import PrintService
from pos.sync.hlc import HLC
from pos.sync.oplog import MAX_QTY, Op, OpStore, replay
from pos.tax import massachusetts

from ..conftest import T0, make_op, seed

DINNER = datetime(2026, 10, 30, 19, 0, tzinfo=UTC)  # a Friday evening: the dinner menu is open
GTC_QUART = {
    "variant_id": "GTC:quart",
    "entry_id": "dinner:87",
    "selections": [{"group_id": "spice", "option_id": "spice:extra"}, {"group_id": "rice", "option_id": "rice:brown"}],
}
LOBSTER = {"unit_price": "48.00", "tax_class": "prepared_food", "name": "Lobster"}


def payload(op_id: str, kind: str, at: int, **data) -> dict:
    return {
        "op_id": op_id,
        "order_id": "o1",
        "hlc": str(HLC(T0 + at, 0, "t1")),
        "device": "t1",
        "kind": kind,
        "data": data,
    }


def client() -> TestClient:
    return TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100),
            menu=MenuService(load_definitions("restaurant"), now=lambda: DINNER),
            taxes=massachusetts(),
            printing=PrintService([]),
        )
    )


def send(c: TestClient, *ops: dict) -> dict:
    return c.post("/orders/o1/ops", json=list(ops)).json()


def codes(answer: dict) -> list[tuple[str, str, str]]:
    return [(r["op_id"], r["error"], r["problems"][0]["code"]) for r in answer["refused"]]


def lines(c: TestClient) -> dict:
    return c.get("/orders/o1").json()["lines"]


# --- the price ------------------------------------------------------------------------------------------


def test_a_dish_with_a_price_of_its_own_and_no_choices_is_refused():
    c = client()
    answer = send(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="Lobster", qty=1, priced={**LOBSTER, "unit_price": "0.01"}),
    )
    assert codes(answer) == [("b", "invalid_line", "no_request")]
    assert answer["accepted"] == ["a"] and lines(c) == {}


def test_a_dish_with_neither_a_price_nor_choices_is_refused_too():
    # it would be on the check for nothing, and its ticket would print all the same
    c = client()
    answer = send(c, payload("a", "create", 0, table="12"), payload("b", "add_line", 1, line_id="L1", item="Lobster"))
    assert codes(answer) == [("b", "invalid_line", "no_request")]
    assert lines(c) == {}


@pytest.mark.parametrize("forged", [{"unit_price": "-50.00"}, {"unit_price": "free"}, {"tax_class": "gratuity"}, 7])
def test_whatever_a_screen_says_of_the_price_the_menu_prices_the_dish(forged):
    c = client()
    answer = send(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="?", qty=2, request=GTC_QUART, priced=forged),
    )
    assert answer["refused"] == []
    priced = lines(c)["L1"]["priced"]
    assert (priced["unit_price"], priced["tax_class"]) == ("25.95", "prepared_food")
    assert c.get("/orders/o1/check").json()["subtotal"] == "51.90"


def test_a_dish_that_takes_anothers_place_with_no_choices_of_its_own_is_that_dish_at_its_price():
    # a dish the hub wrote itself (an online order's, read as it was written) has no choices to send again
    c = client()
    seed(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="Lobster", qty=3, priced=LOBSTER),
    )
    answer = send(
        c,
        payload("c", "void_line", 10, line_id="L1"),
        payload(
            "d", "add_line", 11, line_id="L2", item="Anything", qty=2, replaces="L1", priced={"unit_price": "1.00"}
        ),
    )
    assert answer["refused"] == []
    after = lines(c)
    assert after["L1"]["status"] == "removed"
    assert (after["L2"]["item"], after["L2"]["qty"], after["L2"]["priced"]) == ("Lobster", 2, LOBSTER)
    assert c.get("/orders/o1/check").json()["subtotal"] == "96.00"


def test_a_dish_cannot_take_the_place_of_one_that_is_not_on_the_check_or_has_no_price():
    c = client()
    seed(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="Mystery", qty=1),  # an old line nobody priced
    )
    answer = send(
        c,
        payload("c", "add_line", 10, line_id="L2", item="Lobster", replaces="L9", priced=LOBSTER),
        payload("d", "add_line", 11, line_id="L3", item="Lobster", replaces="L1", priced=LOBSTER),
    )
    assert codes(answer) == [("c", "invalid_line", "no_request"), ("d", "invalid_line", "no_request")]
    assert set(lines(c)) == {"L1"}


def test_it_takes_that_place_only_as_fewer_of_a_dish_the_hub_wrote_voided_in_the_same_batch():
    c = client()
    seed(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="Lobster", qty=3, priced=LOBSTER),
    )
    # nothing takes the lobster off: this would be three more of it, at no word of the menu's
    more = payload("c", "add_line", 10, line_id="L2", item="Lobster", qty=3, replaces="L1")
    assert codes(send(c, more)) == [("c", "invalid_line", "no_request")]
    # nor more of it than the line held: the lobster stays as it was
    answer = send(
        c,
        payload("d", "void_line", 11, line_id="L1"),
        payload("e", "add_line", 12, line_id="L3", item="Lobster", qty=4, replaces="L1"),
    )
    assert codes(answer) == [("e", "invalid_line", "no_request"), ("d", "invalid_void", "not_replaced")]
    assert c.get("/orders/o1/check").json()["subtotal"] == "144.00"
    # and a dish that is off the check already gives its price to nothing
    assert send(c, payload("f", "void_line", 13, line_id="L1"))["refused"] == []
    again = payload("g", "add_line", 14, line_id="L4", item="Lobster", qty=1, replaces="L1")
    assert codes(send(c, again)) == [("g", "invalid_line", "no_request")]
    assert [line["status"] for line in lines(c).values()] == ["removed"]
    assert c.get("/orders/o1/check").json()["subtotal"] == "0.00"


def test_a_dish_rung_from_the_menu_is_replaced_only_by_one_that_names_its_choices():
    # the menu says what it costs now, where it still sells it: its copy brings the choices, as the app's does
    c = client()
    rung = [
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="?", qty=2, request=GTC_QUART),
    ]
    assert send(c, *rung)["refused"] == []
    answer = send(
        c,
        payload("c", "void_line", 10, line_id="L1"),
        payload("d", "add_line", 11, line_id="L2", item="?", qty=1, replaces="L1"),
    )
    assert codes(answer) == [("d", "invalid_line", "no_request"), ("c", "invalid_void", "not_replaced")]
    assert [(line["qty"], line["status"]) for line in lines(c).values()] == [(2, "active")]
    # with its choices it is priced by the menu as it is now
    answer = send(
        c,
        payload("e", "void_line", 12, line_id="L1"),
        payload("f", "add_line", 13, line_id="L3", item="?", qty=1, replaces="L1", request=GTC_QUART),
    )
    assert answer["refused"] == []
    assert lines(c)["L3"]["priced"]["unit_price"] == "25.95"


def test_fewer_and_fewer_of_the_hubs_dish_in_one_batch_is_still_that_dish():
    # a screen back from an outage sends two changes of the same dish at once
    c = client()
    seed(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="Lobster", qty=3, priced=LOBSTER),
    )
    answer = send(
        c,
        payload("c", "void_line", 10, line_id="L1"),
        payload("d", "add_line", 11, line_id="L2", item="Lobster", qty=2, replaces="L1"),
        payload("e", "void_line", 12, line_id="L2"),
        payload("f", "add_line", 13, line_id="L3", item="Lobster", qty=1, replaces="L2"),
    )
    assert answer["refused"] == []
    assert (lines(c)["L3"]["qty"], lines(c)["L3"]["priced"]) == (1, LOBSTER)
    assert c.get("/orders/o1/check").json()["subtotal"] == "48.00"


# --- how many -------------------------------------------------------------------------------------------


@pytest.mark.parametrize("qty", [0, -1, MAX_QTY + 1, 1.5, 2.0, "2", True, None, [2]])
def test_a_new_dish_is_refused_unless_its_quantity_is_a_whole_number_of_dishes(qty):
    c = client()
    answer = send(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="?", qty=qty, request=GTC_QUART),
    )
    assert codes(answer) == [("b", "invalid_line", "bad_qty")]
    assert lines(c) == {}


def test_a_new_dish_may_be_one_to_the_most_and_is_one_when_it_does_not_say():
    c = client()
    answer = send(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="?", request=GTC_QUART),
        payload("c", "add_line", 2, line_id="L2", item="?", qty=MAX_QTY, request=GTC_QUART),
    )
    assert answer["refused"] == []
    assert [line["qty"] for line in lines(c).values()] == [1, MAX_QTY]


@pytest.mark.parametrize("qty", [0, -3, MAX_QTY + 1, 1.5, "2", True, None])
def test_a_changed_quantity_is_refused_unless_it_is_a_whole_number_of_dishes(qty):
    c = client()
    send(
        c,
        payload("a", "create", 0, table="12"),
        payload("b", "add_line", 1, line_id="L1", item="?", qty=2, request=GTC_QUART),
    )
    answer = send(c, payload("c", "set_line", 10, line_id="L1", qty=qty, note="no onions"))
    assert codes(answer) == [("c", "invalid_line", "bad_qty")]
    assert (lines(c)["L1"]["qty"], lines(c)["L1"]["note"]) == (2, "")  # nothing of the operation was kept
    assert send(c, payload("d", "set_line", 11, line_id="L1", qty=5))["refused"] == []
    assert lines(c)["L1"]["qty"] == 5


# --- a log that already holds a quantity nobody can read ---------------------------------------------------


def tea(at: int, **data) -> Op:
    return make_op("add_line", at=at, item="Tea", priced={"unit_price": "3.00", "name": "Tea"}, **data)


@pytest.mark.parametrize(
    ("said", "read"),
    [("abc", 1), (None, 1), ([3], 1), ({"n": 3}, 1), (-3, 0), (0, 0), (10**9, MAX_QTY), (2.9, 2), ("4", 4), (7, 7)],
)
def test_replaying_a_new_dish_never_fails_on_its_quantity(said, read):
    state = replay([make_op("create", at=0, table="12"), tea(1, line_id="L1", qty=said)])
    assert state.lines["L1"].qty == read
    check = check_for(state, massachusetts())  # and the check adds up, whatever the log said
    assert check["subtotal"] == str(3 * read) + ".00"


@pytest.mark.parametrize(("said", "read"), [("abc", 2), (None, 2), ([1], 2), (-3, 0), (10**9, MAX_QTY), (5, 5)])
def test_replaying_a_changed_quantity_never_fails_on_it(said, read):
    state = replay(
        [
            make_op("create", at=0, table="12"),
            tea(1, line_id="L1", qty=2),
            make_op("set_line", at=2, line_id="L1", qty=said),
        ]
    )
    assert state.lines["L1"].qty == read
    assert check_for(state, massachusetts())["subtotal"] == str(3 * read) + ".00"
