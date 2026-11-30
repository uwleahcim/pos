"""A void stamped before its dish (a screen whose clock runs slow) loses nothing of the dish.

Replay goes by the stamps. A dish rung in and sent from one screen, and voided a minute later on another whose
clock is five minutes behind, replays as: the void, then the dish, then the fire. The void wins, as it always
did, but the dish used to be forgotten with it: a line with no name, no price and no quantity, off the voids
report and worth nothing on the report of dishes taken off. Now the line keeps what the dish was; and when
the hub said at the time that the dish had been sent (`sent`, which only the hub writes), it is a void, with
its reason and who approved it, as soon as the dish is there.
"""

from __future__ import annotations

import itertools

from pos.orders.check import check_for
from pos.orders.taken_off import taken_off_rows
from pos.orders.voids import void_rows
from pos.sync.oplog import replay
from pos.tax import massachusetts

from .conftest import make_op, managers_pin
from .orders.test_adjustments import client, payload
from .orders.test_voids import send, table

TEA = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
MIKE = {"staff_id": "s3", "name": "Mike"}


def rung(at: int = 100) -> list:
    """Table 12 opened, and two teas rung in by Amy `at` ms later."""
    dish = {"line_id": "L1", "item": "Tea", "qty": 2, "priced": TEA, "course": "1", "seat": 2, "note": "hot"}
    return [make_op("create", at=0, table="12"), make_op("add_line", at=at, by="Amy", by_id="s1", **dish)]


def void(at: int = 50, **more):
    said = {"reason": "rung-in-wrong", "reason_name": "Rung in wrong", "approved_by": MIKE, "by": "Ben", "by_id": "s2"}
    return make_op("void_line", at=at, node="slow", line_id="L1", **said, **more)


def test_a_dish_taken_off_by_a_slow_clock_is_still_the_dish_it_was():
    state = replay([*rung(), make_op("void_line", at=50, node="slow", line_id="L1", by="Ben", by_id="s2")])
    line = state.lines["L1"]
    assert (line.status, line.item, line.qty, line.priced, line.by, line.by_id) == (
        "removed",
        "Tea",
        2,
        TEA,
        "Amy",
        "s1",
    )
    assert (line.course, line.seat, line.note, line.fired_at) == ("1", 2, "hot", None)
    assert line.added_at is not None and line.added_at.wall_ms == rung()[1].hlc.wall_ms
    assert check_for(state, massachusetts())["subtotal"] == "0.00"  # the void still wins: it is off the check
    (row,) = taken_off_rows(state)
    assert (row["item"], row["qty"], row["amount"], row["by"]) == ("Tea", 2, "20.00", "Ben")


def test_it_is_not_made_a_void_by_a_fire_that_came_after_it_was_taken_off():
    # rung in, taken off unsent on the slow screen, and the rest of the course sent: the kitchen never had it
    ops = [*rung(), make_op("void_line", at=50, node="slow", line_id="L1"), make_op("fire", at=110, course="*")]
    line = replay(ops).lines["L1"]
    assert (line.status, line.fired_at, line.voided) == ("removed", None, None)
    assert void_rows(replay(ops)) == []


def test_a_void_of_a_sent_dish_is_a_void_however_its_stamp_reads():
    fire = make_op("fire", at=110, course="*")
    state = replay([*rung(), fire, void(sent=True)])
    line = state.lines["L1"]
    assert (line.status, line.item, line.qty, line.fired_at) == ("void", "Tea", 2, fire.hlc)
    assert line.voided == {
        "reason": "rung-in-wrong",
        "reason_name": "Rung in wrong",
        "by": "Ben",
        "by_id": "s2",
        "approved_by": MIKE,
        "at_ms": void().hlc.wall_ms,
    }
    (row,) = void_rows(state)
    assert (row["item"], row["qty"], row["amount"], row["reason_name"]) == ("Tea", 2, "20.00", "Rung in wrong")
    assert row["approved_by"] == MIKE and taken_off_rows(state) == []
    assert check_for(state, massachusetts())["subtotal"] == "0.00"


def test_the_same_log_reads_the_same_in_whatever_order_it_arrived():
    ops = [*rung(), make_op("fire", at=110, course="*"), void(sent=True), make_op("fire", at=120, course="1")]
    first = replay(ops).snapshot()
    for order in itertools.permutations(ops):
        assert replay(list(order)).snapshot() == first


def test_a_void_in_its_right_place_reads_as_it_always_did():
    state = replay([*rung(), make_op("fire", at=110, course="*"), void(at=120, sent=True)])
    line = state.lines["L1"]
    assert (line.status, line.item, line.voided["reason_name"], line.voided["at_ms"]) == (
        "void",
        "Tea",
        "Rung in wrong",
        void(at=120).hlc.wall_ms,
    )
    # and a second dish under the same id is still no second dish
    again = make_op("add_line", at=130, line_id="L1", item="Duck", qty=9)
    assert replay([*rung(), again]).lines["L1"].item == "Tea"


def test_only_the_hub_says_that_a_dish_had_been_sent():
    c = client()
    table(c)  # tea (L1) and a duck (L2), both sent
    off = payload("v", "void_line", 10, line_id="L1", reason="rung-in-wrong", by="Amy", **managers_pin(c))
    assert send(c, off)["refused"] == []
    stored = {op.op_id: op.data for op in c.app.state.store.for_order("o1")}
    assert stored["v"]["sent"] is True
    # a dish nobody sent, taken off by a screen that says it was: the word is dropped
    more = [
        payload("n", "add_line", 20, line_id="L3", item="?", replaces="L2", qty=1),
        payload("x", "void_line", 21, line_id="L3", sent=True),
    ]
    send(c, *more)
    stored = {op.op_id: op.data for op in c.app.state.store.for_order("o1")}
    assert "sent" not in stored["x"]
