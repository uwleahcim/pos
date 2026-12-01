"""A dish for points: a guest trades points for one of a dish the owner chose (docs/points.md, "A free dish
for points").

The owner lists dishes under Location › Points with what one of each costs in points; none until then. A
guest whose number is on a check and who has that many points has one of the dish for them: a discount
called Points on that dish, in the check, the bill, the history and every report, so no sale is hidden. No
alcoholic drink unless the owner says points pay for those, and a manager's PIN unless the owner says
otherwise. The points are the guest's again when the trade is taken off, the dish leaves the check or the
check is voided."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal

import pytest

from pos.orders.check import POINTS, check_for
from pos.orders.points import REWARD_POINTS_MOST, REWARDS_MOST, Points, Reward
from pos.orders.rewards import (
    CLOSED,
    DRINK,
    FREE,
    HAD,
    MOVED,
    NO_GUEST,
    NONE,
    NOT_IT,
    SHORT,
    UNKNOWN,
    gone,
    listed,
    named,
)
from pos.orders.spend import HELD, SPENT
from pos.printing.bill import bill_for
from pos.sync.hlc import HLC
from pos.tax import massachusetts

from ..conftest import office
from ..printing.test_bill import paper
from .test_check_guests import check, type_number
from .test_day import BEER, DSN, EGGROLL, SPRING, WINGS, Hub, _ids, at
from .test_guests import GTC, LINDA, OMAR, PRIYA, TODAY, guest, guests
from .test_history import steps
from .test_points import a_year_of_points, another, close, has, put, rules, save
from .test_spend_points import LINDAS, can, lindas, pin, row, send, spend, spending, why

QUART = {"variant_id": "GTC:quart", "entry_id": "dinner:87"}  # 24.95
ROLLS = {"item": "SPRINGROLL", "points": 60}
A_QUART = {"item": "GTC", "variant": "GTC:quart", "points": 90}
EGGS = {"item": "EGGROLL", "points": 60}
A_BEER = {"item": "TSINGTAO", "points": 80}


def trading(*dishes: dict, **more) -> Hub:
    """The year's guests with their points (Linda has 99), on a hub where these dishes can be had for points
    (spring rolls for 60 and a quart of General Tso's for 90 unless said) and points are worth no money."""
    h = a_year_of_points("1")
    save(h, rewards=list(dishes or (ROLLS, A_QUART)), **more)
    return h


def table(h: Hub, order_id: str = "w-1", *dishes: dict) -> Decimal:
    """Linda's table with a General Tso's, an egg roll and spring rolls on it unless said: 20.70."""
    return lindas(h, order_id, *(dishes or (GTC, EGGROLL, SPRING)))


def offer(h: Hub, order_id: str = "w-1") -> dict:
    """What a screen is told about dishes for points on this check."""
    return can(h, order_id)["rewards"]


def ask(h: Hub, order_id: str, reward: str, line_id: str, *, approved: bool = True, **more) -> dict:
    """A screen asks to trade points for the dish on this line, after a manager's PIN or without one."""
    approval = {"approval": pin(h, order_id)} if approved else {}
    data = {"discount_id": f"r-{line_id}", "reason": POINTS, "reward": reward, "line_id": line_id, "applied_by": "Amy"}
    return send(h, order_id, "discount", **{**data, **approval, **more})


def had(h: Hub, order_id: str, line_id: str) -> dict | None:
    """The row of the check that trades points for the dish on this line, or None."""
    rows = h.check(order_id)["discounts"]
    return next((d for d in rows if d.get("reward") and d["line_id"] == line_id), None)


def trade(h: Hub, order_id: str, reward: str, line_id: str, **more) -> dict:
    """Points traded for the dish on this line: the row of the check."""
    answer = ask(h, order_id, reward, line_id, **more)
    assert answer["refused"] == [], answer
    row = had(h, order_id, line_id)
    assert row is not None
    return row


def batch(h: Hub, order_id: str, *ops: tuple[str, dict]) -> dict:
    """Several operations in one go, as a screen back from an outage sends them."""
    h.now += 1_000
    body = [
        {
            "op_id": f"{order_id}-{kind}-{next(_ids)}",
            "order_id": order_id,
            "hlc": str(HLC(h.now + n, next(_ids), "t1")),
            "device": "t1",
            "kind": kind,
            "data": data,
        }
        for n, (kind, data) in enumerate(ops)
    ]
    answer = h.c.post(f"/orders/{order_id}/ops", json=body)
    assert answer.status_code == 202, answer.text
    return answer.json()


def codes(answer: dict) -> list[str]:
    return [refusal["problems"][0]["code"] for refusal in answer["refused"]]


# --- the list ---------------------------------------------------------------------------------------------------------


def test_no_dish_is_had_for_points_until_the_owner_lists_one():
    h = spending()  # points are worth money here, and still no dish is to be had for them
    told = rules(h)
    assert told["rewards"] == [] and (told["rewards_most"], told["reward_points_most"]) == (30, 100_000)
    assert (REWARDS_MOST, REWARD_POINTS_MOST) == (30, 100_000)
    table(h)
    money = h.check("w-1")
    asked = offer(h)
    assert (asked["on"], asked["why"], asked["listed"], asked["lines"], asked["had"]) == (False, NONE, [], [], [])
    assert why(ask(h, "w-1", "SPRINGROLL", "L3")) == NONE
    assert h.check("w-1") == money and has(h, LINDA) == LINDAS
    # and what the hub keeps is what it always kept, until somebody lists a dish
    assert "rewards" not in h.c.app.state.settings.get("points")


def test_the_list_is_a_managers_to_save_and_is_saved_whole():
    h = a_year_of_points("1")
    was = rules(h)
    assert h.c.put("/settings/points", json={"rewards": [ROLLS]}).status_code == 401
    assert rules(h)["rewards"] == []
    told = save(h, rewards=[ROLLS, A_QUART])
    assert told["rewards"] == [
        {
            "id": "SPRINGROLL",
            "item": "SPRINGROLL",
            "variant": "",
            "points": 60,
            "name": "Spring roll",
            "size": "",
            "gone": False,
            "barred": False,
        },
        {
            "id": "GTC:quart",
            "item": "GTC",
            "variant": "GTC:quart",
            "points": 90,
            "name": "General Tso's Chicken",
            "size": "Quart",
            "gone": False,
            "barred": False,
        },
    ]
    assert rules(h)["rewards"] == told["rewards"]
    # nothing else of the rules moved, and no point either
    for name in ("on", "per_dollar", "from", "by", "since", "earlier", "days", "alcohol", "spend", "on_bill"):
        assert told[name] == was[name], name
    assert has(h, LINDA) == LINDAS
    # a save that says nothing of the list leaves it; one that says it replaces it, in the order sent
    assert save(h, days=200)["rewards"] == told["rewards"]
    again = save(h, rewards=[{"item": "EGGROLL", "points": 45}, {"item": "SPRINGROLL", "points": 75}])
    assert [(r["id"], r["points"]) for r in again["rewards"]] == [("EGGROLL", 45), ("SPRINGROLL", 75)]
    # and an empty list is no list: nobody trades, and the hub keeps none
    assert save(h, rewards=[])["rewards"] == []
    assert "rewards" not in h.c.app.state.settings.get("points")


def test_a_dish_with_one_size_is_listed_for_any_size_and_one_with_several_for_one_or_any():
    h = a_year_of_points("1")
    told = save(
        h,
        rewards=[{"item": "SPRINGROLL", "variant": "SPRINGROLL:regular", "points": 60}, {"item": "GTC", "points": 150}],
    )
    assert [(r["id"], r["variant"], r["size"]) for r in told["rewards"]] == [
        ("SPRINGROLL", "", ""),
        ("GTC", "", ""),
    ]


@pytest.mark.parametrize(
    ("asked", "said"),
    [
        ([{"item": "NOPE", "points": 10}], "not on the menu"),
        ([{"item": "GTC", "variant": "GTC:gallon", "points": 10}], "no such size"),
        ([{"item": "GTC", "variant": "EGGROLL:regular", "points": 10}], "no such size"),
        ([{"item": "SPRINGROLL", "points": 0}], "whole number of points"),
        ([{"item": "SPRINGROLL", "points": -5}], "whole number of points"),
        ([{"item": "SPRINGROLL", "points": 1.5}], "whole number of points"),
        ([{"item": "SPRINGROLL", "points": "60"}], "whole number of points"),
        ([{"item": "SPRINGROLL", "points": True}], "whole number of points"),
        ([{"item": "SPRINGROLL", "points": 100_001}], "whole number of points"),
        ([{"item": "SPRINGROLL"}], "whole number of points"),
        ([ROLLS, {"item": "SPRINGROLL", "points": 70}], "on the list twice"),
        ([A_QUART, A_QUART], "on the list twice"),
        ([A_QUART, {"item": "GTC", "points": 50}], "any size and for one size"),
        ([{"item": "GTC", "points": 50}, A_QUART], "any size and for one size"),
        ([{"item": 7, "points": 10}], "list of dishes"),
        ([{"points": 10}], "list of dishes"),
        ([A_BEER], "alcoholic drink"),
    ],
)
def test_a_list_that_is_none_is_refused_in_words_and_nothing_is_saved(asked, said):
    h = trading(EGGS)
    answer = put(h, rewards=asked)
    assert answer.status_code == 422 and answer.json()["detail"]["error"] == "bad_value", answer.text
    assert said in answer.json()["detail"]["message"], answer.text
    assert [(r["id"], r["points"]) for r in rules(h)["rewards"]] == [("EGGROLL", 60)]


def test_a_list_has_thirty_dishes_at_the_most_and_a_dish_costs_a_hundred_thousand_points_at_the_most():
    h = a_year_of_points("1")
    defs = h.c.app.state.menu.defs
    food = [code for code, dish in defs.items.items() if dish.active and defs.inherited(dish, "tax_class") != "alcohol"]
    answer = put(h, rewards=[{"item": food[n % len(food)], "points": 10} for n in range(31)])
    assert answer.status_code == 422 and "At most 30" in answer.json()["detail"]["message"]
    told = save(h, rewards=[{"item": code, "points": 100_000} for code in food])
    assert [r["item"] for r in told["rewards"]] == food and {r["points"] for r in told["rewards"]} == {100_000}
    # what is no list at all
    assert put(h, rewards="SPRINGROLL").status_code == 422 and put(h, rewards=[["SPRINGROLL", 60]]).status_code == 422
    with pytest.raises(ValueError, match="list of dishes"):
        listed("SPRINGROLL", defs, alcohol=False)
    with pytest.raises(ValueError, match="list of dishes"):
        listed(["SPRINGROLL"], defs, alcohol=False)
    with pytest.raises(ValueError, match="list of dishes"):
        Points().saved({"rewards": [ROLLS]}, today=TODAY)  # not weighed against the menu: not saved


def test_a_dish_that_left_the_menu_stays_on_the_list_marked_and_stops_no_save():
    h = trading()
    kept = h.c.app.state.settings
    old = {"item": "MOOSHU", "variant": "", "points": 120, "name": "Last year's special", "size": ""}
    kept.put("points", {**kept.get("points"), "rewards": [*kept.get("points")["rewards"], old]})
    told = rules(h)["rewards"]
    assert [(r["id"], r["name"], r["gone"]) for r in told] == [
        ("SPRINGROLL", "Spring roll", False),
        ("GTC:quart", "General Tso's Chicken", False),
        ("MOOSHU", "Last year's special", True),
    ]
    # no check is offered it, and a manager who changes another row is not stopped by it
    table(h)
    assert [r["id"] for r in offer(h)["listed"]] == ["SPRINGROLL", "GTC:quart"]
    again = save(h, rewards=[{**ROLLS, "points": 70}, {"item": "MOOSHU", "points": 120}])
    assert [(r["id"], r["points"], r["gone"]) for r in again["rewards"]] == [
        ("SPRINGROLL", 70, False),
        ("MOOSHU", 120, True),
    ]
    # but nobody puts a dish that is not on the menu on the list
    assert put(h, rewards=[{"item": "WONTONS", "points": 5}]).status_code == 422
    defs = h.c.app.state.menu.defs
    assert gone(defs, Reward("MOOSHU", 120)) and gone(defs, Reward("GTC", 5, "GTC:gallon"))
    assert not gone(defs, Reward("GTC", 5, "GTC:quart")) and not gone(defs, Reward("GTC", 5))
    assert named((Reward("MOOSHU", 120),), defs, alcohol=False)[0]["name"] == ""


def test_what_is_kept_is_read_with_care():
    junk = [
        {"item": "SPRINGROLL", "points": 60, "name": "  Spring   roll ", "size": None},
        {"item": "SPRINGROLL", "points": 75},  # the same dish again: the first stands
        {"item": "GTC", "variant": "GTC:quart", "points": 90},
        {"item": "", "points": 10},
        {"item": "EGGROLL", "points": 0},
        {"item": "EGGROLL", "points": True},
        {"item": "EGGROLL", "points": 100_001},
        {"item": "EGGROLL"},
        "EGGROLL",
        None,
    ]
    held = Points.of({"rewards": junk})
    assert held.rewards == (
        Reward("SPRINGROLL", 60, name="Spring roll"),
        Reward("GTC", 90, "GTC:quart"),
    )
    assert (held.reward("GTC:quart"), held.reward("GTC"), held.reward(None)) == (held.rewards[1], None, None)
    assert Points.of({"rewards": "SPRINGROLL"}).rewards == () and Points.of(None).rewards == ()
    assert "rewards" not in Points().stored()
    assert Points.of(held.stored()).rewards == held.rewards
    one = Reward("GTC", 90, "GTC:quart")
    assert one.is_of("GTC", "GTC:quart") and not one.is_of("GTC", "GTC:pint") and not one.is_of("EGGROLL", "GTC:quart")
    assert Reward("GTC", 90).is_of("GTC", "GTC:pint") and Reward("GTC", 90).id == "GTC" and one.id == "GTC:quart"


# --- the trade --------------------------------------------------------------------------------------------------------


def test_a_guest_trades_points_for_a_dish_and_it_is_a_discount_on_that_dish():
    h = trading()
    net = table(h)
    assert net == Decimal("20.70")
    asked = offer(h)
    assert (asked["on"], asked["pin"], asked["points"], asked["why"], asked["had"]) == (True, True, LINDAS, "", [])
    assert asked["listed"] == [
        {"id": "SPRINGROLL", "name": "Spring roll", "size": "", "points": 60},
        {"id": "GTC:quart", "name": "General Tso's Chicken", "size": "Quart", "points": 90},
    ]
    # the spring rolls on the check can be had; the General Tso's is a pint, and the list says a quart
    assert asked["lines"] == [
        {"reward": "SPRINGROLL", "line_id": "L3", "name": "Spring roll", "points": 60, "amount": "3.25", "short": 0}
    ]
    before = h.check("w-1")
    took = trade(h, "w-1", "SPRINGROLL", "L3")
    assert (took["name"], took["reason"], took["kind"], took["value"], took["amount"]) == (
        "Points",
        POINTS,
        "amount",
        "3.25",
        "3.25",
    )
    assert (took["points"], took["reward"], took["line_id"]) == (60, "SPRINGROLL", "L3")
    assert (took["applied_by"], took["approved_by"]) == ("Amy", {"staff_id": "s3", "name": "Mike"})
    after = h.check("w-1")
    # the dish stays on the check at its price, and what came off is said beside it
    assert after["subtotal"] == before["subtotal"] == "20.70" and after["discount_total"] == "3.25"
    spring = next(line for line in after["lines"] if line["line_id"] == "L3")
    assert (spring["total"], spring["discount"], spring["net"]) == ("3.25", "3.25", "0.00")
    assert Decimal(after["tax"]) == Decimal("1.22") and Decimal(after["total"]) == Decimal("18.67")
    # the points are spent: 60 of her 99, whatever the dish costs in money
    assert has(h, LINDA) == LINDAS - 60
    again = offer(h)
    assert (again["points"], again["lines"]) == (39, [])
    assert again["had"] == [
        {
            "discount_id": "r-L3",
            "reward": "SPRINGROLL",
            "line_id": "L3",
            "name": "Spring roll",
            "points": 60,
            "amount": "3.25",
        }
    ]
    # and they stay spent when the check is paid and closed: the dish cost 60 points, not 3.25 of anything
    h.pay("w-1", h.now + 1, after["total"])
    close(h, "w-1")
    assert had(h, "w-1", "L3")["points"] == 60
    told = guest(guests(h), LINDA)
    assert (told["points"], told["points_spent"]) == (LINDAS - 60 + 17, 60)  # and the 17.45 she paid earned 17


def test_the_hub_says_what_the_trade_takes_off_whatever_a_screen_says():
    h = trading()
    table(h)
    lie = {"kind": "comp", "value": "99.00", "points": 1, "guest": OMAR, "worth": "50", "approved_by": {"name": "X"}}
    took = trade(h, "w-1", "SPRINGROLL", "L3", **lie)
    assert (took["kind"], took["value"], took["amount"], took["points"]) == ("amount", "3.25", "3.25", 60)
    assert took["approved_by"] == {"staff_id": "s3", "name": "Mike"}
    kept = h.store.view("w-1").discounts["r-L3"]
    assert (kept.guest, kept.worth, kept.not_on, kept.note, kept.reward) == (LINDA, "", (), "", "SPRINGROLL")
    assert has(h, LINDA) == LINDAS - 60 and has(h, OMAR) == guest(guests(trading()), OMAR)["points"]


def test_a_trade_asks_for_a_managers_pin_unless_the_owner_says_otherwise():
    h = trading()
    table(h)
    assert why(ask(h, "w-1", "SPRINGROLL", "L3", approved=False)) == "needs_approval"
    # an approval for another check is none for this one
    check(h, "w-2", "B5", WINGS)
    assert why(ask(h, "w-1", "SPRINGROLL", "L3", approved=False, approval=pin(h, "w-2"))) == "needs_approval"
    assert had(h, "w-1", "L3") is None and has(h, LINDA) == LINDAS
    save(h, spend_pin=False)
    assert offer(h)["pin"] is False
    took = trade(h, "w-1", "SPRINGROLL", "L3", approved=False)
    assert (took["amount"], took["approved_by"], took["applied_by"]) == ("3.25", None, "Amy")


def test_what_the_hub_refuses():
    h = trading()
    table(h)
    money = h.check("w-1")
    # a reward that is not on the list, a dish that is not the reward's, and a line that is not there
    assert why(ask(h, "w-1", "EGGROLL", "L2")) == UNKNOWN
    assert why(ask(h, "w-1", "SPRINGROLL", "L2")) == NOT_IT
    assert why(ask(h, "w-1", "GTC:quart", "L1")) == NOT_IT  # a pint, and the list says a quart
    assert why(ask(h, "w-1", "SPRINGROLL", "L9")) == NOT_IT
    assert why(send(h, "w-1", "discount", discount_id="x", reason=POINTS, reward="SPRINGROLL")) == NOT_IT
    assert why(send(h, "w-1", "discount", reason=POINTS, reward="SPRINGROLL", line_id="L3")) == "bad_request"
    # a guest with too few points: in words that say how many
    type_number(h, "w-1", PRIYA, "Priya")
    short = ask(h, "w-1", "SPRINGROLL", "L3")
    assert why(short) == SHORT
    owns = has(h, PRIYA)
    assert owns == 24 and "has 24 points. Spring roll takes 60." in short["refused"][0]["problems"][0]["message"]
    told = offer(h)
    assert (told["points"], told["why"]) == (owns, "")
    assert [(line["line_id"], line["short"]) for line in told["lines"]] == [("L3", 60 - owns)]
    # no number on the check
    h.op("w-1", "set_field", h.now + 1, phone=None, customer_name=None)
    assert why(ask(h, "w-1", "SPRINGROLL", "L3")) == NO_GUEST
    assert (offer(h)["why"], offer(h)["points"], offer(h)["lines"]) == (NO_GUEST, None, [])
    # a dish taken off the check
    type_number(h, "w-1", LINDA, "Linda")
    h.op("w-1", "void_line", h.now + 1, line_id="L3", reason="changed mind")
    assert why(ask(h, "w-1", "SPRINGROLL", "L3")) == NOT_IT
    assert offer(h)["lines"] == []
    # a closed check
    close(h, "w-1")
    assert why(ask(h, "w-1", "SPRINGROLL", "L3")) == CLOSED
    assert offer(h)["why"] == CLOSED
    assert h.check("w-1")["discounts"] == [] and has(h, LINDA) == LINDAS + 17
    assert Decimal(h.check("w-1")["total"]) == Decimal(money["total"]) - Decimal("3.25") - Decimal("0.23")
    # and a check that is none
    assert offer(h, "nope")["why"] == CLOSED


def test_a_dish_is_had_for_points_once_and_another_of_it_again():
    h = trading(ROLLS, {"item": "EGGROLL", "points": 30})
    table(h, "w-1", SPRING, SPRING, EGGROLL)
    assert [(line["line_id"], line["reward"]) for line in offer(h)["lines"]] == [
        ("L1", "SPRINGROLL"),
        ("L2", "SPRINGROLL"),
        ("L3", "EGGROLL"),
    ]
    trade(h, "w-1", "SPRINGROLL", "L1")
    assert why(ask(h, "w-1", "SPRINGROLL", "L1", discount_id="again")) == HAD
    # 39 points left: the egg roll for 30, and then no second helping of spring rolls
    assert [(line["line_id"], line["short"]) for line in offer(h)["lines"]] == [("L2", 21), ("L3", 0)]
    trade(h, "w-1", "EGGROLL", "L3")
    assert why(ask(h, "w-1", "SPRINGROLL", "L2")) == SHORT
    assert has(h, LINDA) == LINDAS - 90
    rows = h.check("w-1")["discounts"]
    assert [(d["line_id"], d["amount"], d["points"]) for d in rows] == [("L1", "3.25", 60), ("L3", "3.50", 30)]
    assert h.check("w-1")["discount_total"] == "6.75"


def test_two_trades_sent_in_one_go_cannot_both_pass_on_the_same_points():
    h = trading(ROLLS, EGGS)
    table(h, "w-1", SPRING, EGGROLL)
    spring = {"discount_id": "a", "reason": POINTS, "reward": "SPRINGROLL", "line_id": "L1", "approval": pin(h, "w-1")}
    eggs = {"discount_id": "b", "reason": POINTS, "reward": "EGGROLL", "line_id": "L2", "approval": pin(h, "w-1")}
    answer = batch(h, "w-1", ("discount", spring), ("discount", eggs))
    assert len(answer["accepted"]) == 1 and codes(answer) == [SHORT]
    assert [d["discount_id"] for d in h.check("w-1")["discounts"]] == ["a"] and has(h, LINDA) == LINDAS - 60


def test_one_trade_is_one_dish():
    h = trading()
    h.table("w-1", h.now - 60_000, table="B4")
    h.ring("w-1", "L1", SPRING, h.now - 50_000, qty=3)
    type_number(h, "w-1", LINDA, "Linda")
    assert offer(h)["lines"][0]["amount"] == "3.25"
    took = trade(h, "w-1", "SPRINGROLL", "L1")
    assert (took["amount"], took["points"]) == ("3.25", 60)
    line = h.check("w-1")["lines"][0]
    assert (line["total"], line["discount"], line["net"]) == ("9.75", "3.25", "6.50")
    # a fifth off the dish as well: the trade takes one dish's part of what is left, and the points stay 60
    h.op("w-1", "discount", h.now + 1, discount_id="d1", reason="loyalty", kind="percent", value="20", line_id="L1")
    rows = h.check("w-1")["discounts"]
    assert [(d["name"], d["amount"]) for d in rows] == [("Loyalty reward", "1.95"), ("Points", "2.60")]
    assert had(h, "w-1", "L1")["points"] == 60 and h.check("w-1")["lines"][0]["net"] == "5.20"


def test_a_dish_in_one_size_or_in_any():
    h = trading(A_QUART)
    table(h, "w-1", GTC, QUART)
    assert [(line["line_id"], line["amount"]) for line in offer(h)["lines"]] == [("L2", "24.95")]
    assert why(ask(h, "w-1", "GTC:quart", "L1")) == NOT_IT
    assert trade(h, "w-1", "GTC:quart", "L2")["amount"] == "24.95" and has(h, LINDA) == LINDAS - 90
    # listed for any size, the pint is to be had as well, and each for the same points
    h.op("w-1", "remove_discount", h.now + 1, discount_id="r-L2")
    save(h, rewards=[{"item": "GTC", "points": 45}])
    assert [(line["line_id"], line["reward"], line["amount"]) for line in offer(h)["lines"]] == [
        ("L1", "GTC", "13.95"),
        ("L2", "GTC", "24.95"),
    ]
    trade(h, "w-1", "GTC", "L1")
    # an id the check knows already puts nothing on it, and is told so
    assert why(ask(h, "w-1", "GTC", "L2")) == "bad_request"
    trade(h, "w-1", "GTC", "L2", discount_id="r-L2-again")
    assert has(h, LINDA) == LINDAS - 90 and Decimal(h.check("w-1")["total"]) == 0


def test_a_dish_already_had_stays_had_whatever_the_list_says_later():
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    save(h, rewards=[{**ROLLS, "points": 500}])
    assert had(h, "w-1", "L3")["points"] == 60 and has(h, LINDA) == LINDAS - 60
    save(h, rewards=[])
    assert had(h, "w-1", "L3")["points"] == 60 and has(h, LINDA) == LINDAS - 60
    told = offer(h)
    assert (told["on"], told["why"], [row["line_id"] for row in told["had"]]) == (False, NONE, ["L3"])


# --- alcohol ----------------------------------------------------------------------------------------------------------


def test_no_alcoholic_drink_is_had_for_points_unless_the_owner_says_so():
    h = trading()
    refused = put(h, rewards=[ROLLS, A_BEER])
    assert refused.status_code == 422 and "Tsingtao" in refused.json()["detail"]["message"]
    assert "Points pay for alcoholic drinks" in refused.json()["detail"]["message"]
    # with the switch turned on, in the same save or before it
    told = save(h, rewards=[ROLLS, A_BEER], spend_alcohol=True)
    assert [(r["id"], r["barred"]) for r in told["rewards"]] == [("SPRINGROLL", False), ("TSINGTAO", False)]
    table(h, "w-1", SPRING, BEER)
    assert [line["line_id"] for line in offer(h)["lines"]] == ["L1", "L2"]
    assert trade(h, "w-1", "TSINGTAO", "L2")["amount"] == "6.50"
    h.op("w-1", "remove_discount", h.now + 1, discount_id="r-L2")
    # turned off again: the beer stays on the list, marked, and nobody trades for it
    told = save(h, spend_alcohol=False)
    assert [(r["id"], r["barred"]) for r in told["rewards"]] == [("SPRINGROLL", False), ("TSINGTAO", True)]
    asked = offer(h)
    assert [r["id"] for r in asked["listed"]] == ["SPRINGROLL"] and [x["line_id"] for x in asked["lines"]] == ["L1"]
    assert why(ask(h, "w-1", "TSINGTAO", "L2", discount_id="beer")) == DRINK
    # and a list sent with the switch off cannot keep it
    assert put(h, rewards=[ROLLS, A_BEER]).status_code == 422
    assert put(h, rewards=[ROLLS, A_BEER], spend_alcohol=False).status_code == 422


# --- beside points spent as money ------------------------------------------------------------------------------------


def test_a_dish_for_points_needs_no_worth_and_stands_beside_points_spent_as_money():
    h = trading()
    table(h)
    # points are worth no money here: a dish can be had for them all the same
    assert (can(h, "w-1")["on"], offer(h)["on"]) == (False, True)
    trade(h, "w-1", "SPRINGROLL", "L3")
    assert can(h, "w-1")["spent"] is None  # the money of points: none is spent
    # where they are worth money too, both stand on one check: the dish first, the money off what is left
    save(h, worth="10")
    asked = can(h, "w-1")
    assert (asked["points"], asked["most"], asked["why"]) == (39, {"points": 39, "amount": "3.90"}, "")
    spend(h, "w-1", 39)
    took = h.check("w-1")["discounts"][-1]
    assert (took["amount"], took["points"], took["line_id"]) == ("3.90", 39, None) and "reward" not in took
    rows = h.check("w-1")["discounts"]
    assert [(d["line_id"], d["amount"], d["points"]) for d in rows] == [("L3", "3.25", 60), (None, "3.90", 39)]
    assert has(h, LINDA) == 0
    assert can(h, "w-1")["spent"] == {"discount_id": "pts", "points": 39, "amount": "3.90"}
    # a second lot of money is refused as before; the dish is no such lot
    assert why(send(h, "w-1", "discount", discount_id="p2", reason=POINTS, points=1, approval=pin(h, "w-1"))) == SPENT


def test_the_money_of_points_first_and_a_dish_after():
    h = spending()
    save(h, rewards=[ROLLS])
    table(h)
    assert spend(h, "w-1", 30)["amount"] == "3.00"
    took = trade(h, "w-1", "SPRINGROLL", "L3")
    assert (took["amount"], took["points"]) == ("3.25", 60)
    assert [(d["line_id"], d["amount"]) for d in h.check("w-1")["discounts"]] == [("L3", "3.25"), (None, "3.00")]
    assert has(h, LINDA) == LINDAS - 90
    # and one go with both in it counts the points of the first against the second
    h.op("w-1", "remove_discount", h.now + 1, discount_id="pts")
    h.op("w-1", "remove_discount", h.now + 2, discount_id="r-L3")
    spring = {"discount_id": "a", "reason": POINTS, "reward": "SPRINGROLL", "line_id": "L3", "approval": pin(h, "w-1")}
    money = {"discount_id": "b", "reason": POINTS, "points": 99, "approval": pin(h, "w-1")}
    answer = batch(h, "w-1", ("discount", spring), ("discount", money))
    assert codes(answer) == ["not_enough"] and has(h, LINDA) == LINDAS - 60


def test_a_comp_and_a_trade_on_one_dish():
    h = trading()
    table(h)
    comp = {"discount_id": "d2", "reason": "comp", "kind": "comp", "line_id": "L3", "approval": pin(h, "w-1")}
    assert send(h, "w-1", "discount", **comp)["refused"] == []
    # nothing is left to trade points for
    assert offer(h)["lines"] == [] and why(ask(h, "w-1", "SPRINGROLL", "L3")) == FREE
    # comped after the trade: the trade takes nothing, and holds no point
    h.op("w-1", "remove_discount", h.now + 1, discount_id="d2")
    trade(h, "w-1", "SPRINGROLL", "L3")
    assert has(h, LINDA) == LINDAS - 60
    assert send(h, "w-1", "discount", **{**comp, "discount_id": "d3", "approval": pin(h, "w-1")})["refused"] == []
    took = had(h, "w-1", "L3")
    assert (Decimal(took["amount"]), took["points"]) == (0, 0) and has(h, LINDA) == LINDAS
    assert h.check("w-1")["discount_total"] == "3.25"


def test_only_points_are_traded_a_comp_that_says_a_reward_is_a_comp():
    """`reward` on a discount that spends no points means nothing: three spring rolls comped are three."""
    h = trading()
    h.table("w-1", h.now - 60_000, table="B4")
    h.ring("w-1", "L2", SPRING, h.now - 50_000, qty=3)
    type_number(h, "w-1", LINDA, "Linda")
    comp = {"discount_id": "d2", "reason": "comp", "kind": "comp", "line_id": "L2", "reward": "SPRINGROLL"}
    assert send(h, "w-1", "discount", **comp, approval=pin(h, "w-1"))["refused"] == []
    took = next(d for d in h.check("w-1")["discounts"] if d["discount_id"] == "d2")
    assert took["amount"] == "9.75" and "reward" not in took and "points" not in took
    assert offer(h)["had"] == [] and has(h, LINDA) == LINDAS


# --- the points come back ---------------------------------------------------------------------------------------------


def test_points_come_back_when_the_trade_is_taken_off_or_the_dish_leaves_the_check():
    h = trading()
    table(h)
    money = h.check("w-1")
    trade(h, "w-1", "SPRINGROLL", "L3")
    h.op("w-1", "remove_discount", h.now + 1, discount_id="r-L3")
    assert had(h, "w-1", "L3") is None and has(h, LINDA) == LINDAS
    assert h.check("w-1")["total"] == money["total"] and guest(guests(h), LINDA)["points_spent"] == 0
    # traded again, and then the dish is voided: no row, nothing off, and the points are hers
    trade(h, "w-1", "SPRINGROLL", "L3", discount_id="again")
    assert has(h, LINDA) == LINDAS - 60
    h.op("w-1", "void_line", h.now + 1, line_id="L3", reason="changed mind")
    assert h.check("w-1")["discounts"] == [] and has(h, LINDA) == LINDAS
    assert h.check("w-1")["discount_total"] == "0.00"


def test_a_voided_check_trades_nothing():
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    h.op("w-1", "void_order", h.now + 1, reason="left")
    assert has(h, LINDA) == LINDAS and guest(guests(h), LINDA)["points_spent"] == 0


def test_the_trade_follows_its_dish_through_an_edit():
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    # the dish is changed (a note, say): its line is voided and the changed one stands in its place
    h.op("w-1", "void_line", h.now + 1, line_id="L3", reason="edit")
    request = {**SPRING, "qty": 1}
    h.op("w-1", "add_line", h.now + 2, line_id="L3b", item="?", qty=1, request=request, replaces="L3", note="well done")
    took = had(h, "w-1", "L3b")
    assert took is not None and (took["amount"], took["points"]) == ("3.25", 60)
    assert has(h, LINDA) == LINDAS - 60
    assert [row["line_id"] for row in offer(h)["had"]] == ["L3b"] and offer(h)["lines"] == []
    assert why(ask(h, "w-1", "SPRINGROLL", "L3b", discount_id="twice")) == HAD


def test_the_number_stays_on_a_check_that_trades_its_points():
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    assert why(send(h, "w-1", "set_field", phone=OMAR, customer_name="Omar")) == HELD
    assert why(send(h, "w-1", "set_field", phone=None, customer_name=None)) == HELD
    assert send(h, "w-1", "set_field", phone=LINDA, customer_name="Linda B.")["refused"] == []
    h.op("w-1", "remove_discount", h.now + 1, discount_id="r-L3")
    assert send(h, "w-1", "set_field", phone=OMAR, customer_name="Omar")["refused"] == []
    assert has(h, LINDA) == LINDAS


def test_a_trade_pays_for_nobody_whose_number_is_not_on_the_check():
    """A number changed where no hub judged it (two screens, an outage): the trade is no row and holds no
    point of anybody's."""
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    h.store.append([_field(h, "w-1", phone=OMAR, customer_name="Omar")])
    assert h.check("w-1")["discounts"] == [] and has(h, LINDA) == LINDAS
    assert Decimal(h.check("w-1")["discount_total"]) == 0


def _field(h: Hub, order_id: str, **data):
    from pos.sync.oplog import Op

    h.now += 1_000
    stamp = HLC(h.now, next(_ids), "t2")
    return Op(f"{order_id}-field-{next(_ids)}", order_id, stamp, "t2", "set_field", data)


def test_a_trade_stays_behind_when_its_dish_goes_to_another_check():
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    h.op("w-1", "discount", h.now + 1, discount_id="d1", reason="loyalty", kind="percent", value="10", line_id="L2")
    check(h, "w-2", "B5", WINGS)
    for n, line_id in ((2, "L2"), (3, "L3")):
        h.now += 1_000
        h.op("w-2", "add_line", h.now, line_id=f"M{n}", item="?", **{"from": {"order_id": "w-1", "line_id": line_id}})
    # the egg roll's discount comes along as it always did; the points do not
    came = {"order_id": "w-1", "discount_id": "d1"}
    assert send(h, "w-2", "discount", discount_id="c1", line_id="M2", **{"from": came})["refused"] == []
    came = {"order_id": "w-1", "discount_id": "r-L3"}
    stays = send(h, "w-2", "discount", discount_id="c2", line_id="M3", **{"from": came})
    assert why(stays) == MOVED and "guest's again" in stays["refused"][0]["problems"][0]["message"]
    assert why(send(h, "w-2", "discount", discount_id="c3", line_id="M3", reason=POINTS, **{"from": came})) == MOVED
    for n, line_id in ((2, "L2"), (3, "L3")):
        h.op("w-1", "move_line", h.now + n, line_id=line_id, to={"order_id": "w-2", "line_id": f"M{n}"})
    assert h.check("w-1")["discounts"] == [] and has(h, LINDA) == LINDAS
    assert [(d["name"], d["line_id"], d["amount"]) for d in h.check("w-2")["discounts"]] == [
        ("Loyalty reward", "M2", "0.35")
    ]
    # on the check it is on now, the guest of that check trades for it
    type_number(h, "w-2", LINDA, "Linda")
    assert [line["line_id"] for line in offer(h, "w-2")["lines"]] == ["M3"]
    assert trade(h, "w-2", "SPRINGROLL", "M3")["amount"] == "3.25" and has(h, LINDA) == LINDAS - 60


# --- every report shows it --------------------------------------------------------------------------------------------


def test_every_report_shows_the_trade_as_a_discount_and_no_sale_is_hidden():
    h = trading()
    before = h.report()
    net = table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    close(h, "w-1")
    report = h.report()
    sales, was = report["sales"], before["sales"]
    # the spring rolls are sold at their price: the points are in the discounts, by name
    assert Decimal(sales["gross"]) == Decimal(was["gross"]) + net
    assert Decimal(sales["discounts"]) == Decimal(was["discounts"]) + Decimal("3.25")
    assert Decimal(sales["net"]) == Decimal(was["net"]) + net - Decimal("3.25")
    assert [(d["name"], d["amount"]) for d in report["discounts"] if d["name"] == "Points"] == [("Points", "3.25")]
    told = h.c.get("/reports/adjustments", headers=office(h.c)).json()
    points = [d for d in told["discounts"] if d["reason"] == POINTS]
    assert [(d["order_id"], d["name"], d["amount"], d["points"]) for d in points] == [("w-1", "Points", "3.25", 60)]
    assert {"key": POINTS, "amount": "3.25"} in told["by_reason"]
    assert {"key": "Mike", "amount": "3.25"} in told["by_approver"]
    day = TODAY.isoformat()
    span = h.c.get("/reports/sales", params={"from": day, "to": day}, headers=h.manager()).json()["span"]
    assert Decimal(span["sales"]["gross"]) - Decimal(span["sales"]["net"]) == Decimal(sales["discounts"])
    # the guest list: what she spent in points, and the money as a discount on her visit
    linda = guest(guests(h), LINDA)
    assert (linda["points_spent"], linda["points"]) == (60, LINDAS - 60 + 17)


def test_the_bill_and_the_checks_history_say_the_trade():
    h = trading()
    table(h)
    trade(h, "w-1", "SPRINGROLL", "L3")
    state = h.store.view("w-1")
    bill = paper(bill_for(check_for(state, massachusetts()), state.fields, at=datetime(2026, 11, 16, 21, 5)))
    assert any(line.strip() == "Points -3.25" for line in bill), bill  # under the dish
    assert any(line.startswith("Points, Spring roll") and line.endswith("-3.25") for line in bill), bill
    assert "0101" not in " ".join(bill)  # and not whose
    h.op("w-1", "remove_discount", h.now + 1, discount_id="r-L3", by="Amy", by_id="s1")
    told = [step for step in steps(h, "w-1") if step["what"] in ("discount", "discount_removed")]
    assert [(step["what"], step["name"], step["dish"], step["points"]) for step in told] == [
        ("discount", "Points", "Spring roll", 60),
        ("discount_removed", "Points", "Spring roll", 60),
    ]
    assert (told[0]["kind"], told[0]["value"], told[0]["approved_by"]) == ("amount", "3.25", "Mike")


def test_a_check_earns_on_what_is_left_after_the_trade():
    h = trading()
    table(h)  # 20.70
    trade(h, "w-1", "SPRINGROLL", "L3")
    close(h, "w-1")
    assert has(h, LINDA) == LINDAS - 60 + 17  # 17.45 of food that was paid for


def test_a_table_on_several_checks_still_adds_up():
    h = trading()
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**SPRING, "qty": 1})
    type_number(h, "w-1", LINDA, "Linda")
    trade(h, "w-1", "SPRINGROLL", "L2")
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    money = h.check("w-1")
    assert len(money["checks"]) == 2
    assert sum(Decimal(part["total"]) for part in money["checks"]) == Decimal(money["total"])
    assert sum(Decimal(part["discount_total"]) for part in money["checks"]) == Decimal("3.25")


def test_a_to_go_order_trades_like_a_table():
    h = trading()
    another(h, "g-1", h.now + 1_000, SPRING, GTC)
    assert [line["line_id"] for line in offer(h, "g-1")["lines"]] == ["L1"]
    assert trade(h, "g-1", "SPRINGROLL", "L1")["amount"] == "3.25" and has(h, LINDA) == LINDAS - 60


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_dish_is_had_for_points_from_postgres_too():
    import psycopg

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = Hub(now=at(18, day=10), postgres=DSN)
    try:
        save(h, per_dollar="1", rewards=[{"item": "SPRINGROLL", "points": 15}])
        another(h, "l1", at(18, day=10), GTC, (EGGROLL, 2))  # 20.95: 20 points
        close(h, "l1")
        h.now = at(21)
        assert has(h, LINDA) == 20
        table(h)
        assert [(line["line_id"], line["points"], line["short"]) for line in offer(h)["lines"]] == [("L3", 15, 0)]
        assert trade(h, "w-1", "SPRINGROLL", "L3")["amount"] == "3.25"
        assert has(h, LINDA) == 5 and guest(guests(h), LINDA)["points_spent"] == 15
        assert why(send(h, "w-1", "set_field", phone=None, customer_name=None)) == HELD
        h.op("w-1", "remove_discount", h.now + 1, discount_id="r-L3")
        assert has(h, LINDA) == 20 and row(h, "w-1") is None
    finally:
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
