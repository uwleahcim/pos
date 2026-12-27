"""More of a dish the kitchen already has waits to be sent, as a dish of its own (docs/voids.md, "More of a
dish the kitchen has").

Amy opens table A4 and sees one beer that nobody has sent. Ben sends it. Amy, who has not seen that yet, or
whose handheld was out of reach, makes it three. Until 2026-12-27 the check charged three, the bar's ticket
said one, and nothing printed for the other two (the shift test of 2026-12-25). A screen that knows the dish
is sent rings the extra ones in by themselves; the hub now reads the number of one that did not know the
same way.

The hub, its clock and the steps are those of tests/orders/test_closed_check_reopens.py.
"""

# ruff: noqa: F811 (every test takes the fixture `hub` by its name)
from __future__ import annotations

import re
from decimal import Decimal

import pytest

from ..conftest import make_op
from ..printing.fake_printer import decode
from ..printing.test_other_stations import CHICKEN
from .test_closed_check_reopens import (  # noqa: F401 (the fixtures)
    Hub,
    clock,
    dish,
    hub,
    in_the_same_instant,
    paid_and_closed,
    step,
    store,
)


def rung_in(hub: Hub, qty: int = 1, **dish_said) -> None:
    """Amy opens table A4 and rings in a beer, which nobody has sent."""
    opened = step("open", "create", 1, table="A4", guests=2, order_type="dine_in")
    assert hub.send(2, opened, dish("beer", "L1", 2, qty=qty, **dish_said))["refused"] == []


def ben_sends(hub: Hub, at: int = 5) -> dict:
    return hub.send(at, step(f"send-{at}", "fire", at, "Ben", course="*"))


def make_it(qty: int, at: int = 10, by: str = "Amy") -> dict:
    """What a screen sends that shows the beer as not sent."""
    return step(f"make-{qty}-{at}", "set_line", at, by, line_id="L1", qty=qty)


def beers(hub: Hub) -> list[tuple[int, bool]]:
    """The dishes on the check: how many each holds, and whether the kitchen has it."""
    lines = sorted(hub.order()["lines"].values(), key=lambda line: line["rank"])
    return [(line["qty"], line["fired"]) for line in lines if line["status"] == "active"]


def on_paper(hub: Hub, answer: dict) -> list[int]:
    """How many beers each ticket says that a call printed."""
    texts = [decode(hub.c.app.state.printing.store.get(job).data).text for job in answer["print_jobs"]]
    return [int(n) for text in texts for line in text for n in re.findall(r"(\d+) x Tsingtao", line)]


# --- the plain case ---------------------------------------------------------------------------------------


def test_more_of_a_dish_another_screen_just_sent_waits_as_a_dish_of_its_own(hub: Hub):
    rung_in(hub)
    one = Decimal(hub.check()["subtotal"])
    assert len(ben_sends(hub)["print_jobs"]) == 1
    answer = hub.send(11, make_it(3))
    assert answer["refused"] == [] and answer["accepted"] == ["make-3-10"] and answer["print_jobs"] == []
    assert beers(hub) == [(1, True), (2, False)]  # the check shows that two are still to be sent
    assert Decimal(hub.check()["subtotal"]) == 3 * one
    sent = ben_sends(hub, 20)
    assert on_paper(hub, sent) == [2]  # and the bar is told of the two
    assert beers(hub) == [(1, True), (2, True)]


def test_asked_for_before_the_send_the_extra_ones_go_with_it(hub: Hub):
    """Amy made it three at 4, out of reach; Ben sent the check at 5; Amy's word comes at 11. Had it come in
    time, Ben's send would have sent three: the bar hears of the other two now."""
    rung_in(hub)
    ben_sends(hub)
    answer = hub.send(11, make_it(3, at=4))
    assert answer["refused"] == [] and on_paper(hub, answer) == [2]
    assert beers(hub) == [(1, True), (2, True)]


def test_the_extra_ones_are_the_same_dish(hub: Hub):
    rung_in(hub, request=CHICKEN, seat=2, course="mains", note="for the birthday")
    ben_sends(hub)
    hub.send(11, make_it(3))
    was, more = hub.order()["lines"]["L1"], next(v for k, v in hub.order()["lines"].items() if k != "L1")
    same = ("item", "seat", "course", "note", "request", "priced")
    assert {key: more[key] for key in same} == {key: was[key] for key in same}
    assert was["seat"] == 2 and was["note"] == "for the birthday"
    said = hub.history()[-1]
    assert (said["what"], said["by"], said["qty"]) == ("added", "Amy", 2)


def test_the_order_says_what_the_extra_ones_are_more_of(hub: Hub):
    """A screen lays what it sent over what it read, and reads the number the way the hub does (golden.json,
    `more`): it has to know which of the dishes already count."""
    rung_in(hub)
    ben_sends(hub)
    hub.send(11, make_it(3))
    lines = hub.order()["lines"]
    assert {line_id: line["more_of"] for line_id, line in lines.items()} == {"L1": None, "make-3-10": "L1"}


# --- more than one tap ------------------------------------------------------------------------------------


def test_each_tap_says_the_whole_number(hub: Hub):
    """Three taps on the plus of a beer that shows as one say two, three and four: that is four beers."""
    rung_in(hub)
    ben_sends(hub)
    for at, qty in ((10, 2), (12, 3), (14, 4)):
        assert hub.send(at + 1, make_it(qty, at))["refused"] == []
    assert beers(hub) == [(1, True), (3, False)]


def test_and_so_do_the_taps_that_come_in_one_call(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    answer = hub.send(15, make_it(2, 10), make_it(3, 12), make_it(4, 14))
    assert answer["refused"] == [] and answer["accepted"] == ["make-2-10", "make-3-12", "make-4-14"]
    assert beers(hub) == [(1, True), (3, False)]


def test_one_too_many_is_taken_back(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    hub.send(15, make_it(2, 10), make_it(3, 12), make_it(2, 14))
    assert beers(hub) == [(1, True), (1, False)]
    hub.send(17, make_it(1, 16))
    assert beers(hub) == [(1, True)]


def test_once_the_extra_ones_are_sent_too_fewer_is_a_void(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    hub.send(11, make_it(3))
    ben_sends(hub, 12)
    answer = hub.send(15, make_it(2, 14))
    assert [(r["error"], r["problems"][0]["code"]) for r in answer["refused"]] == [("invalid_void", "sent_fewer")]
    assert beers(hub) == [(1, True), (2, True)]
    hub.send(17, make_it(4, 16))  # and one more is one more
    assert beers(hub) == [(1, True), (2, True), (1, False)]


def test_the_extra_ones_that_were_sent_too_count(hub: Hub):
    """One beer and two more are at the bar. A handheld that shows one, not sent, makes it three: there are
    three. Four is one more, and that one is counted from then on as well."""
    rung_in(hub)
    ben_sends(hub)
    hub.send(11, make_it(3))
    ben_sends(hub, 12)
    assert hub.send(15, make_it(3, 14, "Ben"))["refused"] == []
    assert beers(hub) == [(1, True), (2, True)]
    more_of_the_more = dish("more", "L9", 16, "Ben", qty=1, more_of="make-3-10")
    assert hub.send(17, more_of_the_more)["refused"] == []
    assert hub.send(19, make_it(4, 18))["refused"] == []
    assert beers(hub) == [(1, True), (2, True), (1, False)]


def test_the_same_word_twice_counts_once(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    hub.send(11, make_it(3))
    again = hub.send(13, make_it(3))  # its answer was lost, and the screen sends it again
    assert again["accepted"] == [] and again["refused"] == []
    assert beers(hub) == [(1, True), (2, False)]


def test_two_people_who_make_it_three_make_three(hub: Hub):
    """Amy's handheld is out of reach, so she asks Ben, whose screen shows the beer sent and rings in two
    more. Then Amy's own word arrives."""
    rung_in(hub)
    ben_sends(hub)
    hub.send(9, dish("more", "L2", 8, "Ben", qty=2, more_of="L1"))
    assert hub.send(11, make_it(3))["refused"] == []
    assert beers(hub) == [(1, True), (2, False)]


# --- what stays as it was ---------------------------------------------------------------------------------


def test_a_dish_nobody_sent_holds_what_its_line_says(hub: Hub):
    rung_in(hub)
    hub.send(11, make_it(3))
    assert beers(hub) == [(3, False)]
    assert on_paper(hub, ben_sends(hub, 12)) == [3]


@pytest.mark.parametrize("qty", [1, 2])
def test_as_many_as_there_are_adds_nothing(hub: Hub, qty: int):
    rung_in(hub, qty=qty)
    ben_sends(hub)
    assert hub.send(11, make_it(qty))["refused"] == []
    assert beers(hub) == [(qty, True)]


# --- beside the other rules -------------------------------------------------------------------------------


def test_the_extra_ones_come_off_the_number_left(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    row = {"target_id": "TSINGTAO:bottle", "status": "available", "remaining": 2, "by": "Amy"}
    assert hub.c.post("/menu/86", json=row).status_code == 200
    answer = hub.send(11, make_it(4))
    assert [r["problems"][0]["code"] for r in answer["refused"]] == ["none_left"]
    assert beers(hub) == [(1, True)]
    assert hub.send(13, make_it(3, 12))["refused"] == []
    assert beers(hub) == [(1, True), (2, False)]
    assert hub.c.get("/menu/86").json()["items"][0]["left"] == 0


def test_a_number_that_cannot_be_met_takes_what_follows_it_in_the_batch_with_it(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    row = {"target_id": "TSINGTAO:bottle", "status": "available", "remaining": 2, "by": "Amy"}
    assert hub.c.post("/menu/86", json=row).status_code == 200
    answer = hub.send(13, make_it(4, 10), make_it(3, 12))  # one too many, and it is taken back
    assert [(r["op_id"], r["problems"][0]["code"]) for r in answer["refused"]] == [
        ("make-4-10", "none_left"),
        ("make-3-12", "dish_refused"),  # both are said, so nobody takes the check for more than it shows
    ]
    assert beers(hub) == [(1, True)] and len(hub.log()) == 3


def test_the_menu_judges_the_extra_ones_as_any_dish_rung_in(hub: Hub):
    """86'd since, or sold at another price by now: as on a screen that knew the first one was sent."""
    rung_in(hub)
    ben_sends(hub)
    read = hub.c.get("/admin/menu", headers=hub.manager()).json()
    bottle = next(row for row in read["catalog"]["variant"] if row["key"] == "TSINGTAO:bottle")
    data = {**{key: value for key, value in bottle.items() if key != "key"}, "base_price": "9.25"}
    dearer = {"changes": [{"kind": "variant", "op": "put", "data": data}], "revision": read["revision"]}
    assert hub.c.post("/admin/menu/changes", json=dearer, headers=hub.manager()).status_code == 200
    assert hub.send(11, make_it(2))["refused"] == []
    was, more = hub.order()["lines"]["L1"], next(v for k, v in hub.order()["lines"].items() if k != "L1")
    assert was["priced"]["unit_price"] != "9.25" == more["priced"]["unit_price"]

    gone = {"target_id": "TSINGTAO:bottle", "status": "sold_out", "by": "Amy"}
    assert hub.c.post("/menu/86", json=gone).status_code == 200
    (knew,) = hub.send(13, dish("knew", "L8", 12, "Ben", more_of="L1"))["refused"]
    hub.send(15, step("off", "void_line", 14, line_id="make-2-10"))
    (did_not,) = hub.send(17, make_it(2, 16))["refused"]
    assert did_not["problems"] == knew["problems"] and did_not["problems"][0]["code"] == "sold_out"
    assert beers(hub) == [(1, True)]


def test_a_dish_that_is_not_from_the_menu_is_rung_from_the_menu(hub: Hub):
    """An online order's dish says no choices the menu knows. A screen that knew it was sent is told to ring
    more of it from the menu, and so is one that did not."""
    rung_in(hub)
    said = {"line_id": "WEB", "item": "Dragon well", "qty": 1, "priced": {"unit_price": "4.00", "name": "Dragon well"}}
    hub.store.append([make_op("add_line", at=3, node="hub", **said)])
    ben_sends(hub)
    answer = hub.send(11, step("tea", "set_line", 10, line_id="WEB", qty=2))
    assert [r["problems"][0]["code"] for r in answer["refused"]] == ["no_request"]
    assert beers(hub) == [(1, True), (1, True)]


def test_on_a_closed_check_they_open_it_again(hub: Hub):
    rung_in(hub)
    ben_sends(hub)
    paid_and_closed(hub)
    answer = hub.send(21, make_it(2, 20))
    assert len(answer["reopened"]) == 1 and hub.order()["status"] == "open"
    assert beers(hub) == [(1, True), (1, False)]


@pytest.mark.parametrize("first", ["the send", "the number"])
def test_a_send_and_a_new_number_in_the_same_instant(hub: Hub, monkeypatch, first: str):
    """Whichever the hub takes first, the bar's tickets and the check come to the same three beers."""
    rung_in(hub)
    sends, makes = [step("send", "fire", 10, "Ben", course="*")], [make_it(3, 10)]
    batches = (sends, makes) if first == "the send" else (makes, sends)
    answers = in_the_same_instant(hub, monkeypatch, *batches, at=11)
    said = [qty for answer in answers.values() for qty in on_paper(hub, answer)]
    waiting = sum(qty for qty, sent in beers(hub) if not sent)
    assert sum(said) + waiting == 3 == sum(qty for qty, _ in beers(hub))
