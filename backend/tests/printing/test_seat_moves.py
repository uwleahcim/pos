"""A dish that moves to another seat of its table (docs/moves.md, "Moving dishes to another seat"; Square's
"Move to Seat"). It is cooked the same whoever eats it: nothing prints and nothing is marked as changed. The
one exception is a dish the kitchen may still be making that lands on a seat with an allergy: its station is
told, because the ticket on the cook's rail says it is somebody else's."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.printing.reading import MOVED_SLIP_MS
from pos.printing.screen import PASS
from pos.printing.seat_moves import onto_an_allergy
from pos.sync.oplog import replay

from ..conftest import T0, make_op
from ..orders.test_menu_orders import payload
from .fake_printer import decode
from .test_moved_slip import kitchen, post
from .test_other_stations import CHICKEN, ROLL
from .test_screen import screen

TABLE = {"table": "12", "guests": 3, "order_type": "dine_in"}


def sent(c: TestClient, *ops: dict, **fields) -> None:
    """Table 12: a chicken on seat 1 (L1) and a roll on seat 2 (L2), at the kitchen since second 50."""
    post(
        c,
        "o1",
        payload("open", "create", 0, **{**TABLE, **fields}),
        payload("a1", "add_line", 1, line_id="L1", item="?", seat=1, request=CHICKEN),
        payload("a2", "add_line", 2, line_id="L2", item="?", seat=2, request=ROLL),
        *ops,
        payload("fire", "fire", 50, course="*"),
    )


def move(c: TestClient, seat: int | None, *line_ids: str, at: int = 100) -> list[str]:
    """These dishes put on `seat`, as the check does it. What printed for it."""
    ops = [payload(f"s{at}{line}", "set_line", at + n, line_id=line, seat=seat) for n, line in enumerate(line_ids)]
    return post(c, "o1", *ops)["print_jobs"]


def told(c: TestClient, job_id: str) -> list[str]:
    job = c.app.state.printing.store.get(job_id)
    assert job is not None, f"no slip {job_id}"
    return [line.strip() for line in decode(job.data).text if line.strip()]


def test_a_dish_that_changes_seats_is_no_change_to_its_cook_and_nothing_prints():
    c = kitchen("wok", "sushi")
    sent(c)
    assert move(c, 3, "L1", "L2") == []
    lines = c.get("/orders/o1").json()["lines"]
    assert [(lines[i]["seat"], lines[i]["modified_after_fire"]) for i in ("L1", "L2")] == [(3, False), (3, False)]
    # the kitchen's own screen says the seat it is on now, and no word of a change
    [ticket] = screen(c, "wok")["tickets"]
    [on_screen] = [line for line in ticket["lines"] if line["line_id"] == "L1"]
    assert (on_screen["seat"], on_screen["changed"]) == (3, False)
    # onto the table, for everyone: no seat, and still no change
    assert move(c, None, "L1", at=200) == []
    assert c.get("/orders/o1").json()["lines"]["L1"]["seat"] is None


def test_a_new_quantity_or_note_is_still_a_change_whatever_the_seat_did():
    c = kitchen("wok")
    sent(c)
    post(c, "o1", payload("q", "set_line", 100, line_id="L1", seat=2, note="no onions"))
    assert c.get("/orders/o1").json()["lines"]["L1"]["modified_after_fire"] is True


def test_a_dish_that_lands_on_a_seat_with_an_allergy_is_told_to_its_own_station():
    c = kitchen("wok", "sushi")
    sent(c, payload("al", "allergy", 3, seat=2, allergens=["peanut"]))
    assert move(c, 2, "L1") == ["s100L1:seat:wok"]  # the sushi bar's roll was that guest's all along
    slip = told(c, "s100L1:seat:wok")
    assert slip[0] == "*** ALLERGY *** WOK"
    assert "Seat 2: Peanuts" in slip and "For the dishes you already have:" in slip
    assert "** ALLERGY: Peanuts **" in slip
    # a kitchen with a screen in place of paper reads it under the dish (new to the cook, so the screen chimes)
    [ticket] = screen(c, "wok")["tickets"]
    assert [(line["seat"], line["allergy"]) for line in ticket["lines"]] == [(2, "Peanuts")]
    assert len(decode(c.app.state.printing.store.get("s100L1:seat:wok").data).images) == 1  # the one dish


def test_every_dish_moved_together_is_told_once_at_each_station_that_makes_one():
    c = kitchen("wok", "sushi")
    sent(c, payload("al", "allergy", 3, seat=3, note="no shellfish"))
    assert move(c, 3, "L1", "L2") == ["s100L1:seat:wok", "s100L1:seat:sushi"]


def test_a_dish_that_leaves_the_seat_or_lands_on_another_prints_nothing():
    c = kitchen("wok", "sushi")
    sent(c, payload("al", "allergy", 3, seat=1, allergens=["peanut"]))
    assert move(c, 2, "L1") == []  # it was cooked with more care than it needed
    assert move(c, None, "L1", at=200) == []
    # the table's own allergy was on its ticket from the start: another seat of that table is no news
    everyone = kitchen("wok", "sushi")
    sent(everyone, payload("al", "allergy", 3, allergens=["peanut"]))
    assert move(everyone, 2, "L1") == []
    assert move(everyone, None, "L1", at=200) == []


def test_a_dish_already_on_that_seat_is_not_told_again():
    c = kitchen("wok", "sushi")
    sent(c, payload("al", "allergy", 3, seat=2, allergens=["peanut"]))
    assert move(c, 2, "L2") == []  # let go on the seat it is on


def test_a_dish_not_sent_yet_says_it_on_its_own_ticket():
    c = kitchen("wok", "sushi")
    post(
        c,
        "o1",
        payload("open", "create", 0, **TABLE),
        payload("a1", "add_line", 1, line_id="L1", item="?", seat=1, request=CHICKEN),
        payload("al", "allergy", 3, seat=2, allergens=["peanut"]),
    )
    assert move(c, 2, "L1") == []
    post(c, "o1", payload("fire", "fire", 150, course="*"))
    assert "** ALLERGY: Peanuts **" in told(c, "fire:wok")
    # moved and sent in one go: the ticket says it, and no slip beside it
    both = kitchen("wok")
    post(
        both,
        "o1",
        payload("open", "create", 0, **TABLE),
        payload("a1", "add_line", 1, line_id="L1", item="?", seat=1, request=CHICKEN),
        payload("al", "allergy", 3, seat=2, allergens=["peanut"]),
    )
    jobs = post(
        both, "o1", payload("m", "set_line", 100, line_id="L1", seat=2), payload("fire", "fire", 101, course="*")
    )["print_jobs"]
    assert jobs == ["fire:wok"]


def test_food_that_is_out_or_long_gone_is_not_told():
    out = kitchen("wok", "sushi")
    sent(out, payload("al", "allergy", 3, seat=2, allergens=["peanut"]))
    post(out, "o1", payload("go", "done", 90, station=PASS, line_ids=["L1"]))
    assert move(out, 2, "L1") == []  # on the table already: the cook can do nothing about it
    # what the wok called made and nobody has carried out can still be changed
    made = kitchen("wok", "sushi")
    sent(made, payload("al", "allergy", 3, seat=2, allergens=["peanut"]))
    post(made, "o1", payload("go", "done", 90, station="wok", line_ids=["L1"]))
    assert move(made, 2, "L1") == ["s100L1:seat:wok"]
    late = kitchen("wok", now=T0 + 50 + MOVED_SLIP_MS + 1)
    sent(late, payload("al", "allergy", 3, seat=2, allergens=["peanut"]))
    assert move(late, 2, "L1") == []


def test_an_allergy_told_in_the_same_breath_is_said_once():
    c = kitchen("wok", "sushi")
    sent(c)
    jobs = post(
        c,
        "o1",
        payload("m", "set_line", 100, line_id="L1", seat=2),
        payload("al", "allergy", 101, seat=2, allergens=["peanut"]),
    )["print_jobs"]
    assert jobs == ["al:wok", "al:sushi"]


def test_a_move_taken_with_no_hub_in_reach_says_that_it_comes_late():
    c = kitchen("wok", "sushi")
    sent(c, payload("al", "allergy", 3, seat=2, allergens=["peanut"]))
    jobs = post(c, "o1", payload("m", "set_line", 100, line_id="L1", seat=2, offline=True))["print_jobs"]
    assert jobs == ["m:seat:wok"]
    assert any("LATE" in line.upper() for line in told(c, "m:seat:wok"))


@pytest.mark.parametrize(
    "fields",
    [
        {"order_type": "takeout", "phone": "7815550100"},  # a to-go order's `seat` is its bag
        {"order_type": "bar", "tab_name": "Linda"},  # a bar tab has no seats
    ],
)
def test_only_a_tables_check_has_seats(fields):
    def said(fields: dict, *more) -> list[str]:
        ops = [
            make_op("create", at=0, **fields),
            make_op("add_line", at=1, line_id="L1", item="x", seat=1),
            make_op("allergy", at=2, seat=2, allergens=["peanut"]),
            make_op("fire", at=3, course="*"),
        ]
        moved = [make_op("set_line", at=4, line_id="L1", seat=2), *more]
        return [line.line_id for line in onto_an_allergy(replay(ops), replay(ops + moved), T0 + 10)]

    assert said({"order_type": "dine_in", "table": "12"}) == ["L1"]
    assert said(fields) == []
    # and a check that has been closed since is nobody's to cook for
    assert said({"order_type": "dine_in", "table": "12"}, make_op("close", at=5)) == []
