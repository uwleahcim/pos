"""A table opened with one tap counts as many guests as it has seats: the screen's guess, and nobody's word
(docs/order-details.md, "A table"). A charge that goes by the size of the party (the 18% gratuity for six or
more) is put on by itself only for guests somebody counted, or once as many seats have a dish; until then the
check says that it waits (`charge_table`), and a screen offers it (docs/discounts.md)."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from zoneinfo import ZoneInfo

import pytest

from pos.orders.adjustments import ChargeRule, default_rules
from pos.orders.check import check_for, closing_charges
from pos.sync.oplog import replay
from pos.tax import massachusetts

from ..conftest import T0, make_op, office, own_dishes
from .test_adjustments import DUCK, TEA, adj, approval, client, payload


def stands(told):
    """Where the party's gratuity stands on the check: on, off, waiting for a word, or for a larger party."""
    return {row["charge_id"]: row["stands"] for row in told["charge_table"]}["auto_gratuity"]


def opened(guests=6, guessed=6, **fields):
    """A table for six, opened with a tap, and a pot of tea for the table."""
    said = {} if guessed is None else {"guests_guessed": guessed}
    return [
        make_op("create", at=0, table="B7", guests=guests, order_type="dine_in", **said, **fields),
        make_op("add_line", at=1, line_id="L1", item="Tea", qty=1, priced=TEA),
    ]


def check(ops):
    return check_for(replay(ops, "o1"), massachusetts(), default_rules())


def charged(ops):
    return [row["charge_id"] for row in check(ops)["charges"]]


# --- the check ------------------------------------------------------------------------------------------


def test_a_table_for_six_opened_with_a_tap_is_charged_no_gratuity_and_says_that_one_waits():
    told = check(opened())
    assert (told["charges"], told["charge_total"], told["total"]) == ([], "0.00", "10.71")
    # the row it will be, but for what it comes to, and from how many guests on: a screen reckons the rest
    assert told["charge_table"] == [
        {
            "charge_id": "auto_gratuity",
            "name": "Gratuity 18% (party of 6 or more)",
            "kind": "percent",
            "value": "18",
            "gratuity": True,
            "taxed": False,
            "tax_class": "gratuity",
            "min_party": 6,
            "stands": "waits",
        }
    ]


def test_a_table_for_four_has_nothing_waiting():
    assert stands(check(opened(guests=4, guessed=4))) == "few"


def test_the_table_of_charges_is_of_the_kind_of_order_and_leaves_out_a_deliverys_fee():
    # a screen with no hub puts these on a check by itself, and which fee a delivery has goes by how it was picked
    rules = default_rules()
    rules.charges["service"] = ChargeRule("service", "Service 3%", "percent", Decimal(3), automatic=True)
    rules.charges["cake"] = ChargeRule("cake", "Cake fee", "amount", Decimal(15))  # staff put this one on
    listed = {}
    for kind in ("dine_in", "takeout", "delivery"):
        told = check_for(replay([make_op("create", at=0, order_type=kind)], "o1"), massachusetts(), rules)
        listed[kind] = [(row["charge_id"], row["min_party"], row["stands"]) for row in told["charge_table"]]
    assert listed == {
        "dine_in": [("auto_gratuity", 6, "few"), ("service", None, "on")],
        "takeout": [("service", None, "on")],
        "delivery": [("service", None, "on")],
    }


@pytest.mark.parametrize("guests", [6, 7, 10])
def test_somebody_counts_six_or_more_and_the_gratuity_goes_on(guests):
    ops = [*opened(), make_op("set_field", at=2, guests=guests, by="Amy", by_id="s1")]
    told = check(ops)
    assert [(row["charge_id"], row["amount"]) for row in told["charges"]] == [("auto_gratuity", "1.80")]
    assert stands(told) == "on"


@pytest.mark.parametrize("guests", [0, 2, 5])
def test_somebody_counts_fewer_and_nothing_goes_on_or_waits(guests):
    told = check([*opened(), make_op("set_field", at=2, guests=guests, by="Amy", by_id="s1")])
    assert told["charges"] == [] and stands(told) == "few"


def test_guests_that_come_with_no_word_of_a_guess_were_counted():
    # a party off the waitlist or the reservation book, a host's own number, and every app from before this
    assert charged(opened(guests=8, guessed=None)) == ["auto_gratuity"]
    assert charged(opened(guests=8, guessed=0)) == ["auto_gratuity"]


def test_tables_put_together_keep_apart_who_was_counted_and_who_was_not():
    # six were counted, and a table for four joined them: at least six sit there
    joined = make_op("set_field", at=2, guests=10, guests_guessed=4, by="Amy", by_id="s1")
    assert charged([*opened(guests=6, guessed=None), joined]) == ["auto_gratuity"]
    # two tables for four, opened with a tap each: nobody said that eight sit there
    eight = check([*opened(guests=4, guessed=4), make_op("set_field", at=2, guests=8, guests_guessed=8)])
    assert eight["charges"] == [] and stands(eight) == "waits"


def test_a_tab_that_sits_down_at_a_table_for_six_is_charged_none_either():
    ops = [
        make_op("create", at=0, tab=True, customer_name="Lin", order_type="dine_in"),
        make_op("add_line", at=1, line_id="L1", item="Tea", qty=1, priced=TEA),
        make_op("set_field", at=2, table="B7", guests=6, guests_guessed=6, by="Amy", by_id="s1"),
    ]
    assert check(ops)["charges"] == [] and stands(check(ops)) == "waits"


# --- the dishes say it ----------------------------------------------------------------------------------


def seats(*where):
    return [
        make_op("add_line", at=10 + n, line_id=f"S{n}", item="Tea", qty=1, seat=seat, priced=TEA)
        for n, seat in enumerate(where)
    ]


def test_six_seats_with_a_dish_each_are_six_guests():
    assert charged([*opened(), *seats(1, 2, 3, 4, 5)]) == []
    assert charged([*opened(), *seats(1, 2, 3, 4, 5, 6)]) == ["auto_gratuity"]


def test_a_seat_counts_once_and_the_table_and_a_dish_taken_off_count_for_nobody():
    assert charged([*opened(), *seats(1, 1, 2, 2, 6, 6, None, None)]) == []  # two or three guests, one in chair six
    six = [*opened(), *seats(1, 2, 3, 4, 5, 6)]
    assert charged([*six, make_op("void_line", at=30, line_id="S5")]) == []


def test_a_number_somebody_counted_stands_whatever_seats_have_a_dish():
    # five, and six chairs with a plate: the count is a person's word
    ops = [*opened(), *seats(1, 2, 3, 4, 5, 6), make_op("set_field", at=30, guests=5)]
    assert charged(ops) == []


# --- taken off, closed, opened again ----------------------------------------------------------------------


def test_a_gratuity_a_manager_took_off_waits_no_more():
    ops = [*opened(), adj("remove_charge", 2, charge_id="auto_gratuity", approved_by={"id": "s3", "name": "Mike"})]
    told = check(ops)
    assert told["charges"] == [] and stands(told) == "off"


def test_a_check_closed_while_one_waits_closes_without_it():
    state = replay(opened(), "o1")
    assert closing_charges(state, default_rules()) == []
    closed = check([*opened(), make_op("close", at=2, charges=[])])
    assert closed["charges"] == [] and closed["total"] == "10.71" and "charge_table" not in closed
    again = check([*opened(), make_op("close", at=2, charges=[]), make_op("reopen", at=3)])
    assert stands(again) == "waits"


def test_a_check_closed_with_a_gratuity_keeps_it():
    counted = [*opened(), make_op("set_field", at=2, guests=6)]
    rows = closing_charges(replay(counted, "o1"), default_rules())
    assert [row["code"] for row in rows] == ["auto_gratuity"]
    assert charged([*counted, make_op("close", at=3, charges=rows)]) == ["auto_gratuity"]


# --- the order of the stamps --------------------------------------------------------------------------------


def test_the_later_word_stands_whichever_way_round_they_arrive():
    counted = make_op("set_field", at=5, guests=6)
    guess = make_op("set_field", at=3, table="B8", guests=6, guests_guessed=6)
    assert charged([*opened(), guess, counted]) == ["auto_gratuity"]
    assert charged([*opened(), counted, guess]) == ["auto_gratuity"]
    after = make_op("set_field", at=9, table="B8", guests=6, guests_guessed=6)  # a tab moved on, say
    assert charged([*opened(), after, counted]) == []


# --- at the hub's door --------------------------------------------------------------------------------------


def rung(c, **fields):
    ops = [
        payload("a", "create", 0, table="B7", order_type="dine_in", server="Amy", server_id="s1", **fields),
        payload("b", "add_line", 1, line_id="L1", item="Tea", qty=1, priced=TEA),
        payload("c", "add_line", 2, line_id="L2", item="Duck", qty=1, priced=DUCK),
    ]
    answer = c.post("/orders/o1/ops", json=own_dishes(c, ops))
    assert answer.status_code == 202 and answer.json()["refused"] == []


def test_a_service_from_the_tap_to_the_word():
    c = client()
    rung(c, guests=6, guests_guessed=6)
    before = c.get("/orders/o1/check").json()
    assert (before["charges"], before["total"], stands(before)) == ([], "32.11", "waits")
    yes = c.post("/orders/o1/ops", json=[payload("d", "set_field", 3, guests=6, by="Amy", by_id="s1")]).json()
    assert yes["refused"] == []
    after = c.get("/orders/o1/check").json()
    assert [(row["name"], row["amount"]) for row in after["charges"]] == [("Gratuity 18% (party of 6 or more)", "5.40")]
    assert after["total"] == "37.51" and stands(after) == "on"
    # and it comes off as it always did: with a manager, or by counting again
    no = c.post("/orders/o1/ops", json=[payload("e", "remove_charge", 4, charge_id="auto_gratuity")]).json()
    assert no["refused"][0]["problems"][0]["code"] == "needs_approval"
    off = payload("f", "remove_charge", 5, charge_id="auto_gratuity", approval=approval(c))
    assert c.post("/orders/o1/ops", json=[off]).json()["refused"] == []
    assert c.get("/orders/o1/check").json()["total"] == "32.11"


@pytest.mark.parametrize("odd", ["6", 6.0, True, [6], {"n": 6}, "six"])
def test_a_guess_nobody_can_read_is_left_out_and_the_check_opens(odd):
    c = client()
    rung(c, guests=6, guests_guessed=odd)
    assert "guests_guessed" not in c.get("/orders/o1").json()["fields"]
    assert [row["charge_id"] for row in c.get("/orders/o1/check").json()["charges"]] == ["auto_gratuity"]


@pytest.mark.parametrize("odd", ["6", True, [6], {"n": 6}, -4, 1e9, None])
def test_a_log_that_holds_an_odd_guess_still_reads(odd):
    told = check(opened(guessed=odd) if odd is not None else opened(guests_guessed=None, guessed=None))
    assert [row["charge_id"] for row in told["charges"]] in ([], ["auto_gratuity"])


def test_more_guessed_than_there_are_guests_is_nobody_counted():
    assert charged(opened(guests=6, guessed=40)) == []


def test_the_day_counts_no_gratuity_that_waits():
    c = client()
    rung(c, guests=6, guests_guessed=6)
    assert c.post("/orders/o1/ops", json=[payload("z", "close", 9)]).json()["refused"] == []
    day = datetime.fromtimestamp(T0 / 1000, ZoneInfo("America/New_York")).date().isoformat()
    report = c.get("/reports/adjustments", params={"day": day}, headers=office(c)).json()
    assert report["charges"] == [] and report["charge_total"] == "0"


# --- who is told of the guess ---------------------------------------------------------------------------------


def on_the_map(c):
    return c.get("/floor").json()["status"]["B7"][0]


def test_the_floor_map_says_how_many_of_a_tables_guests_nobody_counted():
    c = client()
    rung(c, guests=6, guests_guessed=6)
    assert (on_the_map(c)["guests"], on_the_map(c)["guests_guessed"]) == (6, 6)
    c.post("/orders/o1/ops", json=[payload("d", "set_field", 3, guests=6)])
    assert on_the_map(c)["guests"] == 6 and "guests_guessed" not in on_the_map(c)


def story(c):
    steps = c.get("/orders/o1/history", headers=office(c)).json()["steps"]
    return [step for step in steps if step["what"].startswith("guests")]


def test_the_history_says_who_counted_the_guests():
    c = client()
    rung(c, guests=6, guests_guessed=6)
    c.post("/orders/o1/ops", json=[payload("d", "set_field", 3, guests=6, by="Amy", by_id="s1")])
    assert [(step["what"], step["now"], step["by"]) for step in story(c)] == [("guests_counted", 6, "Amy")]
    c.post("/orders/o1/ops", json=[payload("e", "set_field", 4, guests=6, by="Ben", by_id="s2")])  # said before
    assert len(story(c)) == 1


def test_a_number_that_changes_is_one_step_as_before():
    c = client()
    rung(c, guests=6, guests_guessed=6)
    c.post("/orders/o1/ops", json=[payload("d", "set_field", 3, guests=2, by="Amy", by_id="s1")])
    assert [(step["what"], step["was"], step["now"]) for step in story(c)] == [("guests", 6, 2)]
