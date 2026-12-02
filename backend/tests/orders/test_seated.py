"""Only a table's check has seats (pos.orders.seated).

Mike, 2026-12-01, of the rule for the courses (test_coursed.py): "This also applies to seats (i.e. no seats
for to go and bar tab)". So a bar tab's dish is on no seat, and no ticket and no kitchen screen of a tab
says one. A to-go order had none before this: its dish's `seat` is the bag it leaves in, and stays. A tab
that sits down is its table's check, with seats from then on.

The first tests send operations through the hub the way a screen does and read what the log kept; the last
ones read the paper and the kitchen's screen, for a tab whose dish carries a seat from before the rule."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

import pos.api.ops as hub
from pos.orders.seated import has_seats, says_seat, seat_ops
from pos.sync.oplog import OpStore

from ..conftest import make_op
from ..printing.test_other_stations import BEER, kitchen
from .test_coursed import TAB, TABLE, TO_GO, dish, lines, op, post


def seats(c: TestClient, order_id: str) -> dict[str, int | None]:
    return {line_id: line["seat"] for line_id, line in lines(c, order_id).items()}


def tickets(c: TestClient) -> list[list[str]]:
    """Every line of every ticket the hub printed, as the print log wrote it down, oldest first: the dishes
    too, which print big."""
    out = []
    for job in c.app.state.printing.store.all():
        found = c.app.state.printing.paper(job.job_id)
        assert found is not None, f"no print {job.job_id}"
        out.append([step["text"] for page in found[1] for step in page if step["k"] == "line"])
    return out


def before_the_rule(monkeypatch: pytest.MonkeyPatch, c: TestClient, *ops: dict) -> None:
    """These operations stored as a hub older than the rule kept them: with their seats."""
    with monkeypatch.context() as older:
        older.setattr(hub, "seat_ops", lambda store, ops: ops)
        post(c, *ops)


def test_which_checks_have_seats():
    assert has_seats(TABLE)
    assert has_seats({})  # eaten in, where nothing says otherwise
    assert not has_seats(TO_GO)
    assert not has_seats({"order_type": "delivery"})
    assert not has_seats(TAB)
    # a tab that sat down is its table's check
    assert has_seats({**TAB, "table": "12"})
    assert not has_seats({**TO_GO, "table": "12"})
    # and what a dish's `seat` says: a seat at a table, a bag on a to-go order, nothing on a tab
    assert says_seat(TABLE) and says_seat(TO_GO) and says_seat({})
    assert not says_seat(TAB)
    assert says_seat({**TAB, "table": "12"})


def test_a_table_keeps_its_seats():
    c = kitchen("wok", "bar")
    post(
        c, op("o1", "create", 0, **TABLE), dish("o1", "L1", 1, seat=1), dish("o1", "L2", 2, seat=2), dish("o1", "L3", 3)
    )
    assert seats(c, "o1") == {"L1": 1, "L2": 2, "L3": None}
    post(c, op("o1", "set_line", 10, line_id="L3", seat=2))
    assert seats(c, "o1")["L3"] == 2


def test_a_dish_of_a_tab_is_on_no_seat():
    c = kitchen("wok", "bar")
    # as one batch, the way a new tab comes: its create, then its first dish
    post(c, op("o1", "create", 0, **TAB), dish("o1", "L1", 1, BEER, seat=1, note="no ice", qty=2))
    post(c, dish("o1", "L2", 2, seat=2))
    assert seats(c, "o1") == {"L1": None, "L2": None}
    kept = lines(c, "o1")["L1"]
    assert (kept["note"], kept["qty"]) == ("no ice", 2)  # nothing else of the dish is touched
    # put on a seat by a screen that still offers them: its place is kept, the seat is not
    post(c, op("o1", "set_line", 20, line_id="L2", seat=3, rank=0.5))
    line = lines(c, "o1")["L2"]
    assert (line["seat"], line["rank"]) == (None, 0.5)
    assert all("seat" not in op.data for op in c.app.state.store.for_order("o1"))


def test_a_sent_dish_of_a_tab_is_not_marked_changed_by_a_seat():
    """A new seat for a dish the kitchen has is a change it hears of, at a table. On a tab there is none to
    hear of: no CHG ticket prints for a seat that was never kept."""
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **TAB), dish("o1", "L1", 1), op("o1", "fire", 2, course="*"))
    printed = len(tickets(c))
    post(c, op("o1", "set_line", 10, line_id="L1", seat=2))
    assert seats(c, "o1") == {"L1": None}
    assert len(tickets(c)) == printed


def test_a_to_go_dish_keeps_its_bag():
    """A to-go order's `seat` is the bag the dish leaves in (pos.orders.bags): it was never a seat."""
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **TO_GO), dish("o1", "L1", 1, seat=1), dish("o1", "L2", 2, seat=2))
    post(c, op("o1", "set_line", 10, line_id="L1", seat=2, rank=5))
    assert seats(c, "o1") == {"L1": 2, "L2": 2}
    post(c, op("o1", "fire", 20, course="*"))
    assert any("BAG 2" in line for paper in tickets(c) for line in paper)


def test_a_tab_that_sits_down_has_seats_from_then_on():
    c = kitchen("wok", "bar")
    post(c, op("o1", "create", 0, **TAB), dish("o1", "L1", 1, BEER, seat=1))
    assert seats(c, "o1") == {"L1": None}
    # the party sits down, and its entree is rung in on a seat in the same breath
    post(c, op("o1", "set_field", 10, table="12", guests=2), dish("o1", "L2", 11, seat=2))
    post(c, op("o1", "set_line", 20, line_id="L1", seat=1))
    assert seats(c, "o1") == {"L1": 1, "L2": 2}
    # and what was rung in at the bar before it sat, in the batch that seats it, was a tab's dish still
    c = kitchen("wok", "bar")
    post(c, op("o2", "create", 0, **TAB))
    post(c, dish("o2", "L1", 5, BEER, seat=1), op("o2", "set_field", 10, table="12"), dish("o2", "L2", 11, seat=1))
    assert seats(c, "o2") == {"L1": None, "L2": 1}


def test_a_check_the_hub_never_heard_of_is_left_as_it_is():
    """A screen's later batch can reach the hub before the one that opened the check: nothing says what
    kind of check it is, so nothing is taken off."""
    line = make_op("add_line", order_id="o9", at=1, line_id="L1", item="x", seat=2)
    assert seat_ops(OpStore(), [line]) == [line]
    assert seat_ops(OpStore(), [line])[0].data["seat"] == 2
    # and a batch that names no seat is handed back untouched, with nothing read: taking a dish off its
    # seat names none either
    plain = [
        make_op("add_line", order_id="o9", at=1, line_id="L1", item="x"),
        make_op("set_line", order_id="o9", at=2, line_id="L1", seat=None),
    ]
    assert seat_ops(None, plain) is plain  # type: ignore[arg-type]


def test_the_ticket_of_a_tab_says_no_seat(monkeypatch: pytest.MonkeyPatch):
    c = kitchen("wok", "bar")
    post(c, op("t1", "create", 0, **TABLE), dish("t1", "L1", 1, seat=2), op("t1", "fire", 2, course="*"))
    assert any("[s2]" in line for paper in tickets(c) for line in paper)

    c = kitchen("wok", "bar")
    # rung in before the rule, on a seat
    before_the_rule(monkeypatch, c, op("b1", "create", 0, **TAB), dish("b1", "L1", 1, seat=2))
    post(c, op("b1", "fire", 10, course="*"))
    printed = tickets(c)
    assert len(printed) == 1 and not [line for line in printed[0] if "[s" in line or "BAG" in line], printed
    assert seats(c, "b1") == {"L1": 2}  # the log is as it was: only what is read leaves it out


def test_an_allergy_told_for_a_seat_still_prints_on_a_tab(monkeypatch: pytest.MonkeyPatch):
    """Nothing told of an allergy is ever left out: a tab whose dish carries a seat from before the rule,
    with an allergy noted for that seat, says it at the head of the ticket and under the dish."""
    c = kitchen("wok", "bar")
    before_the_rule(monkeypatch, c, op("b1", "create", 0, **TAB), dish("b1", "L1", 1, seat=2))
    post(c, op("b1", "allergy", 5, seat=2, allergens=[], note="peanuts", by="Ben", by_id="s2"))
    post(c, op("b1", "fire", 10, course="*"))
    [paper] = tickets(c)
    assert len([line for line in paper if "peanuts" in line.lower()]) == 2, paper
    assert not [line for line in paper if "[s" in line], paper


def test_the_kitchen_screen_says_a_seat_for_a_table_alone(monkeypatch: pytest.MonkeyPatch):
    c = kitchen("wok", "bar")
    post(c, op("t1", "create", 0, **TABLE), dish("t1", "L1", 1, seat=2), op("t1", "fire", 2, course="*"))
    post(c, op("g1", "create", 3, **TO_GO), dish("g1", "L1", 4, seat=2), op("g1", "fire", 5, course="*"))
    before_the_rule(monkeypatch, c, op("b1", "create", 6, **TAB), dish("b1", "L1", 7, seat=2))
    post(c, op("b1", "fire", 11, course="*"))
    shown = c.get("/kitchen/screen", params={"stations": "wok"}).json()["tickets"]
    said = {ticket["order_id"]: (ticket["lines"][0]["seat"], ticket["lines"][0].get("bag")) for ticket in shown}
    assert said == {"t1": (2, None), "g1": (None, 2), "b1": (None, None)}
