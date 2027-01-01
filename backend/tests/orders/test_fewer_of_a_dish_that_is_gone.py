"""Fewer of a dish that is sold out meanwhile, and a change the menu does not take (docs/voids.md, "Both or
neither").

Two General Tso's are with the kitchen, and then the last of the chicken is gone, or the rice it was ordered
with. A server who takes one of the two off says it as every screen does: the line of two is voided and a line
of one rung in its place (`replaces`). The hub used to take the void and refuse the one, sold out as it is, so
both dishes left the check and the guest ate for nothing (found on 2026-12-28, older than that). Fewer of a
dish is no new sale: the one stays, at the price it was sold at. And where the menu refuses what was to take a
dish's place for good, the dish it was to replace stays on the check as it was.
"""

from __future__ import annotations

from collections.abc import Callable
from copy import deepcopy
from dataclasses import replace
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions, same_choices
from pos.printing.printers import Printer
from pos.printing.reading import kitchen_changes
from pos.printing.service import PrintService
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore, replay
from pos.tax import massachusetts

from ..conftest import T0, managers_pin
from ..printing.fake_printer import decode
from .test_counts import count, left
from .test_menu_orders import DINNER

QUART = "GTC:quart"
BROWN = {"group_id": "rice", "option_id": "rice:brown"}
WHITE = {"group_id": "rice", "option_id": "rice:white"}
MILD = {"group_id": "spice", "option_id": "spice:mild"}
EXTRA = {"group_id": "spice", "option_id": "spice:extra"}
CHICKEN = {"variant_id": QUART, "entry_id": "dinner:87", "selections": [EXTRA, BROWN]}  # 25.95 with brown rice
WITH_WHITE = {**CHICKEN, "selections": [EXTRA, WHITE]}  # 24.95
ROLL = {"variant_id": "CALROLL:roll"}
STAYS = "That dish stays on the check as it was."


def client() -> TestClient:
    return TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100_000),
            menu=MenuService(load_definitions("restaurant"), now=lambda: DINNER),
            taxes=massachusetts(),
            printing=PrintService([Printer("kitchen", "10.0.0.9")], direct=False, now=lambda: T0 + 100_000),
        )
    )


def step(op_id: str, kind: str, at: int, **data) -> dict:
    stamp = str(HLC(T0 + at, 0, "t1"))
    return {"op_id": op_id, "order_id": "o1", "hlc": stamp, "device": "t1", "kind": kind, "data": data}


def dish(line_id: str, at: int, *, qty: int = 1, request: dict | None = CHICKEN, **data) -> dict:
    asks = {} if request is None else {"request": request}
    return step(f"rung-{line_id}", "add_line", at, line_id=line_id, item="?", qty=qty, **asks, **data)


def off(line_id: str, at: int, **data) -> dict:
    return step(f"off-{line_id}", "void_line", at, line_id=line_id, **data)


def send(c: TestClient, *ops: dict) -> dict:
    answer = c.post("/orders/o1/ops", json=list(ops))
    assert answer.status_code == 202, answer.text
    return answer.json()


def table(c: TestClient, qty: int = 2, *, sent: bool = True) -> None:
    """A table with the chicken on it (L1), which the kitchen has unless `sent` says not."""
    ops = [step("a", "create", 0, table="12", guests=2, order_type="dine_in"), dish("L1", 1, qty=qty)]
    assert send(c, *ops, *([step("sent", "fire", 2, course="*")] if sent else []))["refused"] == []


def approved(c: TestClient) -> dict[str, str]:
    """What a screen puts on the void once the server gave the reason and a manager the PIN."""
    return {"reason": "guest-changed-mind", **managers_pin(c)}


def codes(answer: dict) -> list[tuple[str, str, str]]:
    return [(r["op_id"], r["error"], r["problems"][0]["code"]) for r in answer["refused"]]


def on_check(c: TestClient) -> dict[str, int]:
    """How many of what the check asks money for, by line."""
    return {line["line_id"]: line["qty"] for line in c.get("/orders/o1/check").json()["lines"]}


def comes_to(c: TestClient) -> str:
    return c.get("/orders/o1/check").json()["subtotal"]


def tickets(c: TestClient) -> list[str]:
    """The kitchen's tickets, by the words each begins with."""
    return [decode(job.data).text[0] for job in c.app.state.printing.store.all()]


def heard(c: TestClient, *ops: dict) -> tuple[dict, dict[str, int], dict[str, int]]:
    """The hub's answer to a batch, and what the kitchen hears by it: how many of which lines are sent to it, and
    how many of which it is told to stop."""
    store = c.app.state.store
    before = replay(store.for_order("o1"))
    answer = send(c, *ops)
    sent, gone = kitchen_changes(before, replay(store.for_order("o1")))
    return answer, {line.line_id: line.qty for line in sent}, {line.line_id: line.qty for line in gone}


# --- the ways a dish goes -------------------------------------------------------------------------------


def _saved(c: TestClient, change: Callable[[Any], None]) -> None:
    defs = deepcopy(c.app.state.menu.defs)
    change(defs)
    c.app.state.menu.save(defs, actor="s3")


def _dish_off_sale(defs: Any) -> None:
    defs.items["GTC"] = replace(defs.items["GTC"], active=False)


def _size_deleted(defs: Any) -> None:
    del defs.variants[QUART]


def _rice_off_sale(defs: Any) -> None:
    defs.options["rice:brown"] = replace(defs.options["rice:brown"], active=False)


WENT = {
    "the dish is 86'd": lambda c: c.app.state.menu.set_availability(QUART, "sold_out"),
    "the dish goes off sale": lambda c: _saved(c, _dish_off_sale),
    "the size is deleted": lambda c: _saved(c, _size_deleted),
    "its rice is 86'd": lambda c: c.app.state.menu.set_availability("rice:brown", "sold_out"),
    "its rice goes off sale": lambda c: _saved(c, _rice_off_sale),
}


@pytest.mark.parametrize("went", WENT.values(), ids=WENT.keys())
def test_one_of_two_stays_on_the_check_at_the_price_it_was_sold_at(went):
    c = client()
    table(c, 3)
    priced = c.get("/orders/o1").json()["lines"]["L1"]["priced"]
    assert (comes_to(c), priced["unit_price"]) == ("77.85", "25.95")
    went(c)
    fewer = off("L1", 10, **approved(c)), dish("L2", 11, replaces="L1"), step("again", "fire", 12, course="*")
    answer, sent, gone = heard(c, *fewer)
    assert answer["refused"] == []
    assert (on_check(c), comes_to(c)) == ({"L2": 1}, "25.95")
    after = c.get("/orders/o1").json()["lines"]
    assert (after["L1"]["status"], after["L2"]["item"], after["L2"]["priced"]) == ("void", after["L1"]["item"], priced)
    # and the kitchen reads what it reads whenever a dish is made fewer
    assert (sent, gone, tickets(c)[1:]) == ({"L2": 1}, {"L1": 3}, ["*** MODIFY *** KITCHEN"])


def test_a_dish_nobody_sells_any_more_is_still_no_new_dish():
    """The road is as narrow as it was for the hub's own dishes: fewer of what is on the check, nothing else."""
    c = client()
    table(c, 2)
    c.app.state.menu.set_availability(QUART, "sold_out")
    was = c.get("/orders/o1").json()["lines"]
    # a new one, one more beside it, and one that says it takes the place of a dish nobody takes off
    assert codes(send(c, dish("L2", 10))) == [("rung-L2", "invalid_line", "sold_out")]
    assert codes(send(c, dish("L3", 11, replaces="L1"))) == [("rung-L3", "invalid_line", "sold_out")]
    # more of it than there were
    answer = send(c, off("L1", 12, **approved(c)), dish("L4", 13, qty=3, replaces="L1"))
    assert codes(answer) == [("rung-L4", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]
    assert c.get("/orders/o1").json()["lines"] == was
    # and of a dish that is off the check already there is nothing to keep
    assert send(c, off("L1", 14, **approved(c)))["refused"] == []
    assert codes(send(c, dish("L5", 15, replaces="L1"))) == [("rung-L5", "invalid_line", "sold_out")]
    # not where the same batch takes it off once more either
    once_more = {**off("L1", 16, **approved(c)), "op_id": "off-again"}
    answer = send(c, once_more, dish("L6", 17, replaces="L1"))
    assert codes(answer) == [("rung-L6", "invalid_line", "sold_out")]
    assert (on_check(c), comes_to(c)) == ({}, "0.00")


def test_fewer_and_fewer_of_it_in_one_batch():
    # a screen back from an outage sends both changes at once
    c = client()
    table(c, 3)
    c.app.state.menu.set_availability(QUART, "sold_out")
    pin = approved(c)
    answer = send(
        c,
        off("L1", 10, **pin),
        dish("L2", 11, qty=2, replaces="L1"),
        step("again", "fire", 12, course="*"),
        off("L2", 13, **pin),
        dish("L3", 14, replaces="L2"),
        step("and-again", "fire", 15, course="*"),
    )
    assert answer["refused"] == []
    assert (on_check(c), comes_to(c)) == ({"L3": 1}, "25.95")


def test_a_note_to_the_kitchen_reaches_a_dish_that_sold_out_since():
    # the same dish with a note is a changed dish too: nobody is asked for a reason, and nothing is a new sale
    c = client()
    table(c)
    c.app.state.menu.set_availability(QUART, "sold_out")
    answer = send(c, off("L1", 10, reason="changed"), dish("L2", 11, qty=2, replaces="L1", note="no peanuts"))
    assert answer["refused"] == []
    assert (on_check(c), comes_to(c)) == ({"L2": 2}, "51.90")
    assert c.get("/orders/o1").json()["lines"]["L2"]["note"] == "no peanuts"


def test_a_dish_with_a_number_left_gives_back_what_came_off_and_no_more():
    c = client()
    count(c, "GTC:quart", remaining=3)
    table(c, 3)
    assert left(c, "GTC:quart") == 0
    c.app.state.menu.set_availability("rice:brown", "sold_out")  # and the menu has no price for it either
    answer = send(c, off("L1", 10, **approved(c)), dish("L2", 11, qty=1, replaces="L1"))
    assert (answer["refused"], left(c, "GTC:quart")) == ([], 2)
    # a change the menu refuses takes nothing off the check, and gives no dish back
    no_rice = dish("L3", 13, request={**CHICKEN, "selections": [MILD, BROWN]}, replaces="L2")
    answer = send(c, off("L2", 12, **approved(c)), no_rice)
    assert codes(answer) == [("rung-L3", "invalid_line", "sold_out"), ("off-L2", "invalid_void", "not_replaced")]
    assert (on_check(c), left(c, "GTC:quart")) == ({"L2": 1}, 2)


# --- a change the menu refuses --------------------------------------------------------------------------


@pytest.mark.parametrize("word", ["approved", "changed"])
@pytest.mark.parametrize("qty", [2, 1])
def test_a_change_the_menu_refuses_leaves_the_dish_as_it_was(qty, word):
    """Another rice, and that one is sold out: the dish the guest has stays on the check, whoever approved,
    and the kitchen hears nothing."""
    c = client()
    table(c)
    before = c.get("/orders/o1").json()
    c.app.state.menu.set_availability("rice:white", "sold_out")
    answer = send(
        c,
        off("L1", 10, **(approved(c) if word == "approved" else {"reason": "changed"})),
        dish("L2", 11, qty=qty, request=WITH_WHITE, replaces="L1"),
        step("again", "fire", 12, course="*"),
    )
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]
    assert answer["refused"][1]["problems"][0]["message"] == STAYS
    assert (on_check(c), comes_to(c)) == ({"L1": 2}, "51.90")
    assert c.get("/orders/o1").json()["lines"] == before["lines"]
    assert len(tickets(c)) == 1  # the first one: no VOID of a dish that stays


def test_so_does_one_the_kitchen_has_not_seen():
    c = client()
    table(c, sent=False)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    answer = send(c, off("L1", 10), dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1"))
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]
    assert (on_check(c), comes_to(c)) == ({"L1": 2}, "51.90")


def test_and_one_the_same_batch_rang_in():
    # rung, sent and changed while no hub answered: the change is refused, the dish it was made of is not
    c = client()
    c.app.state.menu.set_availability("rice:white", "sold_out")
    answer = send(
        c,
        step("a", "create", 0, table="12", guests=2, order_type="dine_in"),
        dish("L1", 1, qty=2),
        step("sent", "fire", 2, course="*"),
        off("L1", 10, reason="changed"),
        dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1"),
        step("again", "fire", 12, course="*"),
    )
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]
    assert (on_check(c), comes_to(c)) == ({"L1": 2}, "51.90")


def test_a_dish_that_cannot_be_read_takes_nobodys_place_either():
    c = client()
    table(c)
    answer = send(c, off("L1", 10, **approved(c)), dish("L2", 11, qty="one", replaces="L1"))
    assert [r["op_id"] for r in answer["refused"]] == ["rung-L2", "off-L1"]
    assert on_check(c) == {"L1": 2}


def test_what_the_batch_says_of_other_dishes_goes_through():
    c = client()
    table(c)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    answer, sent, gone = heard(
        c,
        dish("R", 9, request=ROLL),
        off("L1", 10, **approved(c)),
        dish("L2", 11, request=WITH_WHITE, replaces="L1"),
        step("again", "fire", 12, course="*"),
    )
    assert [r["op_id"] for r in answer["refused"]] == ["rung-L2", "off-L1"]
    assert on_check(c) == {"L1": 2, "R": 1}
    assert (sent, gone) == ({"R": 1}, {})  # the roll goes with the same tap, and the chicken is cooked on


def test_taking_a_sold_out_dish_off_altogether_is_a_void_like_any():
    c = client()
    table(c)
    c.app.state.menu.set_availability(QUART, "sold_out")
    assert send(c, off("L1", 10, **approved(c)))["refused"] == []
    assert (on_check(c), comes_to(c)) == ({}, "0.00")


# --- changed twice before the hub heard of it -----------------------------------------------------------


def test_where_only_the_first_change_is_refused_the_last_takes_the_dishs_place():
    """White rice, which is sold out, then milder with the brown rice it had: the second change was made of a
    dish that never came. It used to come beside the first dish, and the check asked for both."""
    c = client()
    table(c)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    milder = {**CHICKEN, "selections": [MILD, BROWN]}
    answer, sent, gone = heard(
        c,
        off("L1", 10, reason="changed"),
        dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1"),
        step("again", "fire", 12, course="*"),
        off("L2", 13, reason="changed"),
        dish("L3", 14, qty=2, request=milder, replaces="L2"),
        step("and-again", "fire", 15, course="*"),
    )
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L2", "invalid_line", "dish_refused")]
    assert (on_check(c), comes_to(c)) == ({"L3": 2}, "51.90")
    after = c.get("/orders/o1").json()["lines"]
    assert (after["L1"]["status"], after["L3"]["replaces"]) == ("void", "L1")
    assert (sent, gone, tickets(c)[1:]) == ({"L3": 2}, {"L1": 2}, ["*** MODIFY *** KITCHEN"])


def test_where_both_are_refused_the_dish_stays():
    c = client()
    table(c)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    pin = approved(c)
    answer = send(
        c,
        off("L1", 10, **pin),
        dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1"),
        off("L2", 12, **pin),
        dish("L3", 13, qty=1, request=WITH_WHITE, replaces="L2"),
    )
    assert codes(answer) == [
        ("rung-L2", "invalid_line", "sold_out"),
        ("rung-L3", "invalid_line", "sold_out"),
        ("off-L1", "invalid_void", "not_replaced"),
        ("off-L2", "invalid_line", "dish_refused"),
    ]
    assert (on_check(c), comes_to(c)) == ({"L1": 2}, "51.90")


def test_where_the_refused_one_is_taken_off_again_nothing_was_to_stay():
    c = client()
    table(c)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    pin = approved(c)
    answer = send(
        c, off("L1", 10, **pin), dish("L2", 11, qty=1, request=WITH_WHITE, replaces="L1"), off("L2", 12, **pin)
    )
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L2", "invalid_line", "dish_refused")]
    assert (on_check(c), comes_to(c)) == ({}, "0.00")


def test_a_new_dish_that_was_refused_and_changed_leaves_the_changed_one_a_dish_of_its_own():
    c = client()
    table(c)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    answer = send(c, dish("N", 10, request=WITH_WHITE), off("N", 11), dish("M", 12, request=ROLL, replaces="N"))
    assert codes(answer) == [("rung-N", "invalid_line", "sold_out"), ("off-N", "invalid_line", "dish_refused")]
    assert on_check(c) == {"L1": 2, "M": 1}


def test_of_two_that_were_to_take_its_place_both_come_or_none():
    # no screen rings two in the place of one; a tablet that splits a dish one day must not lose half of it
    c = client()
    table(c)
    c.app.state.menu.set_availability("rice:white", "sold_out")
    pin = approved(c)
    one, other = dish("L2", 11, request=WITH_WHITE, replaces="L1"), dish("L3", 12, replaces="L1")
    assert codes(send(c, off("L1", 10, **pin), one, other)) == [
        ("rung-L2", "invalid_line", "sold_out"),
        ("off-L1", "invalid_void", "not_replaced"),
        ("rung-L3", "invalid_line", "not_replaced"),
    ]
    assert (on_check(c), comes_to(c)) == ({"L1": 2}, "51.90")
    c.app.state.menu.set_availability("rice:white", "available")
    assert send(c, off("L1", 20, **pin), {**one, "hlc": str(HLC(T0 + 21, 0, "t1"))}, other)["refused"] == []
    assert (on_check(c), comes_to(c)) == ({"L2": 1, "L3": 1}, "50.90")


def test_two_dishes_that_each_say_they_replace_the_other_are_no_end_of_it():
    c = client()
    table(c)
    c.app.state.menu.set_availability(QUART, "sold_out")
    answer = send(c, off("X", 9), dish("X", 10, replaces="Y"), dish("Y", 11, replaces="X"), dish("Z", 12, replaces="Z"))
    assert {r["op_id"] for r in answer["refused"]} == {"off-X", "rung-X", "rung-Y", "rung-Z"}
    assert on_check(c) == {"L1": 2}


# --- the same choices -----------------------------------------------------------------------------------


@pytest.mark.parametrize(
    "other",
    [
        {**CHICKEN, "selections": [BROWN, EXTRA]},
        {**CHICKEN, "selections": [{**EXTRA, "qty": 1, "children": [], "prefix": None}, {**BROWN, "notes": ""}]},
        {**CHICKEN, "components": [], "notes": None, "qty": 2},
    ],
)
def test_the_same_choices_said_another_way_are_the_same(other):
    assert same_choices(CHICKEN, other) and same_choices(other, CHICKEN)


@pytest.mark.parametrize(
    "other",
    [
        None,
        {},
        WITH_WHITE,
        {**CHICKEN, "variant_id": "GTC:pint"},
        {**CHICKEN, "entry_id": "lunch:L12"},
        {**CHICKEN, "selections": [EXTRA]},
        {**CHICKEN, "selections": [EXTRA, BROWN, BROWN]},
        {**CHICKEN, "selections": [EXTRA, {**BROWN, "qty": 2}]},
        {**CHICKEN, "selections": [EXTRA, {**BROWN, "prefix": "no"}]},
        {**CHICKEN, "selections": [EXTRA, {**BROWN, "children": [EXTRA]}]},
        {**CHICKEN, "price": "1.00"},
        {**CHICKEN, "notes": "well done"},
    ],
)
def test_anything_else_is_another_dish(other):
    assert not same_choices(CHICKEN, other) and not same_choices(other, CHICKEN)


def test_two_dishes_that_name_no_choices_are_alike():
    assert same_choices(None, None) and same_choices(None, {}) and same_choices({}, None)
