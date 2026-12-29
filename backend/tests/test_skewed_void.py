"""A void stamped before its dish (a screen whose clock runs slow) loses nothing of the dish.

Replay goes by the stamps. A dish rung in and sent from one screen, and voided a minute later on another whose
clock is five minutes behind, replays as: the void, then the dish, then the fire. The void wins, as it always
did, but the dish used to be forgotten with it: a line with no name, no price and no quantity, off the voids
report and worth nothing on the report of dishes taken off. Now the line keeps what the dish was; and when
the hub said at the time that the dish had been sent (`sent`, which only the hub writes), it is a void, with
its reason and who approved it, as soon as the dish is there.

And the other way round: a dish taken off before anybody sent it, and a Send for its check that reaches the
hub after that with a stamp before it (the tablet that sent it runs slow). The kitchen never had the dish,
and nothing was asked. The hub says that at the time too (`sent: false`), so the dish reads as taken off,
not as a void with no reason and no manager on the Voids report. A take-off without the hub's word, as every
log before 2026-12-25 holds them, reads as it always did.
"""

from __future__ import annotations

import itertools
from dataclasses import replace

from pos.orders.check import check_for
from pos.orders.history import history
from pos.orders.taken_off import taken_off_rows
from pos.orders.voids import void_rows
from pos.printing.reading import kitchen_changes
from pos.sync.oplog import replay
from pos.tax import massachusetts

from .conftest import make_op, managers_pin, office
from .orders.test_adjustments import client, payload, tea_and_duck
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
    # a dish nobody sent, taken off by a screen that says it was: the word is dropped. (The hub refuses this
    # dish, so its take-off comes by itself: said in the dish's own batch it is refused with the dish.)
    nothing_sold = {"variant_id": "no such dish"}
    refused = send(c, payload("n", "add_line", 20, line_id="L3", item="?", request=nothing_sold))["refused"]
    assert [no["op_id"] for no in refused] == ["n"]
    more = [payload("x", "void_line", 21, line_id="L3", sent=True)]
    send(c, *more)
    stored = {op.op_id: op.data for op in c.app.state.store.for_order("o1")}
    assert "sent" not in stored["x"]


# --- the other way round: taken off before it was sent, and a fire stamped before that ----------------------------


def off(at: int = 120, **more):
    """Ben takes the two teas off before anybody sent them. Nothing is asked, so it names no reason."""
    return make_op("void_line", at=at, node="ben", line_id="L1", by="Ben", by_id="s2", **more)


def test_a_dish_taken_off_unsent_is_no_void_though_a_fire_is_stamped_before_it():
    # Amy's tablet runs slow: her Send reached the hub after Ben had taken the teas off, and is stamped
    # before it. The hub said at the time that the kitchen did not have them, and that is how they read
    fire = make_op("fire", at=110, course="*")
    state = replay([*rung(), off(sent=False), fire])
    line = state.lines["L1"]
    assert (line.status, line.fired_at, line.voided, line.modified_after_fire) == ("removed", None, None, False)
    assert line.removed == {"by": "Ben", "by_id": "s2", "device": "ben", "at_ms": off().hlc.wall_ms}
    assert (line.item, line.qty, line.priced) == ("Tea", 2, TEA)
    said = state.snapshot()["lines"]["L1"]
    assert (said["status"], said["fired"], said["sent_ms"], said["voided"]) == ("removed", False, None, None)
    assert void_rows(state) == []
    (row,) = taken_off_rows(state)
    assert (row["item"], row["qty"], row["amount"], row["by"]) == ("Tea", 2, "20.00", "Ben")
    assert check_for(state, massachusetts())["subtotal"] == "0.00"


def test_the_checks_history_says_taken_off_and_no_send_names_the_dish():
    duck = make_op("add_line", at=105, line_id="L2", item="Duck", qty=1, by="Amy")
    ops = [*rung(), duck, off(sent=False), make_op("fire", at=110, course="*", by="Amy")]
    steps = [(step["what"], step.get("dish"), step.get("dishes")) for step in history(ops, "o1")]
    assert steps == [
        ("opened", None, None),
        ("added", "Tea", None),
        ("added", "Duck", None),
        ("sent", None, [{"dish": "Duck", "qty": 1}]),  # the duck went; the teas the kitchen never had are not named
        ("taken_off", "Tea", None),
    ]
    # with nothing else on the check the Send sent nothing, and is no step
    alone = [step["what"] for step in history([*rung(), off(sent=False), make_op("fire", at=110, course="*")], "o1")]
    assert alone == ["opened", "added", "taken_off"]


def test_a_log_with_the_hubs_word_both_ways_reads_the_same_in_whatever_order_it_arrived():
    duck = make_op("add_line", at=105, line_id="L2", item="Duck", qty=1)
    late = make_op("fire", at=110, course="*")
    ops = [*rung(), duck, late, off(sent=False), make_op("fire", at=130, course="*")]
    first = replay(ops).snapshot()
    assert (first["lines"]["L1"]["status"], first["lines"]["L2"]["fired"]) == ("removed", True)
    for order in itertools.permutations(ops):
        assert replay(list(order)).snapshot() == first


def test_a_take_off_without_the_hubs_word_reads_as_it_always_did():
    # every take-off in a log from before 2026-12-25: the stamps alone say whether the kitchen had the dish
    fire = make_op("fire", at=110, course="*")
    state = replay([*rung(), fire, off()])
    line = state.lines["L1"]
    assert (line.status, line.fired_at, line.removed, line.modified_after_fire) == ("void", fire.hlc, None, True)
    assert line.voided == {
        "reason": None,
        "reason_name": "",
        "by": "Ben",
        "by_id": "s2",
        "approved_by": None,
        "at_ms": off().hlc.wall_ms,
    }
    (row,) = void_rows(state)
    assert (row["item"], row["qty"], row["amount"], row["reason"], row["by"]) == ("Tea", 2, "20.00", None, "Ben")
    assert taken_off_rows(state) == []
    steps = [step["what"] for step in history([*rung(), fire, off()], "o1")]
    assert steps == ["opened", "added", "sent", "voided"]
    # and with no fire stamped before it, it is a dish taken off, as it always was
    state = replay([*rung(), off(), make_op("fire", at=130, course="*")])
    line = state.lines["L1"]
    assert (line.status, line.fired_at, line.voided) == ("removed", None, None)
    assert line.removed == {"by": "Ben", "by_id": "s2", "device": "ben", "at_ms": off().hlc.wall_ms}
    assert void_rows(state) == [] and [row["item"] for row in taken_off_rows(state)] == ["Tea"]
    assert [step["what"] for step in history([*rung(), off()], "o1")] == ["opened", "added", "taken_off"]


def test_the_hubs_word_that_a_dish_was_not_sent_changes_nothing_where_no_fire_is_stamped_before_it():
    later = make_op("fire", at=130, course="*")
    for took_off in (off(), off(at=50)):  # in its place, and stamped before its dish by a slow clock
        said = replace(took_off, data={**took_off.data, "sent": False})
        for rest in ([], [later]):
            plain, with_word = replay([*rung(), took_off, *rest]), replay([*rung(), said, *rest])
            assert with_word.snapshot() == plain.snapshot()
            assert taken_off_rows(with_word) == taken_off_rows(plain) and void_rows(with_word) == []


def test_the_hub_says_that_the_kitchen_did_not_have_a_dish_taken_off_unsent():
    c = client()
    tea_and_duck(c)  # tea (L1) and a duck (L2), rung in and not sent
    assert send(c, payload("v", "void_line", 20, line_id="L1", by="Ben", by_id="s2"))["refused"] == []
    stored = {op.op_id: op.data for op in c.app.state.store.for_order("o1")}
    assert stored["v"]["sent"] is False
    # the Send for the check, tapped a moment earlier by the clock of the tablet it was tapped on, arrives now
    before = c.app.state.store.state("o1")
    assert send(c, payload("f", "fire", 10, course="*"))["refused"] == []
    state = c.app.state.store.state("o1")
    tea, duck = state.lines["L1"], state.lines["L2"]
    assert (tea.status, tea.fired_at, tea.voided) == ("removed", None, None)
    assert kitchen_changes(before, state) == ([duck], [])  # the duck goes to the kitchen; of the tea, not a word
    report = c.get("/reports/adjustments", headers=office(c)).json()
    assert (report["voids"], report["void_count"]) == ([], 0)
    assert [(row["item"], row["by"]) for row in report["taken_off"]] == [("Tea", "Ben")]
    steps = c.get("/orders/o1/history", headers=office(c)).json()["steps"]
    assert [step["what"] for step in steps if step.get("line_id") == "L1"] == ["added", "taken_off"]
    # a dish the kitchen has still comes off only by the void rules, and the hub's word for it is the other one
    assert send(c, payload("w", "void_line", 30, line_id="L2", by="Ben"))["refused"] != []
    word = {"reason": "rung-in-wrong", "by": "Ben", **managers_pin(c)}
    assert send(c, payload("x", "void_line", 31, line_id="L2", **word))["refused"] == []
    stored = {op.op_id: op.data for op in c.app.state.store.for_order("o1")}
    assert stored["x"]["sent"] is True and c.app.state.store.state("o1").lines["L2"].status == "void"


def test_a_screen_cannot_say_that_a_sent_dish_was_not_sent():
    c = client()
    table(c)  # tea (L1) and a duck (L2), both sent
    answer = send(c, payload("v", "void_line", 10, line_id="L1", sent=False, by="Amy"))
    assert [p["code"] for p in answer["refused"][0]["problems"]] == ["unknown_reason", "needs_approval"]
    assert (
        send(c, payload("w", "void_line", 11, line_id="L1", sent=False, reason="rung-in-wrong", **managers_pin(c)))[
            "refused"
        ]
        == []
    )
    stored = {op.op_id: op.data for op in c.app.state.store.for_order("o1")}
    assert stored["w"]["sent"] is True
    assert c.app.state.store.state("o1").lines["L1"].status == "void"
