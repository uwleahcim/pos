"""A dish goes from one check to one other check, once, and only from a check that is still open.

A move is two operations on two checks: the dish arrives on the new one (`add_line` with `from`), then leaves
the old one (`move_line`). Between the two it used to be on both, and a second check that asked for it then got
it as well: the dish was sold twice. The hub gives it to the first that asks. Since 2026-12-28 it takes it off
the old check in the same step (test_moves_in_one_step.py), so the next is told it is gone; in a log from
before, half way through a move, that it is taken.
"""

from __future__ import annotations

import threading

from pos.sync.hlc import HLC

from ..conftest import T0, make_op, managers_pin
from .test_adjustments import TEA, client, payload
from .test_moves import FROM_DUCK, FROM_TEA, let_go, other_table, take, total
from .test_voids import codes, lines, send, table


def tables(n: int = 3):
    """Table 12 with its tea and duck sent (o1), and `n - 1` more tables with nothing on them (o2, o3, ...)."""
    c = client()
    table(c)
    for i in range(2, n + 1):
        other_table(c, f"o{i}", str(12 + i))
    return c


def half_moved(c, line_id: str = "M1") -> None:
    """The tea as a log from before holds it between the two calls of its move: on table 12 and on table 14."""
    tea = {"item": "Tea", "priced": TEA, "sent": str(HLC(T0 + 3, 0, "t1")), "from": {**FROM_TEA, "table": "12"}}
    c.app.state.store.append([make_op("add_line", "o2", at=20, node="t1", line_id=line_id, **tea)])
    assert lines(c)["L1"]["status"] == lines(c, "o2")[line_id]["status"] == "active"


def test_a_dish_another_check_already_took_is_not_given_twice():
    c = tables()
    assert take(c, "t1", 20, "M1", FROM_TEA)["refused"] == []
    # (its own `move_line` is still to come) and a third table asks for the tea
    answer = take(c, "t2", 21, "N1", FROM_TEA, order_id="o3")
    assert codes(answer) == [["gone"]] and answer["refused"][0]["error"] == "invalid_line"
    assert lines(c, "o3") == {} and total(c, "o3") == "0.00"
    # nor a second time onto the check that has it
    assert codes(take(c, "t3", 22, "M2", FROM_TEA)) == [["gone"]]
    assert list(lines(c, "o2")) == ["M1"]
    # the duck is nobody's yet: it goes where it is asked for
    assert take(c, "t4", 23, "N2", FROM_DUCK, order_id="o3")["refused"] == []
    # and the move ends as it always did
    assert let_go(c, "m1", 24, "L1", {"order_id": "o2", "line_id": "M1"})["refused"] == []
    assert codes(take(c, "t5", 25, "N3", FROM_TEA, order_id="o3")) == [["gone"]]


def test_nor_one_that_a_log_from_before_holds_on_both():
    c = tables()
    half_moved(c)
    assert codes(take(c, "t2", 21, "N1", FROM_TEA, order_id="o3")) == [["taken"]]
    assert codes(take(c, "t3", 22, "M2", FROM_TEA)) == [["taken"]]
    assert let_go(c, "m1", 24, "L1", {"order_id": "o2", "line_id": "M1"})["accepted"] == ["m1"]
    assert codes(take(c, "t5", 25, "N3", FROM_TEA, order_id="o3")) == [["gone"]]


def test_two_of_one_batch_cannot_both_take_the_dish():
    c = tables(2)
    both = [
        payload("t1", "add_line", 20, "o2", line_id="M1", item="?", **{"from": FROM_TEA}),
        payload("t2", "add_line", 21, "o2", line_id="M2", item="?", **{"from": FROM_TEA}),
    ]
    answer = send(c, *both, order_id="o2")
    assert answer["accepted"] == ["t1"] and codes(answer) == [["taken"]]
    assert list(lines(c, "o2")) == ["M1"]


def test_a_dish_given_up_again_can_go_somewhere_else():
    c = tables()
    half_moved(c)
    # the move was dropped half way: the copy is taken off table 14 again (it came sent, so it is a void)
    off = payload("x", "void_line", 21, "o2", line_id="M1", reason="rung-in-wrong", **managers_pin(c, "o2"))
    assert send(c, off, order_id="o2")["refused"] == []
    assert take(c, "t2", 22, "N1", FROM_TEA, order_id="o3")["refused"] == []
    assert lines(c, "o3")["N1"]["item"] == "Tea"


def test_a_closed_or_voided_check_gives_up_no_dish():
    c = tables()
    assert send(c, payload("shut", "close", 20))["refused"] == []
    answer = take(c, "t1", 21, "M1", FROM_TEA)
    assert codes(answer) == [["not_open"]] and lines(c, "o2") == {}
    # opened again by a manager, it does
    assert send(c, payload("again", "reopen", 22, **managers_pin(c)))["refused"] == []
    assert take(c, "t2", 23, "M1", FROM_TEA)["refused"] == []
    gone = payload("gone", "void_order", 24, reason="guest-changed-mind", **managers_pin(c))
    assert send(c, gone)["refused"] == []
    assert codes(take(c, "t3", 25, "N1", FROM_DUCK, order_id="o3")) == [["not_open"]]


def test_two_screens_asking_at_the_same_moment_get_it_once():
    for attempt in range(20):
        c = tables()
        go = threading.Barrier(2)
        answers: dict[str, dict] = {}

        def ask(order_id: str, line_id: str, go=go, answers=answers, c=c) -> None:
            go.wait()
            answers[order_id] = take(c, f"t-{order_id}", 20, line_id, FROM_TEA, order_id=order_id)

        screens = [threading.Thread(target=ask, args=("o2", "M1")), threading.Thread(target=ask, args=("o3", "N1"))]
        for screen in screens:
            screen.start()
        for screen in screens:
            screen.join()
        got = [order_id for order_id in ("o2", "o3") if lines(c, order_id)]
        assert len(got) == 1, (attempt, answers)
        assert sorted(codes(a) for a in answers.values()) == [[], [["gone"]]], attempt
