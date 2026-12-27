"""Nothing stays in the log of a dish that did not come (docs/order-log-integrity.md).

A batch rings a dish in and says more of it further down: how many, a hold, or it takes the dish off again.
Where a rule refuses the dish, what the same batch says of it is refused with it. The log used to keep those
changes: the check read right, because the replay passes over a change to a dish it does not hold, but a
take-off left a dish with no name behind (the shift test of 2026-12-25).
"""

from __future__ import annotations

from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.printing.service import PrintService
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from ..conftest import T0
from .test_counts import ROLL, count
from .test_menu_orders import DINNER, GTC_QUART

NO_SUCH = {"variant_id": "no_such_dish:regular"}
NOT_ADDED = "That dish was not added to the check."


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
    answer = c.post("/orders/o1/ops", json=list(ops))
    assert answer.status_code == 202, answer.text
    return answer.json()


def codes(answer: dict) -> list[tuple[str, str, str]]:
    return [(r["op_id"], r["error"], r["problems"][0]["code"]) for r in answer["refused"]]


def stored(c: TestClient) -> list[str]:
    """The operations the log kept, by id."""
    return [op.op_id for op in c.app.state.store.for_order("o1")]


def opened(c: TestClient) -> None:
    assert send(c, payload("a", "create", 0, table="12", guests=2, order_type="dine_in"))["refused"] == []


def test_what_a_batch_says_of_a_dish_the_hub_refused_is_refused_with_it():
    c = client()
    opened(c)
    answer = send(
        c,
        payload("b", "add_line", 1, line_id="L1", qty=1, request=GTC_QUART),
        payload("c", "add_line", 2, line_id="L2", qty=1, request=NO_SUCH),  # no dish of the menu's
        payload("d", "set_line", 3, line_id="L2", qty=3),
        payload("e", "set_line", 4, line_id="L2", on_hold=True),
        payload("f", "add_line", 5, line_id="L3", qty=1, request=GTC_QUART),
        payload("g", "set_line", 6, line_id="L1", qty=2),  # of a dish that came: as ever
        payload("h", "fire", 7, course="*"),
    )
    assert codes(answer) == [
        ("c", "invalid_line", "unknown_variant"),
        ("d", "invalid_line", "dish_refused"),
        ("e", "invalid_line", "dish_refused"),
    ]
    assert [r["problems"][0]["message"] for r in answer["refused"][1:]] == [NOT_ADDED, NOT_ADDED]
    assert answer["accepted"] == ["b", "f", "g", "h"]
    assert stored(c) == ["a", "b", "f", "g", "h"]  # nothing of the dish that did not come
    lines = c.get("/orders/o1").json()["lines"]
    assert {i: (line["qty"], line["status"], line["fired"]) for i, line in lines.items()} == {
        "L1": (2, "active", True),
        "L3": (1, "active", True),
    }


def test_a_refused_dish_taken_off_again_in_the_same_batch_leaves_no_dish_without_a_name():
    c = client()
    opened(c)
    answer = send(
        c,
        payload("b", "add_line", 1, line_id="L1", qty=1, request=NO_SUCH),
        payload("c", "void_line", 2, line_id="L1"),
    )
    assert codes(answer) == [("b", "invalid_line", "unknown_variant"), ("c", "invalid_line", "dish_refused")]
    assert answer["accepted"] == [] and stored(c) == ["a"]
    assert c.get("/orders/o1").json()["lines"] == {}


def test_whichever_rule_refused_the_dish():
    # none left of a counted dish: that is judged after the menu priced the dish, and it is the same
    c = client()
    opened(c)
    count(c, remaining=1)
    answer = send(
        c,
        payload("b", "add_line", 1, line_id="L1", qty=1, request=ROLL),
        payload("c", "add_line", 2, line_id="L2", qty=1, request=ROLL),  # the second of one
        payload("d", "set_line", 3, line_id="L2", seat=2),
        payload("e", "set_line", 4, line_id="L1", seat=1),
    )
    assert codes(answer) == [("c", "none_left", "none_left"), ("d", "invalid_line", "dish_refused")]
    assert stored(c) == ["a", "b", "e"]
    assert c.get("/orders/o1").json()["lines"]["L1"]["seat"] == 1


def test_what_is_said_of_a_dish_the_check_holds_stands():
    c = client()
    opened(c)
    assert send(c, payload("b", "add_line", 1, line_id="L1", qty=1, request=GTC_QUART))["refused"] == []
    # the same id rung again, and refused this time: the dish of that id is on the check, and is changed
    answer = send(
        c,
        payload("c", "add_line", 2, line_id="L1", qty=1, request=NO_SUCH),
        payload("d", "set_line", 3, line_id="L1", qty=2),
    )
    assert codes(answer) == [("c", "invalid_line", "unknown_variant")]
    assert c.get("/orders/o1").json()["lines"]["L1"]["qty"] == 2
    # and a dish the batch rings twice, refused once and taken once, came
    answer = send(
        c,
        payload("e", "add_line", 4, line_id="L2", qty=1, request=NO_SUCH),
        payload("f", "add_line", 5, line_id="L2", qty=1, request=GTC_QUART),
        payload("g", "set_line", 6, line_id="L2", qty=4),
    )
    assert codes(answer) == [("e", "invalid_line", "unknown_variant")]
    assert c.get("/orders/o1").json()["lines"]["L2"]["qty"] == 4


def test_a_change_to_a_dish_the_hub_has_not_heard_of_is_stored_as_ever():
    # no dish of this batch: a change that reached the hub ahead of its dish waits in the log for it
    c = client()
    opened(c)
    assert send(c, payload("b", "set_line", 5, line_id="L9", qty=2))["refused"] == []
    assert send(c, payload("c", "void_line", 6, line_id="L8"))["refused"] == []
    assert stored(c) == ["a", "b", "c"]
