"""The ways round the void rules, shut (docs/voids.md, "What counts as a void").

Taking a dish the kitchen has off a check asks for a reason and, unless the location lets servers void, a
manager's PIN (tests/orders/test_voids.py). These are the other roads to the same end, each of which the hub
now judges by the same rules:

- fewer of a sent dish, set on its line;
- a sent dish changed into a cheaper one, or into one that is then taken off before it is sent;
- the whole check voided;
- a closed check opened again.

And a check that was voided whole takes no dish, payment, discount or charge after that.
"""

from __future__ import annotations

import itertools
from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.money import read
from pos.orders.taken_off import taken_off_rows
from pos.orders.voids import counts_as_sent, void_rows
from pos.printing.reading import kitchen_changes
from pos.printing.service import PrintService
from pos.settings import DEFAULTS
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore, replay
from pos.tax import massachusetts

from ..conftest import T0, seed, servers_void

DINNER = datetime(2026, 10, 30, 19, 0, tzinfo=UTC)
TEA = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
DUCK = {"unit_price": "20.00", "tax_class": "prepared_food", "name": "Duck"}
HOT_TEA = {"variant_id": "TEA:pot", "entry_id": "dinner:D1"}  # 2.50 on the menu: cheaper than the duck
CHICKEN = {"variant_id": "GTC:quart", "entry_id": "dinner:87"}  # 24.95: dearer than the duck
REASON = DEFAULTS["voids"]["reasons"][0]["id"]


def payload(op_id: str, op_kind: str, at: int, order_id: str = "o1", **data) -> dict:
    return {
        "op_id": op_id,
        "order_id": order_id,
        "hlc": str(HLC(T0 + at, 0, "t1")),
        "device": "t1",
        "kind": op_kind,
        "data": data,
    }


def client() -> TestClient:
    return TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100_000),
            menu=MenuService(load_definitions("restaurant"), now=lambda: DINNER),
            taxes=massachusetts(),
            printing=PrintService([]),
        )
    )


def table(c: TestClient, order_id: str = "o1", *, tea: int = 1, sent: bool = True) -> None:
    """A table with tea (L1) and a duck (L2), sent to the kitchen unless `sent` says not."""
    seed(
        c,
        payload(f"{order_id}-a", "create", 0, order_id, table="12", guests=2, order_type="dine_in"),
        payload(f"{order_id}-b", "add_line", 1, order_id, line_id="L1", item="Tea", qty=tea, priced=TEA, by="Amy"),
        payload(f"{order_id}-c", "add_line", 2, order_id, line_id="L2", item="Duck", qty=1, priced=DUCK, by="Amy"),
        *([payload(f"{order_id}-d", "fire", 3, order_id, course="*")] if sent else []),
    )


def approval(c: TestClient, order_id: str = "o1", pin: str = "9999", purpose: str = "void") -> str:
    body = {"device": "t1", "pin": pin, "order_id": order_id, "purpose": purpose}
    return c.post("/approvals", json=body).json()["approval"]


def send(c: TestClient, *ops: dict, order_id: str = "o1") -> dict:
    return c.post(f"/orders/{order_id}/ops", json=list(ops)).json()


def codes(answer: dict) -> list[tuple[str, list[str]]]:
    return [(r["op_id"], [p["code"] for p in r["problems"]]) for r in answer["refused"]]


def order(c: TestClient, order_id: str = "o1") -> dict:
    return c.get(f"/orders/{order_id}").json()


def lines(c: TestClient, order_id: str = "o1") -> dict:
    return order(c, order_id)["lines"]


def stored(c: TestClient, op_id: str) -> dict:
    """What the log kept of one operation."""
    return next(op.data for op in c.app.state.store.for_order("o1") if op.op_id == op_id)


# --- fewer of a sent dish, set on its line -----------------------------------------------------------------


def test_fewer_of_a_sent_dish_cannot_be_set_on_its_line():
    c = client()
    table(c, tea=3)
    answer = send(c, payload("e", "set_line", 10, line_id="L1", qty=1, by="Amy"))
    assert codes(answer) == [("e", ["sent_fewer"])] and answer["refused"][0]["error"] == "invalid_void"
    assert lines(c)["L1"]["qty"] == 3
    # not with a manager's approval on it either: fewer of a sent dish is a void, with its reason, on a void
    answer = send(c, payload("f", "set_line", 11, line_id="L1", qty=2, approval=approval(c), reason=REASON))
    assert codes(answer) == [("f", ["sent_fewer"])]
    assert lines(c)["L1"]["qty"] == 3


def test_as_many_of_a_sent_dish_and_fewer_of_an_unsent_one_are_set_as_ever():
    c = client()
    table(c, tea=3)
    # (more of a sent dish waits to be sent, as a dish of its own: test_more_of_a_sent_dish.py)
    assert send(c, payload("f", "set_line", 11, line_id="L1", qty=3, note="hot"))["refused"] == []
    assert lines(c)["L1"]["qty"] == 3 and lines(c)["L1"]["note"] == "hot"
    c2 = client()
    table(c2, tea=3, sent=False)
    assert send(c2, payload("e", "set_line", 10, line_id="L1", qty=1))["refused"] == []
    assert lines(c2)["L1"]["qty"] == 1


# --- a sent dish changed into a cheaper one ----------------------------------------------------------------


def test_a_sent_dish_changed_into_a_cheaper_one_is_a_void():
    c = client()
    table(c)
    change = [
        payload("e", "void_line", 10, line_id="L2", reason="changed"),
        payload("f", "add_line", 11, line_id="L3", item="?", qty=1, request=HOT_TEA, replaces="L2"),
        payload("g", "fire", 12, course="*"),
    ]
    answer = send(c, *change)
    assert codes(answer) == [("e", ["unknown_reason", "needs_approval"]), ("f", ["void_refused"])]
    assert lines(c)["L2"]["status"] == "active" and "L3" not in lines(c)  # the duck stays as it was
    # with a reason from the list and a manager's PIN it goes through, and the log says who approved
    word = {"reason": REASON, "approval": approval(c)}
    again = [
        payload("h", "void_line", 20, line_id="L2", **word),
        payload("i", "add_line", 21, line_id="L3", item="?", qty=1, request=HOT_TEA, replaces="L2"),
        payload("j", "fire", 22, course="*"),
    ]
    assert send(c, *again)["refused"] == []
    after = lines(c)
    assert after["L2"]["status"] == "void" and after["L2"]["voided"]["approved_by"]["name"] == "Mike"
    assert after["L3"]["priced"]["unit_price"] == "2.50" and after["L3"]["fired"]


def test_a_sent_dish_changed_into_one_worth_as_much_or_more_asks_nothing():
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L2", reason="changed"),
        payload("f", "add_line", 11, line_id="L3", item="?", qty=1, request=CHICKEN, replaces="L2"),
        payload("g", "fire", 12, course="*"),
    )
    assert answer["refused"] == []
    assert lines(c)["L2"]["status"] == "void" and lines(c)["L3"]["priced"]["unit_price"] == "24.95"


def test_as_many_of_a_cheaper_dish_do_not_cover_a_sent_one_even_when_more_of_them_would():
    # three hot teas come to 7.50: as many dishes or more is not enough when they are worth less
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L2", reason="changed"),
        payload("f", "add_line", 11, line_id="L3", item="?", qty=3, request=HOT_TEA, replaces="L2"),
    )
    assert codes(answer) == [("e", ["unknown_reason", "needs_approval"]), ("f", ["void_refused"])]


# --- a sent dish changed, and what took its place taken off before it was sent ---------------------------------


def stand_in(c: TestClient) -> None:
    """The three sent teas (L1) changed into three teas not sent yet (L4): nothing is asked for that."""
    table(c, tea=3)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L1", reason="changed"),
        payload("f", "add_line", 11, line_id="L4", item="Tea", qty=3, replaces="L1"),
    )
    assert answer["refused"] == []
    assert lines(c)["L4"]["priced"] == TEA and not lines(c)["L4"]["fired"]


def test_what_took_a_sent_dishs_place_does_not_come_off_unsent_with_nothing_asked():
    c = client()
    stand_in(c)
    answer = send(c, payload("g", "void_line", 20, line_id="L4"))
    assert codes(answer) == [("g", ["unknown_reason", "needs_approval"])]
    assert lines(c)["L4"]["status"] == "active"
    answer = send(c, payload("h", "void_line", 21, line_id="L4", reason=REASON, approval=approval(c), by="Amy"))
    assert answer["refused"] == []
    kept = stored(c, "h")
    assert kept["approved_by"] == {"staff_id": "s3", "name": "Mike"} and kept["reason_name"] and "approval" not in kept


def test_taken_off_by_the_rules_it_is_a_void_on_the_report_with_its_reason_and_who_approved():
    # the three teas the kitchen made left the check here: the voids report says so, not "taken off unsent"
    c = client()
    stand_in(c)
    word = {"reason": REASON, "approval": approval(c), "by": "Amy"}
    assert send(c, payload("h", "void_line", 21, line_id="L4", **word))["refused"] == []
    assert lines(c)["L4"]["status"] == "void"
    state = c.app.state.store.state("o1")
    (row,) = void_rows(state)
    assert (row["line_id"], row["item"], row["qty"], row["amount"]) == ("L4", "Tea", 3, "30.00")
    assert (row["reason"], row["by"], row["approved_by"]) == (REASON, "Amy", {"staff_id": "s3", "name": "Mike"})
    assert taken_off_rows(state) == []
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    steps = c.get("/orders/o1/history", headers={"authorization": f"Bearer {token}"}).json()["steps"]
    step = next(s for s in steps if s["op_id"] == "h")
    assert (step["what"], step["qty"], step["approved_by"]) == ("voided", 3, "Mike") and step["reason"]
    # the kitchen never had this one: it is told nothing, and a fire that comes after sends nothing of it
    before = replay([op for op in c.app.state.store.for_order("o1") if op.op_id != "h"])
    assert kitchen_changes(before, state) == ([], [])
    assert send(c, payload("i", "fire", 30, course="*"))["refused"] == []
    assert not lines(c)["L4"]["fired"]
    # and only the hub says a dish stood in a sent one's place: from a screen the word is dropped
    c2 = client()
    table(c2, tea=3, sent=False)
    assert send(c2, payload("e", "void_line", 10, line_id="L1", stood_in=True))["refused"] == []
    assert lines(c2)["L1"]["status"] == "removed" and "stood_in" not in next(
        op.data for op in c2.app.state.store.for_order("o1") if op.op_id == "e"
    )


def test_nor_can_fewer_of_it_be_set_on_its_line_or_it_be_changed_again_into_less():
    c = client()
    stand_in(c)
    assert codes(send(c, payload("g", "set_line", 20, line_id="L4", qty=1))) == [("g", ["sent_fewer"])]
    answer = send(
        c,
        payload("h", "void_line", 21, line_id="L4", reason="changed"),
        payload("i", "add_line", 22, line_id="L5", item="Tea", qty=1, replaces="L4"),
    )
    assert codes(answer) == [("h", ["unknown_reason", "needs_approval"]), ("i", ["void_refused"])]
    assert lines(c)["L4"]["qty"] == 3 and lines(c)["L4"]["status"] == "active"


def test_a_dish_that_was_never_sent_still_comes_off_and_changes_with_nothing_asked():
    c = client()
    table(c, tea=3, sent=False)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L1", reason="changed"),
        payload("f", "add_line", 11, line_id="L4", item="Tea", qty=1, replaces="L1"),
        payload("g", "void_line", 12, line_id="L4"),
        payload("h", "void_line", 13, line_id="L2"),
    )
    assert answer["refused"] == []
    assert [line["status"] for line in lines(c).values()] == ["removed", "removed", "removed"]


# --- what is put in a sent dish's place covers it only if it is there and stays ------------------------------


def test_a_stand_in_taken_off_in_the_same_batch_covers_nothing():
    # one batch: a dish in the duck's place, that dish off again while the duck still stands, then the duck
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "add_line", 10, line_id="L3", item="?", qty=1, request=CHICKEN, replaces="L2"),
        payload("f", "void_line", 11, line_id="L3"),
        payload("g", "void_line", 12, line_id="L2", reason="changed"),
    )
    assert dict(codes(answer)) == {
        "g": ["unknown_reason", "needs_approval"],
        "e": ["void_refused"],
        "f": ["void_refused"],
    }
    assert lines(c)["L2"]["status"] == "active" and "L3" not in lines(c)
    assert c.get("/orders/o1/check").json()["subtotal"] == "30.00"


def test_nor_one_made_fewer_in_the_same_batch():
    c = client()
    table(c, tea=3)
    answer = send(
        c,
        payload("e", "add_line", 10, line_id="L4", item="Tea", qty=3, replaces="L1"),
        payload("f", "set_line", 11, line_id="L4", qty=1),
        payload("g", "void_line", 12, line_id="L1", reason="changed"),
    )
    assert dict(codes(answer)) == {
        "g": ["unknown_reason", "needs_approval"],
        "e": ["void_refused"],
        "f": ["void_refused"],
    }
    assert (lines(c)["L1"]["status"], lines(c)["L1"]["qty"]) == ("active", 3) and "L4" not in lines(c)


def test_a_line_already_on_the_check_takes_no_dishs_place():
    # the "new" line is the tea that is there already: nothing is added, so nothing covers the duck
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "add_line", 10, line_id="L1", item="?", qty=1, request=CHICKEN, replaces="L2"),
        payload("f", "void_line", 11, line_id="L2", reason="changed"),
    )
    assert dict(codes(answer)) == {"f": ["unknown_reason", "needs_approval"], "e": ["void_refused"]}
    assert lines(c)["L2"]["status"] == "active" and lines(c)["L1"]["priced"] == TEA
    # nor does a line rung twice in the batch under one name
    answer = send(
        c,
        payload("g", "add_line", 20, line_id="L5", item="?", qty=1, request=HOT_TEA),
        payload("h", "add_line", 21, line_id="L5", item="?", qty=1, request=CHICKEN, replaces="L2"),
        payload("i", "void_line", 22, line_id="L2", reason="changed"),
    )
    assert ("i", ["unknown_reason", "needs_approval"]) in codes(answer)
    assert lines(c)["L2"]["status"] == "active"


def test_nor_does_a_stand_in_that_the_batch_takes_off_before_it_rings_it():
    # the duck off, what stands in for it off, and only then the stand-in rung in: the log reads a dish
    # that was off before it came, so nothing ever stood in the duck's place
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L2", reason="changed"),
        payload("f", "void_line", 11, line_id="L3"),
        payload("g", "add_line", 12, line_id="L3", item="?", qty=1, request=CHICKEN, replaces="L2"),
    )
    assert dict(codes(answer)) == {
        "e": ["unknown_reason", "needs_approval"],
        "f": ["void_refused"],
        "g": ["void_refused"],
    }
    assert lines(c)["L2"]["status"] == "active" and "L3" not in lines(c)
    assert c.get("/orders/o1/check").json()["subtotal"] == "30.00"


def test_nor_one_taken_off_first_of_all():
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L3"),
        payload("f", "void_line", 11, line_id="L2", reason="changed"),
        payload("g", "add_line", 12, line_id="L3", item="?", qty=1, request=CHICKEN, replaces="L2"),
    )
    assert dict(codes(answer)) == {
        "f": ["unknown_reason", "needs_approval"],
        "e": ["void_refused"],
        "g": ["void_refused"],
    }
    # and nothing is left in the log of a dish that never came
    assert lines(c)["L2"]["status"] == "active" and "L3" not in lines(c)


def test_a_batch_is_judged_in_the_order_of_its_stamps_not_the_order_it_lists_them():
    # as a review sent it: the stand-in's removal listed before the stand-in, stamped after it. The log
    # reads by the stamps: the chicken took the duck's place, and then it is the chicken that would go
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L2", reason="changed"),
        payload("f", "void_line", 20, line_id="L3"),
        payload("g", "add_line", 15, line_id="L3", item="?", qty=1, request=CHICKEN, replaces="L2"),
    )
    assert codes(answer) == [("f", ["unknown_reason", "needs_approval"])]
    assert (lines(c)["L2"]["status"], lines(c)["L3"]["status"]) == ("void", "active")
    assert c.get("/orders/o1/check").json()["subtotal"] == "34.95"


def test_nor_is_fewer_of_a_stand_in_slipped_in_ahead_of_it():
    c = client()
    table(c, tea=3)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L1", reason="changed"),
        payload("f", "set_line", 20, line_id="L4", qty=1),
        payload("g", "add_line", 15, line_id="L4", item="Tea", qty=3, replaces="L1"),
    )
    assert codes(answer) == [("f", ["sent_fewer"])]
    assert (lines(c)["L1"]["status"], lines(c)["L4"]["qty"]) == ("void", 3)


def test_a_dish_rung_sent_and_voided_in_one_batch_is_a_sent_dish_however_the_batch_lists_them():
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 50, line_id="L3"),
        payload("f", "add_line", 30, line_id="L3", item="?", qty=1, request=CHICKEN),
        payload("g", "fire", 40, course="*"),
    )
    assert codes(answer) == [("e", ["unknown_reason", "needs_approval"])]
    assert lines(c)["L3"]["status"] == "active" and lines(c)["L3"]["fired"]


@pytest.mark.parametrize("sent_between", [True, False])
def test_a_dish_changed_twice_while_no_hub_answered_is_still_no_void(sent_between):
    # a terminal back from an outage sends everything it holds for a check as one batch (the app's
    # outbox): the duck changed into chicken, and the chicken changed again, each worth as much
    c = client()
    table(c)
    answer = send(
        c,
        payload("e", "void_line", 10, line_id="L2", reason="changed"),
        payload("f", "add_line", 11, line_id="L3", item="?", qty=1, request=CHICKEN, replaces="L2"),
        *([payload("g", "fire", 12, course="*")] if sent_between else []),
        payload("h", "void_line", 13, line_id="L3", reason="changed"),
        payload("i", "add_line", 14, line_id="L4", item="?", qty=1, request=CHICKEN, replaces="L3"),
        payload("j", "fire", 15, course="*"),
    )
    assert answer["refused"] == []
    assert [lines(c)[name]["status"] for name in ("L2", "L3", "L4")] == ["void", "void", "active"]
    assert c.get("/orders/o1/check").json()["subtotal"] == "34.95"


def test_a_stand_in_does_not_leave_for_another_check_before_it_is_sent():
    # on another check nothing would say it stands for a dish the kitchen made, and it would come off free
    c = client()
    stand_in(c)
    seed(c, payload("o2-a", "create", 5, "o2", table="14", guests=2, order_type="dine_in"))
    came = {"order_id": "o1", "line_id": "L4"}
    answer = send(c, payload("m", "add_line", 30, "o2", line_id="M1", item="?", **{"from": came}), order_id="o2")
    assert codes(answer) == [("m", ["not_sent"])] and lines(c, "o2") == {}
    # sent, it goes like any dish, and arrives as a dish the kitchen has
    assert send(c, payload("n", "fire", 31, course="*"))["refused"] == []
    answer = send(c, payload("p", "add_line", 32, "o2", line_id="M1", item="?", **{"from": came}), order_id="o2")
    assert answer["refused"] == [] and lines(c, "o2")["M1"]["fired"]
    assert codes(send(c, payload("q", "void_line", 33, "o2", line_id="M1"), order_id="o2")) == [
        ("q", ["unknown_reason", "needs_approval"])
    ]


# --- and no order of saying it gets round them ---------------------------------------------------------------

IN_THE_DUCKS_PLACE = {
    "the duck off": ("void_line", {"line_id": "L2", "reason": "changed"}),
    "two chickens in its place": (
        "add_line",
        {"line_id": "L3", "item": "?", "qty": 2, "request": CHICKEN, "replaces": "L2"},
    ),
    "the chickens off": ("void_line", {"line_id": "L3"}),
    "one chicken": ("set_line", {"line_id": "L3", "qty": 1}),
    "send": ("fire", {"course": "*"}),
}


def test_no_order_of_a_batch_leaves_less_of_what_the_kitchen_made_on_the_check():
    # every choice of these on a sent table of its own, in every order, with no reason from the list and
    # no PIN: 325 batches, and after each the check holds the tea and the duck, or what stands for the duck
    c = client()
    tables = itertools.count(1)
    for size in range(1, len(IN_THE_DUCKS_PLACE) + 1):
        for chosen in itertools.permutations(IN_THE_DUCKS_PLACE, size):
            order_id = f"t{next(tables)}"
            table(c, order_id)
            ops = [
                payload(
                    f"{order_id}-{at}", IN_THE_DUCKS_PLACE[name][0], 10 + at, order_id, **IN_THE_DUCKS_PLACE[name][1]
                )
                for at, name in enumerate(chosen)
            ]
            answer = send(c, *ops, order_id=order_id)
            state = c.app.state.store.state(order_id)
            made = [line for line in state.lines.values() if line.active and counts_as_sent(state, line)]
            worth = sum(read(line.priced["unit_price"]) * line.qty for line in made)
            assert worth >= 30, (chosen, answer["refused"])


# --- the whole check voided ----------------------------------------------------------------------------------


def test_a_check_with_sent_dishes_is_voided_whole_only_by_the_void_rules():
    c = client()
    table(c)
    answer = send(c, payload("e", "void_order", 10, reason="walked out"))
    assert codes(answer) == [("e", ["unknown_reason", "needs_approval"])]
    assert answer["refused"][0]["error"] == "invalid_void" and order(c)["status"] == "open"
    # a token for a discount is no approval of a void, and neither is one for another check
    for token in (approval(c, purpose="adjust"), approval(c, "o2")):
        answer = send(c, payload(f"f-{token[-6:]}", "void_order", 11, reason=REASON, approval=token))
        assert codes(answer)[0][1] == ["needs_approval"]
    answer = send(
        c, payload("g", "void_order", 12, reason=REASON, approval=approval(c), approved_by={"name": "Nobody"})
    )
    assert answer["refused"] == [] and order(c)["status"] == "void"
    kept = stored(c, "g")
    assert kept["approved_by"] == {"staff_id": "s3", "name": "Mike"} and "approval" not in kept
    assert kept["reason_name"] == DEFAULTS["voids"]["reasons"][0]["name"]


def test_a_server_may_not_approve_and_where_servers_void_a_reason_alone_does():
    c = client()
    table(c)
    amy = {"device": "t1", "pin": "1111", "order_id": "o1", "purpose": "void"}
    assert c.post("/approvals", json=amy).status_code == 403
    c.app.state.settings = servers_void()
    assert codes(send(c, payload("e", "void_order", 10))) == [("e", ["unknown_reason"])]
    assert send(c, payload("f", "void_order", 11, reason=REASON))["refused"] == []
    assert order(c)["status"] == "void"


def test_a_check_that_took_money_is_voided_whole_only_by_the_void_rules_too():
    c = client()
    table(c, sent=False)
    assert send(c, payload("e", "pay", 10, payment_id="P1", method="cash", amount="5.00"))["refused"] == []
    assert codes(send(c, payload("f", "void_order", 11))) == [("f", ["unknown_reason", "needs_approval"])]
    assert order(c)["status"] == "open"


def test_a_check_with_nothing_sent_and_nothing_paid_is_voided_with_nothing_asked():
    c = client()
    table(c, sent=False)
    assert send(c, payload("e", "void_order", 10))["refused"] == []
    assert order(c)["status"] == "void"


def test_a_check_whose_sent_dishes_were_all_voided_is_voided_with_nothing_asked():
    c = client()
    table(c)
    word = {"reason": REASON, "approval": approval(c)}
    both = [payload("e", "void_line", 10, line_id="L1", **word), payload("f", "void_line", 11, line_id="L2", **word)]
    assert send(c, *both)["refused"] == []
    assert send(c, payload("g", "void_order", 12))["refused"] == []


# --- a closed check opened again -----------------------------------------------------------------------------


def closed(c: TestClient) -> None:
    table(c)
    assert send(c, payload("e", "close", 10))["refused"] == []
    assert order(c)["status"] == "closed"


def test_a_closed_check_is_opened_again_only_with_a_managers_pin():
    c = client()
    closed(c)
    answer = send(c, payload("f", "reopen", 20, by="Amy"))
    assert codes(answer) == [("f", ["needs_approval"])] and answer["refused"][0]["error"] == "invalid_reopen"
    assert order(c)["status"] == "closed"
    for token in (approval(c, purpose="adjust"), approval(c, "o2"), "made-up"):
        assert codes(send(c, payload(f"g-{token[-6:]}", "reopen", 21, approval=token)))[0][1] == ["needs_approval"]
    answer = send(c, payload("h", "reopen", 22, by="Amy", approval=approval(c), approved_by={"name": "Nobody"}))
    assert answer["refused"] == [] and order(c)["status"] == "open"
    kept = stored(c, "h")
    assert kept["approved_by"] == {"staff_id": "s3", "name": "Mike"} and "approval" not in kept


def test_the_checks_history_says_who_approved_opening_it_again():
    c = client()
    closed(c)
    send(c, payload("f", "reopen", 20, by="Amy", approval=approval(c)))
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    steps = c.get("/orders/o1/history", headers={"authorization": f"Bearer {token}"}).json()["steps"]
    step = next(s for s in steps if s["what"] == "reopened")
    assert (step["by"], step["approved_by"]) == ("Amy", "Mike")


def test_where_servers_void_a_closed_check_is_opened_again_with_nothing_asked():
    c = client()
    closed(c)
    c.app.state.settings = servers_void()
    assert send(c, payload("f", "reopen", 20, approved_by={"name": "Nobody"}))["refused"] == []
    assert order(c)["status"] == "open" and "approved_by" not in stored(c, "f")


def test_a_reopen_of_a_check_that_is_not_closed_changes_nothing_and_asks_nothing():
    c = client()
    table(c)
    assert send(c, payload("e", "reopen", 10))["refused"] == []
    assert order(c)["status"] == "open"


# --- a check voided whole takes nothing more -----------------------------------------------------------------


@pytest.mark.parametrize(
    ("kind", "data"),
    [
        ("add_line", {"line_id": "L9", "item": "?", "qty": 1, "request": HOT_TEA}),
        ("pay", {"payment_id": "P1", "method": "cash", "amount": "5.00"}),
        ("discount", {"discount_id": "D1", "reason": "loyalty", "kind": "percent", "value": "10"}),
        ("charge", {"charge_id": "C1", "code": "delivery_fee"}),
        ("set_line", {"line_id": "L1", "qty": 5}),
    ],
)
def test_a_voided_check_takes_no_dish_payment_discount_or_charge(kind, data):
    c = client()
    table(c, sent=False)
    send(c, payload("e", "void_order", 10))
    answer = send(c, payload("f", kind, 20, **data))
    assert codes(answer) == [("f", ["voided"])] and answer["refused"][0]["error"] == "order_voided"
    assert answer["accepted"] == []
    # nor in the batch that voids it
    c2 = client()
    table(c2, sent=False)
    answer = send(c2, payload("e", "void_order", 10), payload("f", kind, 20, **data))
    assert codes(answer) == [("f", ["voided"])] and answer["accepted"] == ["e"]


def test_a_voided_check_can_still_be_told_things_that_are_no_money():
    c = client()
    table(c, sent=False)
    send(c, payload("e", "void_order", 10))
    assert send(c, payload("f", "set_field", 20, note="cancelled by phone"))["refused"] == []
    assert order(c)["fields"]["note"] == "cancelled by phone"
