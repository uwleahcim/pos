"""An order whose log is older than the door is answered as declared all the same (`pos.api.old_logs`;
docs/operations.md, "A log from before the door").

`test_door.py` ends with the replay of such a log: whatever it holds, nothing falls over. Here is what a
screen is then answered. Every kind is replayed with each odd value under each of its keys (`held_already`,
the same four thousand logs), and the order's answer and its check are read against what their routes
declare, as `tests/answers.py` reads every answer of every test. And the order as the hub holds it is what it
was before: the hub's own readers go by it (`tests/shipday/test_send.py`,
`tests/printing/test_restaurants_clock.py`).
"""

from __future__ import annotations

import json
from types import NoneType
from typing import Any

import pytest

from pos.api import old_logs
from pos.api.answers.check import Check
from pos.api.answers.order import Order
from pos.api.old_logs import FIELD_KINDS, check_answer, order_answer
from pos.orders.adjustments import default_rules
from pos.orders.check import check_for
from pos.sync.oplog import ORDER_FIELDS, OpStore, OrderState, replay
from pos.tax import massachusetts

from ..answers import wrong
from ..orders.test_counter import NOW, client
from ..orders.test_menu_orders import GTC_QUART
from .test_door import held_already, op

SAID_BESIDE = {"moves": True, "exempts": True, "bags": True, "on_hold": True}
"""What `GET /orders/{id}/check` says beside the check: what this hub can do (`pos.api.orders`)."""

THINGS = {name for name, kinds in FIELD_KINDS.items() if dict in kinds} | {"request", "priced"}
"""The keys under which a log holds a thing with keys of its own. Such a thing is not read inside."""

TEA = {"item": "Tea", "priced": {"name": "Tea", "unit_price": "2.00"}}
MIKE = {"staff_id": "s3", "name": "Mike"}


def as_answered(state: OrderState) -> list[str]:
    """What the order's answer and its check hold that their routes do not declare; none when both fit."""
    check = check_answer(check_for(state, massachusetts(), default_rules()))
    order = json.loads(json.dumps(order_answer(state)))
    return wrong(Order, order) + wrong(Check, json.loads(json.dumps({**check, **SAID_BESIDE})))


@pytest.mark.any_operation
def test_whatever_a_log_holds_the_order_and_its_check_are_answered_as_declared():
    """All that still shows is a thing with keys of its own that is empty or holds something odd inside.
    And answering changes nothing of the order as the hub holds it."""
    tried, inside = 0, 0
    for case, ops in held_already():
        state = replay(ops, ops[0].order_id)
        held = json.dumps(state.snapshot(), sort_keys=True)
        found = as_answered(state)
        assert json.dumps(state.snapshot(), sort_keys=True) == held, case
        tried += 1
        if found:
            key, odd = case.split(" = ")
            assert key.split(".")[1] in THINGS and odd in ("{}", "{'a': 1}"), f"{case}: {found[0]}"
            inside += 1
    assert tried > 4000
    assert 0 < inside < tried / 40  # 76 of 4,042 when this was written, and 1,268 before the answers were fitted


@pytest.mark.any_operation
def test_a_field_of_another_kind_is_left_out_of_the_answer_and_stays_on_the_order():
    ops = [
        op("o1", 0, "create", table="12", guests=2, note="by the window", customer_name="Ana", server="Amy"),
        op("o1", 1, "set_field", guests="four", note=7, table=["12"]),  # none is what its field is
        op("o1", 2, "set_field", for_later=1, promised_at=True, shipday_sent="yes"),  # 1 is no yes, yes no time
        # a name may be cleared with nothing, and a server may not: a server is words
        op("o1", 3, "set_field", customer_name=None, server=None),
        op("o1", 4, "set_field", split={"by": "seat"}, online=[], ticket_no=["anything"]),
    ]
    state = replay(ops, "o1")
    assert order_answer(state)["fields"] == {
        "customer_name": None,
        "split": {"by": "seat"},
        "ticket_no": ["anything"],  # declared to take anything: nothing writes it today
    }
    assert as_answered(state) == []
    # the order as the hub holds it says what the log says, and the hub goes on reading it there: a
    # delivery that says it was sent in a way nobody can read is still not sent again (`pos.shipday`)
    assert state.fields["shipday_sent"] == "yes" and state.fields["promised_at"] is True
    assert (state.fields["guests"], state.fields["note"], state.fields["table"]) == ("four", 7, ["12"])
    # what is written after is answered, and a table that is a number is a screen's word of old
    later = order_answer(replay([*ops, op("o1", 5, "set_field", guests=4, table=12)], "o1"))["fields"]
    assert (later["guests"], later["table"]) == (4, 12)
    # a thing is not read inside: an older hub may have written less under the same key
    kept = order_answer(replay([*ops, op("o1", 5, "set_field", shipday_sent={"number": "7"})], "o1"))
    assert kept["fields"]["shipday_sent"] == {"number": "7"}


@pytest.mark.any_operation
def test_a_note_a_reason_and_who_approved_are_answered_by_kind():
    ops = [
        op("o1", 0, "create", table="12"),
        op("o1", 1, "add_line", line_id="L1", note=7, request=["no ice"], **TEA),  # no note, and nothing asked
        op("o1", 2, "add_line", line_id="L2", note="no ice", request=GTC_QUART, **TEA),
        op("o1", 3, "fire", course="*"),
        op("o1", 4, "void_line", line_id="L1", reason=7, approved_by={"staff_id": 3}),
        op("o1", 5, "void_line", line_id="L2", reason="rung-in-wrong", approved_by={**MIKE, "pin": "1234"}),
        op("o1", 6, "discount", discount_id="D1", reason="loyalty", kind="percent", value="10", approved_by="Mike"),
        op("o1", 7, "discount", discount_id="D2", reason="loyalty", kind="percent", value="10", approved_by=MIKE),
        op("o1", 8, "charge", charge_id="C1", code="auto_gratuity", approved_by=MIKE),
        op("o1", 9, "charge", charge_id="C2", code="auto_gratuity", approved_by=["Mike"]),
    ]
    state = replay(ops, "o1")
    order = order_answer(state)
    first, second = order["lines"]["L1"], order["lines"]["L2"]
    assert (first["note"], first["request"], first["void_reason"]) == ("", None, None)
    assert (first["voided"]["reason"], first["voided"]["approved_by"]) == (None, None)
    assert (second["note"], second["request"], second["void_reason"]) == ("no ice", GTC_QUART, "rung-in-wrong")
    # who approved is who by id and by name, and nothing else that was written beside them
    assert (second["voided"]["reason"], second["voided"]["approved_by"]) == ("rung-in-wrong", MIKE)
    assert [order["discounts"][d]["approved_by"] for d in ("D1", "D2")] == [None, MIKE]
    assert [order["charges"][c]["approved_by"] for c in ("C1", "C2")] == [MIKE, None]
    check = check_answer(check_for(state, massachusetts(), default_rules()))
    assert {row["discount_id"]: row["approved_by"] for row in check["discounts"]} == {"D1": None, "D2": MIKE}
    assert as_answered(state) == []
    # and the order as the hub holds it is as the log says
    assert (state.lines["L1"].note, state.lines["L1"].request, state.lines["L1"].void_reason) == (7, ["no ice"], 7)
    assert (state.lines["L1"].voided or {})["reason"] == 7
    assert (state.discounts["D1"].approved_by, state.charges["C2"].approved_by) == ("Mike", ["Mike"])


@pytest.mark.any_operation
def test_a_payment_says_its_amount_to_the_cent_on_the_check_and_counts_as_it_did():
    ops = [
        op("o1", 0, "create", table="12", split={"by": "even", "ways": 2}),
        op("o1", 1, "add_line", line_id="L1", item="Tea", priced={"name": "Tea", "unit_price": "20.00"}),
        op("o1", 2, "pay", payment_id="P1", method="cash", amount="7", tendered="10"),
        op("o1", 3, "pay", payment_id="P2", method="cash", amount=["1.00"]),  # no amount: it counts for nothing
        op("o1", 4, "pay", payment_id="P3", method="cash", amount="1.5", check=2),  # for the second check
    ]
    state = replay(ops, "o1")
    reckoned = check_for(state, massachusetts(), default_rules())
    assert [p["amount"] for p in reckoned["payments"]] == ["7", "0", "1.5"]  # as the log keeps them
    check = check_answer(check_for(state, massachusetts(), default_rules()))
    assert [p["amount"] for p in check["payments"]] == ["7.00", "0.00", "1.50"]
    assert [[p["amount"] for p in one["payments"]] for one in check["checks"]] == [["7.00"], ["1.50"]]
    assert (check["paid"], reckoned["paid"]) == ("8.50", "8.50")
    assert state.payments["P1"].amount == "7"
    assert as_answered(state) == []


def test_the_kind_of_every_field_is_read_off_what_the_orders_answer_declares():
    assert FIELD_KINDS.keys() == ORDER_FIELDS - {"ticket_no"}  # which is declared to take anything
    assert FIELD_KINDS["table"] == {str, int}
    assert FIELD_KINDS["guests"] == {int} and FIELD_KINDS["for_later"] == {bool}
    assert FIELD_KINDS["customer_name"] == {str, NoneType}
    assert FIELD_KINDS["split"] == {dict, NoneType} and FIELD_KINDS["bag_names"] == {dict, NoneType}
    assert FIELD_KINDS["shipday_sent"] == {dict}


@pytest.mark.parametrize("hint", [float, list[str], bytes])
def test_a_field_declared_as_something_this_has_no_word_for_stops_the_hub_from_starting(hint: Any):
    with pytest.raises(TypeError, match="pos.api.old_logs"):
        old_logs._kinds(hint)
    with pytest.raises(TypeError, match="pos.api.old_logs"):
        old_logs._kinds(hint | None)


@pytest.mark.any_operation
def test_every_route_that_answers_an_order_answers_an_old_one_as_declared():
    """Through the hub, where every answer is read against what its route declares (`tests/answers.py`): the
    order, the list of orders whole and brief, the order a number opened last, and the check."""
    log = OpStore(physical=lambda: NOW)
    old = [
        op("o1", 0, "create", order_type="takeout", phone="781 555 1234", customer_name=7, note=["x"], guests="2"),
        op("o1", 1, "add_line", line_id="L1", note=7, request="no ice", **TEA),
        op("o1", 2, "fire", course="*"),
        op("o1", 3, "void_line", line_id="L1", reason=7, approved_by="Mike"),
        op("o1", 4, "add_line", line_id="L2", **TEA),
        op("o1", 5, "discount", discount_id="D1", reason="loyalty", kind="percent", value="10", approved_by="Mike"),
        op("o1", 6, "pay", payment_id="P1", method="cash", amount="1"),
    ]
    log.append(old)  # past the door, as a hub from before it stored them
    c = client(store=log)
    order = c.get("/orders/o1").json()
    assert order["fields"] == {"order_type": "takeout", "phone": "781 555 1234"}
    assert order["lines"]["L1"]["note"] == "" and order["lines"]["L1"]["voided"]["approved_by"] is None
    assert [o["order_id"] for o in c.get("/orders").json()["orders"]] == ["o1"]
    (brief,) = c.get("/orders", params={"brief": 1}).json()["orders"]
    assert brief["fields"] == order["fields"] and brief["due"] == c.get("/orders/o1/check").json()["due"]
    assert c.get("/orders/last", params={"phone": "781-555-1234"}).json()["order"]["fields"] == order["fields"]
    check = c.get("/orders/o1/check").json()
    assert [p["amount"] for p in check["payments"]] == ["1.00"]
    assert [row["approved_by"] for row in check["discounts"]] == [None]
