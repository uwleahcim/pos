"""Spending points: a guest's points take money off their check (docs/points.md, "Spending points").

Where the owner set what points are worth, the points of the guest whose number is on a check take money
off it, as a discount: a row of the check and the bill, in its history with who put it on and who approved
it, and in every report by its name. Nobody spends until the owner sets a worth; nothing comes off alcoholic
drinks unless the owner says so; and a manager's PIN is asked for unless the owner says otherwise. A guest's
count is read off their checks: what they earned less what the discounts on their checks spend now, so
taking the discount off, voiding the check or taking the number off gives the points back by itself."""

from __future__ import annotations

import json
from datetime import date, datetime, timedelta
from decimal import Decimal

import pytest

from pos.orders.check import POINTS, check_for
from pos.orders.guests import Visit
from pos.orders.points import WORTH_MOST, Points, Rule, Spend, money_of, points_for, tally
from pos.orders.spend import CLOSED, HELD, NO_GUEST, NO_POINTS, NOTHING, OFF, SPENT, spend_ops
from pos.printing.bill import bill_for
from pos.reservations import Reservations
from pos.sync.hlc import HLC
from pos.sync.oplog import Op
from pos.tax import massachusetts
from pos.waitlist import Waitlist

from ..conftest import office
from ..printing.test_bill import paper
from .test_check_guests import check, put_together, type_number
from .test_day import BEER, DSN, EGGROLL, WINGS, Hub, _ids, at
from .test_guest_tags import book_table, seat
from .test_guests import GTC, LINDA, OMAR, TODAY, guest, guests, one
from .test_history import steps
from .test_points import a_year_of_points, another, close, has, looked_up, rules, save
from .test_walk_in_number import WALKER, take_off

LINDAS = 99
"""The points Linda has on the year's hub at a point a dollar (`a_year_of_points`): 17 + 27 + 20 + 22 + 13."""


def spending(worth: str = "10", **more) -> Hub:
    """The year's guests with their points, on a hub where 100 points take `worth` dollars off (ten: a point
    is ten cents), with the book and the waitlist on the test's clock."""
    h = a_year_of_points("1")
    state = h.c.app.state
    state.reservations = Reservations(now_ms=lambda: h.now)
    state.waitlist = Waitlist(now_ms=lambda: h.now)
    save(h, worth=worth, **more)
    return h


def lindas(h: Hub, order_id: str = "w-1", *dishes: dict) -> Decimal:
    """Linda's table: a check with her number typed on it; what it comes to before tax."""
    net = check(h, order_id, "B4", *(dishes or (GTC, EGGROLL)))
    type_number(h, order_id, LINDA, "Linda")
    return net


def pin(h: Hub, order_id: str, digits: str = "9999") -> str:
    """A manager's approval of one discount on this check."""
    answer = h.c.post("/approvals", json={"device": "t1", "pin": digits, "order_id": order_id})
    assert answer.status_code == 200, answer.text
    return answer.json()["approval"]


def send(h: Hub, order_id: str, op_kind: str, /, **data) -> dict:
    """One operation as a screen sends it; the hub's whole answer, refusals and all."""
    h.now += 1_000
    body = {
        "op_id": f"{order_id}-{op_kind}-{next(_ids)}",
        "order_id": order_id,
        "hlc": str(HLC(h.now, next(_ids), "t1")),
        "device": "t1",
        "kind": op_kind,
        "data": data,
    }
    answer = h.c.post(f"/orders/{order_id}/ops", json=[body])
    assert answer.status_code == 202, answer.text
    return answer.json()


def ask(h: Hub, order_id: str, points: int, *, approved: bool = True, ident: str = "pts", **more) -> dict:
    """A screen asks to spend so many points on the check, after a manager's PIN or without one."""
    approval = {"approval": pin(h, order_id)} if approved else {}
    data = {"discount_id": ident, "reason": POINTS, "points": points, "applied_by": "Amy", **approval, **more}
    return send(h, order_id, "discount", **data)


def spend(h: Hub, order_id: str, points: int, **more) -> dict:
    """So many points spent on the check: the row of the check that spends them."""
    answer = ask(h, order_id, points, **more)
    assert answer["refused"] == [], answer
    return row(h, order_id)


def why(answer: dict) -> str:
    """Why the hub refused the one operation it was sent."""
    assert len(answer["refused"]) == 1 and answer["accepted"] == [], answer
    return answer["refused"][0]["problems"][0]["code"]


def row(h: Hub, order_id: str) -> dict | None:
    """The row of the check that spends points, or None."""
    return next((d for d in h.check(order_id)["discounts"] if d["reason"] == POINTS), None)


def can(h: Hub, order_id: str) -> dict:
    answer = h.c.get(f"/orders/{order_id}/points")
    assert answer.status_code == 200, answer.text
    return answer.json()


# --- off until the owner sets what points are worth --------------------------------------------------------------


def test_nobody_spends_a_point_until_the_owner_sets_what_points_are_worth():
    h = a_year_of_points("1")
    told = rules(h)
    assert told["spend"] == {"on": False, "worth": "0", "alcohol": False, "pin": True}
    assert (told["spend_by"], told["spend_since"], told["worth_most"]) == ("", None, "100")
    lindas(h)
    money = h.check("w-1")
    asked = can(h, "w-1")
    assert (asked["on"], asked["why"], asked["most"], asked["spent"]) == (
        False,
        OFF,
        {"points": 0, "amount": "0.00"},
        None,
    )
    assert why(ask(h, "w-1", 50)) == OFF
    assert h.check("w-1") == money and has(h, LINDA) == LINDAS
    # and what the hub keeps is what it always kept, until somebody sets a worth
    assert "spend" not in h.c.app.state.settings.get("points")


def test_what_points_are_worth_is_a_managers_to_set_and_moves_no_point_earned():
    h = a_year_of_points("1")
    was = rules(h)
    assert h.c.put("/settings/points", json={"worth": "5"}).status_code == 401
    assert rules(h)["spend"]["on"] is False
    told = save(h, worth="5.00")
    assert told["spend"] == {"on": True, "worth": "5", "alcohol": False, "pin": True}
    assert (told["spend_by"], told["spend_since"]) == ("Mike", "2026-11-16")
    # nothing about earning moved: the same rules since the same day, and no version before them
    for name in ("on", "per_dollar", "from", "by", "since", "earlier", "days", "alcohol"):
        assert told[name] == was[name], name
    assert has(h, LINDA) == LINDAS
    # each switch by itself, the rest staying as it was
    assert save(h, spend_alcohol=True)["spend"] == {"on": True, "worth": "5", "alcohol": True, "pin": True}
    assert save(h, spend_pin=False)["spend"] == {"on": True, "worth": "5", "alcohol": True, "pin": False}
    assert save(h, per_dollar="2")["spend"] == {"on": True, "worth": "5", "alcohol": True, "pin": False}
    # 0 turns spending off again, and the guest list is told the same rules
    assert save(h, worth="0")["spend"]["on"] is False
    assert guests(h)["points"]["spend"] == {"on": False, "worth": "0", "alcohol": True, "pin": False}


@pytest.mark.parametrize("worth", ["-1", "abc", "100.01", "1.234", "101"])
def test_a_worth_that_is_none_is_refused_and_nothing_is_saved(worth):
    h = a_year_of_points("1")
    answer = h.c.put("/settings/points", json={"worth": worth}, headers=h.manager())
    assert answer.status_code == 422 and answer.json()["detail"]["error"] == "bad_value", answer.text
    assert rules(h)["spend"]["on"] is False


def test_the_sums_of_a_worth():
    assert WORTH_MOST == 100
    five = Spend(worth=Decimal(5))
    assert (five.amount_of(100), five.amount_of(1), five.amount_of(19), five.amount_of(0)) == (
        Decimal("5.00"),
        Decimal("0.05"),
        Decimal("0.95"),
        0,
    )
    # a point worth less than a cent: what points take off is rounded down, what an amount costs up
    half = Decimal("0.5")
    assert (money_of(1, half), money_of(3, half), money_of(200, half)) == (0, Decimal("0.01"), Decimal("1.00"))
    assert (points_for(Decimal("0.01"), half), points_for(Decimal("1.00"), half)) == (2, 200)
    assert points_for(Decimal("3.50"), Decimal(10)) == 35 and points_for(Decimal("3.51"), Decimal(10)) == 36
    assert points_for(Decimal("5.00"), Decimal(0)) == 0 and money_of(50, Decimal(0)) == 0
    # the fewest points that pay an amount always pay it
    for cents in range(1, 400):
        amount = Decimal(cents) / 100
        for worth in (Decimal("0.5"), Decimal("3.33"), Decimal(5), Decimal(100)):
            assert money_of(points_for(amount, worth), worth) >= amount


# --- spending ------------------------------------------------------------------------------------------------------


def test_a_guests_points_take_money_off_their_check_as_a_discount():
    h = spending()
    net = lindas(h)  # General Tso's and an egg roll: 17.45
    assert net == Decimal("17.45")
    asked = can(h, "w-1")
    assert (asked["on"], asked["worth"], asked["pin"], asked["alcohol"]) == (True, "10", True, False)
    assert (asked["guest"], asked["points"], asked["why"]) == (True, LINDAS, "")
    assert asked["most"] == {"points": LINDAS, "amount": "9.90"} and asked["spent"] is None
    before = h.check("w-1")
    took = spend(h, "w-1", 50)
    assert (took["name"], took["kind"], took["value"], took["amount"], took["points"]) == (
        "Points",
        "amount",
        "5.00",
        "5.00",
        50,
    )
    assert (took["applied_by"], took["approved_by"]) == ("Amy", {"staff_id": "s3", "name": "Mike"})
    after = h.check("w-1")
    # a discount in every sense: the dishes are sold at their price, the points come off before the tax
    assert (after["subtotal"], after["discount_total"]) == (before["subtotal"], "5.00")
    assert Decimal(after["tax"]) == Decimal("0.87") and Decimal(before["tax"]) == Decimal("1.22")
    assert Decimal(after["total"]) == Decimal("17.45") - 5 + Decimal("0.87")
    assert [line["net"] for line in after["lines"]] == ["9.95", "2.50"]  # off every dish by what it is worth
    # the points are spent at once, on an open check
    assert has(h, LINDA) == LINDAS - 50 and looked_up(h, LINDA)["points"] == LINDAS - 50
    asked = can(h, "w-1")
    assert (asked["points"], asked["why"]) == (LINDAS - 50, SPENT)
    assert asked["spent"] == {"discount_id": "pts", "points": 50, "amount": "5.00"}
    assert asked["most"] == {"points": 0, "amount": "0.00"}


def test_the_guest_list_says_what_a_guest_spent_and_counts_the_money_as_a_discount():
    h = spending()
    was = guest(guests(h), LINDA)
    assert (was["points"], was["points_spent"]) == (LINDAS, 0)
    net = lindas(h)
    spend(h, "w-1", 50)
    report = guests(h)
    linda = guest(report, LINDA)
    assert (linda["points"], linda["points_spent"]) == (LINDAS - 50, 50)
    assert Decimal(linda["spent"]) == Decimal(was["spent"]) + net - 5  # the money, less the discount
    assert report["totals"]["points_spent"] == 50
    visit = one(h, LINDA)["latest"][0]
    assert (visit["order_id"], visit["points_spent"], Decimal(visit["net"])) == ("w-1", 50, net - 5)
    assert all(row["points_spent"] == 0 for row in report["guests"] if row["phone"] != LINDA)


def test_a_check_earns_on_what_is_left_after_the_points_once_it_is_closed():
    h = spending()
    lindas(h)
    spend(h, "w-1", 50)
    close(h, "w-1")
    # 17.45 less 5.00 of points: 12.45, a point a dollar
    assert has(h, LINDA) == LINDAS - 50 + 12
    visit = one(h, LINDA)["latest"][0]
    assert (visit["points"], visit["points_spent"]) == (12, 50)


def test_the_hub_says_what_the_points_take_off_whatever_a_screen_says():
    h = spending()
    lindas(h)
    took = spend(h, "w-1", 50, kind="comp", value="500.00", worth="100", guest=OMAR, not_on=[], line_id="L1")
    assert (took["kind"], took["value"], took["amount"], took["points"], took["line_id"]) == (
        "amount",
        "5.00",
        "5.00",
        50,
        None,
    )
    put_on = h.store.view("w-1").discounts["pts"]
    assert (put_on.guest, put_on.worth, put_on.not_on, put_on.points) == (LINDA, "10", ("alcohol",), 50)
    assert has(h, LINDA) == LINDAS - 50 and has(h, OMAR) == 128
    # a screen is told how many points and never whose: that is the number on the check
    said = h.c.get("/orders/w-1").json()["discounts"]["pts"]
    assert said["points"] == 50 and "guest" not in said
    assert LINDA not in json.dumps(can(h, "w-1"))


def test_points_are_trimmed_to_what_the_check_takes_so_none_is_spent_on_nothing():
    h = spending()
    lindas(h, "w-1", EGGROLL)  # 3.50
    assert can(h, "w-1")["most"] == {"points": 35, "amount": "3.50"}
    took = spend(h, "w-1", LINDAS)
    assert (took["value"], took["amount"], took["points"]) == ("3.50", "3.50", 35)
    assert has(h, LINDA) == LINDAS - 35
    assert Decimal(h.check("w-1")["total"]) == 0


def test_a_point_worth_less_than_a_cent_spends_whole_cents():
    h = spending("0.5")  # 200 points a dollar
    lindas(h)
    assert can(h, "w-1")["most"] == {"points": 98, "amount": "0.49"}  # 99 points are 49.5 cents
    took = spend(h, "w-1", LINDAS)
    assert (took["amount"], took["points"]) == ("0.49", 98)
    assert has(h, LINDA) == 1


# --- who may, and what the hub refuses ---------------------------------------------------------------------------


def test_spending_asks_for_a_managers_pin_unless_the_owner_says_otherwise():
    h = spending()
    lindas(h)
    assert why(ask(h, "w-1", 50, approved=False)) == "needs_approval"
    # a server's PIN approves no discount, and one for another check is none for this one
    assert h.c.post("/approvals", json={"device": "t1", "pin": "1111", "order_id": "w-1"}).status_code == 403
    check(h, "w-2", "B5", WINGS)
    other = pin(h, "w-2")
    assert (
        why(send(h, "w-1", "discount", discount_id="p", reason=POINTS, points=50, approval=other)) == "needs_approval"
    )
    assert row(h, "w-1") is None and has(h, LINDA) == LINDAS
    save(h, spend_pin=False)
    assert can(h, "w-1")["pin"] is False
    took = spend(h, "w-1", 50, approved=False)
    assert (took["amount"], took["approved_by"], took["applied_by"]) == ("5.00", None, "Amy")


def test_what_the_hub_refuses():
    h = spending()
    check(h, "w-1", "B4", GTC)
    # no number on the check: nobody's points
    assert can(h, "w-1")["why"] == NO_GUEST and why(ask(h, "w-1", 50)) == NO_GUEST
    # a guest with no points
    type_number(h, "w-1", WALKER, "Dana")
    assert (can(h, "w-1")["points"], can(h, "w-1")["why"]) == (0, NO_POINTS)
    assert why(ask(h, "w-1", 50)) == NO_POINTS
    # more than they have
    type_number(h, "w-1", LINDA, "Linda")
    refused = ask(h, "w-1", LINDAS + 1)
    assert why(refused) == "not_enough" and "99 points" in refused["refused"][0]["problems"][0]["message"]
    # no points said, or none that are a count
    for points in (0, -5, "50", 2.5, True, None):
        assert why(ask(h, "w-1", points)) == "bad_value", points
    assert why(send(h, "w-1", "discount", reason=POINTS, points=50, approval=pin(h, "w-1"))) == "bad_request"
    # one discount of points a check
    spend(h, "w-1", 20)
    assert why(ask(h, "w-1", 20, ident="more")) == SPENT
    assert has(h, LINDA) == LINDAS - 20
    # a closed check
    lindas(h, "w-2", WINGS)
    close(h, "w-2")
    assert can(h, "w-2")["why"] == CLOSED and why(ask(h, "w-2", 20)) == CLOSED
    # and no reason of the list: a screen is not offered points among the reasons
    assert all(rule["code"] != POINTS for rule in h.c.get("/pricing/rules").json()["discounts"])


def test_a_guests_points_cannot_be_spent_twice():
    h = spending()
    lindas(h, "w-1", GTC)
    lindas(h, "w-2", GTC)
    spend(h, "w-1", LINDAS)
    assert has(h, LINDA) == 0
    assert can(h, "w-2")["why"] == NO_POINTS and why(ask(h, "w-2", 1)) == NO_POINTS
    assert row(h, "w-2") is None


def test_one_batch_cannot_spend_a_guests_points_on_two_checks():
    """The hub judges a batch against the points as they stood before it: the ones its own earlier
    operations spent are counted off, so two checks in one batch cannot both have them all."""
    h = spending()
    lindas(h, "w-1", GTC)
    lindas(h, "w-2", GTC)
    state = h.c.app.state

    def all_of_them(order_id: str) -> Op:
        data = {"discount_id": "pts", "reason": POINTS, "points": LINDAS, "applied_by": "Amy"}
        stamp = HLC(h.now + 1_000, next(_ids), "t1")
        return Op(f"{order_id}-pts", order_id, stamp, "t1", "discount", {**data, "approval": pin(h, order_id)})

    kept, refused = spend_ops(
        lambda: Points.of(state.settings.get("points")),
        state.points_of,
        state.taxes,
        state.pricing,
        state.tokens,
        state.store,
        [all_of_them("w-1"), all_of_them("w-2")],
    )
    assert [(op.order_id, op.data["points"]) for op in kept] == [("w-1", LINDAS)]
    assert [(r["op_id"], r["problems"][0]["code"]) for r in refused] == [("w-2-pts", NO_POINTS)]


def test_a_seated_partys_points_are_spent_once_their_number_is_typed_on_the_check():
    h = spending()
    net = check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Linda P.", "+1 (781) 555-0101")["booking"], "t-1")
    # she sits there with her points, but nobody's points are spent on the word of a name
    assert h.c.get("/orders/t-1/seated").json()["parties"][0]["points"] == LINDAS
    assert can(h, "t-1")["why"] == NO_GUEST and why(ask(h, "t-1", 50)) == NO_GUEST
    type_number(h, "t-1", LINDA, "Linda")
    assert spend(h, "t-1", 50)["amount"] == "5.00"
    assert has(h, LINDA) == LINDAS - 50
    assert Decimal(guest(guests(h), LINDA)["spent"]) >= net - 5


# --- alcoholic drinks ------------------------------------------------------------------------------------------------


def test_points_take_nothing_off_alcoholic_drinks_unless_the_owner_says_so():
    h = spending()
    lindas(h, "w-1", BEER)  # a beer alone: 6.50
    assert can(h, "w-1")["why"] == NOTHING
    refused = ask(h, "w-1", 50)
    assert why(refused) == NOTHING and "alcoholic drinks" in refused["refused"][0]["problems"][0]["message"]
    drinks_tax = Decimal(h.check("w-1")["tax"])
    # an egg roll beside it: the points pay for the egg roll, and not a cent of the beer
    h.ring("w-1", "L2", EGGROLL, h.now + 1)
    assert can(h, "w-1")["most"] == {"points": 35, "amount": "3.50"}
    took = spend(h, "w-1", LINDAS)
    assert (took["amount"], took["points"]) == ("3.50", 35)
    money = h.check("w-1")
    assert {line["name"]: line["net"] for line in money["lines"]} == {"Tsingtao": "6.50", "Egg roll": "0.00"}
    assert Decimal(money["tax"]) == drinks_tax and Decimal(money["total"]) == Decimal("6.50") + drinks_tax
    # the owner says drinks count: from now on, for the points spent from now
    save(h, spend_alcohol=True)
    assert row(h, "w-1")["amount"] == "3.50"  # the discount already there keeps what it took off
    lindas(h, "w-2", BEER)
    assert can(h, "w-2")["most"] == {"points": 64, "amount": "6.40"}  # what she has left
    assert spend(h, "w-2", 64)["amount"] == "6.40"
    assert h.store.view("w-2").discounts["pts"].not_on == ()


def test_with_drinks_left_out_the_food_earns_on_what_the_points_left_of_it():
    h = spending()
    lindas(h, "w-1", GTC, BEER)  # 13.95 of food, 6.50 of beer
    spend(h, "w-1", 50)  # 5.00 off the food
    close(h, "w-1")
    # drinks do not earn (as it is until the owner says so): 13.95 less 5.00 is 8.95 of food
    visit = one(h, LINDA)["latest"][0]
    assert (visit["points"], visit["points_spent"]) == (8, 50)
    assert has(h, LINDA) == LINDAS - 50 + 8


# --- with other discounts ---------------------------------------------------------------------------------------------


def test_points_go_with_any_other_discount_and_come_off_last():
    h = spending()
    lindas(h)  # 17.45
    spend(h, "w-1", LINDAS)  # 9.90
    # a loyalty reward on top: neither stops the other, and the percentage is of the dishes
    h.op("w-1", "discount", h.now + 1, discount_id="d1", reason="loyalty", kind="percent", value="20")
    rows = h.check("w-1")["discounts"]
    assert [(d["name"], d["amount"]) for d in rows] == [("Loyalty reward", "3.49"), ("Points", "9.90")]
    assert h.check("w-1")["discount_total"] == "13.39" and has(h, LINDA) == 0
    # a comp of the General Tso's: the points pay what is left of the check, and spend no more than that
    h.op("w-1", "remove_discount", h.now + 1, discount_id="d1")
    comp = {"discount_id": "d2", "reason": "comp", "kind": "comp", "line_id": "L1", "approval": pin(h, "w-1")}
    assert send(h, "w-1", "discount", **comp)["refused"] == []
    rows = h.check("w-1")["discounts"]
    assert [(d["name"], d["amount"]) for d in rows] == [("Manager comp", "13.95"), ("Points", "3.50")]
    # held as given while the check is open; closed, the points that paid the 3.50 are spent
    assert row(h, "w-1")["points"] == LINDAS and has(h, LINDA) == 0
    close(h, "w-1")
    assert row(h, "w-1")["points"] == 35 and has(h, LINDA) == LINDAS - 35
    assert Decimal(h.check("w-1")["total"]) == 0


def test_another_discount_is_judged_as_if_the_points_were_not_there():
    h = spending()
    lindas(h)
    h.op("w-1", "discount", h.now + 1, discount_id="d1", reason="loyalty", kind="percent", value="10")
    spend(h, "w-1", 50)
    # two of the list's reasons still do not stack on each other
    again = send(h, "w-1", "discount", discount_id="d3", reason="loyalty", kind="percent", value="10")
    assert why(again) == "no_stacking"


# --- the points come back ---------------------------------------------------------------------------------------------


def test_points_taken_off_the_check_are_the_guests_again():
    h = spending()
    lindas(h)
    money = h.check("w-1")
    spend(h, "w-1", 50)
    h.op("w-1", "remove_discount", h.now + 1, discount_id="pts")
    assert row(h, "w-1") is None and has(h, LINDA) == LINDAS
    assert h.check("w-1")["total"] == money["total"]
    assert guest(guests(h), LINDA)["points_spent"] == 0
    # and can be spent again, on this check or another
    assert spend(h, "w-1", 30, ident="again")["amount"] == "3.00"
    assert has(h, LINDA) == LINDAS - 30


def test_a_voided_check_spends_nothing():
    h = spending()
    lindas(h)
    spend(h, "w-1", 50)
    h.op("w-1", "void_order", h.now + 1, reason="left")
    assert has(h, LINDA) == LINDAS and guest(guests(h), LINDA)["points_spent"] == 0


def test_an_open_check_holds_its_points_and_a_closed_one_spends_what_it_took_off():
    h = spending()
    lindas(h)  # General Tso's 13.95, an egg roll 3.50
    spend(h, "w-1", LINDAS)  # 9.90
    h.op("w-1", "void_line", h.now + 1, line_id="L1", by="Amy", by_id="s1")  # the General Tso's comes off
    took = row(h, "w-1")
    # it takes less off, and holds every point it was given while the check is open
    assert (took["value"], took["amount"], took["points"]) == ("9.90", "3.50", LINDAS)
    assert has(h, LINDA) == 0 and can(h, "w-1")["spent"]["points"] == LINDAS
    # so they are not spent on another check meanwhile, and here again when the dish is rung in again
    check(h, "w-2", "B5", WINGS)
    type_number(h, "w-2", LINDA, "Linda")
    assert can(h, "w-2")["why"] == NO_POINTS and why(ask(h, "w-2", 10, ident="p2")) == NO_POINTS
    h.ring("w-1", "L3", GTC, h.now + 1)
    assert (row(h, "w-1")["amount"], row(h, "w-1")["points"]) == ("9.90", LINDAS)
    # closed with less on it than the points were given for: the fewest that pay what came off are spent,
    # and the rest are hers again
    h.op("w-1", "void_line", h.now + 1, line_id="L3", by="Amy", by_id="s1")
    close(h, "w-1")
    took = row(h, "w-1")
    assert (took["amount"], took["points"]) == ("3.50", 35)
    assert has(h, LINDA) == LINDAS - 35  # and nothing earned: the points paid for all of it
    assert spend(h, "w-2", 10, ident="p2")["amount"] == "1.00"
    # reopened, it holds what it was given again
    h.op("w-1", "reopen", h.now + 1)
    assert row(h, "w-1")["points"] == LINDAS


def test_the_number_stays_on_a_check_that_spends_its_points():
    h = spending()
    lindas(h)
    spend(h, "w-1", 50)
    # taken off, or another guest's typed over it: refused, so nobody frees points to spend them twice
    for other in (None, "", OMAR):
        answer = send(h, "w-1", "set_field", phone=other, customer_name="Omar" if other else None)
        assert why(answer) == HELD
        assert "Take the points off first" in answer["refused"][0]["problems"][0]["message"]
    assert row(h, "w-1")["amount"] == "5.00" and has(h, LINDA) == LINDAS - 50
    assert h.store.view("w-1").fields["phone"] == LINDA
    # the same number written another way, or the name alone, is no change
    assert send(h, "w-1", "set_field", phone="+1 (781) 555-0101", customer_name="Linda C.")["refused"] == []
    assert send(h, "w-1", "set_field", customer_name="Linda Chen")["refused"] == []
    assert row(h, "w-1")["amount"] == "5.00"
    # the points taken off first, the number changes like any other
    h.op("w-1", "remove_discount", h.now + 1, discount_id="pts")
    take_off(h, "w-1")
    type_number(h, "w-1", OMAR, "Omar")
    assert (has(h, LINDA), has(h, OMAR)) == (LINDAS, 128) and can(h, "w-1")["why"] == ""
    # a check that spends no points changes its number as it always did
    lindas(h, "w-3")
    take_off(h, "w-3")


def test_points_pay_for_nobody_whose_number_is_not_on_the_check():
    """A number changed where no hub judged it (an operation that arrives from another hub's log): the
    points are no row of the check and take nothing, and they are the guest's again."""
    h = spending()
    lindas(h)
    money = h.check("w-1")
    spend(h, "w-1", 50)

    def arrives(**fields) -> None:
        h.now += 1_000
        stamp = HLC(h.now, next(_ids), "hub2")
        h.store.append([Op(f"w-1-number-{next(_ids)}", "w-1", stamp, "hub2", "set_field", fields)])

    arrives(phone=None, customer_name=None)
    assert row(h, "w-1") is None and h.check("w-1") == money  # no row, nothing off the total
    assert has(h, LINDA) == LINDAS
    # another guest's number on it: Linda's points pay for nobody else, and Omar's are untouched
    arrives(phone=OMAR, customer_name="Omar")
    assert row(h, "w-1") is None and (has(h, LINDA), has(h, OMAR)) == (LINDAS, 128)
    assert can(h, "w-1")["why"] == "" and can(h, "w-1")["spent"] is None
    # hers again: the discount stands as it was given
    arrives(phone="+1 781 555 0101", customer_name="Linda")
    assert row(h, "w-1")["amount"] == "5.00" and has(h, LINDA) == LINDAS - 50


def test_two_tables_put_together_give_the_points_of_the_emptied_check_back():
    h = spending()
    lindas(h, "w-1", GTC)
    spend(h, "w-1", 50)
    check(h, "w-2", "B5", WINGS)
    put_together(h, "w-1", "w-2", 1)
    assert has(h, LINDA) == LINDAS and row(h, "w-2") is None
    assert Decimal(h.check("w-2")["discount_total"]) == 0


# --- every report shows it --------------------------------------------------------------------------------------------


def test_every_report_shows_the_points_as_a_discount_and_no_sale_is_hidden():
    h = spending()
    before = h.report()
    net = lindas(h)
    spend(h, "w-1", 50)
    close(h, "w-1")
    report = h.report()
    sales, was = report["sales"], before["sales"]
    # the dishes are sold at their price: the points are in the discounts, by name
    assert Decimal(sales["gross"]) == Decimal(was["gross"]) + net
    assert Decimal(sales["discounts"]) == Decimal(was["discounts"]) + 5
    assert Decimal(sales["net"]) == Decimal(was["net"]) + net - 5
    assert [(d["name"], d["amount"]) for d in report["discounts"] if d["name"] == "Points"] == [("Points", "5.00")]
    # the adjustments report: by reason, by who put it on and by who approved it
    told = h.c.get("/reports/adjustments", headers=office(h.c)).json()
    points = [d for d in told["discounts"] if d["reason"] == POINTS]
    assert [(d["order_id"], d["name"], d["amount"], d["points"]) for d in points] == [("w-1", "Points", "5.00", 50)]
    assert {"key": POINTS, "amount": "5.00"} in told["by_reason"]
    assert {"key": "Mike", "amount": "5.00"} in told["by_approver"]
    # the sales over a span of days
    day = TODAY.isoformat()
    span = h.c.get("/reports/sales", params={"from": day, "to": day}, headers=h.manager()).json()["span"]
    assert Decimal(span["sales"]["gross"]) - Decimal(span["sales"]["net"]) == Decimal(sales["discounts"])


def test_the_bill_and_the_checks_history_say_the_points():
    h = spending()
    lindas(h)
    spend(h, "w-1", 50)
    state = h.store.view("w-1")
    bill = paper(bill_for(check_for(state, massachusetts()), state.fields, at=datetime(2026, 11, 16, 21, 5)))
    assert any(line.startswith("Points") and line.endswith("-5.00") for line in bill), bill
    assert "0101" not in " ".join(bill)  # and not whose
    h.op("w-1", "remove_discount", h.now + 1, discount_id="pts", by="Amy", by_id="s1")
    told = [step for step in steps(h, "w-1") if step["what"] in ("discount", "discount_removed")]
    assert [(step["what"], step["name"], step["points"]) for step in told] == [
        ("discount", "Points", 50),
        ("discount_removed", "Points", 50),
    ]
    assert (told[0]["kind"], told[0]["value"], told[0]["dish"]) == ("amount", "5.00", None)


def test_a_table_on_several_checks_still_adds_up():
    h = spending()
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**WINGS, "qty": 1})
    type_number(h, "w-1", LINDA, "Linda")
    spend(h, "w-1", 50)
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    money = h.check("w-1")
    assert len(money["checks"]) == 2
    assert sum(Decimal(part["total"]) for part in money["checks"]) == Decimal(money["total"])
    assert sum(Decimal(part["discount_total"]) for part in money["checks"]) == Decimal("5.00")


# --- the count --------------------------------------------------------------------------------------------------------


def visit(order_id: str, day: date, net: str, *, spent: int = 0, spent_day: date | None = None, **more) -> Visit:
    """A closed check of Linda's that came to `net`, on which she spent so many points."""
    made = {"closed": True, "spent": spent, "spender": LINDA if spent else "", "spent_day": spent_day, **more}
    return Visit(LINDA, order_id, None, day, 0, Decimal(net), "Linda", "takeout", (), **made)


def a_point_a_dollar(days: int = 365) -> Points:
    return Points((Rule(TODAY - timedelta(days=400), Decimal(1)),), days)


def test_points_spent_come_off_the_oldest_points_first():
    old, new = TODAY - timedelta(days=300), TODAY - timedelta(days=10)
    rules = a_point_a_dollar()
    earned = [visit("a", old, "10.00"), visit("b", new, "20.00")]
    assert tally(earned, rules, TODAY).points == 30
    # 15 spent five days ago: the ten that run out soonest, and five of the twenty
    counted = tally([*earned, visit("c", TODAY - timedelta(days=5), "0.00", spent=15)], rules, TODAY)
    assert (counted.points, counted.spent) == (15, 15)
    assert counted.next() == {"points": 15, "until": (new + timedelta(days=364)).isoformat()}
    # the order the visits are read in changes nothing
    again = tally([visit("c", TODAY - timedelta(days=5), "0.00", spent=15), *reversed(earned)], rules, TODAY)
    assert (again.points, again.next()) == (counted.points, counted.next())


def test_points_that_had_run_out_by_then_pay_for_nothing():
    rules = a_point_a_dollar(30)
    earned = [visit("a", TODAY - timedelta(days=40), "10.00"), visit("b", TODAY - timedelta(days=5), "20.00")]
    assert tally(earned, rules, TODAY).points == 20  # the ten of forty days ago are gone
    counted = tally([*earned, visit("c", TODAY - timedelta(days=3), "0.00", spent=15)], rules, TODAY)
    assert (counted.points, counted.spent) == (5, 15)


def test_a_count_never_goes_below_nothing():
    rules = a_point_a_dollar()
    earned = [visit("a", TODAY - timedelta(days=5), "20.00")]
    # more spent than there is (the check that earned the rest was voided since): what there is, and no debt
    counted = tally([*earned, visit("c", TODAY - timedelta(days=3), "0.00", spent=50)], rules, TODAY)
    assert (counted.points, counted.spent) == (0, 20)
    # points earned after the spending are not what was spent
    early = tally([*earned, visit("c", TODAY - timedelta(days=9), "0.00", spent=5)], rules, TODAY)
    assert (early.points, early.spent) == (20, 0)


def test_points_spent_on_somebody_elses_number_are_not_this_guests():
    rules = a_point_a_dollar()
    earned = [visit("a", TODAY - timedelta(days=5), "20.00")]
    other = visit("c", TODAY - timedelta(days=3), "0.00", spent=15)._replace(spender=OMAR)
    assert tally([*earned, other], rules, TODAY).points == 20


def test_points_spent_on_an_order_for_a_day_still_to_come_are_spent_now():
    h = spending()
    next_week = at(18, day=23)
    another(h, "f1", h.now, GTC, promised_at=next_week)
    assert spend(h, "f1", 50)["amount"] == "5.00"
    # the order is no visit until its day, but the points are spent: on her row, and for the next check
    assert has(h, LINDA) == LINDAS - 50 and looked_up(h, LINDA)["points"] == LINDAS - 50
    assert all(row["order_id"] != "f1" for row in one(h, LINDA)["latest"])
    lindas(h, "w-1", GTC)
    assert can(h, "w-1")["most"] == {"points": LINDAS - 50, "amount": "4.90"}


# --- in PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_points_are_spent_from_postgres_too():
    import psycopg

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = Hub(now=at(18, day=10), postgres=DSN)
    try:
        save(h, per_dollar="1", worth="10")
        another(h, "l1", at(18, day=10), GTC, (EGGROLL, 2))  # 20.95: 20 points
        close(h, "l1")
        h.now = at(21)
        assert has(h, LINDA) == 20
        lindas(h)
        assert can(h, "w-1")["most"] == {"points": 20, "amount": "2.00"}
        assert spend(h, "w-1", 15)["amount"] == "1.50"
        assert has(h, LINDA) == 5 and guest(guests(h), LINDA)["points_spent"] == 15
        # the number stays on a check that spends its points; the row taken off, they are hers again
        assert why(send(h, "w-1", "set_field", phone=None, customer_name=None)) == HELD
        h.op("w-1", "remove_discount", h.now + 1, discount_id="pts")
        assert has(h, LINDA) == 20 and row(h, "w-1") is None
        take_off(h, "w-1")
    finally:
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
