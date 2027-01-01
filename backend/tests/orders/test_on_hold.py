"""A dish on hold (docs/hold.md): kept back by hand, so a fire leaves it on the check.

Mike, 2026-12-01: "allow option to temporary hold individual lines/items to prevent from firing (even if
they are part of the current course to be fired). The hold is removed once other items are fired." Asked
whether the fire of another course ends a hold too, he tapped "Yes, at any fire".

The rule is the log's (`pos.sync.oplog.apply`), so the first half of these tests replay operations like a
calculator; the second half sends them through the hub the way a screen does, and reads what printed."""

from __future__ import annotations

import itertools
import random
import threading

from pos.floor import check_timer
from pos.orders.on_hold import holding
from pos.sync.oplog import replay

from ..conftest import T0, make_op
from ..printing.fake_printer import decode
from ..printing.one_fire import ticket_for_fire
from .test_day import BEER, EGGROLL, WINGS, Hub, at
from .test_history import steps

MIN = 60_000


def add(at_ms: int, line_id: str, course: str | None = "1", **data):
    return make_op("add_line", at=at_ms, line_id=line_id, item=line_id, course=course, **data)


def hold(at_ms: int, line_id: str, on: object = True, **data):
    return make_op("set_line", at=at_ms, line_id=line_id, on_hold=on, **data)


def fire(at_ms: int, course: str = "*"):
    return make_op("fire", at=at_ms, course=course)


def sent(state) -> list[str]:
    return sorted(line.line_id for line in state.lines.values() if line.fired_at is not None)


def on_hold(state) -> list[str]:
    return sorted(line.line_id for line in state.lines.values() if line.on_hold)


TABLE = [make_op("create", at=0, table="12"), add(1, "soup"), add(2, "wings"), add(3, "duck", "2"), add(4, "rice", "2")]


def test_a_dish_on_hold_stays_when_its_course_is_fired_and_goes_with_the_next_fire():
    held = replay([*TABLE, hold(10, "soup")])
    assert on_hold(held) == ["soup"] and held.snapshot()["lines"]["soup"]["on_hold"] is True
    assert held.snapshot()["lines"]["wings"]["on_hold"] is False

    fired = replay([*TABLE, hold(10, "soup"), fire(20, "1")])
    assert sent(fired) == ["wings"]  # its own course went, and it stayed
    assert on_hold(fired) == []  # other dishes were fired: the hold is over
    assert fired.snapshot()["lines"]["soup"]["fired"] is False

    again = replay([*TABLE, hold(10, "soup"), fire(20, "1"), fire(30, "1")])
    assert sent(again) == ["soup", "wings"]
    assert again.lines["soup"].fired_at.wall_ms == T0 + 30  # by the second fire, not the first


def test_fire_everything_leaves_the_dishes_on_hold_too():
    fired = replay([*TABLE, hold(10, "soup"), hold(11, "duck"), fire(20)])
    assert sent(fired) == ["rice", "wings"]
    assert on_hold(fired) == []
    assert sent(replay([*TABLE, hold(10, "soup"), hold(11, "duck"), fire(20), fire(30)])) == [
        "duck",
        "rice",
        "soup",
        "wings",
    ]


def test_the_fire_of_another_course_ends_the_hold_and_sends_nothing_of_it():
    """His tap: "Yes, at any fire". A held entree is free as soon as the appetizers fire, and goes with the
    other entrees."""
    fired = replay([*TABLE, hold(10, "duck"), fire(20, "1")])
    assert sent(fired) == ["soup", "wings"]
    assert on_hold(fired) == []
    assert sent(replay([*TABLE, hold(10, "duck"), fire(20, "1"), fire(30, "2")])) == ["duck", "rice", "soup", "wings"]


def test_a_dish_put_on_hold_again_between_two_fires_stays_back_from_both():
    """One tap that fires two courses ("Same round again" of drinks that went in two, docs/round-again.md): the
    first fire ends every hold on the check, so the screen puts what is on hold in the second on hold again."""
    first = [*TABLE, hold(10, "wings"), hold(11, "duck"), fire(20, "1")]
    assert sent(replay([*first, fire(22, "2")])) == ["duck", "rice", "soup"]  # without it the duck goes along
    both = [*first, hold(21, "duck"), fire(22, "2")]
    assert sent(replay(both)) == ["rice", "soup"] and on_hold(replay(both)) == []
    assert sent(replay([*both, fire(30)])) == ["duck", "rice", "soup", "wings"]


def test_a_fire_that_sent_nothing_leaves_the_holds_as_they_are():
    # everything it could send is on hold
    both = replay([*TABLE, hold(10, "soup"), hold(11, "wings"), fire(20, "1")])
    assert sent(both) == [] and on_hold(both) == ["soup", "wings"]
    # a course with nothing in it
    empty = replay([*TABLE, hold(10, "soup"), fire(20, "3")])
    assert sent(empty) == [] and on_hold(empty) == ["soup"]
    # and one whose dishes all went before
    twice = replay([*TABLE, fire(5, "2"), hold(10, "soup"), fire(20, "2")])
    assert sent(twice) == ["duck", "rice"] and on_hold(twice) == ["soup"]


def test_a_void_that_comes_late_for_the_only_dish_a_fire_sent_does_not_put_the_holds_back():
    """The egg roll is on hold, the wings go, the egg roll goes with the next fire. Then a void of the wings
    arrives from a screen that was away, stamped before the first fire; the hub marks it `sent`, since the
    kitchen had them. That fire still took the wings there, so it still ended the hold: the egg roll stays
    sent, and is not printed again."""
    ops = [
        make_op("create", at=0, table="12"),
        add(1, "wings"),
        add(2, "eggroll"),
        hold(3, "eggroll"),
        fire(5),
        fire(9),
    ]
    assert sent(replay(ops)) == ["eggroll", "wings"]
    late = make_op("void_line", at=4, line_id="wings", sent=True, reason="guest")
    state = replay([*ops, late])
    assert state.lines["wings"].status == "void" and state.lines["wings"].fired_at is not None
    assert state.lines["eggroll"].fired_at is not None and not state.lines["eggroll"].on_hold


def test_a_hold_taken_off_by_hand_lets_the_dish_go_with_the_rest():
    fired = replay([*TABLE, hold(10, "soup"), hold(15, "soup", False), fire(20, "1")])
    assert sent(fired) == ["soup", "wings"]


def test_a_hold_put_on_after_a_fire_is_for_the_next_one():
    ops = [*TABLE, hold(10, "soup"), fire(20, "1"), hold(25, "soup")]
    assert on_hold(replay(ops)) == ["soup"]
    again = replay([*ops, add(26, "dumplings"), fire(30, "1")])
    assert sent(again) == ["dumplings", "wings"] and on_hold(again) == []


def test_a_dish_the_kitchen_has_is_never_on_hold():
    fired = replay([*TABLE, fire(10), hold(20, "soup")])
    assert on_hold(fired) == [] and sent(fired) == ["duck", "rice", "soup", "wings"]


def test_only_true_is_a_hold():
    for word in ("yes", 1, None, [], {"on": True}):
        assert on_hold(replay([*TABLE, hold(10, "soup", word)])) == [], word
    # and anything but true takes one off
    assert on_hold(replay([*TABLE, hold(10, "soup"), hold(11, "soup", "no")])) == []


def test_a_dish_on_hold_keeps_its_hold_while_it_is_changed_and_moved_about():
    moved = [
        *TABLE,
        hold(10, "soup"),
        make_op("set_line", at=11, line_id="soup", qty=3, note="no scallions"),
        make_op("set_line", at=12, line_id="soup", course="2", rank=9.5),
    ]
    state = replay(moved)
    assert on_hold(state) == ["soup"] and (state.lines["soup"].qty, state.lines["soup"].course) == (3, "2")
    assert sent(replay([*moved, fire(20, "2")])) == ["duck", "rice"]


def test_a_dish_changed_while_on_hold_is_still_on_hold():
    """An edit takes the dish off and rings the changed one in its place (`replaces`)."""
    edited = [
        *TABLE,
        hold(10, "soup"),
        make_op("void_line", at=11, line_id="soup"),
        add(12, "soup2", replaces="soup"),
    ]
    state = replay(edited)
    assert on_hold(state) == ["soup", "soup2"]  # the log's own word for the one that came off stays
    snapshot = state.snapshot()["lines"]
    assert snapshot["soup2"]["on_hold"] is True and snapshot["soup"]["on_hold"] is False  # no screen is told of it
    assert sent(replay([*edited, fire(20, "1")])) == ["wings"]

    # what takes the place of a dish the kitchen has is on no hold: that dish was sent
    resent = [*TABLE, fire(10), make_op("void_line", at=11, line_id="soup", reason="changed"), add(12, "soup2")]
    assert on_hold(replay(resent)) == []


def test_the_log_reads_the_same_in_whatever_order_its_operations_came():
    ops = [*TABLE, hold(10, "soup"), hold(11, "duck"), fire(20, "1"), hold(25, "rice"), fire(30), fire(40)]
    want = replay(ops).snapshot()
    assert sorted(line_id for line_id, line in want["lines"].items() if line["fired"]) == [
        "duck",
        "rice",
        "soup",
        "wings",
    ]
    rng = random.Random(7)
    for _ in range(50):
        shuffled = ops[:]
        rng.shuffle(shuffled)
        assert replay(shuffled, "o1").snapshot() == want


def test_every_hold_and_fire_in_any_order_of_stamps_sends_each_dish_once_at_most():
    """Three dishes, a hold on one, and two fires, stamped in every order: no dish is sent by two fires, and
    a dish on hold when a fire comes is not sent by it."""
    base = [make_op("create", at=0), add(1, "a"), add(2, "b"), add(3, "c", "2")]
    moves = [("hold", "a"), ("fire", "1"), ("fire", "*")]
    for order in itertools.permutations(range(3)):
        ops = list(base)
        for stamp, which in enumerate(order, start=10):
            kind, word = moves[which]
            ops.append(hold(stamp, word) if kind == "hold" else fire(stamp, word))
        state = replay(ops)
        held_first = order[0] == 0
        assert ("a" in sent(state)) == (not held_first or order.index(0) < 1), order
        assert sent(state) == (["a", "b", "c"] if "a" in sent(state) else ["b", "c"])


def test_a_dish_left_behind_on_hold_is_timed_from_that_fire_not_from_when_it_was_rung():
    """The floor map's "dishes nobody sent" (`pos.floor.check_timer`): until the fire that left it, the dish
    was kept back on purpose, and nobody forgot it."""
    ops = [make_op("create", at=0, table="12"), add(1 * MIN, "soup"), add(2 * MIN, "wings"), hold(3 * MIN, "soup")]
    left = check_timer(replay([*ops, fire(20 * MIN, "1")]), ["1", "2"])
    assert (left["stage"], left["since_ms"]) == ("unsent", T0 + 20 * MIN)
    # without a hold the same dish, added after its course went, has waited since it was rung
    late = [make_op("create", at=0, table="12"), add(2 * MIN, "wings"), fire(20 * MIN, "1"), add(25 * MIN, "soup")]
    assert check_timer(replay(late), ["1", "2"])["since_ms"] == T0 + 25 * MIN
    # and one still on hold, with nothing sent at all, has waited since it was rung, like the rest
    assert check_timer(replay(ops), ["1", "2"])["since_ms"] == T0 + 1 * MIN


# Through the hub, as a screen sends them.


def table(h: Hub) -> None:
    h.table("o1", at(18))
    h.ring("o1", "L1", WINGS, at(18, 1))
    h.ring("o1", "L2", EGGROLL, at(18, 2), qty=2)
    h.ring("o1", "L3", BEER, at(18, 3))


def lines(h: Hub) -> dict:
    return h.c.get("/orders/o1").json()["lines"]


def test_the_hub_says_that_it_keeps_dishes_on_hold_and_which_are():
    h = Hub(now=at(18))
    table(h)
    assert h.check("o1")["on_hold"] is True  # a screen offers Hold only to a hub that says so
    h.op("o1", "set_line", at(18, 5), line_id="L2", on_hold=True, by="Amy", by_id="s1")
    assert {line_id: line["on_hold"] for line_id, line in lines(h).items()} == {"L1": False, "L2": True, "L3": False}
    brief = h.c.get("/orders?status=open&brief=true").json()["orders"][0]["lines"]
    assert brief["L2"]["on_hold"] is True  # a list of checks is told too


def tickets(h: Hub) -> list[int]:
    """How many dishes are on each kitchen ticket the hub printed, oldest first. A dish with a Chinese name is
    printed as a picture, the others as a line of text."""
    papers = [decode(job.data) for job in h.printing.store.all()]
    return [len(paper.images) + sum(" x " in t for t in paper.text) for paper in papers]


def dishes(h: Hub, fire_no: int) -> list[str]:
    """What the `fire_no`-th fire of the check sent, as its ticket is made up from the log: "2 蛋卷"."""
    fires = [op for op in h.store.for_order("o1") if op.kind == "fire"]
    ticket = ticket_for_fire(h.store.state("o1"), fires[fire_no], station="kitchen", ticket_no=1)
    return [] if ticket is None else [f"{line.qty} {line.label}" for line in ticket.lines]


def test_the_kitchen_gets_no_ticket_for_a_dish_on_hold_until_the_fire_after():
    h = Hub(now=at(18))
    table(h)
    h.op("o1", "set_line", at(18, 5), line_id="L2", on_hold=True, by="Amy", by_id="s1")
    h.op("o1", "fire", at(18, 6), course="*", by="Amy", by_id="s1")
    assert tickets(h) == [2]  # the wings and the beer, and no egg roll
    said = lines(h)
    assert (said["L2"]["fired"], said["L2"]["on_hold"]) == (False, False)  # left behind, and the hold is over
    assert said["L1"]["fired"] and said["L3"]["fired"]

    h.op("o1", "fire", at(18, 20), course="*", by="Amy", by_id="s1")
    assert tickets(h) == [2, 1]
    assert (dishes(h, 0), dishes(h, 1)) == (["1 鸡翅", "1 Tsingtao"], ["2 蛋卷"])
    assert lines(h)["L2"]["sent_ms"] == at(18, 20)


def test_a_hold_stamped_before_the_fire_that_sent_the_dish_is_left_out():
    """A screen that was away from the hub, or whose clock runs behind: its hold would be read ahead of the
    fire, the dish would count as not sent, and the next fire would print it a second time."""
    h = Hub(now=at(18))
    table(h)
    h.op("o1", "fire", at(18, 6), course="*", by="Amy", by_id="s1")
    assert tickets(h) == [3]
    # the hold comes after the fire, stamped a minute before it
    h.op("o1", "set_line", at(18, 5), line_id="L2", on_hold=True, rank=0.5, by="Ben", by_id="s2")
    said = lines(h)
    assert (said["L2"]["fired"], said["L2"]["on_hold"], said["L2"]["rank"]) == (True, False, 0.5)  # the rest is kept
    h.op("o1", "fire", at(18, 20), course="*", by="Amy", by_id="s1")
    assert tickets(h) == [3]  # nothing prints twice
    kept = [op for op in h.store.for_order("o1") if op.kind == "set_line"]
    assert [sorted(op.data) for op in kept] == [["by", "by_id", "line_id", "rank"]]  # the log never held it


def test_a_whole_shift_taken_while_the_hub_was_away_keeps_its_holds():
    """One batch, in the order of its stamps: a dish rung, put on hold, and the rest fired."""
    h = Hub(now=at(18))
    table(h)

    def body(n: int, kind: str, minute: int, **data) -> dict:
        return {
            "op_id": f"batch-{n}",
            "order_id": "o1",
            "hlc": f"{at(18, minute):013d}-{n:04d}-t1",
            "device": "t1",
            "kind": kind,
            "data": data,
        }

    answer = h.c.post(
        "/orders/o1/ops",
        json=[
            body(1, "set_line", 5, line_id="L2", on_hold=True),
            body(2, "fire", 6, course="*"),
            body(3, "set_line", 7, line_id="L2", on_hold=True),  # held again for the next one
            body(4, "set_line", 8, line_id="L1", on_hold=True),  # too late: the batch itself sent it
        ],
    )
    assert answer.status_code == 202 and answer.json()["refused"] == [], answer.text
    said = lines(h)
    assert (said["L2"]["fired"], said["L2"]["on_hold"]) == (False, True)
    assert (said["L1"]["fired"], said["L1"]["on_hold"]) == (True, False)
    kept = {op.op_id: op.data for op in h.store.for_order("o1") if op.op_id.startswith("batch-")}
    assert "on_hold" in kept["batch-3"] and "on_hold" not in kept["batch-4"]
    assert tickets(h) == [2]


def test_a_word_about_a_hold_that_is_neither_yes_nor_no_is_left_out_and_the_rest_kept():
    h = Hub(now=at(18))
    table(h)
    h.op("o1", "set_line", at(18, 5), line_id="L2", on_hold="please", qty=3, by="Amy", by_id="s1")
    said = lines(h)
    assert (said["L2"]["on_hold"], said["L2"]["qty"]) == (False, 3)
    kept = [op.data for op in h.store.for_order("o1") if op.kind == "set_line"]
    assert all("on_hold" not in data for data in kept)


def test_the_history_says_who_put_a_dish_on_hold_and_which_dishes_a_fire_left_behind():
    h = Hub(now=at(18))
    table(h)
    h.op("o1", "set_line", at(18, 5), line_id="L2", on_hold=True, by="Amy", by_id="s1")
    h.op("o1", "set_line", at(18, 6), line_id="L3", on_hold=True, by="Amy", by_id="s1")
    h.op("o1", "set_line", at(18, 7), line_id="L3", on_hold=False, by="Ben", by_id="s2")
    h.op("o1", "fire", at(18, 8), course="*", by="Amy", by_id="s1")
    h.op("o1", "fire", at(18, 20), course="*", by="Amy", by_id="s1")
    told = [s for s in steps(h) if s["what"] in ("changed", "sent")]
    assert [(s["what"], s["by"]) for s in told] == [
        ("changed", "Amy"),
        ("changed", "Amy"),
        ("changed", "Ben"),
        ("sent", "Amy"),
        ("sent", "Amy"),
    ]
    assert [s["changes"] for s in told[:3]] == [
        [{"field": "on_hold", "was": False, "now": True}],
        [{"field": "on_hold", "was": False, "now": True}],
        [{"field": "on_hold", "was": True, "now": False}],
    ]
    assert [d["dish"] for d in told[3]["dishes"]] == ["Chicken wings", "Tsingtao"]
    assert told[3]["held_back"] == [{"dish": "Egg roll", "qty": 2}]
    assert [d["dish"] for d in told[4]["dishes"]] == ["Egg roll"] and told[4]["held_back"] == []


def test_what_asks_whether_the_kitchen_has_a_dish_waits_for_the_fire_under_way():
    """A fire and a hold are judged and stored as one step, under one lock, so a fire cannot send the dish
    between the question and the answer. A void asks the same question (is the dish sent: then it takes a
    reason and a manager), and so does fewer of a dish, and the void of a whole check. Without the lock, one
    screen's fire and another screen's void in the same moment were both taken: the dish went to the
    kitchen and came off the check with nothing asked (the shift test of 2026-12-25)."""
    lock = threading.Lock()
    asks = [
        fire(MIN),
        hold(MIN, "a"),
        make_op("void_line", at=MIN, line_id="a"),
        make_op("void_order", at=MIN),
        make_op("set_line", at=MIN, line_id="a", qty=1),
    ]
    for op in asks:
        assert holding(lock, [add(0, "b"), op]) is lock, op.kind
    for op in (add(0, "a"), hold(MIN, "a", on=False), make_op("set_line", at=MIN, line_id="a", seat=2)):
        assert holding(lock, [op]) is not lock, op.kind
