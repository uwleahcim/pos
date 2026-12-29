"""A dish that two screens have in hand is on one check, once (docs/voids.md, "Both or neither").

Ben changes a dish, puts it on another table or takes it off, while Amy's handheld is out of reach or her box on
that very dish is open. The first word that reaches the hub stands, and hers is refused with why. But hers comes
in a row: she changes the dish and then changes it again, puts it on the house, moves it and changes it at the
table she moved it to. The hub refused the first of those steps and took the next one, which named a dish it had
never heard of: two chickens to pay for and two to cook, or one at each of two tables, and a comp that was on
nothing. And a dish that a manager had taken off was back on the check when she tapped Update (all found on
2026-12-29).

So every word about a dish that did not come is a word about the dish it was to be (`pos.orders.changes`), and is
answered with where that one is by now (`pos.orders.moves.left_ops`).
"""

from __future__ import annotations

import itertools

import pytest
from fastapi.testclient import TestClient

from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore

from ..conftest import T0, make_op, managers_pin, office
from .test_a_dish_changed_twice import MEANWHILE, MILDER, by
from .test_fewer_of_a_dish_that_is_gone import CHICKEN, ROLL, approved, client, dish, off, step, table, tickets

TAKEN_OFF = "That dish was taken off at another screen meanwhile. Ring it in again if the guest wants it."
STILL_THERE = "That dish is still on table 12. Change it there."
WENT = "That dish went to table A4. Change it there."
BROUGHT = "That dish was brought here at another screen meanwhile. See how it stands now, and change it again."
OVERTAKEN = "That dish was changed again or taken off after this. The check shows how it stands now."


def tell(c: TestClient, *ops: dict) -> dict:
    """One call: the steps of one check."""
    answer = c.post(f"/orders/{ops[0]['order_id']}/ops", json=list(ops))
    assert answer.status_code == 202, answer.text
    return answer.json()


def says(screen: str, *ops: dict, on: str = "o1") -> list[dict]:
    """The steps as a screen says them of a check."""
    return [{**by(screen, op), "order_id": on} for op in ops]


def tables(*, sent: bool = True) -> TestClient:
    """Two chickens on table 12 (`o1`, L1), and tables A4 (`o2`) and B7 (`o3`) with nothing on them."""
    c = client()
    table(c, sent=sent)
    for order_id, named in (("o2", "A4"), ("o3", "B7")):
        opened = step(f"open-{order_id}", "create", 3, table=named, guests=2, order_type="dine_in")
        assert tell(c, *says("desk", opened, on=order_id))["refused"] == []
    return c


def change(was: str, new: str, at: int, *, sent: bool = True, qty: int = 2, request: dict = MILDER, **said) -> list:
    """A dish changed, as every screen says it: the old one off, the new one in its place, and sent again."""
    why = {"reason": "changed"} if sent else {}
    steps = [off(was, at, **why), dish(new, at + 1, qty=qty, request=request, replaces=was, **said)]
    return [*steps, *([step(f"again-{new}", "fire", at + 2, course="*")] if sent else [])]


def brought(new: str, at: int, came: tuple[str, str] = ("o1", "L1")) -> dict:
    """The half of a move that the table says which takes the dish. (The other half the hub writes itself.)"""
    return step(f"take-{new}", "add_line", at, line_id=new, item="?", **{"from": dict(zip(FROM, came, strict=True))})


FROM = ("order_id", "line_id")


def loyal(line_id: str, at: int, ident: str = "D1") -> dict:
    """A reward that asks for no PIN, and so can be given with no hub in reach."""
    said = {"discount_id": ident, "line_id": line_id, "reason": "loyalty", "kind": "percent", "value": "20"}
    return {**step(f"reward-{ident}", "discount", at), "data": said}


def whole(c: TestClient) -> dict[str, dict[str, int]]:
    """How many of which dish the tables are asked money for."""
    checks = {name: c.get(f"/orders/{order_id}/check").json() for order_id, name in NAMES.items()}
    return {name: held for name, check in checks.items() if (held := {x["line_id"]: x["qty"] for x in check["lines"]})}


NAMES = {"o1": "12", "o2": "A4", "o3": "B7"}


def told(answer: dict) -> dict[str, str]:
    """What was refused, each step with the words the screen gets."""
    return {r["op_id"].partition("-")[2]: r["problems"][0]["message"] for r in answer["refused"]}


# --- changed by both ------------------------------------------------------------------------------------


@pytest.mark.parametrize("again", [False, True], ids=["in one call", "after a lost answer"])
@pytest.mark.parametrize("sent", [True, False], ids=["with the kitchen", "not sent yet"])
def test_a_second_change_goes_the_way_of_the_first(sent, again):
    """Ben made it mild. Amy, who has not seen that, made it mild too, and then wrote "no peanuts" on it."""
    c = tables(sent=sent)
    assert tell(c, *says("ben", *change("L1", "B1", 10, sent=sent)))["refused"] == []
    printed = len(tickets(c))
    first = says("amy", *change("L1", "A1", 20, sent=sent))
    if again:  # the hub's no was lost on its way, and the screen says it all once more
        assert set(told(tell(c, *first)).values()) == {MEANWHILE}
    answer = tell(c, *first, *says("amy", *change("A1", "A2", 30, sent=sent, note="no peanuts")))
    assert told(answer) == dict.fromkeys(("off-L1", "rung-A1", "off-A1", "rung-A2"), MEANWHILE)
    # and so does a third, in a call of its own
    answer = tell(c, *says("amy", *change("A2", "A3", 40, sent=sent, note="no onions")))
    assert told(answer) == dict.fromkeys(("off-A2", "rung-A3"), MEANWHILE)
    assert (whole(c), len(tickets(c))) == ({"12": {"B1": 2}}, printed)


def test_what_else_she_says_of_her_change_goes_with_it_and_a_reward_finds_the_dish():
    c = tables(sent=False)
    assert tell(c, *says("ben", *change("L1", "B1", 10, sent=False)))["refused"] == []
    steps = [step("seat", "set_line", 23, line_id="A1", seat=2), step("three", "set_line", 24, line_id="A1", qty=3)]
    answer = tell(c, *says("amy", *change("L1", "A1", 20, sent=False), *steps, loyal("A1", 25), off("A1", 26)))
    assert told(answer) == dict.fromkeys(("off-L1", "rung-A1", "seat", "three", "off-A1"), MEANWHILE)
    assert whole(c) == {"12": {"B1": 2}}
    (reward,) = c.get("/orders/o1/check").json()["discounts"]
    assert reward["amount"] == "10.38"  # a fifth of the two chickens Ben made mild


# --- moved by one of them -------------------------------------------------------------------------------


def test_a_dish_that_went_to_another_table_is_not_changed_here_however_often_she_does():
    c = tables()
    assert tell(c, *says("ben", brought("B1", 10), on="o2"))["refused"] == []
    printed = len(tickets(c))
    steps = [*change("L1", "A1", 20), *change("A1", "A2", 30, note="no peanuts"), loyal("A2", 33)]
    answer = tell(c, *says("amy", *steps))
    assert told(answer) == dict.fromkeys(("off-L1", "rung-A1", "off-A1", "rung-A2", "reward-D1"), WENT)
    assert {r["error"] for r in answer["refused"]} == {"invalid_line", "invalid_adjustment"}
    assert (whole(c), len(tickets(c))) == ({"A4": {"B1": 2}}, printed)


@pytest.mark.parametrize("calls", [1, 2], ids=["in one call", "each in its own"])
def test_a_dish_that_did_not_come_is_not_changed_where_it_was_to_come(calls):
    """Ben made it mild at table 12. Amy, who has not seen that, put it on table A4, and changed it there."""
    c = tables()
    assert tell(c, *says("ben", *change("L1", "B1", 10)))["refused"] == []
    printed = len(tickets(c))
    came = says("amy", brought("A1", 20), on="o2")
    more = says("amy", *change("A1", "A2", 30, note="no peanuts"), loyal("A2", 33), on="o2")
    answers = [tell(c, *came, *more)] if calls == 1 else [tell(c, *came), tell(c, *more)]
    said = {op: words for answer in answers for op, words in told(answer).items()}
    assert said.pop("take-A1") == "That dish is no longer on the check it was to come from."
    assert said == dict.fromkeys(("off-A1", "rung-A2", "reward-D1"), STILL_THERE)
    # nor in the call after that, by the name it would have had by then
    answer = tell(c, *says("amy", *change("A2", "A3", 40), on="o2"))
    assert told(answer) == dict.fromkeys(("off-A2", "rung-A3"), STILL_THERE)
    assert (whole(c), len(tickets(c))) == ({"12": {"B1": 2}}, printed)


def test_one_that_both_put_on_the_same_table_is_there_once_and_a_reward_finds_it():
    c = tables()
    assert tell(c, *says("ben", brought("B1", 10), on="o2"))["refused"] == []
    assert len(told(tell(c, *says("amy", brought("A1", 20), on="o2")))) == 1
    answer = tell(c, *says("amy", *change("A1", "A2", 30), loyal("A1", 33), on="o2"))
    assert told(answer) == dict.fromkeys(("off-A1", "rung-A2"), BROUGHT)
    assert whole(c) == {"A4": {"B1": 2}}
    (reward,) = c.get("/orders/o2/check").json()["discounts"]
    assert reward["amount"] == "10.38"


def test_she_is_told_where_it_is_by_now_through_every_change_and_every_table():
    """Ben put it on A4, made it mild there and put it on B7."""
    c = tables()
    for order_id, steps in (
        ("o2", [brought("B1", 10)]),
        ("o2", change("B1", "B2", 12)),
        ("o3", [brought("B3", 16, ("o2", "B2"))]),
    ):
        assert tell(c, *says("ben", *steps, on=order_id))["refused"] == []
    words = "That dish went to table B7. Change it there."
    assert set(told(tell(c, *says("amy", *change("L1", "A1", 20)))).values()) == {words}
    # she had put it on A4 herself, as far as her screen knows
    tell(c, *says("amy", brought("A2", 30), on="o2"))
    assert set(told(tell(c, *says("amy", *change("A2", "A3", 31), on="o2"))).values()) == {words}
    assert whole(c) == {"B7": {"B3": 2}}


def test_a_dish_that_stays_since_nobody_sent_it_yet_is_still_there():
    """A change of a sent dish that nobody has sent again does not leave its table (`not_sent`), and what the
    screen says of it at the other one is answered with where it is."""
    c = tables()
    assert tell(c, *says("amy", *change("L1", "A1", 10)[:2]))["refused"] == []
    answer = tell(c, *says("amy", brought("A2", 20, ("o1", "A1")), on="o2"))
    assert [r["problems"][0]["code"] for r in answer["refused"]] == ["not_sent"]
    answer = tell(c, *says("amy", step("seat", "set_line", 22, line_id="A2", seat=1), off("A2", 23), on="o2"))
    assert told(answer) == dict.fromkeys(("seat", "off-A2"), STILL_THERE)
    assert whole(c) == {"12": {"A1": 2}}


# --- taken off by one of them ---------------------------------------------------------------------------


@pytest.mark.parametrize("late", [5, 50], ids=["said before his", "said after it"])
def test_a_dish_that_was_taken_off_does_not_come_back_by_a_change(late):
    """Both went back, and Ben took them off with Mike's PIN. Amy, who has not seen that, takes one of the two
    off: she is told, nothing is cooked, and the void in the report is Ben's, with its reason."""
    c = tables()
    assert tell(c, *says("ben", off("L1", 10, reason="kitchen-error", **managers_pin(c))))["refused"] == []
    printed = len(tickets(c))
    fewer = change("L1", "A1", late, qty=1, request=CHICKEN)
    fewer[0]["data"] |= approved(c)
    assert told(tell(c, *says("amy", *fewer))) == {"rung-A1": TAKEN_OFF}
    assert (whole(c), len(tickets(c))) == ({}, printed)
    (void,) = c.get("/reports/adjustments", headers=office(c)).json()["voids"]
    assert (void["qty"], void["reason"], void["approved_by"]["name"]) == (2, "kitchen-error", "Mike")


def test_nor_one_that_was_changed_first_and_then_taken_off():
    """Amy made it mild, and Ben took that off. Cat, who has seen neither, and Amy each change it once more."""
    c = tables()
    assert tell(c, *says("amy", *change("L1", "A1", 10)))["refused"] == []
    assert tell(c, *says("ben", off("A1", 20, **approved(c))))["refused"] == []
    assert told(tell(c, *says("cat", *change("L1", "C1", 30, note="no onions")))) == {"rung-C1": TAKEN_OFF}
    answer = tell(c, *says("amy", *change("A1", "A2", 40), *change("A2", "A3", 50, note="no peanuts")))
    assert told(answer) == {"rung-A2": TAKEN_OFF, "rung-A3": TAKEN_OFF}
    assert whole(c) == {}


@pytest.mark.parametrize(
    "said",
    [("set_line", {"qty": 5}), ("set_line", {"seat": 2}), ("set_line", {"on_hold": True}), ("discount", {})],
    ids=str,
)
def test_what_else_is_said_of_a_dish_that_was_taken_off_is_answered(said):
    c = tables(sent=False)
    assert tell(c, *says("ben", off("L1", 10)))["refused"] == []
    kind, data = said
    late = loyal("L1", 20) if kind == "discount" else step("late", kind, 20, line_id="L1", **data)
    answer = tell(c, *says("amy", late))
    assert list(told(answer).values()) == [TAKEN_OFF]
    assert answer["refused"][0]["error"] == ("invalid_adjustment" if kind == "discount" else "invalid_line")


def test_the_halves_of_one_change_that_come_in_two_calls_are_one_change_all_the_same():
    """The screen that took it off knows that it did: what it puts in the place comes."""
    c = tables()
    first, second, _ = says("ben", *change("L1", "B1", 10, request=CHICKEN))
    first["data"] |= approved(c)
    assert tell(c, first)["refused"] == [] and whole(c) == {}
    assert tell(c, second)["refused"] == [] and whole(c) == {"12": {"B1": 2}}
    # and not what another puts there
    assert told(tell(c, *says("amy", *change("L1", "A1", 20)))) == dict.fromkeys(("off-L1", "rung-A1"), MEANWHILE)


def test_what_she_puts_in_the_place_of_one_she_took_off_goes_by_the_last_of_her_changes():
    """The half that takes it off came in a call before. In the next one it is milder than there is (sold out), and
    then as it was, with a note: that one comes, and the dish it was to stay for is off long since."""
    c = tables()
    first, *rest = says("amy", *change("L1", "A1", 10), *change("A1", "A2", 20, request=CHICKEN, note="no peanuts"))
    first["data"] |= approved(c)
    assert tell(c, first)["refused"] == [] and whole(c) == {}
    c.app.state.menu.set_availability("spice:mild", "sold_out")
    assert set(told(tell(c, *rest))) == {"rung-A1", "off-A1"} and whole(c) == {"12": {"A2": 2}}


@pytest.mark.parametrize(
    ("bens", "stands_at"),
    [(change("L1", "B1", 10, sent=False), "51.90"), ([off("L1", 10)], "0.00")],
    ids=["changed it", "took it off"],
)
def test_a_comp_is_taken_off_the_dish_as_it_is_now(bens, stands_at):
    c = tables(sent=False)
    assert tell(c, *says("desk", loyal("L1", 5)))["refused"] == []
    assert tell(c, *says("ben", *bens))["refused"] == []
    assert tell(c, *says("amy", step("no-reward", "remove_discount", 20, discount_id="D1")))["refused"] == []
    check = c.get("/orders/o1/check").json()
    assert (check["discounts"], check["subtotal"]) == ([], stands_at)


def test_a_dish_that_is_where_this_hub_cannot_see_it_is_not_changed_here_either():
    """One went to a check it does not know, and one was to come from such a check."""
    c = tables()
    away = {"line_id": "L1", "to": {"order_id": "o9", "line_id": "Z1"}}
    c.app.state.store.append([make_op("move_line", at=10, order_id="o1", **away)])
    answer = tell(c, *says("amy", *change("L1", "A1", 20)))
    assert told(answer) == dict.fromkeys(("off-L1", "rung-A1"), "That dish went to another check. Change it there.")
    assert set(told(tell(c, *says("amy", brought("A5", 30, ("o8", "Z2")), on="o2")))) == {"take-A5"}
    answer = tell(c, *says("amy", *change("A5", "A6", 31), on="o2"))
    assert told(answer) == dict.fromkeys(("off-A5", "rung-A6"), "That dish is still on another check. Change it there.")
    assert whole(c) == {}


def test_two_who_take_the_same_dish_off_both_have_their_way_and_the_first_word_stands():
    """Nobody is told anything, also not of the seat she gave it before: it is off, as both wanted. The report has the
    void that reached the hub first, whatever the clock of the other screen says."""
    c = tables()
    assert tell(c, *says("ben", off("L1", 10, reason="kitchen-error", **managers_pin(c))))["refused"] == []
    seat, drag = (step(name, "set_line", at, line_id="L1", **{name: 2}) for name, at in (("seat", 4), ("rank", 20)))
    answer = tell(c, *says("amy", seat, off("L1", 5, **approved(c)), drag))
    assert answer["refused"] == [] and whole(c) == {}
    (void,) = c.get("/reports/adjustments", headers=office(c)).json()["voids"]
    assert void["reason"] == "kitchen-error"


def test_a_dish_that_nobody_has_on_the_check_any_more_is_not_changed_at_the_table_it_was_to_go_to():
    """Ben took it off at table 12, Amy put it on A4. There she changes it, and then takes it off: that is so."""
    c = tables()
    assert tell(c, *says("ben", off("L1", 10, **approved(c))))["refused"] == []
    tell(c, *says("amy", brought("A1", 20), on="o2"))
    answer = tell(c, *says("amy", *change("A1", "A2", 30), off("A2", 33), on="o2"))
    assert told(answer) == {"rung-A2": TAKEN_OFF}
    assert whole(c) == {} and list(c.get("/orders/o2").json()["lines"]) == []


# --- a screen that is alone -----------------------------------------------------------------------------


def test_a_lost_answer_is_not_another_screens_word():
    """Amy made it milder than there was (sold out), and then wrote a note on it: her note stands. The hub's
    answer was lost, and her screen says both again. Nobody else touched the dish, and nothing is to be done."""
    c = tables()
    c.app.state.menu.set_availability("spice:mild", "sold_out")
    steps = says("amy", *change("L1", "A1", 10), *change("A1", "A2", 20, request=CHICKEN, note="no peanuts"))
    assert told(tell(c, *steps))["rung-A1"].endswith(" is sold out")
    assert whole(c) == {"12": {"A2": 2}}
    for sold in ("sold_out", "available"):
        c.app.state.menu.set_availability("spice:mild", sold)
        assert told(tell(c, *steps)) == dict.fromkeys(("rung-A1", "off-A1"), OVERTAKEN)
        assert whole(c) == {"12": {"A2": 2}}


def test_nor_where_she_took_it_off_again():
    c = tables()
    c.app.state.menu.set_availability("spice:mild", "sold_out")
    steps = says("amy", *change("L1", "A1", 10), off("A1", 20, **approved(c)))
    assert "rung-A1" in told(tell(c, *steps)) and whole(c) == {}
    c.app.state.menu.set_availability("spice:mild", "available")
    assert told(tell(c, *steps)) == {"rung-A1": OVERTAKEN}
    assert whole(c) == {}


@pytest.mark.parametrize("more", [False, True], ids=["changed", "changed, and taken off again"])
def test_nor_is_a_call_that_is_judged_while_the_hub_still_has_the_first(more):
    """The app gave up waiting and sent it again: the second is told nothing of what the first did."""
    c = tables()
    steps = says("amy", *change("L1", "A1", 10), *([off("A1", 20, **approved(c))] if more else []))
    store = c.app.state.store

    class Early(OpStore):
        """The log as the second call finds it when it asks what is known: nothing of the first yet."""

        def __contains__(self, op_id: object) -> bool:
            return False

    assert tell(c, *steps)["refused"] == []
    store.__class__ = Early
    again = tell(c, *steps)
    store.__class__ = OpStore
    assert (again["refused"], again["accepted"]) == ([], [])
    assert whole(c) == ({} if more else {"12": {"A1": 2}})


# --- every way at once ----------------------------------------------------------------------------------

BENS = {
    "changes it": [("o1", change("L1", "B1", 10))],
    "changes it twice": [("o1", change("L1", "B1", 10)), ("o1", change("B1", "B2", 13, note="hot"))],
    "takes it off": [("o1", [off("L1", 10, reason="kitchen-error")])],
    "changes it and takes it off": [("o1", change("L1", "B1", 10)), ("o1", [off("B1", 13, reason="kitchen-error")])],
    "puts it on A4": [("o2", [brought("B1", 10)])],
    "changes it and puts it on A4": [("o1", change("L1", "B1", 10)), ("o2", [brought("B2", 13, ("o1", "B1"))])],
    "puts it on A4 and changes it there": [("o2", [brought("B1", 10)]), ("o2", change("B1", "B2", 13))],
    "puts it on B7": [("o3", [brought("B1", 10)])],
}
"""What Ben does with the two chickens of table 12, in calls that reach the hub first."""


def her_steps(taps: tuple[str, ...]) -> list[tuple[str, dict]]:
    """What Amy's screen makes of a row of taps, on the dish as it shows it: the steps, each with its check."""
    where, now, at, out = "o1", "L1", 20, []
    for n, tap in enumerate(taps):
        at += 5
        if tap == "change":
            out += [(where, op) for op in change(now, f"A{n}", at)]
            now = f"A{n}"
        elif tap == "move":
            to = "o2" if where == "o1" else "o1"
            went = {"order_id": to, "line_id": f"A{n}"}
            out.append((to, brought(f"A{n}", at, (where, now))))
            out.append((where, step(f"left-{n}", "move_line", at + 1, line_id=now, to=went)))
            where, now = to, f"A{n}"
        elif tap == "seat":
            out.append((where, step(f"seat-{n}", "set_line", at, line_id=now, seat=1)))
        elif tap == "reward":
            out.append((where, loyal(now, at, f"D{n}")))
    return out


def tap_of(op: dict) -> int:
    """Which of a row of taps a step belongs to: they are five milliseconds apart (`her_steps`)."""
    return HLC.parse(op["hlc"]).wall_ms // 5


def on_the(n: int, op: dict) -> dict:
    """A step as it is said on the `n`-th set of the three tables."""
    data = {
        key: {**value, "order_id": f"{value['order_id']}.{n}"} if key in ("from", "to") else value
        for key, value in op["data"].items()
    }
    return {**op, "op_id": f"{op['op_id']}.{n}", "order_id": f"{op['order_id']}.{n}", "data": data}


def stands(store: OpStore, n: int) -> dict[str, dict[str, int]]:
    """How many of which dish is on each of those three."""
    checks = {name: store.view(f"{order_id}.{n}") for order_id, name in NAMES.items()}
    return {name: {x.line_id: x.qty for x in check.lines.values() if x.active} for name, check in checks.items()}


@pytest.mark.parametrize("ben", BENS.values(), ids=BENS.keys())
def test_whatever_the_two_of_them_do_it_is_never_there_twice(ben):
    """Amy's taps come after Ben's, in the calls her outbox makes of them (the steps of one check up to the next
    of another), or tap by tap. The two chickens are on one check afterwards, or on none where he took them off,
    and no step of hers did nothing without a word."""
    c = client()
    store = c.app.state.store
    c.put("/settings/voids", json={**c.get("/settings/voids").json(), "approval": "none"}, headers=office(c))
    rows = [(*taps, "seat", "reward") for taps in itertools.product(("change", "move"), repeat=3)]
    for n, (taps, by_tap) in enumerate(itertools.product(rows, (False, True))):
        opened = {"guests": 2, "order_type": "dine_in"}
        for order_id, *dishes in (("o1", dish("L1", 1, qty=2), step("sent", "fire", 2, course="*")), ("o2",), ("o3",)):
            create = step(f"open-{order_id}", "create", 0, table=f"{NAMES[order_id]}.{n}", **opened)
            tell(c, *(on_the(n, op) for op in says("desk", create, *dishes, on=order_id)))
        for order_id, steps in ben:
            assert tell(c, *(on_the(n, op) for op in says("ben", *steps, on=order_id)))["refused"] == []

        stood, printed = stands(store, n), len(tickets(c))
        assert sorted(sum(held.values()) for held in stood.values()) in ([0, 0, 2], [0, 0, 0])
        steps = [(order_id, on_the(n, *says("amy", op, on=order_id))) for order_id, op in her_steps(taps)]
        silent = set()
        for _, run in itertools.groupby(steps, key=lambda each: (each[0], tap_of(each[1]) if by_tap else 0)):
            call = [op for _, op in run]
            refused = {r["op_id"] for r in tell(c, *call)["refused"]}
            silent |= {op["op_id"].split("-")[1] for op in call if op["op_id"] not in refused}
        assert (stands(store, n), len(tickets(c))) == (stood, printed), (taps, by_tap)
        # no step of hers is passed over but a send with nothing to send, a dish taken off that is off, and a reward
        # that found the dish as it is now
        off_it_is = not any(stood.values())
        here = stood[NAMES[steps[-1][0]]]
        assert silent <= {"again"} | ({"off"} if off_it_is else set()) | ({"reward"} if here else set()), (taps, by_tap)


# --- what the hub remembers -----------------------------------------------------------------------------


def test_the_hub_knows_which_dish_each_one_was_to_be():
    from pos.orders.changes import NeverCame, both_or_neither, rung_in

    came = {"from": {"order_id": "o9", "line_id": "K1"}}
    ops = [
        make_op("add_line", line_id="N1", item="Tea", replaces="L1"),
        make_op("add_line", line_id="N2", item="Tea", **came),
        make_op("add_line", line_id="N3", item="Tea", replaces="N2"),
        make_op("add_line", line_id="N4", item="Tea"),
        make_op("add_line", line_id="N5", item="Tea", **{"from": "nowhere"}),
    ]
    here = ops[0].order_id
    rung = rung_in(ops)
    assert rung == {
        (here, "N1"): (here, "L1"),
        (here, "N2"): ("o9", "K1"),
        (here, "N3"): (here, "N2"),
        (here, "N4"): None,
        (here, "N5"): None,
    }
    never_came, store = NeverCame(), OpStore(physical=lambda: T0 + 100)
    never_came.note(rung, [])
    meant = {name: never_came.meant(store, (here, name)) for name in ("N1", "N2", "N3", "N4", "N5", "L1")}
    assert meant == {
        "N1": (here, "L1"),
        "N2": ("o9", "K1"),
        "N3": ("o9", "K1"),  # through every one that never came, to the other check
        "N4": (here, "N4"),
        "N5": (here, "N5"),
        "L1": (here, "L1"),
    }
    # what is said of one that is not on this check goes on naming it: nothing here has another name for it. In the
    # next call, and in the same one
    said = [make_op("set_line", at=9, line_id=name, seat=2) for name in ("N3", "N1")]
    for read in (never_came.read(store, said), both_or_neither(store, rung, said)[0]):
        assert [op.data["line_id"] for op in read] == ["N3", "L1"]


def test_a_dish_rung_in_beside_all_that_is_a_dish_like_any():
    """Nothing here is about a dish that is new, or about the other dishes of the call."""
    c = tables()
    assert tell(c, *says("ben", *change("L1", "B1", 10)))["refused"] == []
    roll = dish("R1", 24, request=ROLL)
    noted = step("note", "set_line", 25, line_id="R1", seat=1)
    answer = tell(c, *says("amy", *change("L1", "A1", 20), roll, noted))
    assert set(told(answer)) == {"off-L1", "rung-A1"}
    assert whole(c) == {"12": {"B1": 2, "R1": 1}}
    assert HLC.parse(noted["hlc"]).wall_ms == T0 + 25 and c.get("/orders/o1").json()["lines"]["R1"]["seat"] == 1
