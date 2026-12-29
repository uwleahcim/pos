"""One dish, changed twice, is on the check once (docs/voids.md, "Both or neither").

A change is the old line voided and a new one rung in its place (`replaces`). The hub judges what one call
brings it, and a dish changed twice may come in two: after an outage a call ends where the next step is another
table's, and a box that was open on the changed dish closes after the hub said no. Where it had refused the first
change (white rice, which had sold out meanwhile), the second named a dish it had never heard of, and came beside
the one the guest was eating: two on the check, two tickets, and one that was sent back was still paid for. And
two screens that each changed one dish had both changes on the check (both found on 2026-12-29).

So what is said later of a dish that never came is said of the dish that stayed (`pos.orders.changes.NeverCame`),
a dish that another screen has changed meanwhile is not changed a second time (`pos.orders.moves.left_ops`), and
nothing comes in the place of a dish that stays (`both_or_neither`). All that two screens do to one dish between
them, moved and taken off too, is in test_a_dish_at_two_screens.py.
"""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.orders.changes import NeverCame, rung_in
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore

from ..conftest import make_op, office
from .test_adjustments import approval
from .test_counts import count
from .test_fewer_of_a_dish_that_is_gone import (
    BROWN,
    CHICKEN,
    MILD,
    ROLL,
    STAYS,
    WITH_WHITE,
    approved,
    client,
    codes,
    comes_to,
    dish,
    heard,
    off,
    on_check,
    send,
    step,
    table,
    tickets,
)

MILDER = {**CHICKEN, "selections": [MILD, BROWN]}  # 25.95, as the one with the kitchen
PINT = {**CHICKEN, "variant_id": "GTC:pint"}
FIRE = step("again", "fire", 12, course="*")
FIRE_2 = step("and-again", "fire", 15, course="*")
MEANWHILE = "That dish was changed at another screen meanwhile. See how it stands now, and change it again."


def no_white_rice(c: TestClient) -> None:
    c.app.state.menu.set_availability("rice:white", "sold_out")


def refused_once(c: TestClient, *, sent: bool = True, **said) -> None:
    """Two chickens on the table, and a change of them to white rice that the hub does not take."""
    table(c, sent=sent)
    no_white_rice(c)
    why = {"reason": "changed", **said} if sent else {}
    change = [off("L1", 10, **why), dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1")]
    answer = send(c, *change, *([FIRE] if sent else []))
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]
    assert on_check(c) == {"L1": 2}


def by(screen: str, op: dict) -> dict:
    """The step as another screen says it."""
    stamp = HLC.parse(op["hlc"])
    ours = {"device": screen, "hlc": str(HLC(stamp.wall_ms, stamp.counter, screen))}
    return {**op, **ours, "op_id": f"{screen}-{op['op_id']}"}


def a_comp(c: TestClient, at: int, line_id: str) -> dict:
    """The dish on the house, with a manager's PIN."""
    said = {"discount_id": "D1", "line_id": line_id, "reason": "comp", "kind": "comp", "applied_by": "Amy"}
    return {**step("comp", "discount", at), "data": {**said, "approval": approval(c)}}


def line(c: TestClient, line_id: str) -> dict:
    return c.get("/orders/o1").json()["lines"][line_id]


# --- in two calls ---------------------------------------------------------------------------------------


@pytest.mark.parametrize("sent", [True, False], ids=["with the kitchen", "not sent yet"])
def test_the_second_change_takes_the_place_of_the_dish_that_stayed(sent):
    c = client()
    refused_once(c, sent=sent)
    why = {"reason": "changed"} if sent else {}
    answer, told, gone = heard(
        c, off("L2", 13, **why), dish("L3", 14, qty=2, request=MILDER, replaces="L2"), *([FIRE_2] if sent else [])
    )
    assert answer["refused"] == []
    assert (on_check(c), comes_to(c), line(c, "L3")["replaces"]) == ({"L3": 2}, "51.90", "L1")
    if sent:
        assert (told, gone, tickets(c)[1:]) == ({"L3": 2}, {"L1": 2}, ["*** MODIFY *** KITCHEN"])


def test_and_so_does_a_third():
    c = client()
    refused_once(c)
    c.app.state.menu.set_availability("spice:mild", "sold_out")
    second = [off("L2", 13, reason="changed"), dish("L3", 14, qty=2, request=MILDER, replaces="L2"), FIRE_2]
    assert codes(send(c, *second)) == [
        ("rung-L3", "invalid_line", "sold_out"),
        ("off-L2", "invalid_void", "not_replaced"),
    ]
    assert on_check(c) == {"L1": 2}
    noted = dish("L4", 17, qty=2, replaces="L3", note="no peanuts")
    assert send(c, off("L3", 16, reason="changed"), noted, step("last", "fire", 18, course="*"))["refused"] == []
    assert (on_check(c), comes_to(c), line(c, "L4")["replaces"]) == ({"L4": 2}, "51.90", "L1")


def test_taken_off_after_that_it_is_the_dish_that_stayed_that_goes():
    c = client()
    refused_once(c)
    # sent as it was, it takes a reason and a manager, as always
    assert codes(send(c, off("L2", 13))) == [("off-L2", "invalid_void", "unknown_reason")]
    assert on_check(c) == {"L1": 2}
    answer, told, gone = heard(c, {**off("L2", 14, **approved(c)), "op_id": "off-again"})
    assert answer["refused"] == [] and (told, gone) == ({}, {"L1": 2})
    assert (on_check(c), comes_to(c), tickets(c)[1:]) == ({}, "0.00", ["*** VOID *** KITCHEN"])
    (void,) = c.get("/reports/adjustments", headers=office(c)).json()["voids"]
    assert (void["qty"], void["amount"], void["reason"]) == (2, "51.90", "guest-changed-mind")


def test_whatever_else_is_said_of_it_is_said_of_the_dish_that_stayed():
    c = client()
    refused_once(c, sent=False)
    answer = send(
        c,
        step("seat", "set_line", 13, line_id="L2", seat=2),
        step("three", "set_line", 14, line_id="L2", qty=3),
        a_comp(c, 15, "L2"),
        step("hold", "set_line", 16, line_id="L2", on_hold=True),
        step("fire", "fire", 17, course="*"),
    )
    assert answer["refused"] == []
    dish_now = line(c, "L1")
    assert (dish_now["seat"], dish_now["qty"], dish_now["on_hold"], dish_now["fired"]) == (2, 3, True, False)
    assert c.get("/orders/o1/check").json()["total"] == "0.00"


def test_more_of_it_is_more_of_the_dish_that_stayed():
    c = client()
    refused_once(c)
    more = dish("L3", 13, request=CHICKEN, more_of="L2")
    assert send(c, more)["refused"] == []
    assert (on_check(c), line(c, "L3")["more_of"]) == ({"L1": 2, "L3": 1}, "L1")


def test_moved_to_another_table_it_is_the_dish_that_stayed_that_goes():
    c = client()
    refused_once(c)
    there = [
        {**step("b", "create", 13, table="A4", guests=2, order_type="dine_in"), "order_id": "o2"},
        {
            **step("take", "add_line", 14, line_id="M1", item="?", **{"from": {"order_id": "o1", "line_id": "L2"}}),
            "order_id": "o2",
        },
    ]
    answer = c.post("/orders/o2/ops", json=there).json()
    assert answer["refused"] == []
    # and the screen's own word for it, which comes in a call of the check it left
    assert send(c, step("gone", "move_line", 15, line_id="L2", to={"order_id": "o2", "line_id": "M1"}))["refused"] == []
    assert on_check(c) == {}
    assert [(row["line_id"], row["qty"]) for row in c.get("/orders/o2/check").json()["lines"]] == [("M1", 2)]


def test_a_change_that_no_manager_approved_is_no_different():
    """One of the two taken off with no PIN, which the void rules refuse, and in the next call the last one too."""
    c = client()
    table(c)
    assert codes(send(c, off("L1", 10, reason="fewer"), dish("L2", 11, replaces="L1"), FIRE)) == [
        ("off-L1", "invalid_void", "unknown_reason"),
        ("rung-L2", "invalid_line", "void_refused"),
    ]
    answer = send(c, off("L2", 13, reason="changed"), dish("L3", 14, request=MILDER, replaces="L2"), FIRE_2)
    assert codes(answer) == [("off-L2", "invalid_void", "unknown_reason"), ("rung-L3", "invalid_line", "void_refused")]
    assert (on_check(c), comes_to(c), tickets(c)[1:]) == ({"L1": 2}, "51.90", [])


def test_one_that_was_new_had_nobodys_place():
    c = client()
    table(c)
    no_white_rice(c)
    assert codes(send(c, dish("N", 10, request=WITH_WHITE))) == [("rung-N", "invalid_line", "sold_out")]
    assert send(c, off("N", 11), dish("M", 12, request=ROLL, replaces="N"))["refused"] == []
    assert on_check(c) == {"L1": 2, "M": 1}


def test_one_that_came_after_all_is_itself():
    """The hub refused the change, its answer was lost, and the rice was back when the screen said it again."""
    c = client()
    refused_once(c)
    c.app.state.menu.set_availability("rice:white", "available")
    # (white rice comes to a dollar less, so it takes a manager, as always)
    first = [off("L1", 10, **approved(c)), dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1")]
    assert send(c, *first, FIRE)["refused"] == []
    assert on_check(c) == {"L2": 2}
    second = [off("L2", 13, **approved(c)), dish("L3", 14, qty=2, request=MILDER, replaces="L2"), FIRE_2]
    assert send(c, *second)["refused"] == []
    assert (on_check(c), line(c, "L3")["replaces"]) == ({"L3": 2}, "L2")


@pytest.mark.parametrize("back", [False, True], ids=["still sold out", "back meanwhile"])
def test_both_changes_in_one_call_after_a_lost_answer(back):
    """The screen never heard the hub's no, and says it all again: a dish the call itself rings in is that one."""
    c = client()
    refused_once(c)
    pin = approved(c)
    if back:
        c.app.state.menu.set_availability("rice:white", "available")
    answer = send(
        c,
        off("L1", 10, **pin),
        dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1"),
        off("L2", 13, **pin),
        dish("L3", 14, qty=2, request=MILDER, replaces="L2"),
        FIRE_2,
    )
    assert codes(answer) == (
        [] if back else [("rung-L2", "invalid_line", "sold_out"), ("off-L2", "invalid_line", "dish_refused")]
    )
    assert (on_check(c), comes_to(c)) == ({"L3": 2}, "51.90")


def test_the_hub_remembers_the_newest_of_them():
    def rings(line_id: str, was: str) -> list:
        return [make_op("add_line", line_id=line_id, item="Tea", replaces=was)]

    never_came, store = NeverCame(most=2), OpStore()
    off_it = make_op("void_line", at=9, line_id="N1")
    assert never_came.read(store, [off_it]) == [off_it]
    for new, was in (("N1", "L1"), ("N2", "L2"), ("N3", "N2")):
        never_came.note(rung_in(rings(new, was)), [])
    never_came.note(rung_in(rings("N4", "L4")), rings("N4", "L4"))  # (this one came: there is nothing to remember)
    said = never_came.read(store, [make_op("void_line", at=n, line_id=f"N{n}") for n in (1, 2, 3, 4)])
    assert [op.data["line_id"] for op in said] == ["N1", "L2", "L2", "N4"]
    # two that each say they had the other's place are no end of it
    never_came.note(rung_in([*rings("X", "Y"), *rings("Y", "X")]), [])
    assert never_came.read(store, [make_op("void_line", line_id="X")])[0].data["line_id"] in ("X", "Y")


# --- at two screens -------------------------------------------------------------------------------------


def changed_at(c: TestClient, screen: str, at: int, new: str, *, qty: int = 1, request=CHICKEN, **said) -> dict:
    steps = [off("L1", at, **said), dish(new, at + 1, qty=qty, request=request, replaces="L1")]
    return send(c, *(by(screen, op) for op in [*steps, step(f"fire-{new}", "fire", at + 2, course="*")]))


@pytest.mark.parametrize("late", [10, 50], ids=["said before the other", "said after it"])
def test_two_servers_who_each_take_one_of_two_off_leave_one(late):
    """Amy and Ben both hear that one goes back, and each takes it off with Mike's PIN."""
    c = client()
    table(c)
    assert changed_at(c, "ben", 30, "L3", **approved(c))["refused"] == []
    printed = len(tickets(c))
    answer = changed_at(c, "amy", late, "L2", **approved(c))
    assert codes(answer) == [
        ("amy-off-L1", "invalid_line", "changed_meanwhile"),
        ("amy-rung-L2", "invalid_line", "changed_meanwhile"),
    ]
    assert {r["problems"][0]["message"] for r in answer["refused"]} == {MEANWHILE}
    assert (on_check(c), comes_to(c), len(tickets(c))) == ({"L3": 1}, "25.95", printed)


@pytest.mark.parametrize("sent", [True, False], ids=["with the kitchen", "not sent yet"])
def test_one_dish_is_not_made_two_by_two_changes(sent):
    c = client()
    table(c, sent=sent)
    why = {"reason": "changed"} if sent else {}
    assert changed_at(c, "desk", 30, "L3", qty=2, request=MILDER, **why)["refused"] == []
    assert len(codes(changed_at(c, "hand", 10, "L2", qty=2, request=MILDER, **why))) == 2
    assert (on_check(c), comes_to(c)) == ({"L3": 2}, "51.90")


@pytest.mark.parametrize(
    "said",
    [("void_line", {}), ("set_line", {"qty": 5}), ("set_line", {"seat": 2}), ("set_line", {"note": "no peanuts"})],
    ids=str,
)
def test_what_a_screen_says_of_the_dish_it_still_shows_is_not_lost_without_a_word(said):
    c = client()
    table(c, sent=False)
    changed_at(c, "ben", 10, "L3", request=MILDER)
    kind, data = said
    answer = send(c, by("amy", step("late", kind, 20, line_id="L1", **data)))
    assert codes(answer) == [("amy-late", "invalid_line", "changed_meanwhile")]
    assert on_check(c) == {"L3": 1}


def test_its_place_in_the_list_is_nobodys_loss_and_a_comp_finds_the_changed_dish():
    c = client()
    table(c)
    changed_at(c, "ben", 10, "L3", qty=2, request=MILDER, reason="changed")
    late = [step("drag", "set_line", 20, line_id="L1", rank=4.5), a_comp(c, 21, "L1")]
    assert send(c, *(by("amy", op) for op in late))["refused"] == []
    assert c.get("/orders/o1/check").json()["total"] == "0.00"


def test_a_dish_that_was_changed_and_went_to_another_table_is_said_to_be_there():
    c = client()
    table(c)
    changed_at(c, "ben", 10, "L3", qty=2, request=MILDER, reason="changed")
    there = [
        {**step("b", "create", 14, table="A4", guests=2, order_type="dine_in"), "order_id": "o2"},
        {
            **step("take", "add_line", 15, line_id="M1", item="?", **{"from": {"order_id": "o1", "line_id": "L3"}}),
            "order_id": "o2",
        },
    ]
    assert c.post("/orders/o2/ops", json=there).json()["refused"] == []
    answer = changed_at(c, "amy", 20, "L2", qty=2, request=MILDER, reason="changed")
    assert codes(answer)[1] == ("amy-rung-L2", "invalid_line", "moved_away")
    assert answer["refused"][1]["problems"][0]["message"] == "That dish went to table A4. Change it there."
    assert on_check(c) == {}


def test_one_call_that_is_judged_twice_is_no_change_at_two_screens():
    """The app gave up waiting and sent it again, while the hub still had the first: the second is told nothing."""
    c = client()
    table(c)
    steps = [off("L1", 10, reason="changed"), dish("L2", 11, qty=2, request=MILDER, replaces="L1"), FIRE]
    store = c.app.state.store

    class Early(OpStore):
        """The log as the second call finds it when it asks what is known: nothing of the first yet."""

        def __contains__(self, op_id: object) -> bool:
            return False

    assert send(c, *steps)["refused"] == []
    store.__class__ = Early
    again = send(c, *steps)
    store.__class__ = OpStore
    assert again["refused"] == [] and (on_check(c), comes_to(c)) == ({"L2": 2}, "51.90")


def test_a_change_of_a_dish_that_was_taken_off_elsewhere_says_only_why_it_did_not_come():
    """Ben took both off. Amy, who has not seen it, takes one off, and the dish is sold out by now: she is told
    the first, and not that a dish which nobody has any more stays on the check."""
    c = client()
    table(c)
    assert send(c, by("ben", off("L1", 10, **approved(c))))["refused"] == []
    c.app.state.menu.set_availability(CHICKEN["variant_id"], "sold_out")
    assert codes(changed_at(c, "amy", 20, "L2", **approved(c))) == [("amy-rung-L2", "invalid_line", "taken_off")]
    assert (on_check(c), comes_to(c)) == ({}, "0.00")


# --- in one call, where a later rule refuses the first change --------------------------------------------


def test_a_first_change_that_finds_none_left_leaves_the_dish_and_nothing_beside_it():
    """To the pint, of which one is left, and then to the milder quart, before any hub answered."""
    c = client()
    table(c, sent=False)
    count(c, "GTC:pint", remaining=1)
    answer = send(
        c,
        off("L1", 10),
        dish("L2", 11, qty=2, request=PINT, replaces="L1"),
        off("L2", 13),
        dish("L3", 14, qty=2, request=MILDER, replaces="L2"),
        off("L3", 16),
        dish("L4", 17, qty=2, request=MILDER, replaces="L3", note="no peanuts"),
    )
    assert sorted(codes(answer)) == [
        ("off-L1", "none_left", "none_left"),
        ("off-L2", "invalid_line", "dish_refused"),
        ("off-L3", "invalid_line", "dish_refused"),
        ("rung-L2", "none_left", "none_left"),
        ("rung-L3", "invalid_line", "not_replaced"),
        ("rung-L4", "invalid_line", "not_replaced"),
    ]
    assert (on_check(c), comes_to(c)) == ({"L1": 2}, "51.90")
    # and what the screen says of the last of them in its next call it says of the dish that stayed
    assert send(c, step("seat", "set_line", 20, line_id="L4", seat=2))["refused"] == []
    assert line(c, "L1")["seat"] == 2


def test_the_numbers_left_are_those_of_what_came():
    """What the batch rang in after a change that found none left did not come either: it took none."""
    c = client()
    table(c, sent=False)
    for size, remaining in (("GTC:pint", 1), ("GTC:quart", 5)):
        count(c, size, remaining=remaining)
    answer = send(
        c,
        off("L1", 10),
        dish("L2", 11, qty=2, request=PINT, replaces="L1"),
        off("L2", 13),
        dish("L3", 14, qty=3, request=MILDER, replaces="L2"),
        dish("L4", 16, qty=1, request=MILDER),
    )
    assert {op_id for op_id, _, _ in codes(answer)} == {"off-L1", "rung-L2", "off-L2", "rung-L3"}
    assert on_check(c) == {"L1": 2, "L4": 1}
    left = {size: state.remaining for size, state in c.app.state.menu.counts().items()}
    assert left == {"GTC:pint": 1, "GTC:quart": 4}


def test_so_does_one_that_no_manager_approved():
    c = client()
    table(c)
    answer = send(
        c,
        off("L1", 10, reason="fewer"),
        dish("L2", 11, replaces="L1"),
        off("L2", 13, reason="changed"),
        dish("L3", 14, request=MILDER, replaces="L2"),
        FIRE_2,
    )
    assert {(op_id, code) for op_id, _, code in codes(answer)} == {
        ("off-L1", "unknown_reason"),
        ("rung-L2", "void_refused"),
        ("off-L2", "void_refused"),
        ("rung-L3", "not_replaced"),
    }
    assert {r["problems"][0]["message"] for r in answer["refused"] if r["op_id"] == "rung-L3"} == {STAYS}
    assert (on_check(c), comes_to(c), tickets(c)[1:]) == ({"L1": 2}, "51.90", [])


def test_a_comp_on_a_change_that_did_not_come_is_on_the_dish_that_stayed():
    c = client()
    table(c)
    no_white_rice(c)
    answer = send(
        c,
        off("L1", 10, reason="changed"),
        dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1"),
        FIRE,
        a_comp(c, 13, "L2"),
    )
    assert codes(answer) == [("rung-L2", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]
    assert c.get("/orders/o1").json()["discounts"]["D1"]["line_id"] == "L1"
    assert c.get("/orders/o1/check").json()["total"] == "0.00"


# --- in one call, and what else it says of a change that did not come ------------------------------------

REFUSED = [("rung-L2", "invalid_line", "sold_out"), ("off-L1", "invalid_void", "not_replaced")]


def to_white_rice(*, sent: bool = True, **said) -> list[dict]:
    """The change the hub does not take."""
    return [off("L1", 10, **({"reason": "changed"} if sent else {}), **said), WHITE_RICE]


WHITE_RICE = dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1")


def the_voids(c: TestClient) -> list[tuple[int, str, str]]:
    """The voids of the day as the report has them: how many, why, and who approved it."""
    rows = c.get("/reports/adjustments", headers=office(c)).json()["voids"]
    return [(row["qty"], row["reason"], (row["approved_by"] or {}).get("name", "")) for row in rows]


def test_put_on_hold_after_the_change_it_is_the_dish_that_stayed_that_waits():
    """She made it white rice, put that on hold and sent the rest. The hub refused the hold with the dish, and the
    send took the one that was to wait."""
    c = client()
    table(c, sent=False)
    no_white_rice(c)
    held = step("hold", "set_line", 13, line_id="L2", on_hold=True)
    everything_else = step("fire", "fire", 14, course="*")
    answer, told, _ = heard(c, *to_white_rice(sent=False), held, dish("R", 12, request=ROLL), everything_else)
    assert codes(answer) == REFUSED
    assert (told, line(c, "L1")["fired"], line(c, "R")["fired"]) == ({"R": 1}, False, True)


def test_another_number_and_another_seat_are_the_dish_that_stayed():
    c = client()
    table(c, sent=False)
    no_white_rice(c)
    more = [step("three", "set_line", 13, line_id="L2", qty=3), step("seat", "set_line", 14, line_id="L2", seat=2)]
    assert codes(send(c, *to_white_rice(sent=False), *more)) == REFUSED
    assert (on_check(c), line(c, "L1")["seat"]) == ({"L1": 3}, 2)


@pytest.mark.parametrize("why", ["sold out", "none left"])
@pytest.mark.parametrize("by_whom", ["another screen, before", "this one, in the same call"])
def test_of_a_dish_the_kitchen_has_by_now_a_number_is_answered_and_a_hold_is_nothing(by_whom, why):
    """The kitchen has the two that stayed. Three of them would be one more to cook, by a step that says so to
    nobody, and one on hold is long made: nothing is cooked twice, and the screen is told of the number."""
    c = client()
    table(c, sent=by_whom.startswith("another"))
    first = [step("send", "fire", 9, course="*")] if by_whom.startswith("this") else []
    said = [step(f"say-{n}", "set_line", 13 + n, line_id="L2", **each) for n, each in enumerate(WORDS)]
    if why == "sold out":
        no_white_rice(c)
        change = to_white_rice()
    else:
        count(c, "GTC:pint", remaining=1)
        change = [off("L1", 10, **approved(c)), dish("L2", 11, qty=2, request=PINT, replaces="L1")]
    answer, told, gone = heard(c, *first, *change, *said, step("fire", "fire", 20, course="*"))
    assert {op_id for op_id, _, _ in codes(answer)} == {"off-L1", "rung-L2", "say-0"}
    assert codes(answer)[-1] == ("say-0", "invalid_line", "dish_refused")
    assert (told, gone) == (({"L1": 2} if first else {}), {})
    dish_now = line(c, "L1")
    assert (on_check(c), dish_now["on_hold"], dish_now["seat"]) == ({"L1": 2}, False, 2)


WORDS: list[dict] = [{"qty": 3}, {"on_hold": True}, {"seat": 2}]


@pytest.mark.parametrize("why", ["sold out", "none left"])
def test_a_hold_on_the_change_does_not_have_the_dish_that_stayed_cooked_twice(why):
    """Amy's handheld is out of reach: she changes the two and puts them on hold. Ben sends them meanwhile as they
    are. Her change does not come, and her hold, read ahead of his send, would have the next one cook them again."""
    c = client()
    table(c, sent=False)
    assert send(c, by("ben", step("send", "fire", 30, course="*")))["refused"] == []
    if why == "sold out":
        no_white_rice(c)
        new = dish("L2", 11, qty=2, request=WITH_WHITE, replaces="L1")
    else:
        count(c, "GTC:quart", remaining=1)
        new = dish("L2", 11, qty=4, request=MILDER, replaces="L1")
    change = [off("L1", 10), new]
    hold = step("hold", "set_line", 13, line_id="L2", on_hold=True)
    answer, told, _ = heard(c, *change, hold, step("fire", "fire", 40, course="*"))
    assert {op_id for op_id, _, _ in codes(answer)} == {"off-L1", "rung-L2"}
    assert (told, line(c, "L1")["fired"], line(c, "L1")["on_hold"]) == ({}, True, False)


@pytest.mark.parametrize("why", ["sold out", "none left"])
def test_sent_back_after_the_change_the_dish_that_stayed_is_off_with_that_reason(why):
    """She made it white rice, which had run out, and then it came back: she gave the reason, and Mike the PIN. The
    hub took neither, and the guest paid for it."""
    c = client()
    table(c)
    if why == "sold out":
        no_white_rice(c)
        change = to_white_rice()
    else:
        count(c, "GTC:pint", remaining=1)
        # (a pint is less than the quart: Mike's PIN for that as well, and the reason of the day it was)
        change = [off("L1", 10, **approved(c)), dish("L2", 11, qty=2, request=PINT, replaces="L1")]
    back = {**approved(c), "reason": "kitchen-error"}
    answer, _, gone = heard(c, *change, FIRE, off("L2", 13, **back))
    assert {op_id for op_id, _, _ in codes(answer)} >= {"rung-L2"}
    assert (on_check(c), comes_to(c), gone) == ({}, "0.00", {"L1": 2})
    assert the_voids(c) == [(2, "kitchen-error", "Mike")]
    assert tickets(c)[1:] == ["*** VOID *** KITCHEN"]


def test_whether_the_kitchen_had_it_is_said_of_the_dish_that_goes_not_of_the_one_that_never_came():
    """The kitchen had the two quarts. The pints that were to take their place it never saw."""
    c = client()
    table(c)
    count(c, "GTC:pint", remaining=1)
    change = [off("L1", 10, **approved(c)), dish("L2", 11, qty=2, request=PINT, replaces="L1")]
    send(c, *change, off("L2", 13, **{**approved(c), "reason": "kitchen-error"}))
    (void,) = (op.data for op in c.app.state.store.for_order("o1") if op.kind == "void_line")
    assert (void["line_id"], void["reason"], void["sent"], "stood_in" in void) == ("L1", "kitchen-error", True, False)


def test_with_no_reason_it_is_not_taken_off_but_asked_for_as_ever():
    c = client()
    table(c)
    no_white_rice(c)
    answer = send(c, *to_white_rice(), FIRE, off("L2", 13))
    assert ("off-L1", "invalid_void", "unknown_reason") in codes(answer)
    assert (on_check(c), the_voids(c)) == ({"L1": 2}, [])


def test_one_taken_off_after_the_change_goes_by_the_reason_given_then():
    """Two of white rice, which had run out, and then one of the two went back, with a reason and a PIN."""
    c = client()
    table(c)
    no_white_rice(c)
    one = dish("L3", 14, request=CHICKEN, replaces="L2")
    answer = send(c, *to_white_rice(), FIRE, off("L2", 13, **approved(c)), one, FIRE_2)
    assert codes(answer) == [REFUSED[0], ("off-L2", "invalid_line", "dish_refused")]
    assert (on_check(c), comes_to(c), the_voids(c)) == ({"L3": 1}, "25.95", [(1, "guest-changed-mind", "Mike")])


def test_and_by_the_first_where_the_second_is_a_mere_change():
    """One of the two went back, with a reason and a PIN, and the other was to have white rice. Then not."""
    c = client()
    table(c)
    no_white_rice(c)
    first = [off("L1", 10, **approved(c)), dish("L2", 11, request=WITH_WHITE, replaces="L1"), FIRE]
    second = [off("L2", 13, reason="changed"), dish("L3", 14, request=MILDER, replaces="L2"), FIRE_2]
    assert codes(send(c, *first, *second)) == [REFUSED[0], ("off-L2", "invalid_line", "dish_refused")]
    assert (on_check(c), comes_to(c), the_voids(c)) == ({"L3": 1}, "25.95", [(1, "guest-changed-mind", "Mike")])


def test_more_of_the_change_is_more_of_the_dish_that_stayed():
    c = client()
    table(c)
    no_white_rice(c)
    assert codes(send(c, *to_white_rice(), dish("L3", 13, request=CHICKEN, more_of="L2"))) == REFUSED
    assert (on_check(c), line(c, "L3")["more_of"]) == ({"L1": 2, "L3": 1}, "L1")


def test_a_comp_on_a_dish_that_was_new_and_did_not_come_is_answered():
    """There is no dish it could be on: it was stored, and took nothing off any."""
    c = client()
    table(c)
    no_white_rice(c)
    answer = send(c, dish("N", 10, request=WITH_WHITE), a_comp(c, 11, "N"))
    assert codes(answer) == [("rung-N", "invalid_line", "sold_out"), ("comp", "invalid_adjustment", "dish_refused")]
    assert c.get("/orders/o1").json()["discounts"] == {}
