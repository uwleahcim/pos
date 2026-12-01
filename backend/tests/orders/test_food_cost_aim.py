"""A food cost to aim for (docs/food-cost-aim.md).

A manager types the hundredths of its price a dish may cost to make, 30 say. Dishes sold then says which
dishes the menu shows, and which of their sizes, cost more than that in the days read, and what one of them
would have to sell for to meet it. It is one figure for the location, kept with its settings; it changes no
price, no sale and no other figure, and until it is typed every answer is what it was. These tests type costs
and an aim and ring dishes through the hub the way the screens do."""

from __future__ import annotations

from dataclasses import replace
from decimal import Decimal

import pytest

from pos.orders.dishes import NOW, _Sold
from pos.orders.sales import aim_price, over_aim, percent
from pos.settings import AIM_LEAST, AIM_MOST, DEFAULTS, SettingStore, clean_food_cost, food_cost_aim

from .test_cost_per_dish import QUART, hub, type_costs
from .test_day import BEER, Hub, at, evening
from .test_dishes import dish, dishes, picks
from .test_option_cost import type_option_costs
from .test_push_or_fix import APPS, ASKED, DRAFT, four, night, said
from .test_sales import sales, sheet, week_before

AIM_KEYS = ("over_aim", "aim_each", "sold_each")
"""What a dish or a size says where it is over the aim; the report itself says `aim_percent`."""
PITCHER = {"variant_id": "DRAFT:pitcher", "entry_id": "dinner:B2"}  # 22.00; a pint is 7.00


def aim(h: Hub, percent: object, **headers: str):
    """What Location settings sends when a manager types a food cost to aim for (None: the box emptied)."""
    return h.c.put("/settings/food_cost", json={"aim_percent": percent}, headers=headers or h.manager())


def aiming(h: Hub, percent: object) -> Hub:
    saved = aim(h, percent)
    assert saved.status_code == 200, saved.text
    return h


def kept(h: Hub) -> object:
    answer = h.c.get("/settings/food_cost", headers=h.manager())
    assert answer.status_code == 200, answer.text
    return answer.json()["aim_percent"]


def over(row: dict) -> tuple | None:
    """What a dish or a size says of the aim: what one would have to sell for, and what one sold for; None
    where it says nothing."""
    assert all(key in row for key in AIM_KEYS) or not any(key in row for key in AIM_KEYS), row
    if "over_aim" not in row:
        return None
    assert row["over_aim"] is True
    return (row["aim_each"], row["sold_each"])


def size_of(row: dict, name: str) -> dict:
    return next(size for size in row["sizes"] if size["name"] == name)


def says_an_aim(answer: object) -> bool:
    """Whether a JSON answer has anything of an aim in it, at any depth."""
    if isinstance(answer, dict):
        return any(key in (*AIM_KEYS, "aim_percent") for key in answer) or any(map(says_an_aim, answer.values()))
    return isinstance(answer, list) and any(map(says_an_aim, answer))


def session(h: Hub, pin: str, power: str | None = None) -> dict[str, str]:
    asked = {"device": "t1", "pin": pin} | ({"power": power} if power else {})
    answer = h.c.post("/admin/session", json=asked)
    assert answer.status_code == 200, answer.text
    return {"authorization": f"Bearer {answer.json()['token']}"}


# --- typing the aim -----------------------------------------------------------------------------------------


def test_until_an_aim_is_typed_there_is_none_and_the_list_of_dishes_reads_as_it_did():
    h = four()
    assert kept(h) is None
    before = dishes(h)
    assert not says_an_aim(before)
    # typed and taken away again: the same answer, key for key
    assert not says_an_aim(dishes(aiming(aiming(h, 30), None)))
    assert dishes(h) == before
    assert kept(h) is None


def test_a_manager_types_the_aim_and_reads_it_back():
    h = hub()
    assert aim(h, 30).json() == {"aim_percent": 30}
    assert kept(h) == 30
    assert aim(h, 28).json() == {"aim_percent": 28}
    assert kept(h) == 28
    for least_or_most in (AIM_LEAST, AIM_MOST):
        assert aim(h, least_or_most).json() == {"aim_percent": least_or_most}
    # emptied, or sent with nothing: no aim
    assert aim(h, None).json() == {"aim_percent": None}
    assert h.c.put("/settings/food_cost", json={}, headers=h.manager()).json() == {"aim_percent": None}
    assert kept(aiming(h, 35)) == 35


@pytest.mark.parametrize("bad", [0, 100, -5, 250, 30.5, "abc", "thirty", [30], {"percent": 30}])
def test_an_aim_that_is_no_whole_percent_from_1_to_99_is_refused_and_the_one_before_stays(bad):
    h = aiming(hub(), 30)
    refused = aim(h, bad)
    assert refused.status_code == 422, refused.text
    assert kept(h) == 30


def test_what_the_hub_takes_for_an_aim():
    assert clean_food_cost({"aim_percent": 30}) == {"aim_percent": 30}
    assert clean_food_cost({"aim_percent": 30.0}) == {"aim_percent": 30}
    assert clean_food_cost({}) == clean_food_cost({"aim_percent": None}) == DEFAULTS["food_cost"]
    for bad in (True, False, 0, 100, 29.5, "30", float("nan"), float("inf")):
        with pytest.raises(ValueError):
            clean_food_cost({"aim_percent": bad})
    # what the reports go by: nothing where there are no settings, and nothing for a value no manager could
    # have saved
    store = SettingStore()
    assert food_cost_aim(None) is None and food_cost_aim(store) is None
    store.put("food_cost", {"aim_percent": 30})
    assert food_cost_aim(store) == 30
    for stored in ({"aim_percent": 0}, {"aim_percent": "30"}, {"aim_percent": True}, {}):
        store.put("food_cost", stored)
        assert food_cost_aim(store) is None, stored


def test_only_a_manager_sets_the_aim_and_only_the_back_office_reads_it():
    h = aiming(hub(), 30)
    server = h.c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    for headers in ({}, {"authorization": "Bearer nobody"}, {"authorization": f"Bearer {server.get('token', 'x')}"}):
        assert h.c.get("/settings/food_cost", headers=headers).status_code == 401
        assert h.c.put("/settings/food_cost", json={"aim_percent": 5}, headers=headers).status_code == 401
    # a server handed the menu editor reads it there, and one handed the reports too; neither sets it
    for power in ("menu", "reports"):
        assert h.c.put("/settings/powers", json={"roles": {power: ["server"]}}, headers=h.manager()).status_code == 200
        amy = session(h, "1111", power)
        assert h.c.get("/settings/food_cost", headers=amy).json() == {"aim_percent": 30}
        refused = h.c.put("/settings/food_cost", json={"aim_percent": 5}, headers=amy)
        assert refused.status_code == 403, refused.text
        # taken back, the session that is open reads it no more
        assert h.c.put("/settings/powers", json={"roles": {power: []}}, headers=h.manager()).status_code == 200
        refused = h.c.get("/settings/food_cost", headers=amy)
        assert refused.status_code == 403
        assert refused.json()["detail"] == {"error": "not_allowed", "role": "server", "power": "menu"}
    assert kept(h) == 30


def test_no_ordering_screen_is_told_the_aim():
    h = aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30)
    for path in ("/menu", "/orders", "/orders/a1", "/orders/a1/check", "/settings/quotes", "/settings/pin_entry"):
        answer = h.c.get(path)
        assert answer.status_code == 200, path
        assert "aim" not in answer.text and "food_cost" not in answer.text, path


# --- the rule -----------------------------------------------------------------------------------------------


def test_the_rule_is_held_to_the_food_cost_as_it_is_shown_and_the_price_it_says_meets_the_aim():
    hundred = Decimal(100)
    for cost_cents in range(0, 2600, 7):
        for price_cents in (0, 1, 99, 325, 895, 1295, 1695, 2495):
            cost, price = Decimal(cost_cents) / hundred, Decimal(price_cents) / hundred
            for aimed in (1, 25, 30, 33, 99):
                shown = percent(cost, price)
                # over exactly where the percentage a screen shows is more than the aim
                assert over_aim(cost, price, aimed) == (shown is not None and Decimal(shown) > aimed)
                meets = aim_price(cost, aimed)
                # the price it says meets the aim, and a cent less would not
                assert cost * hundred <= aimed * meets
                assert cost * hundred > aimed * (meets - Decimal("0.01"))
                assert not over_aim(cost, meets, aimed)
                if over_aim(cost, price, aimed):
                    assert meets > price
    # what reads "30.0%" is not over 30, whatever comes after the tenth
    assert percent(Decimal("5.09"), Decimal("16.95")) == "30.0" and not over_aim(Decimal("5.09"), Decimal("16.95"), 30)
    assert percent(Decimal("5.10"), Decimal("16.95")) == "30.1" and over_aim(Decimal("5.10"), Decimal("16.95"), 30)
    # nothing charged: no food cost to hold against anything
    assert not over_aim(Decimal("1.00"), Decimal("0"), 30)
    assert aim_price(Decimal("4.50"), 30) == Decimal("15.00")
    assert aim_price(Decimal("4.51"), 30) == Decimal("15.04")  # 15.0333: up, so that it is met
    assert aim_price(Decimal("0"), 30) == Decimal("0.00")


# --- the list of dishes sold --------------------------------------------------------------------------------


def test_a_dish_over_the_aim_says_so_with_what_one_would_have_to_sell_for():
    # an egg roll (3.50) costs 0.50: 14.3%; a spring roll (3.25) 2.75: 84.6%; wings (8.95) 2.50: 27.9%; a
    # platter (16.95) 4.00: 23.6%
    h = aiming(four(), 30)
    report = dishes(h)
    assert report["aim_percent"] == 30
    assert over(dish(report, "Spring roll")) == ("9.17", "3.25")  # 2.75 is 30% of 9.1667: up to the cent
    assert [name for name in ASKED if over(dish(report, name))] == ["Spring roll"]
    # a lower aim takes in the wings; what is within it still says nothing
    report = dishes(aiming(h, 25))
    assert report["aim_percent"] == 25
    assert over(dish(report, "Spring roll")) == ("11.00", "3.25")
    assert over(dish(report, "Chicken wings")) == ("10.00", "8.95")
    assert over(dish(report, "Egg roll")) is None and over(dish(report, "Pu Pu Platter")) is None
    # the food cost it was held against is the one the row says
    for name in ASKED:
        row = dish(report, name)
        assert (over(row) is not None) == (Decimal(row["cost_percent"]) > 25), name


def test_a_food_cost_that_reads_as_the_aim_is_not_over_it():
    # a platter at 16.95: 5.09 is 30.03% of it and reads 30.0%; 5.10 reads 30.1%
    within = dishes(aiming(night(type_costs(hub(), APPS | {"PUPU:regular": "5.09"}), pupu=3, eggroll=1), 30))
    assert dish(within, "Pu Pu Platter")["cost_percent"] == "30.0"
    assert over(dish(within, "Pu Pu Platter")) is None
    beyond = dishes(aiming(night(type_costs(hub(), APPS | {"PUPU:regular": "5.10"}), pupu=3, eggroll=1), 30))
    assert dish(beyond, "Pu Pu Platter")["cost_percent"] == "30.1"
    assert over(dish(beyond, "Pu Pu Platter")) == ("17.00", "16.95")


def test_the_options_a_dish_went_out_with_count_in_what_it_is_held_at():
    # a quart of General Tso's (24.95) costs 6.00: 24.0%. With shrimp it sells for 28.95, and where the
    # shrimp costs 3.00 the two cost 9.00: 31.1%
    h = type_option_costs(type_costs(hub(), {"GTC:quart": "6.00"}), {"addons:shrimp": "3.00"})
    h.table("c1", at(18), table="3")
    h.ring("c1", "L1", {**QUART, "selections": picks(("addons", "shrimp"))}, at(18, 1))
    h.now = at(21)
    row = dish(dishes(aiming(h, 30)), "General Tso's Chicken")
    assert (row["costed_amount"], row["cost"], row["cost_percent"]) == ("28.95", "9.00", "31.1")
    assert over(row) == ("30.00", "28.95")
    # a second quart as it comes: 53.90 for the two, 15.00 to make, 27.8%
    h.ring("c1", "L2", QUART, at(18, 2))
    h.now = at(21)
    row = dish(dishes(h), "General Tso's Chicken")
    assert (row["cost_percent"], over(row)) == ("27.8", None)


def test_each_size_says_its_own_and_the_dish_says_what_they_come_to_together():
    # a pint of draft (7.00) costs 3.00: 42.9%; a pitcher (22.00) 5.00: 22.7%
    h = type_costs(hub(), {"DRAFT:pint": "3.00", "DRAFT:pitcher": "5.00", "TSINGTAO:bottle": "1.25"})
    h.table("d1", at(18), table="3")
    h.ring("d1", "L1", DRAFT, at(18, 1), qty=4)
    h.ring("d1", "L2", PITCHER, at(18, 2))
    h.ring("d1", "L3", BEER, at(18, 3))
    h.now = at(21)
    draft = dish(dishes(aiming(h, 30)), "House draft")
    assert over(size_of(draft, "Pint")) == ("10.00", "7.00")
    assert over(size_of(draft, "Pitcher")) is None
    # four pints and a pitcher sold for 50.00 and cost 17.00: 34.0%, 3.40 each, which is 30% of 11.3333
    assert (draft["costed_amount"], draft["cost"], draft["cost_percent"]) == ("50.00", "17.00", "34.0")
    assert over(draft) == ("11.34", "10.00")
    # with more pitchers the dish is within the aim, and its pint is over it all the same
    h.ring("d1", "L4", PITCHER, at(18, 4), qty=3)
    h.now = at(21)
    draft = dish(dishes(h), "House draft")
    assert (draft["cost_percent"], over(draft)) == ("27.6", None)
    assert over(size_of(draft, "Pint")) == ("10.00", "7.00")


def test_what_one_would_have_to_sell_for_is_never_the_cent_it_sold_at():
    # thirty of a dish sold three for 2.00: 0.6667 each, which reads 0.67. They cost 6.02, 30.1%, and
    # 0.6689 each would meet 30%: that reads 0.67 too, so the next cent is said
    sold = _Sold()
    sold.add(NOW, 30, Decimal("20.00"), (Decimal("6.02"), 30, Decimal("20.00")))
    assert sold.aimed(30) == {"over_aim": True, "aim_each": "0.68", "sold_each": "0.67"}
    assert sold.aimed(31) == {} and sold.aimed(None) == {}
    # nothing known of the cost: nothing to say
    plain = _Sold()
    plain.add(NOW, 30, Decimal("20.00"))
    assert plain.aimed(30) == {}


def test_a_cost_known_for_a_part_of_a_dish_is_held_for_that_part():
    # two spring rolls rung before a cost was typed for anything keep none; the cost typed later counts for
    # them at today's figure, so all three are held
    h = hub()
    h.table("a1", at(18), table="3")
    h.ring("a1", "L1", ASKED["Spring roll"], at(18, 1), qty=2)
    type_costs(h, APPS)
    h.ring("a1", "L2", ASKED["Spring roll"], at(18, 2))
    h.ring("a1", "L3", ASKED["Egg roll"], at(18, 3))
    h.now = at(21)
    row = dish(dishes(aiming(h, 30)), "Spring roll")
    assert (row["count"], row["costed_count"], row["cost"]) == (3, 3, "8.25")
    assert over(row) == ("9.17", "3.25")


def test_only_a_dish_the_menu_shows_and_that_sold_with_a_cost_says_anything():
    h = aiming(four(), 30)
    # a dish with a cost that sold none in these days has no food cost here: the menu editor holds its sizes
    h2 = aiming(night(type_costs(hub(), APPS), eggroll=10, wings=6), 30)
    unsold = dish(dishes(h2), "Spring roll")
    assert (unsold["count"], over(unsold)) == (0, None)
    # a dish with no cost typed is not known, so it is not over anything
    h3 = aiming(night(type_costs(hub(), {"EGGROLL:regular": "0.50"}), eggroll=4, spring=3), 30)
    assert over(dish(dishes(h3), "Spring roll")) is None and "cost" not in dish(dishes(h3), "Spring roll")
    # a dish taken off the menu since has no price to change: its row says nothing of the aim
    today = h.c.app.state.menu.defs
    today.items["SPRINGROLL"] = replace(today.items["SPRINGROLL"], active=False)
    gone = dish(dishes(h), "Spring roll")
    assert (gone["on_menu"], gone["count"], gone["cost_percent"], over(gone)) == (False, 3, "84.6", None)
    # the categories and the span say nothing of it either: it is said dish by dish
    report = dishes(h2)
    assert not says_an_aim(report["categories"]) and not says_an_aim(report["span"])
    assert not says_an_aim(report["before"])


def test_a_dish_of_the_days_before_is_not_held_only_the_days_read():
    # last Monday three spring rolls (84.6%); this Monday egg rolls only
    h = type_costs(hub(), APPS)
    night(h, "w1", day=9, spring=3)
    night(h, "a1", eggroll=4, wings=1)
    report = dishes(aiming(h, 30), "2026-11-16", "2026-11-16")
    row = dish(report, "Spring roll")
    assert (row["count"], row["before_count"], row["before_cost_percent"]) == (0, 3, "84.6")
    assert over(row) is None
    assert over(dish(dishes(h, "2026-11-09", "2026-11-09"), "Spring roll")) == ("9.17", "3.25")


# --- nothing else moves -------------------------------------------------------------------------------------


def test_an_aim_changes_no_price_no_sale_and_no_other_figure():
    def rung() -> Hub:
        return week_before(evening(type_costs(hub(), APPS | {"TSINGTAO:bottle": "1.25", "GTC:quart": "6.00"})))

    plain, aimed = rung(), aiming(rung(), 20)

    def without(report):
        if isinstance(report, dict):
            return {k: without(v) for k, v in report.items() if k not in (*AIM_KEYS, "aim_percent")}
        return [without(value) for value in report] if isinstance(report, list) else report

    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        told = dishes(aimed, first, last)
        assert says_an_aim(told) and without(told) == dishes(plain, first, last)
        assert sales(aimed, first, last) == sales(plain, first, last)
        assert sheet(aimed, first, last) == sheet(plain, first, last)
    for day in ("2026-11-09", "2026-11-15", "2026-11-16"):
        assert aimed.report(day) == plain.report(day)
    assert aimed.c.get("/menu").json() == plain.c.get("/menu").json()
    for order_id in ("o1", "o2", "w1"):
        ours, theirs = aimed.check(order_id), plain.check(order_id)
        assert {k: v for k, v in ours.items() if k != "payments"} == {
            k: v for k, v in theirs.items() if k != "payments"
        }
    # the four groups of Push or fix are the ones they were: the aim sorts nothing
    for row, was in zip(dishes(aimed)["dishes"], dishes(plain)["dishes"], strict=True):
        assert said(row) == said(was), row["name"]
