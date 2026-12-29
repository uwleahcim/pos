"""A dish that goes to another check is on one check at every moment (docs/moves.md).

A move is two calls of a screen: the check that takes the dish, then the check that lets it go. Between the
two the dish used to be on both, and whatever another screen did in that moment went wrong: the course was
fired there and the dish was cooked twice, it was taken off there and stayed on the new check, two checks were
each merged into the other and nobody was charged (the shift test of 2026-12-25). Now the hub takes it off the
check it leaves in the step that brings it to the other, and says where it went to a screen that has not seen
it go.

The hub, its clock and the steps are those of tests/orders/test_closed_check_reopens.py.
"""

# ruff: noqa: F811 (every test takes the fixture `hub` by its name)
from __future__ import annotations

import threading

import pytest

from pos.api.ops import price_lines

from ..conftest import make_op
from ..printing.fake_printer import decode
from ..printing.test_other_stations import ROLL
from .test_closed_check_reopens import (  # noqa: F401 (the fixtures)
    Hub,
    clock,
    dish,
    hub,
    in_the_same_instant,
    step,
    store,
)
from .test_voids import approval

FROM = {"order_id": "o1", "line_id": "L1"}
TO = {"order_id": "o2", "line_id": "M1"}


def two_tables(hub: Hub, *more: dict, **said) -> None:
    """Table A4 (`o1`) with a roll that nobody has sent, and table B2 (`o2`) with nothing on it."""
    a4 = step("open", "create", 1, table="A4", guests=2, order_type="dine_in")
    b2 = step("open-2", "create", 3, "Ben", "o2", table="B2", guests=2, order_type="dine_in")
    assert hub.send(2, a4, dish("roll", "L1", 2, request=ROLL, **said), *more)["refused"] == []
    assert hub.send(3, b2)["refused"] == []


def take(at: int = 10, op_id: str = "take", order_id: str = "o2", line_id: str = "M1", came: dict = FROM) -> dict:
    """The first call of a move, as the app sends it: Ben brings the roll over to B2."""
    said = {"line_id": line_id, "item": "?", "from": came, "moved_by": "Ben", "moved_by_id": "s2"}
    return step(op_id, "add_line", at, "Ben", order_id, **said)


def let_go(at: int = 11) -> dict:
    """And the second."""
    return step("let-go", "move_line", at, "Ben", line_id="L1", to=TO)


def on(hub: Hub, order_id: str) -> list[tuple[str, bool]]:
    """The dishes on a check, and whether the kitchen has each."""
    lines = hub.order(order_id)["lines"].values()
    return [(line["priced"]["name"], line["fired"]) for line in lines if line["status"] == "active"]


def why(answer: dict) -> list[tuple[str, str]]:
    return [(r["op_id"], r["problems"][0]["code"]) for r in answer["refused"]]


def tickets(hub: Hub) -> int:
    """How many times the kitchen was asked for the roll, the one dish of these tables (a slip that says the
    table changed asks for nothing)."""
    papers = [" ".join(decode(job.data).text) for job in hub.c.app.state.printing.store.all()]
    return sum("MOVED" not in paper for paper in papers)


# --- the plain case ---------------------------------------------------------------------------------------


def test_the_dish_leaves_in_the_step_that_brings_it(hub: Hub):
    two_tables(hub)
    worth = hub.check("o1")["total"]
    answer = hub.send(11, take())
    assert answer["accepted"] == ["take"] and answer["refused"] == []  # (the hub's own half is not the screen's)
    assert on(hub, "o1") == [] and on(hub, "o2") == [("California roll", False)]
    assert (hub.check("o1")["total"], hub.check("o2")["total"]) == ("0.00", worth)
    out, came = hub.history("o1")[-1], hub.history("o2")[-1]
    assert (out["what"], out["by"], out["dish"], out["other_table"]) == ("moved_out", "Ben", "California roll", "B2")
    assert (came["what"], came["by"], came["at_ms"]) == ("moved_in", "Ben", out["at_ms"])


def test_both_checks_say_it_was_whoever_is_signed_in(hub: Hub):
    """And not whom the step names: Ben is signed in at the screen that says Mike did it."""
    two_tables(hub)
    op = take()
    hub.send(11, {**op, "data": {**op["data"], "moved_by": "Mike", "moved_by_id": "s3"}})
    assert [(s["by"], s["by_id"]) for s in (hub.history("o1")[-1], hub.history("o2")[-1])] == [("Ben", "s2")] * 2
    assert hub.order("o2")["lines"]["M1"]["by"] == "Amy"  # who rang the roll in stays who rang it in


def test_the_screens_own_word_for_it_changes_nothing(hub: Hub):
    two_tables(hub)
    hub.send(11, take())
    held = len(hub.log("o1"))
    answer = hub.send(12, let_go())
    assert answer["refused"] == [] and answer["accepted"] == []
    assert len(hub.log("o1")) == held
    assert [s["what"] for s in hub.history("o1")].count("moved_out") == 1


def test_a_call_that_is_sent_again_moves_the_dish_once(hub: Hub):
    two_tables(hub)
    hub.send(11, take())
    held = len(hub.log("o1"))
    again = hub.send(13, take())  # its answer was lost
    assert again["refused"] == [] and again["accepted"] == [] and len(hub.log("o1")) == held
    assert on(hub, "o1") == [] and on(hub, "o2") == [("California roll", False)]


def test_a_hub_that_was_started_again_reads_it_the_same(hub: Hub):
    two_tables(hub)
    hub.send(11, take())
    hub.c = hub.started()
    assert on(hub, "o1") == [] and on(hub, "o2") == [("California roll", False)]


# --- what lands on the check the dish left ----------------------------------------------------------------


@pytest.mark.parametrize("sent_at", [9, 12], ids=["tapped before the move", "tapped after it"])
def test_a_course_fired_there_does_not_cook_it_twice(hub: Hub, sent_at: int):
    """Amy's screen still shows the roll on A4, and she sends the check between Ben's two calls."""
    two_tables(hub)
    hub.send(11, take())
    assert hub.send(13, step("send", "fire", sent_at, course="*"))["print_jobs"] == []
    hub.send(14, let_go())
    assert on(hub, "o2") == [("California roll", False)]  # B2's check says that it is still to be sent
    assert len(hub.send(16, step("send-2", "fire", 15, "Ben", "o2", course="*"))["print_jobs"]) == 1
    assert tickets(hub) == 1


@pytest.mark.parametrize("first", ["the move", "the send"])
def test_a_move_and_a_send_in_the_same_instant_cook_it_once(hub: Hub, monkeypatch, first: str):
    two_tables(hub)
    moves, sends = [take()], [step("send", "fire", 10, course="*")]
    batches = (moves, sends) if first == "the move" else (sends, moves)
    answers = in_the_same_instant(hub, monkeypatch, *batches, at=11)
    assert all(answer["refused"] == [] for answer in answers.values())
    hub.send(16, step("send-2", "fire", 15, "Ben", "o2", course="*"))
    assert on(hub, "o1") == [] and on(hub, "o2") == [("California roll", True)]
    assert tickets(hub) == 1


def test_a_dish_taken_off_there_says_where_it_went(hub: Hub):
    """Amy takes the roll off A4. It is on B2 by now, and B2 is to pay for it."""
    two_tables(hub)
    count = {"target_id": "CALROLL:roll", "status": "available", "remaining": 3, "by": "Amy"}
    assert hub.c.post("/menu/86", json=count).status_code == 200
    hub.send(11, take())
    answer = hub.send(13, step("off", "void_line", 12, line_id="L1"))
    assert why(answer) == [("off", "moved_away")]
    assert answer["refused"][0]["problems"][0]["message"] == "That dish went to table B2. Change it there."
    assert on(hub, "o2") == [("California roll", False)]
    assert hub.c.get("/menu/86").json()["items"][0]["left"] == 3  # (it was sold before the three were counted)


@pytest.mark.parametrize(
    "said", [{"qty": 2}, {"note": "no wasabi"}, {"seat": 2}, {"course": "mains"}, {"on_hold": True}], ids=str
)
def test_a_change_to_it_there_says_so_too(hub: Hub, said: dict):
    two_tables(hub)
    hub.send(11, take())
    assert why(hub.send(13, step("change", "set_line", 12, line_id="L1", **said))) == [("change", "moved_away")]
    assert hub.order("o2")["lines"]["M1"]["qty"] == 1


def test_only_its_place_on_the_check_is_nobodys_loss(hub: Hub):
    """A dish dragged on A4 may move the lines around it down, the one that left among them."""
    two_tables(hub)
    hub.send(11, take())
    assert hub.send(13, step("drag", "set_line", 12, line_id="L1", rank=4.5))["refused"] == []


def test_a_dish_that_left_is_not_changed_into_another_there(hub: Hub):
    """The roll was sent, and Amy changes it: a void, the changed roll in its place and a send, one batch. It
    went to B2 a moment before, so a second roll would be cooked and charged."""
    two_tables(hub, step("send", "fire", 3, course="*"))
    hub.send(11, take())
    void = step("void", "void_line", 12, line_id="L1", reason="changed")
    again = dish("again", "L9", 13, request=ROLL, replaces="L1", note="no wasabi")
    answer = hub.send(15, void, again, step("resend", "fire", 14, course="*"))
    assert why(answer) == [("void", "moved_away"), ("again", "moved_away")] and answer["print_jobs"] == []
    assert on(hub, "o1") == [] and on(hub, "o2") == [("California roll", True)]


def a_comp(hub: Hub, at: int, line_id: str = "L1") -> dict:
    """The whole roll on the house, with Mike's PIN."""
    said = {"discount_id": "D1", "line_id": line_id, "reason": "comp", "kind": "comp", "applied_by": "Amy"}
    return step("comp", "discount", at, **said, approval=approval(hub.c, purpose="adjust"))


def the_comp_along(at: int) -> dict:
    """The third call of a move, for a dish with a comp on it: B2's check takes the comp over too."""
    said = {"discount_id": "D2", "line_id": "M1", "from": {"order_id": "o1", "discount_id": "D1"}}
    return step("along", "discount", at, "Ben", "o2", **said)


def test_a_comp_given_there_says_so_too(hub: Hub):
    """Amy's screen still shows the roll on A4, and she comps it. It would be B2's guest who paid for it."""
    two_tables(hub)
    hub.send(11, take())
    answer = hub.send(13, a_comp(hub, 12))
    assert why(answer) == [("comp", "moved_away")] and answer["refused"][0]["error"] == "invalid_adjustment"
    assert hub.order("o1")["discounts"] == {}


def test_and_one_taken_off_there(hub: Hub):
    """The comp went along to B2. Taken off A4's check it would still be on the roll, with Amy sure it is not.
    It is found through a change to the dish as well: the comp was given on the roll before it."""
    two_tables(hub)
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    changed = [step("was", "void_line", 6, line_id="L1"), dish("now", "L9", 7, request=ROLL, replaces="L1")]
    assert hub.send(8, *changed)["refused"] == []
    came = {"order_id": "o1", "line_id": "L9"}
    assert hub.send(12, take(came=came), the_comp_along(11))["refused"] == []
    answer = hub.send(14, step("off", "remove_discount", 13, discount_id="D1"))
    assert why(answer) == [("off", "moved_away")] and answer["refused"][0]["error"] == "invalid_adjustment"
    assert hub.check("o2")["total"] == "0.00"
    # on B2 it comes off
    assert hub.send(16, step("off-2", "remove_discount", 15, "Ben", "o2", discount_id="D2"))["refused"] == []
    assert hub.check("o2")["total"] != "0.00"


def test_a_discount_on_the_whole_check_is_that_checks_own(hub: Hub):
    two_tables(hub)
    hub.send(11, take())
    said = {"reason": "loyalty", "kind": "percent", "value": "10", "applied_by": "Amy"}
    assert hub.send(13, step("ten", "discount", 12, discount_id="D1", **said))["refused"] == []
    assert hub.send(15, step("off", "remove_discount", 14, discount_id="D1"))["refused"] == []


def test_it_is_told_where_the_dish_is_now(hub: Hub):
    """From A4 to B2, and from B2 to a bar tab."""
    two_tables(hub)
    tab = step("open-3", "create", 4, "Ben", "o3", customer_name="Linda", order_type="dine_in", tab=True)
    assert hub.send(5, tab)["refused"] == []
    hub.send(11, take())
    hub.send(13, take(12, "take-2", "o3", "N1", came=TO))
    (refused,) = hub.send(15, step("off", "void_line", 14, line_id="L1"))["refused"]
    assert refused["problems"][0]["message"] == "That dish went to Linda's tab. Change it there."


# --- the check it leaves is closed ------------------------------------------------------------------------


def amy_is_paid(hub: Hub, at: int) -> list[dict]:
    pay = step("pay", "pay", at, payment_id="P1", method="cash", amount=hub.check("o1")["due"])
    return [pay, step("close", "close", at + 1, nothing_due=True)]


def test_a_dish_that_was_paid_for_stays_where_it_was_paid(hub: Hub, monkeypatch):
    """Ben's move has found A4 open when Amy's payment and her close come, and are stored. The roll was paid
    for on A4: it is not charged again on B2."""
    two_tables(hub)
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    paid = amy_is_paid(hub, 8)
    calls: list[threading.Thread] = []

    def priced(*args):
        if not calls:
            calls.append(threading.Thread(target=lambda: hub.send(10, *paid)))
            calls[0].start()
            calls[0].join(60)
        return price_lines(*args)

    monkeypatch.setattr("pos.api.ops.price_lines", priced)
    answer = hub.send(11, take(), the_comp_along(11))
    assert why(answer) == [("take", "not_open"), ("along", "dish_refused")] and answer["accepted"] == []
    assert on(hub, "o1") == [("California roll", False)] and hub.order("o1")["status"] == "closed"
    assert on(hub, "o2") == [] and hub.order("o2")["lines"] == {}
    assert why(hub.send(12, let_go())) == [("let-go", "not_arrived")]


def test_nor_is_it_changed_there_into_one_that_is_charged(hub: Hub, monkeypatch):
    """The same moment, and Ben's call goes on: without wasabi, at B2. There is no roll there to change, and the
    one that would have taken its place takes none of the rolls that are left."""
    two_tables(hub)
    hub.c.post("/menu/86", json={"target_id": ROLL["variant_id"], "status": "available", "remaining": 5, "by": "Amy"})
    paid = amy_is_paid(hub, 8)
    calls: list[threading.Thread] = []

    def priced(*args):
        if not calls:
            calls.append(threading.Thread(target=lambda: hub.send(10, *paid)))
            calls[0].start()
            calls[0].join(60)
        return price_lines(*args)

    monkeypatch.setattr("pos.api.ops.price_lines", priced)
    changed = [step("off", "void_line", 11, "Ben", "o2", line_id="M1")]
    changed += [dish("again", "M2", 12, "Ben", request=ROLL, replaces="M1", qty=2) | {"order_id": "o2"}]
    # and once more, before any of that is sent
    changed += [step("off-1", "void_line", 12, "Ben", "o2", line_id="M2")]
    changed += [dish("once-more", "M3", 12, "Ben", request=ROLL, replaces="M2", qty=3) | {"order_id": "o2"}]
    answer = hub.send(12, take(), *changed)
    assert why(answer)[0] == ("take", "not_open")
    assert dict(why(answer)[1:]) == dict.fromkeys(("off", "again", "off-1", "once-more"), "dish_refused")
    assert on(hub, "o1") == [("California roll", False)] and hub.order("o2")["lines"] == {}
    assert hub.c.app.state.menu.counts()[ROLL["variant_id"]].remaining == 5
    # and in the next call she is told where the roll is
    answer = hub.send(14, step("off-2", "void_line", 13, "Ben", "o2", line_id="M2"))
    assert answer["refused"][0]["problems"][0]["message"] == "That dish is still on table A4. Change it there."


@pytest.mark.parametrize("first", ["the move", "the close"])
def test_a_move_and_a_close_in_the_same_instant_leave_it_on_one_check(hub: Hub, monkeypatch, first: str):
    two_tables(hub)
    moves, closes = [take()], amy_is_paid(hub, 9)
    batches = (moves, closes) if first == "the move" else (closes, moves)
    in_the_same_instant(hub, monkeypatch, *batches, at=11)
    assert sorted([*on(hub, "o1"), *on(hub, "o2")]) == [("California roll", False)]


# --- two checks put together ------------------------------------------------------------------------------


def emptied(order_id: str, onto: str, by: str, at: int, *, app_knows: bool) -> list[dict]:
    """How a merge ends on the check that is emptied. An app from before 2026-12-27 says no `nothing_due`."""
    word = {"nothing_due": True} if app_knows else {}
    return [
        step(f"into-{onto}", "set_field", at, by, order_id, merged_into=onto),
        step(f"shut-{order_id}", "close", at + 1, by, order_id, **word),
    ]


@pytest.mark.parametrize("app_knows", [True, False], ids=["this app", "an app from before"])
def test_two_tables_each_merged_into_the_other_are_not_both_closed(hub: Hub, app_knows: bool):
    """Amy puts A4 onto B2 while Ben puts B2 onto A4. Each check took the other's dish, and each used to be
    closed as emptied: both tables free, and nobody charged."""
    two_tables(hub)
    assert hub.send(5, dish("beer", "K1", 4, "Ben") | {"order_id": "o2"})["refused"] == []
    hub.send(11, take())
    hub.send(11, take(10, "take-back", "o1", "J1", came={"order_id": "o2", "line_id": "K1"}))
    one = hub.send(13, *emptied("o1", "o2", "Amy", 12, app_knows=app_knows))
    two = hub.send(13, *emptied("o2", "o1", "Ben", 12, app_knows=app_knows))
    assert why(one) == [("into-o2", "dishes_left"), ("shut-o1", "dishes_left")]
    assert why(two) == [("into-o1", "dishes_left"), ("shut-o2", "dishes_left")]
    assert "Tsingtao" in one["refused"][0]["problems"][0]["message"]
    assert hub.open_checks() == {"o1", "o2"} == hub.on_the_floor()
    assert "merged_into" not in hub.order("o1")["fields"] and "merged_into" not in hub.order("o2")["fields"]


def test_a_dish_rung_in_while_its_table_is_emptied_keeps_the_table(hub: Hub):
    two_tables(hub)
    hub.send(11, take())
    assert hub.send(12, dish("beer", "K1", 11))["refused"] == []  # Amy, who has not seen the merge
    answer = hub.send(13, *emptied("o1", "o2", "Ben", 12, app_knows=True))
    assert why(answer) == [("into-o2", "dishes_left"), ("shut-o1", "dishes_left")]
    assert hub.open_checks() == {"o1", "o2"}
    # the same again takes the beer over as well, and then the table is empty
    hub.send(15, take(14, "take-beer", "o2", "M2", came={"order_id": "o1", "line_id": "K1"}))
    assert (
        hub.send(17, *[{**op, "op_id": op["op_id"] + "-2"} for op in emptied("o1", "o2", "Ben", 16, app_knows=True)])[
            "refused"
        ]
        == []
    )
    assert hub.open_checks() == {"o2"} and len(on(hub, "o2")) == 2


# --- a log from before ------------------------------------------------------------------------------------


def half_moved(hub: Hub) -> None:
    """The roll as the log held it between the two calls of a move, until 2026-12-28: on both checks."""
    said = {"line_id": "M1", "item": "California roll", "qty": 1, "request": ROLL, "from": {**FROM, "table": "A4"}}
    hub.store.append([make_op("add_line", "o2", at=10, node="ben", **said)])
    assert on(hub, "o1") == [("California roll", False)] and "M1" in hub.order("o2")["lines"]


def test_a_move_the_hub_was_updated_in_the_middle_of_ends_as_it_always_did(hub: Hub):
    two_tables(hub)
    half_moved(hub)
    assert why(hub.send(12, take(11, "third", "o3"))) == [("third", "taken")]  # it is B2's already
    assert hub.send(13, let_go())["accepted"] == ["let-go"]
    assert on(hub, "o1") == []


# --- it does not leave unless it arrives ------------------------------------------------------------------


def test_a_dish_that_does_not_arrive_does_not_leave(hub: Hub):
    """The new check has a dish under that name already, or had it taken off before it came: nothing arrives,
    so nothing leaves."""
    two_tables(hub)
    assert hub.send(5, dish("beer", "M1", 4, "Ben") | {"order_id": "o2"})["refused"] == []
    assert why(hub.send(11, take())) == [("take", "not_arrived")]
    ahead = step("ahead", "void_line", 11, "Ben", "o2", line_id="M9")
    assert why(hub.send(14, ahead, take(12, "late", line_id="M9"))) == [("late", "not_arrived")]
    assert on(hub, "o1") == [("California roll", False)] and on(hub, "o2") == [("Tsingtao", False)]


def test_one_brought_over_and_taken_off_again_has_left(hub: Hub):
    """All in one batch, from a handheld that was out of reach: it is a dish taken off B2."""
    two_tables(hub)
    assert hub.send(15, take(), step("off", "void_line", 12, "Ben", "o2", line_id="M1"))["refused"] == []
    assert on(hub, "o1") == [] and on(hub, "o2") == []
    assert [s["what"] for s in hub.history("o2")][-2:] == ["moved_in", "taken_off"]


# --- what is on the dish goes with it ---------------------------------------------------------------------


def comps(hub: Hub, order_id: str = "o2") -> list[tuple[str, str]]:
    """The comps and discounts a check counts: the reason, and the dish each is on."""
    return [(d["reason"], d["line_id"]) for d in hub.check(order_id)["discounts"]]


def test_a_comp_the_screen_had_not_seen_goes_along(hub: Hub):
    """Mike comped the roll on another screen a moment ago. Ben's still shows it at its price, and his move says
    nothing of a comp. B2's guest would have paid for it."""
    two_tables(hub)
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    answer = hub.send(11, take())
    assert answer["accepted"] == ["take"] and answer["refused"] == []
    assert hub.check("o2")["total"] == "0.00" and comps(hub) == [("comp", "M1")] and comps(hub, "o1") == []
    along = hub.history("o2")[-1]
    assert (along["what"], along["carried"], along["by"]) == ("discount", True, "Ben")
    given = hub.order("o2")["discounts"].popitem()[1]
    assert given["approved_by"]["name"] == "Mike" and given["from"] == {"order_id": "o1", "discount_id": "D1"}


def test_one_the_screen_does_say_goes_along_once(hub: Hub):
    """In the same call as the dish, as the app sends it, or in one of its own, where a long move was cut in two:
    the hub has brought it over by then, and there is nothing left to do or to refuse."""
    two_tables(hub)
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    assert hub.send(11, take(), the_comp_along(11))["accepted"] == ["take", "along"]
    assert list(hub.order("o2")["discounts"]) == ["D2"] and comps(hub) == [("comp", "M1")]


def test_nor_twice_in_a_call_of_its_own(hub: Hub):
    two_tables(hub)
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    hub.send(11, take())
    answer = hub.send(12, the_comp_along(11))
    assert answer["refused"] == [] and answer["accepted"] == []
    assert comps(hub) == [("comp", "M1")]
    # taken off B2 meanwhile, it is not put back by the call that comes late
    (own,) = hub.order("o2")["discounts"]
    assert hub.send(14, step("off", "remove_discount", 13, "Ben", "o2", discount_id=own))["refused"] == []
    late = the_comp_along(14) | {"op_id": "along-2"}
    assert hub.send(15, late)["refused"] == [] and comps(hub) == []


def test_one_that_was_taken_off_does_not(hub: Hub):
    two_tables(hub)
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    assert hub.send(8, step("off", "remove_discount", 7, discount_id="D1"))["refused"] == []
    hub.send(11, take())
    assert comps(hub) == [] and hub.check("o2")["total"] == "9.09"


@pytest.mark.parametrize("on_what", [{}, {"line_id": "K1"}], ids=["the whole check", "another dish"])
def test_nor_one_that_is_not_on_the_dish(hub: Hub, on_what: dict):
    two_tables(hub, dish("beer", "K1", 3))
    ten = {"reason": "loyalty", "kind": "percent", "value": "10", "applied_by": "Amy"}
    assert hub.send(6, step("ten", "discount", 5, discount_id="D8", **ten, **on_what))["refused"] == []
    hub.send(11, take())
    assert hub.order("o2")["discounts"] == {} and hub.check("o2")["total"] == "9.09"


def test_a_dish_that_does_not_come_brings_no_comp(hub: Hub):
    """And the hub says nothing to the screen of a step of its own."""
    two_tables(hub)
    assert hub.send(5, dish("beer", "M1", 4, "Ben") | {"order_id": "o2"})["refused"] == []
    assert hub.send(6, a_comp(hub, 5))["refused"] == []
    assert why(hub.send(11, take())) == [("take", "not_arrived")]
    assert comps(hub) == [] and comps(hub, "o1") == [("comp", "L1")]


@pytest.mark.parametrize("first", ["the move", "the word"])
@pytest.mark.parametrize("word", ["a note", "a comp"])
def test_a_word_of_it_in_the_same_instant_goes_along_or_is_answered(hub: Hub, monkeypatch, word: str, first: str):
    """Amy tells the kitchen something of the roll on A4, or comps it, in the instant Ben moves it. It is on the
    roll at B2, or her screen says where the roll went: never nothing."""
    two_tables(hub)
    note = step("word", "set_line", 10, line_id="L1", note="no wasabi")
    words, moves = [note if word == "a note" else a_comp(hub, 10) | {"op_id": "word"}], [take()]
    batches = (moves, words) if first == "the move" else (words, moves)
    answers = in_the_same_instant(hub, monkeypatch, *batches, at=11)
    said = why(answers["second" if first == "the move" else "first"])
    got = hub.order("o2")["lines"]["M1"]["note"] == "no wasabi" if word == "a note" else comps(hub) == [("comp", "M1")]
    assert said == ([("word", "moved_away")] if first == "the move" else []) and got == (first == "the word")
