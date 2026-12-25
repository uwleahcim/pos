"""A food cost to aim for (docs/food-cost-aim.md).

A manager types the hundredths of its price a dish may cost to make, 30 say. Dishes sold then says which
dishes the menu shows, and which of their sizes, cost more than that in the days read, and what one of them
would have to sell for to meet it. It is one figure for the location, kept with its settings; it changes no
price, no sale and no other figure, and until it is typed every answer is what it was. These tests type costs
and an aim and ring dishes through the hub the way the screens do."""

from __future__ import annotations

from dataclasses import replace
from datetime import date
from decimal import Decimal

import pytest

from pos import localtime
from pos.orders.dishes import NOW, OVER_FROM, OVER_NAMED, _over_from, _Sold, food_cost_of
from pos.orders.food_cost import (
    AIM_CATEGORIES_MAX,
    AIM_CATEGORY_CODE_MAX,
    AIM_DISH_CODE_MAX,
    AIM_DISHES_MAX,
    AIM_LEAST,
    AIM_MOST,
    clean_food_cost,
    food_cost_aims,
    food_cost_dishes,
)
from pos.orders.sales import aim_price, over_aim, percent
from pos.settings import DEFAULTS, SettingStore

from .test_cost_per_dish import QUART, hub, type_costs
from .test_day import BEER, DSN, Hub, at, evening
from .test_dishes import dish, dishes, picks
from .test_option_cost import type_option_costs
from .test_push_or_fix import APPS, ASKED, DRAFT, four, night, said
from .test_sales import sales, sheet, week_before
from .test_today import today

AIM_KEYS = ("over_aim", "aim_each", "sold_each")
"""What a dish or a size says where it is over the aim; the report itself says `aim_percent`."""
OF_AN_AIM = (*AIM_KEYS, "aim_percent", "aim_own", "aim_above", "whole", "apart", "rest")
"""Every key an answer has only because of an aim: those, the number itself, a dish's or a category's own
number, the number of the category above one (`aim_above`), what a category says of its dishes together
(`whole`), and of the dishes it was held without (`apart`, `rest`)."""
PITCHER = {"variant_id": "DRAFT:pitcher", "entry_id": "dinner:B2"}  # 22.00; a pint is 7.00


def aim(h: Hub, percent: object, categories: object = None, dishes: object = None, **headers: str):
    """What Location settings sends when a manager types a food cost to aim for (None: the box emptied).
    `categories`: the categories with one of their own, by code; left out, as an app from before they had
    any leaves it out. `dishes`: the dishes with one of their own, in the same way."""
    asked = {"aim_percent": percent} | ({} if categories is None else {"categories": categories})
    asked |= {} if dishes is None else {"dishes": dishes}
    return h.c.put("/settings/food_cost", json=asked, headers=headers or h.manager())


def aiming(h: Hub, percent: object, categories: object = None, dishes: object = None) -> Hub:
    saved = aim(h, percent, categories, dishes)
    assert saved.status_code == 200, saved.text
    return h


def only(percent: object) -> dict:
    """What the hub answers where the location aims for `percent` and no category or dish for one of its own."""
    return {"aim_percent": percent, "categories": {}, "dishes": {}}


def with_own(percent: object, categories: dict, dishes: dict | None = None) -> dict:
    """What the hub answers where categories, or dishes, aim for a food cost of their own."""
    return {"aim_percent": percent, "categories": categories, "dishes": dishes or {}}


def own(h: Hub) -> object:
    """The categories the hub keeps a food cost of their own for."""
    answer = h.c.get("/settings/food_cost", headers=h.manager())
    assert answer.status_code == 200, answer.text
    return answer.json()["categories"]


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
        return any(key in OF_AN_AIM for key in answer) or any(map(says_an_aim, answer.values()))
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
    assert aim(h, 30).json() == only(30)
    assert kept(h) == 30
    assert aim(h, 28).json() == only(28)
    assert kept(h) == 28
    for least_or_most in (AIM_LEAST, AIM_MOST):
        assert aim(h, least_or_most).json() == only(least_or_most)
    # emptied, or sent with nothing: no aim
    assert aim(h, None).json() == only(None)
    assert h.c.put("/settings/food_cost", json={}, headers=h.manager()).json() == only(None)
    assert kept(aiming(h, 35)) == 35


@pytest.mark.parametrize("bad", [0, 100, -5, 250, 30.5, "abc", "thirty", [30], {"percent": 30}])
def test_an_aim_that_is_no_whole_percent_from_1_to_99_is_refused_and_the_one_before_stays(bad):
    h = aiming(hub(), 30)
    refused = aim(h, bad)
    assert refused.status_code == 422, refused.text
    assert kept(h) == 30


def test_what_the_hub_takes_for_an_aim():
    assert clean_food_cost({"aim_percent": 30}) == only(30)
    assert clean_food_cost({"aim_percent": 30.0}) == only(30)
    assert clean_food_cost({}) == clean_food_cost({"aim_percent": None}) == DEFAULTS["food_cost"]
    for bad in (True, False, 0, 100, 29.5, "30", float("nan"), float("inf")):
        with pytest.raises(ValueError):
            clean_food_cost({"aim_percent": bad})
    # what the reports go by: nothing where there are no settings, and nothing for a value no manager could
    # have saved
    store = SettingStore()
    assert food_cost_aims(None)[0] is None and food_cost_aims(store)[0] is None
    store.put("food_cost", {"aim_percent": 30})
    assert food_cost_aims(store)[0] == 30
    for stored in ({"aim_percent": 0}, {"aim_percent": "30"}, {"aim_percent": True}, {}):
        store.put("food_cost", stored)
        assert food_cost_aims(store)[0] is None, stored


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
        assert h.c.get("/settings/food_cost", headers=amy).json() == only(30)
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
    for path in (
        "/menu",
        "/orders?hours=24",
        "/orders/a1",
        "/orders/a1/check",
        "/settings/quotes",
        "/settings/pin_entry",
    ):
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
    # the span says nothing of it either, and a category only of its dishes together (`whole`)
    report = dishes(h2)
    assert not any(key in its for its in report["categories"] for key in (*AIM_KEYS, "aim_percent"))
    assert not says_an_aim(report["span"]) and not says_an_aim(report["before"])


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
            return {k: without(v) for k, v in report.items() if k not in OF_AN_AIM}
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


# --- a category with a food cost of its own -----------------------------------------------------------------

BAR = {"DRAFT:pint": "3.00", "TSINGTAO:bottle": "1.25"}


def bar_and_kitchen() -> Hub:
    """The four appetizers of `four`, and at the bar four pints of draft (7.00, 3.00 to pour: 42.9%) and four
    bottles of Tsingtao (6.50, 1.25: 19.2%). The appetizers are the category `sides`, the beers `beer`."""
    return night(type_costs(hub(), APPS | BAR), eggroll=10, spring=3, wings=6, pupu=1, draft=4, beer=4)


def held_at(row: dict) -> object:
    """The category's own number a dish or a size over it was held to; None where it went by the location's
    (the report says that one), and where it says nothing of an aim."""
    assert "aim_percent" not in row or "over_aim" in row, row
    return row.get("aim_percent")


def category(report: dict, code: str) -> dict:
    return next(its for its in report["categories"] if its["code"] == code)


def unmarked(report: object) -> object:
    """A report with everything of an aim taken out, at any depth."""
    if isinstance(report, dict):
        return {k: unmarked(v) for k, v in report.items() if k not in OF_AN_AIM}
    return [unmarked(value) for value in report] if isinstance(report, list) else report


def test_a_category_takes_a_food_cost_of_its_own_and_the_hub_reads_it_back():
    h = hub()
    both = with_own(30, {"beer": 22, "rolls": 35})
    assert aim(h, 30, {"rolls": 35, "beer": 22}).json() == both
    assert (kept(h), own(h)) == (30, {"beer": 22, "rolls": 35})
    # all of them are said each time: one left out, or sent with nothing, has none of its own any more
    assert aim(h, 30, {"rolls": 35, "beer": None}).json()["categories"] == {"rolls": 35}
    assert own(aiming(h, 30, {"sides": AIM_LEAST, "beer": AIM_MOST})) == {"beer": AIM_MOST, "sides": AIM_LEAST}
    assert aim(h, 30, {}).json() == only(30)
    # a category may have one where the location has none
    assert aim(h, None, {"beer": 22}).json() == with_own(None, {"beer": 22})


def test_an_app_from_before_says_nothing_of_the_categories_and_they_keep_theirs():
    h = aiming(hub(), 30, {"beer": 22})
    assert aim(h, 28).json() == with_own(28, {"beer": 22})
    assert aim(h, None).json() == with_own(None, {"beer": 22})
    assert h.c.put("/settings/food_cost", json={}, headers=h.manager()).json()["categories"] == {"beer": 22}
    assert own(h) == {"beer": 22}


@pytest.mark.parametrize(
    "bad",
    [
        {"beer": 0},
        {"beer": 100},
        {"beer": -3},
        {"beer": 22.5},
        {"beer": "abc"},
        {"beer": [22]},
        {"": 22},
        {" beer": 22},
        {"beer": 22, "rolls": 0},
        ["beer"],
        "beer",
        22,
    ],
)
def test_a_food_cost_for_a_category_that_is_no_whole_percent_is_refused_and_nothing_of_it_is_kept(bad):
    h = aiming(hub(), 30, {"rolls": 35})
    refused = aim(h, 25, bad)
    assert refused.status_code == 422, refused.text
    assert (kept(h), own(h)) == (30, {"rolls": 35})


def test_what_the_hub_takes_for_the_categories():
    asked = {"aim_percent": 30, "categories": {"rolls": 35, "beer": 22.0, "sides": None}}
    assert clean_food_cost(asked) == with_own(30, {"beer": 22, "rolls": 35})
    assert clean_food_cost({"categories": None}) == clean_food_cost({"categories": {}}) == only(None)
    long = "x" * AIM_CATEGORY_CODE_MAX
    assert clean_food_cost({"categories": {long: 22}})["categories"] == {long: 22}
    for bad in (
        {"beer": True},
        {"beer": 0},
        {"beer": 100},
        {"beer": 22.5},
        {"beer": "22"},
        {"beer": float("nan")},
        {7: 22},
        {"": 22},
        {"beer ": 22},
        {long + "x": 22},
        ["beer"],
        "beer",
        22,
    ):
        with pytest.raises(ValueError):
            clean_food_cost({"aim_percent": 30, "categories": bad})
    most = {f"c{n:03}": 30 for n in range(AIM_CATEGORIES_MAX)}
    assert clean_food_cost({"categories": most})["categories"] == most
    with pytest.raises(ValueError):
        clean_food_cost({"categories": most | {"one-more": 30}})
    # what the reports go by
    store = SettingStore()
    assert food_cost_aims(None) == food_cost_aims(store) == (None, {})
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}})
    assert food_cost_aims(store) == (30, {"beer": 22}) and food_cost_aims(store)[0] == 30
    # kept by a hub from before a category had its own: the one number, and no category's
    store.put("food_cost", {"aim_percent": 30})
    assert food_cost_aims(store) == (30, {})
    # a value no manager could have saved is trusted for nothing
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 0}})
    assert food_cost_aims(store) == (None, {}) and food_cost_aims(store)[0] is None


def test_a_dish_is_held_to_its_category_s_own_and_says_which():
    h = bar_and_kitchen()
    # by the location's 30 alone: the spring roll (84.6%) and the draft (42.9%), and no row says a number
    report = dishes(aiming(h, 30))
    assert sorted(row["name"] for row in report["dishes"] if over(row)) == ["House draft", "Spring roll"]
    assert not any("aim_percent" in row for row in (*report["dishes"], *report["categories"]))
    # the bar aims for 45: the draft is within it, and the kitchen goes by 30 as before
    report = dishes(aiming(h, 30, {"beer": 45}))
    assert report["aim_percent"] == 30
    assert over(dish(report, "House draft")) is None and over(size_of(dish(report, "House draft"), "Pint")) is None
    assert over(dish(report, "Spring roll")) == ("9.17", "3.25") and held_at(dish(report, "Spring roll")) is None
    assert category(report, "beer")["aim_percent"] == 45
    assert "aim_percent" not in category(report, "sides")
    # the bar aims for 15: the draft and the Tsingtao (19.2%) are over it, and each says the number it was
    # held to, as does a size
    report = dishes(aiming(h, 30, {"beer": 15}))
    draft, bottle = dish(report, "House draft"), dish(report, "Tsingtao")
    assert (over(draft), held_at(draft)) == (("20.00", "7.00"), 15)  # 3.00 is 15% of 20.00
    assert (over(size_of(draft, "Pint")), held_at(size_of(draft, "Pint"))) == (("20.00", "7.00"), 15)
    assert (over(bottle), held_at(bottle)) == (("8.34", "6.50"), 15)  # 1.25 is 15% of 8.3333: up
    assert (over(dish(report, "Spring roll")), held_at(dish(report, "Spring roll"))) == (("9.17", "3.25"), None)
    # the appetizers aim for 90, the bar for 15: the spring roll is within its own
    report = dishes(aiming(h, 30, {"sides": 90, "beer": 15}))
    assert sorted(row["name"] for row in report["dishes"] if over(row)) == ["House draft", "Tsingtao"]
    assert (category(report, "sides")["aim_percent"], category(report, "beer")["aim_percent"]) == (90, 15)


def test_a_category_of_its_own_is_held_where_the_location_aims_for_nothing():
    h = bar_and_kitchen()
    report = dishes(aiming(h, None, {"beer": 30}))
    assert "aim_percent" not in report
    draft = dish(report, "House draft")
    assert (over(draft), held_at(draft)) == (("10.00", "7.00"), 30)
    assert category(report, "beer")["aim_percent"] == 30
    # the kitchen aims for nothing, so nothing of it is held
    assert [row["name"] for row in report["dishes"] if over(row)] == ["House draft"]
    # taken away again: not a word of an aim
    assert not says_an_aim(dishes(aiming(h, None, {})))


def test_with_no_category_of_its_own_the_list_reads_as_it_did_with_the_one_aim():
    h = bar_and_kitchen()
    plain = dishes(aiming(h, 30))
    # a category the menu does not have is kept and holds nothing; one given a number and taken back too
    assert dishes(aiming(h, 30, {"brunch": 12})) == plain
    assert own(h) == {"brunch": 12}
    assert dishes(aiming(aiming(h, 30, {"beer": 22}), 30, {})) == plain
    # the location's own number typed for a category is that category's own all the same, and is said
    same = dishes(aiming(h, 30, {"beer": 30}))
    assert held_at(dish(same, "House draft")) == 30 and category(same, "beer")["aim_percent"] == 30
    assert over(dish(same, "House draft")) == over(dish(plain, "House draft"))


def test_a_dish_the_menu_no_longer_shows_says_nothing_of_its_category_s_own_either():
    h = aiming(bar_and_kitchen(), 30, {"beer": 15})
    today = h.c.app.state.menu.defs
    today.items["DRAFT"] = replace(today.items["DRAFT"], active=False)
    gone = dish(dishes(h), "House draft")
    assert (gone["on_menu"], gone["cost_percent"], over(gone), held_at(gone)) == (False, "42.9", None, None)
    assert all(over(size) is None for size in gone["sizes"])


def test_a_category_s_own_changes_no_figure_only_what_is_marked():
    def rung() -> Hub:
        return week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"})))

    plain, aimed = rung(), aiming(rung(), 30, {"beer": 15, "sides": 20, "chefs": 10})
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        told = dishes(aimed, first, last)
        assert any("aim_percent" in its for its in told["categories"])
        assert unmarked(told) == dishes(plain, first, last)
        assert sales(aimed, first, last) == sales(plain, first, last)
        assert sheet(aimed, first, last) == sheet(plain, first, last)
    assert aimed.c.get("/menu").json() == plain.c.get("/menu").json()
    for row, was in zip(dishes(aimed)["dishes"], dishes(plain)["dishes"], strict=True):
        assert said(row) == said(was), row["name"]


def test_no_ordering_screen_is_told_a_category_s_own():
    h = aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30, {"sides": 20})
    for path in (
        "/menu",
        "/orders?hours=24",
        "/orders/a1",
        "/orders/a1/check",
        "/settings/quotes",
        "/settings/pin_entry",
    ):
        answer = h.c.get(path)
        assert answer.status_code == 200, path
        assert "aim" not in answer.text and "food_cost" not in answer.text, path


def test_a_category_under_another_goes_by_the_one_above_it_until_it_has_its_own():
    # the beers stand under the drinks, as a menu may put its categories under one another
    h = bar_and_kitchen()
    today = h.c.app.state.menu.defs
    today.categories["beer"] = replace(today.categories["beer"], parent="drinks")
    report = dishes(aiming(h, 30, {"drinks": 15}))
    draft, bottle = dish(report, "House draft"), dish(report, "Tsingtao")
    assert (over(draft), held_at(draft)) == (("20.00", "7.00"), 15)
    assert (over(bottle), held_at(bottle)) == (("8.34", "6.50"), 15)
    assert (category(report, "beer")["aim_percent"], category(report, "drinks")["aim_percent"]) == (15, 15)
    # the kitchen is under nothing that has one: the location's
    assert (over(dish(report, "Spring roll")), held_at(dish(report, "Spring roll"))) == (("9.17", "3.25"), None)
    # its own number counts before the one above it
    report = dishes(aiming(h, 30, {"drinks": 15, "beer": 45}))
    assert over(dish(report, "House draft")) is None and over(dish(report, "Tsingtao")) is None
    assert (category(report, "beer")["aim_percent"], category(report, "drinks")["aim_percent"]) == (45, 15)
    # and with none above it either, the location's
    report = dishes(aiming(h, 30, {}))
    assert (over(dish(report, "House draft")), held_at(dish(report, "House draft"))) == (("10.00", "7.00"), None)


# --- a dish with a food cost of its own ---------------------------------------------------------------------


def own_dishes(h: Hub) -> object:
    """The dishes the hub keeps a food cost of their own for."""
    answer = h.c.get("/settings/food_cost", headers=h.manager())
    assert answer.status_code == 200, answer.text
    return answer.json()["dishes"]


def its_own(row: dict) -> object:
    """The number of its own a dish says; None where it has none, or says nothing of it."""
    return row.get("aim_own")


def test_a_dish_takes_a_food_cost_of_its_own_and_the_hub_reads_it_back():
    h = hub()
    all_three = with_own(30, {"beer": 22}, {"DRAFT": 45, "SPRINGROLL": 85})
    assert aim(h, 30, {"beer": 22}, {"SPRINGROLL": 85, "DRAFT": 45}).json() == all_three
    assert (kept(h), own(h), own_dishes(h)) == (30, {"beer": 22}, {"DRAFT": 45, "SPRINGROLL": 85})
    # all of them are said each time: one left out, or sent with nothing, has none of its own any more
    assert aim(h, 30, {"beer": 22}, {"SPRINGROLL": 85, "DRAFT": None}).json()["dishes"] == {"SPRINGROLL": 85}
    assert own_dishes(aiming(h, 30, {}, {"WINGS": AIM_LEAST, "DRAFT": AIM_MOST})) == {
        "DRAFT": AIM_MOST,
        "WINGS": AIM_LEAST,
    }
    assert aim(h, 30, {}, {}).json() == only(30)
    # a dish may have one where neither the location nor its category has any
    assert aim(h, None, {}, {"DRAFT": 45}).json() == with_own(None, {}, {"DRAFT": 45})


def test_whoever_says_nothing_of_the_dishes_leaves_them_theirs():
    # the box for the restaurant's number says neither the categories nor the dishes, and an app from before
    # a dish had its own says the categories alone
    h = aiming(hub(), 30, {"beer": 22}, {"DRAFT": 45})
    assert aim(h, 28).json() == with_own(28, {"beer": 22}, {"DRAFT": 45})
    assert aim(h, 28, {"rolls": 35}).json() == with_own(28, {"rolls": 35}, {"DRAFT": 45})
    assert h.c.put("/settings/food_cost", json={}, headers=h.manager()).json()["dishes"] == {"DRAFT": 45}
    # and whoever says the dishes alone leaves the categories theirs
    saved = h.c.put("/settings/food_cost", json={"aim_percent": 28, "dishes": {"WINGS": 40}}, headers=h.manager())
    assert saved.json() == with_own(28, {"rolls": 35}, {"WINGS": 40})
    assert (kept(h), own(h), own_dishes(h)) == (28, {"rolls": 35}, {"WINGS": 40})


@pytest.mark.parametrize(
    "bad",
    [
        {"DRAFT": 0},
        {"DRAFT": 100},
        {"DRAFT": -3},
        {"DRAFT": 22.5},
        {"DRAFT": "abc"},
        {"DRAFT": [22]},
        {"": 22},
        {" DRAFT": 22},
        {"DRAFT": 22, "WINGS": 0},
        ["DRAFT"],
        "DRAFT",
        22,
    ],
)
def test_a_food_cost_for_a_dish_that_is_no_whole_percent_is_refused_and_nothing_of_it_is_kept(bad):
    h = aiming(hub(), 30, {"rolls": 35}, {"WINGS": 40})
    refused = aim(h, 25, {"beer": 22}, bad)
    assert refused.status_code == 422, refused.text
    assert (kept(h), own(h), own_dishes(h)) == (30, {"rolls": 35}, {"WINGS": 40})


def test_what_the_hub_takes_for_the_dishes():
    asked = {"aim_percent": 30, "dishes": {"WINGS": 35, "DRAFT": 22.0, "PUPU": None}}
    assert clean_food_cost(asked) == with_own(30, {}, {"DRAFT": 22, "WINGS": 35})
    assert clean_food_cost({"dishes": None}) == clean_food_cost({"dishes": {}}) == only(None)
    long = "x" * AIM_DISH_CODE_MAX
    assert clean_food_cost({"dishes": {long: 22}})["dishes"] == {long: 22}
    for bad in (
        {"DRAFT": True},
        {"DRAFT": 0},
        {"DRAFT": 100},
        {"DRAFT": 22.5},
        {"DRAFT": "22"},
        {"DRAFT": float("nan")},
        {7: 22},
        {"": 22},
        {"DRAFT ": 22},
        {long + "x": 22},
        ["DRAFT"],
        "DRAFT",
        22,
    ):
        with pytest.raises(ValueError, match="dish|food cost to aim for"):
            clean_food_cost({"aim_percent": 30, "dishes": bad})
    most = {f"d{n:04}": 30 for n in range(AIM_DISHES_MAX)}
    assert clean_food_cost({"dishes": most})["dishes"] == most
    with pytest.raises(ValueError, match="dishes"):
        clean_food_cost({"dishes": most | {"one-more": 30}})
    # (a menu has more dishes than categories, and may give more of them a number)
    assert AIM_DISHES_MAX > AIM_CATEGORIES_MAX
    # what the reports go by
    store = SettingStore()
    assert food_cost_dishes(None) == food_cost_dishes(store) == {}
    assert DEFAULTS["food_cost"] == only(None)
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}, "dishes": {"DRAFT": 45}})
    assert food_cost_dishes(store) == {"DRAFT": 45} and food_cost_aims(store) == (30, {"beer": 22})
    # kept by a hub from before a dish had its own: the location's and the categories', and no dish's
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}})
    assert food_cost_dishes(store) == {} and food_cost_aims(store) == (30, {"beer": 22})
    # (and the app is answered "no dish yet", not left without the word: it then offers the boxes for them)
    assert store.get("food_cost") == {"aim_percent": 30, "categories": {"beer": 22}, "dishes": {}}
    # a value no manager could have saved is trusted for nothing, the rest of it neither
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}, "dishes": {"DRAFT": 0}})
    assert food_cost_dishes(store) == {} and food_cost_aims(store) == (None, {})


def test_a_dish_is_held_to_its_own_number_and_says_which():
    h = bar_and_kitchen()
    # by the location's 30 alone the spring roll (84.6%) and the draft (42.9%) are over, and no dish has its own
    report = dishes(aiming(h, 30))
    assert sorted(row["name"] for row in report["dishes"] if over(row)) == ["House draft", "Spring roll"]
    assert not any("aim_own" in row for row in report["dishes"])
    # a dish kept cheap on purpose: the spring roll aims for 85 and is within it. It says its number all the
    # same; the draft goes by 30 as before
    report = dishes(aiming(h, 30, {}, {"SPRINGROLL": 85}))
    roll = dish(report, "Spring roll")
    assert (over(roll), its_own(roll), held_at(roll)) == (None, 85, None)
    assert [row["name"] for row in report["dishes"] if over(row)] == ["House draft"]
    assert [row["name"] for row in report["dishes"] if "aim_own" in row] == ["Spring roll"]
    assert held_at(dish(report, "House draft")) is None and report["aim_percent"] == 30
    # held to 84 it is over, and says the number it was held to: 2.75 is 84% of 3.28 (3.2738: up)
    roll = dish(dishes(aiming(h, 30, {}, {"SPRINGROLL": 84})), "Spring roll")
    assert (over(roll), its_own(roll), held_at(roll)) == (("3.28", "3.25"), 84, 84)
    # a dish that must earn more: the egg roll (14.3%) aims for 10, and 0.50 is 10% of 5.00
    report = dishes(aiming(h, 30, {}, {"EGGROLL": 10}))
    egg = dish(report, "Egg roll")
    assert (over(egg), its_own(egg), held_at(egg)) == (("5.00", "3.50"), 10, 10)
    assert sorted(row["name"] for row in report["dishes"] if over(row)) == ["Egg roll", "House draft", "Spring roll"]
    # the dish's sizes go by the dish's number, and say it where they are over
    report = dishes(aiming(h, 30, {}, {"DRAFT": 15}))
    draft = dish(report, "House draft")
    assert (over(draft), its_own(draft), held_at(draft)) == (("20.00", "7.00"), 15, 15)
    assert (over(size_of(draft, "Pint")), held_at(size_of(draft, "Pint"))) == (("20.00", "7.00"), 15)
    assert "aim_own" not in size_of(draft, "Pint")  # (the number is the dish's, said once on the dish)
    draft = dish(dishes(aiming(h, 30, {}, {"DRAFT": 45})), "House draft")
    assert over(draft) is None and over(size_of(draft, "Pint")) is None and its_own(draft) == 45


def test_a_dish_s_own_number_counts_before_its_category_s():
    h = bar_and_kitchen()
    # the bar aims for 45 and the draft (42.9%) for 15: the draft is over, the Tsingtao (19.2%) within the bar's
    report = dishes(aiming(h, 30, {"beer": 45}, {"DRAFT": 15}))
    draft, bottle = dish(report, "House draft"), dish(report, "Tsingtao")
    assert (over(draft), its_own(draft), held_at(draft)) == (("20.00", "7.00"), 15, 15)
    assert (over(bottle), its_own(bottle)) == (None, None)
    assert category(report, "beer")["aim_percent"] == 45
    # the other way round: the bar aims for 15, and the draft for 45 is within its own while the Tsingtao is over
    report = dishes(aiming(h, 30, {"beer": 15}, {"DRAFT": 45}))
    draft, bottle = dish(report, "House draft"), dish(report, "Tsingtao")
    assert (over(draft), its_own(draft)) == (None, 45)
    assert (over(bottle), held_at(bottle), its_own(bottle)) == (("8.34", "6.50"), 15, None)
    # and a category above its category plays no part either
    today = h.c.app.state.menu.defs
    today.categories["beer"] = replace(today.categories["beer"], parent="drinks")
    report = dishes(aiming(h, 30, {"drinks": 15}, {"DRAFT": 45}))
    assert over(dish(report, "House draft")) is None and held_at(dish(report, "Tsingtao")) == 15


def test_a_dish_of_its_own_is_held_where_nothing_else_aims_for_anything():
    h = bar_and_kitchen()
    report = dishes(aiming(h, None, {}, {"DRAFT": 30}))
    assert "aim_percent" not in report
    draft = dish(report, "House draft")
    assert (over(draft), its_own(draft), held_at(draft)) == (("10.00", "7.00"), 30, 30)
    # nothing else is held: no other dish, and no category as a whole
    assert [row["name"] for row in report["dishes"] if over(row) or "aim_own" in row] == ["House draft"]
    assert not any(key in its for its in report["categories"] for key in ("aim_percent", "whole"))
    # taken away again: not a word of an aim
    assert not says_an_aim(dishes(aiming(h, None, {}, {})))


def test_with_no_dish_of_its_own_the_list_reads_as_it_did():
    h = bar_and_kitchen()
    plain = dishes(aiming(h, 30, {"beer": 22}))
    # a dish the menu does not have is kept and holds nothing; one given a number and taken back too
    assert dishes(aiming(h, 30, {"beer": 22}, {"NOPE": 12})) == plain
    assert own_dishes(h) == {"NOPE": 12}
    assert dishes(aiming(aiming(h, 30, {"beer": 22}, {"DRAFT": 45}), 30, {"beer": 22}, {})) == plain
    # the number the dish would go by anyway, typed for the dish, is its own all the same, and is said
    same = dishes(aiming(h, 30, {}, {"SPRINGROLL": 30}))
    roll = dish(same, "Spring roll")
    assert (over(roll), its_own(roll), held_at(roll)) == (("9.17", "3.25"), 30, 30)


def test_a_dish_the_menu_no_longer_shows_says_nothing_of_its_own_number():
    h = aiming(bar_and_kitchen(), 30, {}, {"DRAFT": 15})
    today = h.c.app.state.menu.defs
    today.items["DRAFT"] = replace(today.items["DRAFT"], active=False)
    gone = dish(dishes(h), "House draft")
    assert (gone["on_menu"], gone["cost_percent"], over(gone), held_at(gone), its_own(gone)) == (
        False,
        "42.9",
        None,
        None,
        None,
    )
    assert all(over(size) is None for size in gone["sizes"])


def test_a_dish_s_own_number_changes_no_figure_only_what_is_marked():
    def rung() -> Hub:
        return week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"})))

    plain = rung()
    aimed = aiming(rung(), 30, {"beer": 15}, {"DRAFT": 45, "EGGROLL": 10, "GTC": 20, "SPRINGROLL": 85})
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        told = dishes(aimed, first, last)
        assert any("aim_own" in row for row in told["dishes"])
        assert unmarked(told) == dishes(plain, first, last)
        assert sales(aimed, first, last) == sales(plain, first, last)
        assert sheet(aimed, first, last) == sheet(plain, first, last)
    assert aimed.c.get("/menu").json() == plain.c.get("/menu").json()
    for row, was in zip(dishes(aimed)["dishes"], dishes(plain)["dishes"], strict=True):
        assert said(row) == said(was), row["name"]


def test_no_ordering_screen_is_told_a_dish_s_own():
    h = aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30, {}, {"SPRINGROLL": 85})
    for path in (
        "/menu",
        "/orders?hours=24",
        "/orders/a1",
        "/orders/a1/check",
        "/settings/quotes",
        "/settings/pin_entry",
    ):
        answer = h.c.get(path)
        assert answer.status_code == 200, path
        assert "aim" not in answer.text and "food_cost" not in answer.text, path


# --- a category's dishes together -----------------------------------------------------------------------------


NAMED = ("over_from", "over_more")
"""What a category over its number says of the dishes that put it there (`named`)."""


def whole(report: dict, code: str) -> dict | None:
    """What a category says of its dishes together against the number they go by: the number, its place
    and the money it is over by; None where it says nothing. (The dishes it names: `named`.)"""
    said = category(report, code).get("whole")
    return None if said is None else {key: value for key, value in said.items() if key not in NAMED}


def named(report: dict, code: str) -> list[tuple[str, str, str]]:
    """The dishes a category says put it over its number, as it lists them: code, name, the money."""
    said = category(report, code).get("whole") or {}
    return [(one["item"], one["name"], one["over_by"]) for one in said.get("over_from", [])]


def held(report: dict) -> dict[str, int]:
    """The categories held as a whole, each with its place."""
    return {its["code"]: its["whole"]["place"] for its in report["categories"] if "whole" in its}


def tally(cost: str, sold_for: str, count: int = 1) -> _Sold:
    """So many dishes that cost `cost` to make and sold for `sold_for` together."""
    sold = _Sold()
    sold.add(NOW, count, Decimal(sold_for), (Decimal(cost), count, Decimal(sold_for)))
    return sold


def test_a_category_s_dishes_together_are_held_to_the_location_s_number():
    # the appetizers cost 32.25 of the 115.40 they sold for, 27.9%; the beers 17.00 of 54.00, 31.5%
    report = dishes(aiming(bar_and_kitchen(), 30))
    apps, bar = category(report, "sides"), category(report, "beer")
    assert (apps["cost"], apps["costed_amount"], apps["cost_percent"]) == ("32.25", "115.40", "27.9")
    assert (bar["cost"], bar["costed_amount"], bar["cost_percent"]) == ("17.00", "54.00", "31.5")
    # the bar is over 30: by 0.80, since 30% of 54.00 is 16.20. It stands first; the appetizers are within
    assert whole(report, "beer") == {"aim_percent": 30, "over_by": "0.80", "place": 1}
    assert whole(report, "sides") == {"aim_percent": 30, "place": 2}
    # a category that sold nothing has no food cost to hold, and only a category says this
    assert held(report) == {"beer": 1, "sides": 2}
    assert not any("whole" in row for row in (report, report["span"], report["before"], *report["dishes"]))
    assert not any("whole" in size for row in report["dishes"] for size in row["sizes"])


def test_a_category_s_dishes_together_are_held_to_its_own_number():
    h = bar_and_kitchen()
    # the bar aims for 15: over by 17.00 less 8.10
    report = dishes(aiming(h, 30, {"beer": 15}))
    assert whole(report, "beer") == {"aim_percent": 15, "over_by": "8.90", "place": 1}
    assert whole(report, "sides") == {"aim_percent": 30, "place": 2}
    # the bar aims for 45 and is 13.5 within it; the appetizers are 2.1 within the location's 30. Neither
    # is over: the one nearer its number stands first
    report = dishes(aiming(h, 30, {"beer": 45}))
    assert whole(report, "sides") == {"aim_percent": 30, "place": 1}
    assert whole(report, "beer") == {"aim_percent": 45, "place": 2}
    # the appetizers aim for 20 and the bar for 31: the appetizers are 7.9 over, the bar 0.5
    report = dishes(aiming(h, 30, {"sides": 20, "beer": 31}))
    assert whole(report, "sides") == {"aim_percent": 20, "over_by": "9.17", "place": 1}  # 32.25 less 23.08
    assert whole(report, "beer") == {"aim_percent": 31, "over_by": "0.26", "place": 2}  # 17.00 less 16.74


def test_only_a_category_with_a_number_to_go_by_is_held_as_a_whole():
    h = bar_and_kitchen()
    # the location aims for nothing and the bar for 45: the kitchen is held to nothing
    report = dishes(aiming(h, None, {"beer": 45}))
    assert held(report) == {"beer": 1}
    assert whole(report, "beer") == {"aim_percent": 45, "place": 1}
    # no number anywhere: not a word of it
    assert not says_an_aim(dishes(aiming(h, None, {})))
    # a number for a category the menu does not have holds nothing
    assert not says_an_aim(dishes(aiming(h, None, {"brunch": 12})))


def test_a_category_is_held_for_what_a_cost_is_known_of_and_one_with_none_is_not_held():
    # a cost for the draft and none for the Tsingtao: the bar is held for its four pints, 12.00 of 28.00
    part = night(type_costs(hub(), APPS | {"DRAFT:pint": "3.00"}), eggroll=10, draft=4, beer=4)
    report = dishes(aiming(part, 30))
    bar = category(report, "beer")
    assert (bar["count"], bar["costed_count"], bar["costed_amount"], bar["cost_percent"]) == (8, 4, "28.00", "42.9")
    assert whole(report, "beer") == {"aim_percent": 30, "over_by": "3.60", "place": 1}  # 12.00 less 8.40
    assert whole(report, "sides") == {"aim_percent": 30, "place": 2}
    # no cost for anything of the bar: it is not known, so it is not held, and it takes no place
    none = night(type_costs(hub(), APPS), eggroll=10, draft=4, beer=4)
    report = dishes(aiming(none, 30, {"beer": 15}))
    assert held(report) == {"sides": 1}
    assert category(report, "beer")["aim_percent"] == 15 and "cost" not in category(report, "beer")


def test_the_days_before_play_no_part_in_a_category_as_a_whole():
    h = aiming(bar_and_kitchen(), 30)
    before = dishes(h)
    # the Monday before: forty pints, at 42.9%. This Monday's bar stands as it stood
    night(h, "w1", day=9, draft=40)
    report = dishes(h)
    assert category(report, "beer")["before_cost_percent"] == "42.9"
    assert [its.get("whole") for its in report["categories"]] == [its.get("whole") for its in before["categories"]]
    # and read by itself that Monday is held by itself: 120.00 of 280.00, over 30 by 36.00
    assert whole(dishes(h, "2026-11-09", "2026-11-09"), "beer") == {"aim_percent": 30, "over_by": "36.00", "place": 1}
    assert held(dishes(h, "2026-11-09", "2026-11-09")) == {"beer": 1}


def test_a_dish_the_menu_shows_no_more_counts_in_its_category_and_one_gone_from_the_menu_in_none():
    h = aiming(bar_and_kitchen(), 30)
    today = h.c.app.state.menu.defs
    # the draft is switched off: it says nothing for itself, and what it sold is the bar's all the same
    today.items["DRAFT"] = replace(today.items["DRAFT"], active=False)
    report = dishes(h)
    assert over(dish(report, "House draft")) is None
    assert whole(report, "beer") == {"aim_percent": 30, "over_by": "0.80", "place": 1}
    # the wings are no dish of the menu any more: they stand under "Off the menu now", which is no category
    # and aims for nothing, and the appetizers are held without them (17.25 of 61.70, 28.0%)
    del today.items["WINGS"]
    today.entries[:] = [entry for entry in today.entries if entry.item != "WINGS"]
    report = dishes(h)
    gone = category(report, "")
    assert (gone["name"], gone["cost"], gone["cost_percent"]) == ("Off the menu now", "15.00", "27.9")
    assert "whole" not in gone and "aim_percent" not in gone
    assert category(report, "sides")["cost_percent"] == "28.0"
    assert held(report) == {"beer": 1, "sides": 2}


def test_a_category_under_another_is_held_as_a_whole_to_the_one_above_it():
    h = bar_and_kitchen()
    today = h.c.app.state.menu.defs
    today.categories["beer"] = replace(today.categories["beer"], parent="drinks")
    report = dishes(aiming(h, 30, {"drinks": 15}))
    assert whole(report, "beer") == {"aim_percent": 15, "over_by": "8.90", "place": 1}
    assert whole(report, "sides") == {"aim_percent": 30, "place": 2}
    # the drinks themselves sold nothing: they have a number and nothing to hold against it
    assert category(report, "drinks")["aim_percent"] == 15 and whole(report, "drinks") is None
    # its own number counts before the one above it
    report = dishes(aiming(h, 30, {"drinks": 15, "beer": 45}))
    assert whole(report, "beer") == {"aim_percent": 45, "place": 2}


def test_categories_as_far_over_as_each_other_stand_by_the_money_and_then_as_the_menu_lists_them():
    # wings alone are 27.9% and pints alone 42.9%: held to 25 and to 40, each is 2.9 over
    even = {"sides": 25, "beer": 40}
    # four wings are over by 1.05 and four pints by 0.80: the appetizers first
    report = dishes(aiming(night(type_costs(hub(), APPS | BAR), wings=4, draft=4), None, even))
    assert (whole(report, "sides")["over_by"], whole(report, "beer")["over_by"]) == ("1.05", "0.80")
    assert held(report) == {"sides": 1, "beer": 2}
    # one wing is over by 0.26: the bar first
    h = night(type_costs(hub(), APPS | BAR), wings=1, draft=4)
    report = dishes(aiming(h, None, even))
    assert (whole(report, "sides")["over_by"], whole(report, "beer")["over_by"]) == ("0.26", "0.80")
    assert held(report) == {"beer": 1, "sides": 2}
    # held to 30 and to 45 each is 2.1 within, and no money says which: as the menu lists them
    report = dishes(aiming(h, None, {"sides": 30, "beer": 45}))
    assert [its["code"] for its in report["categories"] if "whole" in its] == ["sides", "beer"]
    assert held(report) == {"sides": 1, "beer": 2}
    # the menu is put in another order, the beers before the appetizers: so are the two
    today = h.c.app.state.menu.defs
    today.categories["beer"] = replace(today.categories["beer"], sort=-1)
    report = dishes(h)
    assert [its["code"] for its in report["categories"] if "whole" in its] == ["beer", "sides"]
    assert held(report) == {"beer": 1, "sides": 2}


def test_the_places_run_from_one_with_none_left_out_and_follow_what_is_said():
    h = aiming(week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"}))), 30, {"beer": 15})
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        report = dishes(h, first, last)
        told = sorted((its["whole"] for its in report["categories"] if "whole" in its), key=lambda w: w["place"])
        assert told and [said["place"] for said in told] == list(range(1, len(told) + 1))
        # those over their number first, the most money first among those as far over as each other; then
        # those within it. Each is over exactly where its food cost, as shown, is over its number
        assert [("over_by" in said) for said in told] == sorted((("over_by" in said) for said in told), reverse=True)
        for its in report["categories"]:
            if "whole" in its:
                is_over = Decimal(its["cost_percent"]) > its["whole"]["aim_percent"]
                assert ("over_by" in its["whole"]) == is_over, its["code"]
                assert its["whole"]["aim_percent"] == its.get("aim_percent", report["aim_percent"])


def test_what_a_tally_says_of_itself_as_a_whole():
    # 30.05 of 100.00 reads 30.1%: over 30, by the five cents
    apart, said = tally("30.05", "100.00").whole(30)
    assert (apart, said) == (Decimal("0.1"), {"aim_percent": 30, "over_by": "0.05"})
    # 30.04 of 100.00 reads 30.0%: nothing that reads 30.0% is over 30
    assert tally("30.04", "100.00").whole(30) == (Decimal("0.0"), {"aim_percent": 30})
    assert tally("30.00", "100.00").whole(30) == (Decimal("0.0"), {"aim_percent": 30})
    # within it: how far, and no money
    assert tally("22.00", "100.00").whole(30) == (Decimal("-8.0"), {"aim_percent": 30})
    # four cents of twelve read 33.3%, which is over 30 by less than half a cent: a cent is said, never 0.00
    assert tally("0.04", "0.12").whole(30) == (Decimal("3.3"), {"aim_percent": 30, "over_by": "0.01"})
    # no number, no cost known, or sold for nothing: nothing to hold
    assert tally("30.05", "100.00").whole(None) is None
    plain = _Sold()
    plain.add(NOW, 30, Decimal("20.00"))
    assert plain.whole(30) is None
    assert tally("2.00", "0.00").whole(30) is None
    # only the days read are held: a cost known for the days before alone is nothing to hold
    earlier = _Sold()
    earlier.add(1, 4, Decimal("28.00"), (Decimal("12.00"), 4, Decimal("28.00")))
    assert earlier.whole(30) is None


# --- a dish with its own number is no part of its category as a whole -------------------------------------------

OF_A_WHOLE = ("whole", "apart", "rest")
"""What a category says only of its dishes together against their number."""

SOLD_KEYS = ("count", "amount", "cost", "costed_count", "costed_amount")
"""What a row says was sold and what it cost, in the days read; the same with `before_` of the days before."""


def left_out(report: dict, code: str) -> tuple[int, dict] | None:
    """How many dishes that aim for their own a category was held without, and what the others came to (what
    was held); None where it says neither. It never says the one without the other."""
    its = category(report, code)
    assert ("apart" in its) == ("rest" in its), its
    return (its["apart"], its["rest"]) if "apart" in its else None


def its_figures(report: dict, code: str) -> dict:
    """A category's own figures: everything it says but what is of its dishes together against their number."""
    return {key: value for key, value in category(report, code).items() if key not in OF_A_WHOLE}


def test_a_dish_with_its_own_number_is_left_out_of_what_its_category_is_held_for():
    h = bar_and_kitchen()
    # the appetizers aim for 20 and are over by 9.17, and the spring roll, the wings and the platter put them
    # there; with no dish aiming for its own, no category says that it left one out
    plain = dishes(aiming(h, 30, {"sides": 20}))
    assert whole(plain, "sides") == {"aim_percent": 20, "over_by": "9.17", "place": 1}
    assert [one[0] for one in named(plain, "sides")] == ["SPRINGROLL", "WINGS", "PUPU"]
    assert not any(key in its for its in plain["categories"] for key in ("apart", "rest"))
    # the spring roll (84.6%) gets 90 of its own and is within it. The appetizers are held without it: the
    # other seventeen cost 24.00 of the 105.65 they sold for, 22.7%, and 20% of that is 21.13
    report = dishes(aiming(h, 30, {"sides": 20}, {"SPRINGROLL": 90}))
    assert over(dish(report, "Spring roll")) is None and its_own(dish(report, "Spring roll")) == 90
    assert whole(report, "sides") == {"aim_percent": 20, "over_by": "2.87", "place": 1}
    # it names the dishes that go by its number and are over it, and the spring roll is none of them
    assert named(report, "sides") == [("WINGS", "Chicken wings", "4.26"), ("PUPU", "Pu Pu Platter", "0.61")]
    # and it says that it left one out, and what the others came to
    assert left_out(report, "sides") == (
        1,
        {
            "count": 17,
            "amount": "105.65",
            "before_count": 0,
            "before_amount": "0.00",
            "cost": "24.00",
            "costed_count": 17,
            "costed_amount": "105.65",
            "left": "81.65",
            "cost_percent": "22.7",
            "before_cost": "0.00",
            "before_costed_count": 0,
            "before_costed_amount": "0.00",
            "before_left": "0.00",
            "before_cost_percent": None,
        },
    )
    # the category's own figures are every dish's still, the spring roll's among them: every sale stays in
    sides = category(report, "sides")
    assert (sides["count"], sides["amount"], sides["cost"], sides["cost_percent"]) == (20, "115.40", "32.25", "27.9")
    assert its_figures(report, "sides") == its_figures(plain, "sides")
    # a category none of whose dishes aims for its own says what it said
    assert category(report, "beer") == category(plain, "beer") and left_out(report, "beer") is None
    assert report["aim_percent"] == plain["aim_percent"] == 30
    # held to 22, the others are 0.7 over where all four were 5.9 over: the bar, 1.5 over its 30, now stands first
    assert held(dishes(aiming(h, 30, {"sides": 22}, {}))) == {"sides": 1, "beer": 2}
    report = dishes(aiming(h, 30, {"sides": 22}, {"SPRINGROLL": 90}))
    assert whole(report, "sides") == {"aim_percent": 22, "over_by": "0.76", "place": 2}  # 24.00 less 23.24
    assert held(report) == {"beer": 1, "sides": 2}


def test_leaving_a_dish_out_works_both_ways():
    h = bar_and_kitchen()
    # all four appetizers are at 27.9%, within the location's 30
    assert whole(dishes(aiming(h, 30)), "sides") == {"aim_percent": 30, "place": 2}
    # the egg roll (14.3%) must earn more and aims for 10. Without it the others cost 27.25 of 80.40, 33.9%:
    # over 30 by 3.13 (30% of 80.40 is 24.12), and the spring roll is what puts them there
    report = dishes(aiming(h, 30, {}, {"EGGROLL": 10}))
    assert whole(report, "sides") == {"aim_percent": 30, "over_by": "3.13", "place": 1}
    assert named(report, "sides") == [("SPRINGROLL", "Spring roll", "5.33")]
    count, rest = left_out(report, "sides")
    assert (count, rest["count"], rest["cost"], rest["costed_amount"], rest["cost_percent"]) == (
        1,
        10,
        "27.25",
        "80.40",
        "33.9",
    )
    # the egg roll is held all the same: to its own 10, which it is over
    assert over(dish(report, "Egg roll")) == ("5.00", "3.50")
    assert held(report) == {"sides": 1, "beer": 2}


def test_a_dish_is_left_out_whatever_its_own_number_and_whether_it_is_over_it():
    h = bar_and_kitchen()
    for own_number in (AIM_LEAST, 30, 84, 85, AIM_MOST):
        # (30 is the number the spring roll would go by anyway: typed for the dish, it is the dish's own)
        report = dishes(aiming(h, 30, {}, {"SPRINGROLL": own_number}))
        assert left_out(report, "sides")[0] == 1, own_number
        assert category(report, "sides")["rest"]["cost_percent"] == "22.7", own_number
        assert whole(report, "sides") == {"aim_percent": 30, "place": 2}, own_number


def test_only_a_dish_with_a_cost_known_is_said_to_be_left_out():
    # a number for a dish the menu does not have: nothing
    h = bar_and_kitchen()
    plain = dishes(aiming(h, 30, {"sides": 20}))
    assert dishes(aiming(h, 30, {"sides": 20}, {"NOPE": 12}))["categories"] == plain["categories"]
    # a number for a dish that sold nothing, in the days read or before them: the dish says its number, and
    # its category was held without nothing of it, so it says nothing
    quiet = night(type_costs(hub(), APPS | BAR), eggroll=10, wings=6, draft=4, beer=4)
    plain = dishes(aiming(quiet, 30, {"sides": 20}))
    report = dishes(aiming(quiet, 30, {"sides": 20}, {"SPRINGROLL": 90}))
    assert its_own(dish(report, "Spring roll")) == 90 and dish(report, "Spring roll")["count"] == 0
    assert report["categories"] == plain["categories"]
    # a cost for the draft and none for the Tsingtao, which aims for 50: nothing of the Tsingtao was held
    # before, so nothing is left out now, and the bar is held for its four pints as it was
    part = night(type_costs(hub(), APPS | {"DRAFT:pint": "3.00"}), eggroll=10, draft=4, beer=4)
    report = dishes(aiming(part, 30, {}, {"TSINGTAO": 50}))
    assert left_out(report, "beer") is None
    assert category(report, "beer") == category(dishes(aiming(part, 30, {}, {})), "beer")
    assert category(report, "beer")["whole"]["over_by"] == "3.60"


def test_a_category_with_no_number_to_go_by_says_nothing_of_a_dish_left_out():
    h = bar_and_kitchen()
    # the spring roll aims for 90 and nothing else for anything: no category is held, so none left one out
    report = dishes(aiming(h, None, {}, {"SPRINGROLL": 90}))
    assert not any(key in its for its in report["categories"] for key in (*OF_A_WHOLE, "aim_percent"))
    # the bar alone has a number: the appetizers still say nothing, and the bar is held with every dish of it
    report = dishes(aiming(h, None, {"beer": 45}, {"SPRINGROLL": 90}))
    assert left_out(report, "sides") is None and "whole" not in category(report, "sides")
    assert held(report) == {"beer": 1} and left_out(report, "beer") is None
    # the "Off the menu now" of a dish gone from the menu is no category: it is held to nothing and says nothing
    today = h.c.app.state.menu.defs
    del today.items["SPRINGROLL"]
    today.entries[:] = [entry for entry in today.entries if entry.item != "SPRINGROLL"]
    report = dishes(aiming(h, 30, {}, {"SPRINGROLL": 90}))
    assert not any(key in category(report, "") for key in OF_A_WHOLE)
    assert left_out(report, "sides") is None and whole(report, "sides") == {"aim_percent": 30, "place": 2}


def test_with_every_dish_of_it_left_out_a_category_is_held_for_nothing():
    h = bar_and_kitchen()
    report = dishes(aiming(h, 30, {}, {"EGGROLL": 20, "SPRINGROLL": 90, "WINGS": 30, "PUPU": 30}))
    # it says how many, and that nothing is left: no cost is said of nothing sold, and it takes no place
    assert left_out(report, "sides") == (4, {"count": 0, "amount": "0.00", "before_count": 0, "before_amount": "0.00"})
    assert "whole" not in category(report, "sides")
    assert held(report) == {"beer": 1}
    # its own figures are what they were
    assert its_figures(report, "sides") == its_figures(dishes(aiming(h, 30, {}, {})), "sides")


def test_a_dish_the_menu_shows_no_more_is_not_left_out_though_it_has_a_number():
    h = aiming(bar_and_kitchen(), 30, {}, {"DRAFT": 45})
    # the draft aims for 45: the bar is held for its bottles alone, 5.00 of 26.00, and is within 30
    report = dishes(h)
    assert whole(report, "beer") == {"aim_percent": 30, "place": 2}
    assert left_out(report, "beer")[0] == 1 and category(report, "beer")["rest"]["cost_percent"] == "19.2"
    # switched off, the draft says nothing of its number, and is held to none of its own: it counts in the
    # bar as any dish the menu shows no more, and the bar is over 30 by 0.80 because of it
    today = h.c.app.state.menu.defs
    today.items["DRAFT"] = replace(today.items["DRAFT"], active=False)
    report = dishes(h)
    assert its_own(dish(report, "House draft")) is None
    assert left_out(report, "beer") is None
    assert whole(report, "beer") == {"aim_percent": 30, "over_by": "0.80", "place": 1}
    assert named(report, "beer") == [("DRAFT", "House draft", "3.60")]


def test_a_dish_left_out_is_left_out_of_the_days_before_too():
    # this Monday ten egg rolls and six wings; the Monday before, three spring rolls and nothing else
    h = night(type_costs(hub(), APPS | BAR), eggroll=10, wings=6)
    night(h, "w1", day=9, spring=3)
    plain = dishes(aiming(h, 30))
    report = dishes(aiming(h, 30, {}, {"SPRINGROLL": 90}))
    # the appetizers' own days before are the spring rolls'
    sides = category(report, "sides")
    assert (sides["before_count"], sides["before_cost"], sides["before_cost_percent"]) == (3, "8.25", "84.6")
    # the others sold nothing then. The dish is said to be left out though it sold nothing in the days read
    count, rest = left_out(report, "sides")
    assert (count, rest["count"], rest["cost_percent"]) == (1, 16, "22.5")
    assert (rest["before_count"], rest["before_cost"], rest["before_cost_percent"]) == (0, "0.00", None)
    # and what is held of the days read is what it was: the spring roll sold none in them
    assert category(report, "sides")["whole"] == category(plain, "sides")["whole"] == {"aim_percent": 30, "place": 1}


def test_what_is_held_is_the_category_less_its_dishes_that_aim_for_their_own():
    numbers = {"DRAFT": 45, "EGGROLL": 10, "GTC": 20, "SPRINGROLL": 85}
    h = aiming(week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"}))), 30, {"beer": 15}, numbers)
    plain = aiming(week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"}))), 30, {"beer": 15})
    seen = 0
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        report, was = dishes(h, first, last), dishes(plain, first, last)
        for its in report["categories"]:
            code = its["code"]
            # a category's own figures are what they are with no dish aiming for its own
            assert its_figures(report, code) == its_figures(was, code), code
            theirs = [
                row
                for row in report["dishes"]
                if (row["menu"], row["category"]) == (its["menu"], code) and "aim_own" in row
            ]
            costed = [row for row in theirs if row.get("costed_count") or row.get("before_costed_count")]
            if not costed or "aim_percent" not in (its.get("whole") or its | report):
                continue
            count, rest = left_out(report, code)
            assert count == len(costed), code
            seen += count
            # what the others came to is the category less those dishes, in the days read and in the ones before
            for key in (*SOLD_KEYS, *(f"before_{key}" for key in SOLD_KEYS)):
                less = Decimal(its.get(key, 0)) - sum(Decimal(row.get(key, 0)) for row in theirs)
                assert Decimal(rest.get(key, 0)) == less, (code, key)
            # and the category is held for exactly that: over where the others' food cost is over its number
            if "whole" in its:
                assert ("over_by" in its["whole"]) == (Decimal(rest["cost_percent"]) > its["whole"]["aim_percent"])
                assert not any(one["item"] in numbers for one in its["whole"].get("over_from", []))
            else:
                assert "cost_percent" not in rest or rest["cost_percent"] is None
    assert seen >= 4


# --- one dish's number by itself (what Dishes sold sends) -------------------------------------------------------


def aim_dish(h: Hub, code: object, percent: object = None):
    """What Dishes sold sends from under a dish when a manager types the dish's own number (None: the box
    emptied): the one dish and nothing else."""
    return h.c.put("/settings/food_cost/dish", json={"dish": code, "aim_percent": percent}, headers=h.manager())


def all_kept(h: Hub) -> tuple:
    return (kept(h), own(h), own_dishes(h))


def test_one_dish_is_given_its_own_number_and_every_other_number_stays():
    h = aiming(hub(), 30, {"beer": 22}, {"DRAFT": 45})
    assert aim_dish(h, "SPRINGROLL", 85).json() == with_own(30, {"beer": 22}, {"DRAFT": 45, "SPRINGROLL": 85})
    assert all_kept(h) == (30, {"beer": 22}, {"DRAFT": 45, "SPRINGROLL": 85})
    # another number for a dish that has one, and the least and the most there are
    assert aim_dish(h, "DRAFT", 40).json() == with_own(30, {"beer": 22}, {"DRAFT": 40, "SPRINGROLL": 85})
    for least_or_most in (AIM_LEAST, AIM_MOST):
        assert aim_dish(h, "WINGS", least_or_most).json()["dishes"]["WINGS"] == least_or_most
    # emptied (null, or nothing said of the number): the one dish has none of its own any more
    assert aim_dish(h, "WINGS").json() == with_own(30, {"beer": 22}, {"DRAFT": 40, "SPRINGROLL": 85})
    emptied = h.c.put("/settings/food_cost/dish", json={"dish": "DRAFT"}, headers=h.manager())
    assert emptied.json() == with_own(30, {"beer": 22}, {"SPRINGROLL": 85})
    # of a dish with none of its own there is nothing to take away, and nothing changes
    assert aim_dish(h, "PUPU").json() == with_own(30, {"beer": 22}, {"SPRINGROLL": 85})
    assert all_kept(h) == (30, {"beer": 22}, {"SPRINGROLL": 85})
    # a dish may have one where neither the location nor its category has any
    assert aim_dish(hub(), "DRAFT", 45).json() == with_own(None, {}, {"DRAFT": 45})


def test_what_was_saved_elsewhere_since_the_list_was_read_is_kept():
    # Dishes sold was read while the restaurant aimed for 30. Location then saved another number for the
    # restaurant, for a category and for two dishes; the one dish is all Dishes sold says, so none of it is lost
    h = aiming(hub(), 30, {"beer": 22}, {"DRAFT": 45})
    aiming(h, 28, {"rolls": 35}, {"DRAFT": 44, "WINGS": 40})
    saved = aim_dish(h, "SPRINGROLL", 85)
    assert saved.json() == with_own(28, {"rolls": 35}, {"DRAFT": 44, "SPRINGROLL": 85, "WINGS": 40})
    assert aim_dish(h, "WINGS").json() == with_own(28, {"rolls": 35}, {"DRAFT": 44, "SPRINGROLL": 85})
    # and Location, saving after, says all of them again as it always did
    assert aim(h, 28, {"rolls": 35}, {"DRAFT": 44}).json() == with_own(28, {"rolls": 35}, {"DRAFT": 44})


@pytest.mark.parametrize("bad", [0, 100, -3, 250, 22.5, "abc", [22], {"percent": 22}])
def test_a_number_for_one_dish_that_is_no_whole_percent_is_refused_and_nothing_changes(bad):
    h = aiming(hub(), 30, {"rolls": 35}, {"WINGS": 40})
    for code in ("WINGS", "DRAFT"):  # one that has its own, and one that has none
        refused = aim_dish(h, code, bad)
        assert refused.status_code == 422, refused.text
    assert all_kept(h) == (30, {"rolls": 35}, {"WINGS": 40})


@pytest.mark.parametrize("code", ["", " WINGS", "WINGS ", "x" * (AIM_DISH_CODE_MAX + 1), 7, None, ["WINGS"]])
def test_a_number_for_what_cannot_be_a_dish_s_code_is_refused_and_nothing_changes(code):
    h = aiming(hub(), 30, {"rolls": 35}, {"WINGS": 40})
    refused = aim_dish(h, code, 25)
    assert refused.status_code == 422, refused.text
    assert all_kept(h) == (30, {"rolls": 35}, {"WINGS": 40})


def test_the_longest_code_takes_a_number_and_a_dish_the_menu_lacks_is_not_looked_up():
    h = aiming(hub(), 30)
    long = "x" * AIM_DISH_CODE_MAX
    assert aim_dish(h, long, 25).json()["dishes"] == {long: 25}
    # (as for all the dishes at once: one the menu has not is kept, holds nothing and says nothing)
    plain = dishes(aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30))
    other = aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30)
    assert aim_dish(other, "NOPE", 12).json()["dishes"] == {"NOPE": 12}
    assert dishes(other) == plain


def test_one_by_one_no_more_dishes_take_a_number_than_all_at_once():
    most = {f"d{n:04}": 30 for n in range(AIM_DISHES_MAX)}
    h = aiming(hub(), 30, {}, most)
    refused = aim_dish(h, "one-more", 30)
    assert refused.status_code == 422, refused.text
    assert "dishes" in refused.json()["detail"]["message"]
    assert own_dishes(h) == most
    # one that has its own takes another number, and one taken away makes room for one more
    assert aim_dish(h, "d0000", 31).status_code == 200
    assert aim_dish(h, "d0001").status_code == 200
    assert aim_dish(h, "one-more", 30).status_code == 200
    after = {code: number for code, number in most.items() if code != "d0001"} | {"d0000": 31, "one-more": 30}
    assert own_dishes(h) == after and len(after) == AIM_DISHES_MAX


def test_only_a_manager_gives_one_dish_its_number():
    h = aiming(hub(), 30, {}, {"DRAFT": 45})
    asked = {"dish": "DRAFT", "aim_percent": 5}
    server = h.c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    for headers in ({}, {"authorization": "Bearer nobody"}, {"authorization": f"Bearer {server.get('token', 'x')}"}):
        assert h.c.put("/settings/food_cost/dish", json=asked, headers=headers).status_code == 401
    # a server handed the menu editor or the reports reads the numbers, and sets none: not one dish's either
    for power in ("menu", "reports"):
        assert h.c.put("/settings/powers", json={"roles": {power: ["server"]}}, headers=h.manager()).status_code == 200
        amy = session(h, "1111", power)
        for one in (asked, {"dish": "DRAFT"}, {"dish": "WINGS", "aim_percent": 40}):
            refused = h.c.put("/settings/food_cost/dish", json=one, headers=amy)
            assert refused.status_code == 403, refused.text
            assert refused.json()["detail"] == {"error": "not_allowed", "role": "server", "power": "settings"}
    assert all_kept(h) == (30, {}, {"DRAFT": 45})


def test_dishes_sold_reads_one_dish_s_number_as_it_reads_the_same_number_typed_under_location():
    def rung() -> Hub:
        return aiming(bar_and_kitchen(), 30, {"beer": 22})

    h = rung()
    assert aim_dish(h, "SPRINGROLL", 85).status_code == 200
    report = dishes(h)
    roll = dish(report, "Spring roll")
    assert (over(roll), its_own(roll), held_at(roll)) == (None, 85, None)
    # the dish is held to its own, and its category without it
    assert left_out(report, "sides") is not None and left_out(report, "sides")[0] == 1
    assert report == dishes(aiming(rung(), 30, {"beer": 22}, {"SPRINGROLL": 85}))
    # taken away again, the list reads as it did before the dish had any
    assert aim_dish(h, "SPRINGROLL").status_code == 200
    assert dishes(h) == dishes(rung())
    # and Today reads the same numbers (the days are the seven before today)
    assert today(h) == today(rung())


def test_one_dish_s_number_changes_no_price_no_sale_and_no_other_figure():
    def rung() -> Hub:
        return week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"})))

    plain, aimed = rung(), aiming(rung(), 30, {"beer": 15})
    for code, number in (("DRAFT", 45), ("EGGROLL", 10), ("GTC", 20), ("SPRINGROLL", 85)):
        assert aim_dish(aimed, code, number).status_code == 200
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        assert any("aim_own" in row for row in dishes(aimed, first, last)["dishes"])
        assert unmarked(dishes(aimed, first, last)) == dishes(plain, first, last)
        assert sales(aimed, first, last) == sales(plain, first, last)
        assert sheet(aimed, first, last) == sheet(plain, first, last)
    assert aimed.c.get("/menu").json() == plain.c.get("/menu").json()
    # no ordering screen is told
    for path in ("/menu", "/orders?hours=24", "/settings/quotes", "/settings/pin_entry"):
        answer = aimed.c.get(path)
        assert answer.status_code == 200, path
        assert "aim" not in answer.text and "food_cost" not in answer.text, path


def test_one_dish_s_number_is_written_over_what_the_reports_trust_and_no_more():
    # kept by a hub from before a dish had its own: the location's and the categories' stay
    h = hub()
    store = h.c.app.state.settings
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}})
    assert aim_dish(h, "WINGS", 40).json() == with_own(30, {"beer": 22}, {"WINGS": 40})
    # a value no manager could have saved holds nothing in any report, and is not carried along
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}, "dishes": {"DRAFT": 0}})
    assert aim_dish(h, "WINGS", 40).json() == with_own(None, {}, {"WINGS": 40})
    assert all_kept(h) == (None, {}, {"WINGS": 40})


# --- one category's number by itself (what Dishes sold sends) ---------------------------------------------------


def aim_category(h: Hub, code: object, percent: object = None):
    """What Dishes sold sends from over a category's dishes when a manager types the category's own number
    (None: the box emptied): the one category and nothing else."""
    asked = {"category": code, "aim_percent": percent}
    return h.c.put("/settings/food_cost/category", json=asked, headers=h.manager())


def test_one_category_is_given_its_own_number_and_every_other_number_stays():
    h = aiming(hub(), 30, {"beer": 22}, {"DRAFT": 45})
    assert aim_category(h, "sides", 28).json() == with_own(30, {"beer": 22, "sides": 28}, {"DRAFT": 45})
    assert all_kept(h) == (30, {"beer": 22, "sides": 28}, {"DRAFT": 45})
    # another number for a category that has one, and the least and the most there are
    assert aim_category(h, "beer", 20).json() == with_own(30, {"beer": 20, "sides": 28}, {"DRAFT": 45})
    for least_or_most in (AIM_LEAST, AIM_MOST):
        assert aim_category(h, "rolls", least_or_most).json()["categories"]["rolls"] == least_or_most
    # emptied (null, or nothing said of the number): the one category has none of its own any more
    assert aim_category(h, "rolls").json() == with_own(30, {"beer": 20, "sides": 28}, {"DRAFT": 45})
    emptied = h.c.put("/settings/food_cost/category", json={"category": "beer"}, headers=h.manager())
    assert emptied.json() == with_own(30, {"sides": 28}, {"DRAFT": 45})
    # of a category with none of its own there is nothing to take away, and nothing changes
    assert aim_category(h, "soup").json() == with_own(30, {"sides": 28}, {"DRAFT": 45})
    assert all_kept(h) == (30, {"sides": 28}, {"DRAFT": 45})
    # a category may have one where the location has none
    assert aim_category(hub(), "beer", 22).json() == with_own(None, {"beer": 22})


def test_a_category_and_a_dish_of_one_code_each_keep_their_own():
    # the code of a category is no dish's, whatever it is spelled like: one call never touches the other's
    h = aiming(hub(), 30)
    assert aim_category(h, "DRAFT", 20).json() == with_own(30, {"DRAFT": 20})
    assert aim_dish(h, "DRAFT", 45).json() == with_own(30, {"DRAFT": 20}, {"DRAFT": 45})
    assert aim_category(h, "DRAFT").json() == with_own(30, {}, {"DRAFT": 45})
    assert aim_dish(h, "DRAFT").json() == only(30)


def test_what_was_saved_elsewhere_since_the_list_was_read_is_kept_with_a_category_too():
    # Dishes sold was read while the restaurant aimed for 30. Location then saved another number for the
    # restaurant, for a category and for two dishes; the one category is all Dishes sold says, so none is lost
    h = aiming(hub(), 30, {"beer": 22}, {"DRAFT": 45})
    aiming(h, 28, {"rolls": 35}, {"DRAFT": 44, "WINGS": 40})
    saved = aim_category(h, "sides", 26)
    assert saved.json() == with_own(28, {"rolls": 35, "sides": 26}, {"DRAFT": 44, "WINGS": 40})
    assert aim_category(h, "rolls").json() == with_own(28, {"sides": 26}, {"DRAFT": 44, "WINGS": 40})
    # a dish given its own from Dishes sold in between is kept as well
    assert aim_dish(h, "PUPU", 33).status_code == 200
    assert aim_category(h, "beer", 15).json() == with_own(
        28, {"beer": 15, "sides": 26}, {"DRAFT": 44, "PUPU": 33, "WINGS": 40}
    )
    # and Location, saving after, says all of them again as it always did
    assert aim(h, 28, {"rolls": 35}, {"DRAFT": 44}).json() == with_own(28, {"rolls": 35}, {"DRAFT": 44})


@pytest.mark.parametrize("bad", [0, 100, -3, 250, 22.5, "abc", [22], {"percent": 22}])
def test_a_number_for_one_category_that_is_no_whole_percent_is_refused_and_nothing_changes(bad):
    h = aiming(hub(), 30, {"rolls": 35}, {"WINGS": 40})
    for code in ("rolls", "beer"):  # one that has its own, and one that has none
        refused = aim_category(h, code, bad)
        assert refused.status_code == 422, refused.text
    assert all_kept(h) == (30, {"rolls": 35}, {"WINGS": 40})


@pytest.mark.parametrize("code", ["", " beer", "beer ", "x" * (AIM_CATEGORY_CODE_MAX + 1), 7, None, ["beer"]])
def test_a_number_for_what_cannot_be_a_category_s_code_is_refused_and_nothing_changes(code):
    h = aiming(hub(), 30, {"rolls": 35}, {"WINGS": 40})
    refused = aim_category(h, code, 25)
    assert refused.status_code == 422, refused.text
    assert all_kept(h) == (30, {"rolls": 35}, {"WINGS": 40})


def test_the_longest_code_takes_a_number_and_a_category_the_menu_lacks_is_not_looked_up():
    h = aiming(hub(), 30)
    long = "x" * AIM_CATEGORY_CODE_MAX
    assert aim_category(h, long, 25).json()["categories"] == {long: 25}
    # (as for all the categories at once: one the menu has not is kept, holds nothing and says nothing)
    plain = dishes(aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30))
    other = aiming(night(type_costs(hub(), APPS), eggroll=2, spring=2), 30)
    assert aim_category(other, "nope", 12).json()["categories"] == {"nope": 12}
    assert dishes(other) == plain


def test_one_by_one_no_more_categories_take_a_number_than_all_at_once():
    most = {f"c{n:03}": 30 for n in range(AIM_CATEGORIES_MAX)}
    h = aiming(hub(), 30, most)
    refused = aim_category(h, "one-more", 30)
    assert refused.status_code == 422, refused.text
    assert "categories" in refused.json()["detail"]["message"]
    assert own(h) == most
    # one that has its own takes another number, and one taken away makes room for one more
    assert aim_category(h, "c000", 31).status_code == 200
    assert aim_category(h, "c001").status_code == 200
    assert aim_category(h, "one-more", 30).status_code == 200
    after = {code: number for code, number in most.items() if code != "c001"} | {"c000": 31, "one-more": 30}
    assert own(h) == after and len(after) == AIM_CATEGORIES_MAX


def test_only_a_manager_gives_one_category_its_number():
    h = aiming(hub(), 30, {"beer": 22})
    asked = {"category": "beer", "aim_percent": 5}
    server = h.c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    for headers in ({}, {"authorization": "Bearer nobody"}, {"authorization": f"Bearer {server.get('token', 'x')}"}):
        assert h.c.put("/settings/food_cost/category", json=asked, headers=headers).status_code == 401
    # a server handed the menu editor or the reports reads the numbers, and sets none: not one category's either
    for power in ("menu", "reports"):
        assert h.c.put("/settings/powers", json={"roles": {power: ["server"]}}, headers=h.manager()).status_code == 200
        amy = session(h, "1111", power)
        for one in (asked, {"category": "beer"}, {"category": "sides", "aim_percent": 40}):
            refused = h.c.put("/settings/food_cost/category", json=one, headers=amy)
            assert refused.status_code == 403, refused.text
            assert refused.json()["detail"] == {"error": "not_allowed", "role": "server", "power": "settings"}
    assert all_kept(h) == (30, {"beer": 22}, {})


def test_dishes_sold_reads_one_category_s_number_as_it_reads_the_same_number_typed_under_location():
    def rung() -> Hub:
        return aiming(bar_and_kitchen(), 30, {}, {"SPRINGROLL": 85})

    h = rung()
    assert aim_category(h, "beer", 22).status_code == 200
    report = dishes(h)
    assert category(report, "beer")["aim_percent"] == 22 and "aim_percent" not in category(report, "sides")
    # the beers are held to their own number, the rest to the restaurant's, and a dish with its own keeps it
    assert category(report, "beer")["whole"]["aim_percent"] == 22
    assert category(report, "sides")["whole"]["aim_percent"] == 30
    assert its_own(dish(report, "Spring roll")) == 85
    assert report == dishes(aiming(rung(), 30, {"beer": 22}, {"SPRINGROLL": 85}))
    # taken away again, the list reads as it did before the category had any
    assert aim_category(h, "beer").status_code == 200
    assert dishes(h) == dishes(rung())
    # and Today reads the same numbers (the days are the seven before today)
    assert today(h) == today(rung())


def which(report: dict, code: str) -> tuple[object, object, object]:
    """Of a category in Dishes sold: the number its dishes go by where that is a category's (`aim_percent`),
    its own number as the hub keeps it (`aim_own`), and the number of the nearest category above it that has
    one (`aim_above`). None for each the row has no key for: a number that is not there is never said as 0."""
    row = category(report, code)
    assert all(row[key] for key in ("aim_percent", "aim_own", "aim_above") if key in row), row
    return row.get("aim_percent"), row.get("aim_own"), row.get("aim_above")


def test_a_category_says_which_number_is_its_own_and_which_is_the_one_above_it():
    # (the box of Dishes sold holds the category's own number, and says what an empty box goes by)
    h = bar_and_kitchen()
    today_s = h.c.app.state.menu.defs
    today_s.categories["beer"] = replace(today_s.categories["beer"], parent="drinks")
    # nothing of its own and nothing above it: none of the three, as before this
    assert which(dishes(aiming(h, 30)), "beer") == (None, None, None)
    # the one above it has a number: it goes by that, and none is its own
    report = dishes(aiming(h, 30, {"drinks": 15}))
    assert which(report, "beer") == (15, None, 15)
    assert which(report, "drinks") == (15, 15, None) and which(report, "sides") == (None, None, None)
    # its own counts first, and the one above it is still said: what it would go by with its own taken away
    report = dishes(aiming(h, 30, {"drinks": 15, "beer": 45}))
    assert which(report, "beer") == (45, 45, 15) and which(report, "drinks") == (15, 15, None)
    # its own with nothing above it, and the same number as the one above it is its own all the same
    assert which(dishes(aiming(h, 30, {"beer": 45})), "beer") == (45, 45, None)
    assert which(dishes(aiming(h, None, {"drinks": 15, "beer": 15})), "beer") == (15, 15, 15)
    # typed from Dishes sold it reads the same, and emptied there the one above it is what is left
    assert aim_category(aiming(h, 30, {"drinks": 15}), "beer", 45).status_code == 200
    assert which(dishes(h), "beer") == (45, 45, 15)
    assert aim_category(h, "beer").status_code == 200
    assert which(dishes(h), "beer") == (15, None, 15)


def test_a_category_two_above_is_the_one_above_where_the_nearest_has_none_and_a_dish_s_own_is_not():
    h = bar_and_kitchen()
    today_s = h.c.app.state.menu.defs
    today_s.categories["beer"] = replace(today_s.categories["beer"], parent="drinks")
    today_s.categories["drinks"] = replace(today_s.categories["drinks"], parent="sides")
    # the nearest above the beers that has a number is two above them
    report = dishes(aiming(h, 30, {"sides": 28, "beer": 45}, {"DRAFT": 60}))
    assert which(report, "beer") == (45, 45, 28) and which(report, "sides") == (28, 28, None)
    # the nearer one counts once it has one
    assert which(dishes(aiming(h, 30, {"sides": 28, "drinks": 15, "beer": 45})), "beer") == (45, 45, 15)
    # a dish's own number is the dish's: it is no number of its category, nor of the one above
    report = dishes(aiming(h, 30, {}, {"DRAFT": 60}))
    assert which(report, "beer") == (None, None, None) and its_own(dish(report, "House draft")) == 60
    # a category the menu lacks, or a dish of one code with a category, gives no row a number
    assert which(dishes(aiming(h, 30, {"brunch": 12, "DRAFT": 9})), "beer") == (None, None, None)


def test_one_category_s_number_changes_no_price_no_sale_and_no_other_figure():
    def rung() -> Hub:
        return week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"})))

    plain, aimed = rung(), aiming(rung(), 30)
    for code, number in (("beer", 15), ("sides", 20)):
        assert aim_category(aimed, code, number).status_code == 200
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        assert any("aim_percent" in row for row in dishes(aimed, first, last)["categories"])
        assert unmarked(dishes(aimed, first, last)) == dishes(plain, first, last)
        assert sales(aimed, first, last) == sales(plain, first, last)
        assert sheet(aimed, first, last) == sheet(plain, first, last)
    assert aimed.c.get("/menu").json() == plain.c.get("/menu").json()
    # no ordering screen is told
    for path in ("/menu", "/orders?hours=24", "/settings/quotes", "/settings/pin_entry"):
        answer = aimed.c.get(path)
        assert answer.status_code == 200, path
        assert "aim" not in answer.text and "food_cost" not in answer.text, path


def test_one_category_s_number_is_written_over_what_the_reports_trust_and_no_more():
    # kept by a hub from before a dish had its own: the location's and the other categories' stay
    h = hub()
    store = h.c.app.state.settings
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}})
    assert aim_category(h, "sides", 28).json() == with_own(30, {"beer": 22, "sides": 28})
    # a value no manager could have saved holds nothing in any report, and is not carried along
    store.put("food_cost", {"aim_percent": 30, "categories": {"beer": 0}, "dishes": {"DRAFT": 45}})
    assert aim_category(h, "sides", 28).json() == with_own(None, {"sides": 28})
    assert all_kept(h) == (None, {"sides": 28}, {})


def test_the_hub_says_all_three_of_what_it_keeps_whatever_it_kept_before():
    # (every food cost call declares the same answer, docs/answers.md: the tests' client reads each against it)
    h = hub()
    assert h.c.get("/settings/food_cost", headers=h.manager()).json() == only(None)
    h.c.app.state.settings.put("food_cost", {"aim_percent": 30, "categories": {"beer": 22}})
    said = h.c.get("/settings/food_cost", headers=h.manager())
    assert said.status_code == 200 and set(said.json()) == {"aim_percent", "categories", "dishes"}, said.text


# --- the dishes that put a category over ------------------------------------------------------------------------


def over_dishes(report: dict, code: str) -> dict[str, Decimal]:
    """Every dish of a category that is over the number the category goes by, with the money: reckoned here
    from the dish's own row, to hold what the category names against."""
    its = category(report, code)
    aim_percent = its["whole"]["aim_percent"]
    found = {}
    for row in report["dishes"]:
        if row["category"] != code or row["menu"] != its["menu"] or "cost" not in row or not row["costed_count"]:
            continue
        cost, sold_for = Decimal(row["cost"]), Decimal(row["costed_amount"])
        if sold_for > 0 and Decimal(row["cost_percent"]) > aim_percent:
            found[row["item"]] = max(
                (cost - sold_for * aim_percent / 100).quantize(Decimal("0.01"), "ROUND_HALF_UP"), Decimal("0.01")
            )
        elif sold_for <= 0 and cost > 0:
            found[row["item"]] = cost
    return found


def test_a_category_over_its_number_names_the_dishes_that_put_it_there():
    # the bar is over 30 by 0.80. Its pints cost 12.00 of the 28.00 they sold for, 3.60 more than 30% of it;
    # the bottles are within 30 and give 2.80 of that back
    report = dishes(aiming(bar_and_kitchen(), 30))
    assert named(report, "beer") == [("DRAFT", "House draft", "3.60")]
    assert category(report, "beer")["whole"] == {
        "aim_percent": 30,
        "over_by": "0.80",
        "place": 1,
        "over_from": [{"item": "DRAFT", "name": "House draft", "over_by": "3.60"}],
    }
    # the appetizers aim for 20 and are over by 9.17: the spring rolls by 6.30 (8.25 less 1.95), the wings
    # by 4.26 (15.00 less 10.74) and the platter by 0.61 (4.00 less 3.39); the egg rolls give 2.00 back
    report = dishes(aiming(bar_and_kitchen(), 30, {"sides": 20}))
    assert whole(report, "sides")["over_by"] == "9.17"
    assert named(report, "sides") == [
        ("SPRINGROLL", "Spring roll", "6.30"),
        ("WINGS", "Chicken wings", "4.26"),
        ("PUPU", "Pu Pu Platter", "0.61"),
    ]
    assert "over_more" not in category(report, "sides")["whole"]
    assert Decimal("6.30") + Decimal("4.26") + Decimal("0.61") - Decimal("2.00") == Decimal("9.17")


def test_a_category_within_its_number_names_no_dish_though_one_of_them_is_over():
    # the appetizers are at 27.9% and aim for 30; their spring rolls alone are at 84.6%
    report = dishes(aiming(bar_and_kitchen(), 30))
    assert dish(report, "Spring roll")["cost_percent"] == "84.6" and over(dish(report, "Spring roll")) is not None
    assert category(report, "sides")["whole"] == {"aim_percent": 30, "place": 2}
    assert named(report, "sides") == []
    # and only a category's `whole` ever names any
    assert not any(key in row for key in NAMED for row in (report, *report["dishes"], *report["categories"]))


def test_three_are_named_at_the_most_the_most_money_first_and_the_rest_are_counted():
    assert OVER_FROM == 3
    # held to 10 all four appetizers are over: the wings by 9.63, the spring rolls by 7.28, the platter by
    # 2.31 and the egg rolls by 1.50
    report = dishes(aiming(bar_and_kitchen(), 30, {"sides": 10}))
    assert named(report, "sides") == [
        ("WINGS", "Chicken wings", "9.63"),
        ("SPRINGROLL", "Spring roll", "7.28"),
        ("PUPU", "Pu Pu Platter", "2.31"),
    ]
    assert category(report, "sides")["whole"]["over_more"] == 1
    assert over_dishes(report, "sides")["EGGROLL"] == Decimal("1.50")
    # held to 12 the egg rolls (14.3%) are still over, held to 15 no more: three are over, and none is counted
    assert category(dishes(aiming(bar_and_kitchen(), 30, {"sides": 12})), "sides")["whole"]["over_more"] == 1
    report = dishes(aiming(bar_and_kitchen(), 30, {"sides": 15}))
    assert len(named(report, "sides")) == 3 and "over_more" not in category(report, "sides")["whole"]


def test_a_dish_named_is_over_by_what_its_own_row_says():
    h = aiming(
        week_before(evening(type_costs(hub(), APPS | BAR | {"GTC:quart": "6.00"}))), 30, {"beer": 15, "sides": 10}
    )
    seen = 0
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        report = dishes(h, first, last)
        for its in report["categories"]:
            said = its.get("whole") or {}
            if "over_by" not in said:
                assert not any(key in said for key in NAMED), its["code"]
                continue
            over_here = over_dishes(report, its["code"])
            told = said.get("over_from", [])
            # every one named is a dish of this category that is over its number, by that money
            assert [Decimal(one["over_by"]) for one in told] == [over_here[one["item"]] for one in told]
            assert [one["name"] for one in told] == [
                next(row["name"] for row in report["dishes"] if row["item"] == one["item"]) for one in told
            ]
            # the most money first, three at the most, and the rest counted
            assert [Decimal(one["over_by"]) for one in told] == sorted(over_here.values(), reverse=True)[:OVER_FROM]
            assert len(told) + said.get("over_more", 0) == len(over_here)
            assert ("over_from" in said) == bool(over_here) and said.get("over_more", 1) > 0
            seen += len(told)
    assert seen >= 3


def test_a_dish_the_menu_shows_no_more_is_named_and_one_gone_from_the_menu_is_not():
    h = aiming(bar_and_kitchen(), 30, {"sides": 20})
    today = h.c.app.state.menu.defs
    # the draft is switched off: it has no price to change, and it is what put the bar over all the same
    today.items["DRAFT"] = replace(today.items["DRAFT"], active=False)
    report = dishes(h)
    assert over(dish(report, "House draft")) is None
    assert named(report, "beer") == [("DRAFT", "House draft", "3.60")]
    # the wings are no dish of the menu any more: they stand in no category, and the appetizers are held,
    # and name their dishes, without them
    del today.items["WINGS"]
    today.entries[:] = [entry for entry in today.entries if entry.item != "WINGS"]
    report = dishes(h)
    assert named(report, "sides") == [("SPRINGROLL", "Spring roll", "6.30"), ("PUPU", "Pu Pu Platter", "0.61")]
    assert "whole" not in category(report, "")


def test_the_days_before_name_no_dish():
    h = aiming(bar_and_kitchen(), 30)
    # the Monday before: forty bottles and nothing else at the bar. This Monday's bar names what it named
    night(h, "w1", day=9, beer=40)
    report = dishes(h)
    assert named(report, "beer") == [("DRAFT", "House draft", "3.60")]
    # and that Monday read by itself is within its number and names nothing
    assert named(dishes(h, "2026-11-09", "2026-11-09"), "beer") == []


def test_a_dish_with_no_cost_known_is_not_named():
    # a cost for the draft and none for the Tsingtao: the bar is held for its pints, and names them
    part = night(type_costs(hub(), APPS | {"DRAFT:pint": "3.00"}), eggroll=10, draft=4, beer=4)
    report = dishes(aiming(part, 30))
    assert named(report, "beer") == [("DRAFT", "House draft", "3.60")]
    assert whole(report, "beer")["over_by"] == "3.60"


def test_naming_the_dishes_changes_no_figure_and_no_place():
    h = bar_and_kitchen()
    report = dishes(aiming(h, 30, {"sides": 20}))
    # everything of an aim taken out, the answer is the one of a hub with no aim
    assert unmarked(report) == unmarked(dishes(aiming(h, None, {})))
    assert held(report) == {"sides": 1, "beer": 2}


def test_what_a_tally_is_over_by():
    # 30.05 of 100.00 reads 30.1%: over 30 by the five cents
    assert tally("30.05", "100.00").over(30) == Decimal("0.05")
    # nothing that reads 30.0% is over 30, and nothing within it
    assert tally("30.04", "100.00").over(30) is None
    assert tally("30.00", "100.00").over(30) is None
    assert tally("22.00", "100.00").over(30) is None
    # over by less than half a cent: a cent is said, never 0.00
    assert tally("0.04", "0.12").over(30) == Decimal("0.01")
    # what sold for nothing has no food cost to read: it is over by all it cost, where that is a cent
    assert tally("2.00", "0.00", 4).over(30) == Decimal("2.00")
    assert tally("0.004", "0.00").over(30) is None
    # no cost known, or one known for the days before alone: nothing
    plain = _Sold()
    plain.add(NOW, 30, Decimal("20.00"))
    assert plain.over(30) is None
    earlier = _Sold()
    earlier.add(1, 4, Decimal("28.00"), (Decimal("12.00"), 4, Decimal("28.00")))
    assert earlier.over(30) is None
    # and a category over its number is over by what `over` says of all its dishes together
    assert tally("30.05", "100.00").whole(30)[1]["over_by"] == str(tally("30.05", "100.00").over(30))


def test_how_the_dishes_over_are_put_in_order():
    def told(*dishes: tuple[str, str, _Sold]) -> dict:
        return _over_from(dishes, 30)

    wings, rolls = ("W", "Wings", tally("40.00", "100.00")), ("R", "Rolls", tally("50.00", "100.00"))
    # the most money first
    assert told(wings, rolls) == {
        "over_from": [
            {"item": "R", "name": "Rolls", "over_by": "20.00"},
            {"item": "W", "name": "Wings", "over_by": "10.00"},
        ]
    }
    assert told(rolls, wings) == told(wings, rolls)
    # as far over as each other: by their names, and two of one name by their codes
    same = [(code, name, tally("40.00", "100.00")) for code, name in (("A9", "Beta"), ("Z1", "Alpha"), ("A1", "Beta"))]
    assert [one["item"] for one in told(*same)["over_from"]] == ["Z1", "A1", "A9"]
    assert [one["item"] for one in told(*reversed(same))["over_from"]] == ["Z1", "A1", "A9"]
    # one that sold for nothing counts with all it cost
    free = ("F", "Free rice", tally("12.00", "0.00", 24))
    assert told(wings, free)["over_from"][0] == {"item": "F", "name": "Free rice", "over_by": "12.00"}
    # none over: not a word; one within its number is not named
    within = ("S", "Soup", tally("10.00", "100.00"))
    assert told(within) == {} and told() == {}
    assert told(within, wings) == {"over_from": [{"item": "W", "name": "Wings", "over_by": "10.00"}]}
    # four over: three named and one counted; five: two counted
    many = [(f"D{n}", f"Dish {n}", tally(f"{40 + n}.00", "100.00")) for n in range(5)]
    assert [one["item"] for one in told(*many[:4])["over_from"]] == ["D3", "D2", "D1"]
    assert told(*many[:4])["over_more"] == 1 and told(*many)["over_more"] == 2
    assert "over_more" not in told(*many[:3])


# --- what Today says of it ----------------------------------------------------------------------------------

WEEK = ("2026-11-10", "2026-11-16")
"""The seven whole days before Tuesday the 17th, the days Today reads the food cost of on that day: `night`'s
Monday is the last of them."""


def on_today(h: Hub) -> dict | None:
    """What Today says of the food cost; None where it says nothing of it."""
    return today(h).get("food_cost")


def tuesday(h: Hub, hour: int = 12) -> Hub:
    """The same hub read on the day after `night`'s Monday."""
    h.now = at(hour, day=17)
    return h


def on_card(code: str, name: str, over_by: str, held_to: int, cost: str, before: str | None = None) -> dict:
    """A category over its number as Today names it: by how much money, the number it is held to, its food
    cost in the seven days, and in the seven before those where anything with a cost sold in them."""
    said = {"menu": "dinner", "code": code, "name": name, "over_by": over_by}
    said |= {"aim_percent": held_to, "cost_percent": cost}
    return said | ({} if before is None else {"before_cost_percent": before})


def test_today_says_the_food_cost_of_the_seven_days_before_and_the_categories_over():
    h = tuesday(aiming(bar_and_kitchen(), 30, {"sides": 20, "beer": 31}))
    cursor = h.store.cursor
    assert on_today(h) == {
        "first": "2026-11-10",
        "last": "2026-11-16",
        "cost_percent": "29.1",  # 49.25 of the 169.40 everything sold for
        "held": 2,
        "over_count": 2,
        # the appetizers are 7.9 over their 20 and the bar 0.5 over its 31: the furthest over first, each
        # with its number and its food cost (32.25 of 115.40, 17.00 of 54.00)
        "over": [
            on_card("sides", "Appetizers", "9.17", 20, "27.9"),
            on_card("beer", "Beer", "0.26", 31, "31.5"),
        ],
    }
    assert h.store.cursor == cursor  # reading changes nothing
    # it is the list's own reading of those days: the figures, which are over, and their order
    report = dishes(h, *WEEK)
    assert on_today(h) == food_cost_of(report)
    assert on_today(h)["cost_percent"] == report["span"]["cost_percent"]
    over = [its for its in report["categories"] if "over_by" in its.get("whole", {})]
    assert [(one["code"], one["over_by"]) for one in on_today(h)["over"]] == [
        (its["code"], its["whole"]["over_by"]) for its in sorted(over, key=lambda its: its["whole"]["place"])
    ]


def test_today_names_the_one_number_only_where_every_dish_goes_by_it():
    h = tuesday(aiming(bar_and_kitchen(), 30, {}))
    said = on_today(h)
    # one number for all: the bar is over it by 0.80 and the appetizers are within it
    assert (said["aim_percent"], said["held"], said["over_count"]) == (30, 2, 1)
    assert said["over"] == [on_card("beer", "Beer", "0.80", 30, "31.5")]
    # a category with one of its own: no one number stands beside the food cost of all the dishes
    said = on_today(aiming(h, 30, {"beer": 45}))
    assert "aim_percent" not in said and said["cost_percent"] == "29.1"
    # and now none is over: the count says so, and nobody is named
    assert (said["held"], said["over_count"], said["over"]) == (2, 0, [])
    assert "over_more" not in said
    # a number for the bar alone: only the bar is held
    said = on_today(aiming(h, None, {"beer": 15}))
    assert "aim_percent" not in said and (said["held"], said["over_count"]) == (1, 1)
    assert said["over"] == [on_card("beer", "Beer", "8.90", 15, "31.5")]
    # a dish with one of its own, and no category with any: not every dish goes by the 30 either
    said = on_today(aiming(h, 30, {}, {"SPRINGROLL": 90}))
    assert "aim_percent" not in said and said["cost_percent"] == "29.1"
    # also one that sold nothing in those days, as a category with its own that sold nothing
    assert "aim_percent" not in on_today(aiming(h, 30, {}, {"GTC": 20}))
    assert "aim_percent" not in on_today(aiming(h, 30, {"drinks": 15}, {}))
    # a number for a dish the menu does not have is nobody's: the one number stands
    assert on_today(aiming(h, 30, {}, {"NOPE": 12}))["aim_percent"] == 30


def test_today_holds_a_category_without_its_dishes_that_aim_for_their_own():
    # the appetizers aim for 20 and the bar for 31; the spring roll is kept cheap on purpose and aims for 90
    h = tuesday(aiming(bar_and_kitchen(), 30, {"sides": 20, "beer": 31}, {"SPRINGROLL": 90}))
    assert on_today(h) == {
        "first": "2026-11-10",
        "last": "2026-11-16",
        "cost_percent": "29.1",  # of everything sold, the spring roll too: 49.25 of 169.40
        "held": 2,
        "over_count": 2,
        # the appetizers without the spring roll are over their 20 by 2.87, where with it they were by 9.17;
        # their food cost is the others' too (24.00 of 105.65), the one the list reads on their row
        "over": [
            on_card("sides", "Appetizers", "2.87", 20, "22.7"),
            on_card("beer", "Beer", "0.26", 31, "31.5"),
        ],
    }
    # it is what Dishes sold says of those days, so the two never disagree
    report = dishes(h, *WEEK)
    assert on_today(h) == food_cost_of(report)
    assert category(report, "sides")["whole"]["over_by"] == "2.87" and left_out(report, "sides")[0] == 1
    assert (
        left_out(report, "sides")[1]["cost_percent"] == "22.7" and category(report, "sides")["cost_percent"] == "27.9"
    )
    # held to the location's 30 the appetizers without it are within, and only the bar is over
    said = on_today(aiming(h, 30, {}, {"SPRINGROLL": 90}))
    assert (said["held"], said["over_count"]) == (2, 1)
    assert said["over"] == [on_card("beer", "Beer", "0.80", 30, "31.5")]
    # and it works the other way: without the egg roll that must earn more, the appetizers are over 30
    said = on_today(aiming(h, 30, {}, {"EGGROLL": 10}))
    assert [(one["code"], one["over_by"]) for one in said["over"]] == [("sides", "3.13"), ("beer", "0.80")]
    # every dish of the only category with a cost aims for its own: nothing is held, and Today says nothing
    alone = night(type_costs(hub(), APPS), eggroll=10, spring=3)
    assert on_today(tuesday(aiming(alone, 30, {}, {"SPRINGROLL": 90})))["held"] == 1
    assert on_today(aiming(alone, 30, {}, {"EGGROLL": 20, "SPRINGROLL": 90})) is None
    # and a number for a dish alone holds no category: Today says nothing of it
    assert on_today(aiming(h, None, {}, {"DRAFT": 30})) is None


def test_today_reads_the_seven_whole_days_before_today_and_no_other():
    h = aiming(bar_and_kitchen(), 30, {})
    # on the Monday itself, at nine: its own dishes are not of the days before it
    assert on_today(h) is None
    week = on_today(tuesday(h))
    assert (week["first"], week["last"]) == WEEK
    # what is rung today plays no part, however much of it there is
    night(h, "t1", day=17, draft=40)
    assert on_today(tuesday(h, 21)) == week
    # one in the morning is still Tuesday's service
    h.now = at(1, day=18)
    assert on_today(h) == week
    # the Monday after, that Monday is the first of the seven days: it is read with Tuesday's forty pints
    h.now = at(12, day=23)
    said = on_today(h)
    assert (said["first"], said["last"]) == ("2026-11-16", "2026-11-22")
    assert said == food_cost_of(dishes(h, "2026-11-16", "2026-11-22"))
    assert said["cost_percent"] == "37.7"  # 49.25 and 120.00 of 169.40 and 280.00
    # and the day after it is the eighth day back: only the pints are left, 120.00 of 280.00
    h.now = at(12, day=24)
    said = on_today(h)
    assert (said["first"], said["last"], said["cost_percent"], said["held"]) == ("2026-11-17", "2026-11-23", "42.9", 1)
    # (the Monday is now of the seven days before, and its bar is what the pints are held beside)
    assert said["over"] == [on_card("beer", "Beer", "36.00", 30, "42.9", "31.5")]
    assert said["before_cost_percent"] == "29.1"
    # a week on, nothing was sold in the seven days
    h.now = at(12, day=30)
    assert on_today(h) is None


def test_today_says_nothing_of_food_cost_until_there_is_a_number_and_a_cost():
    h = tuesday(bar_and_kitchen())
    before = today(h)
    assert "food_cost" not in before
    # a number for a category the menu does not have holds nothing
    assert "food_cost" not in today(aiming(h, None, {"brunch": 12}))
    # with a number, everything else of the answer is what it was
    answer = today(aiming(h, 30, {}))
    assert answer["food_cost"]["held"] == 2
    assert {key: value for key, value in answer.items() if key != "food_cost"} == before
    # the number taken away again: not a word
    assert today(aiming(h, None, {})) == before
    # a number and no cost typed: nothing is known, so nothing is said
    plain = tuesday(aiming(night(hub(), eggroll=10, draft=4), 30, {}))
    assert "food_cost" not in today(plain)
    # a number and costs, and nothing sold in the seven days
    quiet = tuesday(aiming(type_costs(hub(), APPS | BAR), 30, {}))
    assert "food_cost" not in today(quiet)


def test_with_no_number_today_does_not_add_the_dishes_up(monkeypatch: pytest.MonkeyPatch):
    def never(*args: object, **more: object) -> dict:
        raise AssertionError("the dishes were added up with no number to hold them to")

    h = tuesday(bar_and_kitchen())
    monkeypatch.setattr("pos.api.today.dishes_report", never)
    assert "food_cost" not in today(h)
    # nor with a number for a dish alone: no category is then held to anything
    aiming(h, None, {}, {"DRAFT": 30})
    assert "food_cost" not in today(h)
    # with a number they are, for the location's and for a category's own alone
    for numbers in ((30, {}), (None, {"beer": 15})):
        aiming(h, *numbers)
        with pytest.raises(AssertionError, match="no number to hold them to"):
            today(h)


def test_today_is_read_by_whoever_may_see_the_reports_and_by_nobody_else():
    h = tuesday(aiming(bar_and_kitchen(), 30, {}))
    assert h.c.get("/reports/today").status_code == 401
    # a host handed the reports reads what a manager reads, as in Dishes sold
    assert h.c.put("/settings/powers", json={"roles": {"reports": ["host"]}}, headers=h.manager()).status_code == 200
    host = session(h, "3333", "reports")
    assert today(h, host)["food_cost"] == on_today(h)


def test_how_today_picks_the_categories_it_names():
    def its(code: str, place: int | None, over: str | None = None, **more: object) -> dict:
        whole = {"aim_percent": 30, "place": place} | ({"over_by": over} if over else {})
        held = {} if place is None else {"whole": whole}
        return {"menu": "dinner", "menu_name": "Dinner", "code": code, "name": code.title(), **held, **more}

    def told(*categories: dict, aim: int | None = 30, rows: tuple[dict, ...] = ()) -> dict | None:
        span = {"first": "2026-11-10", "last": "2026-11-16", "cost_percent": "31.0"}
        report = {"span": span, "before": {}, "dishes": list(rows), "categories": list(categories)}
        return food_cost_of(report | ({} if aim is None else {"aim_percent": aim}))

    # in the order the list by food cost places them, whatever order the menu has them in
    menu = [
        its("soup", 4, "1.00"),
        its("beer", 1, "2.00"),
        its("rice", 5),
        its("wok", 3, "9.00"),
        its("sushi", 2, "5.00"),
        its("tea", None),
    ]
    said = told(*menu)
    assert [one["code"] for one in said["over"]] == ["beer", "sushi", "wok"]
    assert said["over"][0] == {"menu": "dinner", "code": "beer", "name": "Beer", "over_by": "2.00", "aim_percent": 30}
    # five held and four of them over: three named and one counted
    assert len(said["over"]) == OVER_NAMED
    assert (said["held"], said["over_count"], said["over_more"]) == (5, 4, 1)
    assert told(*reversed(menu)) == said
    # three over: all named, and nothing counted beside them
    three = told(*menu[1:])
    assert (three["over_count"], len(three["over"])) == (3, 3) and "over_more" not in three
    # the days and the food cost of all the dishes are the report's own
    assert (said["first"], said["last"], said["cost_percent"]) == ("2026-11-10", "2026-11-16", "31.0")
    # none held: nothing to say
    assert told(its("tea", None)) is None and told() is None
    # the one number, where there is one and no category has its own
    assert said["aim_percent"] == 30
    assert "aim_percent" not in told(*menu, its("bar", None, aim_percent=22))
    assert "aim_percent" not in told(*menu, aim=None)
    # nor where a dish has its own; a dish that only says what it was held to (over its category's) is no such
    assert "aim_percent" not in told(*menu, rows=({"item": "EGGROLL"}, {"item": "SPRINGROLL", "aim_own": 85}))
    assert told(*menu, rows=({"item": "EGGROLL", "over_aim": True, "aim_percent": 30},))["aim_percent"] == 30
    # and a report read without its dishes (a week of the weeks) is taken as it is
    assert (
        food_cost_of({"span": {"first": "a", "last": "b"}, "categories": menu, "aim_percent": 30})["aim_percent"] == 30
    )


# --- which way it is going: the seven days before those ---------------------------------------------------------

BEFORE = ("2026-11-03", "2026-11-09")
"""The seven days before `WEEK`: the days Dishes sold holds beside it, and so the ones Today does."""


def thursday_before(h: Hub, order_id: str = "b1", *, day: int = 5, **sold: int) -> Hub:
    """One more table, on a day of the seven before `WEEK` (the Thursday unless another is asked for): ten egg
    rolls and a spring roll (7.75 of 38.25: 20.3%), two pints and six bottles (13.50 of 53.00: 25.5%), unless
    other dishes are asked for. Together 21.25 of 91.25: 23.3%."""
    return night(h, order_id, day=day, **(sold or {"eggroll": 10, "spring": 1, "draft": 2, "beer": 6}))


def before_of(said: dict) -> dict:
    """What Today says each food cost was in the days before: of all the dishes (under None) and of each
    category it names, by its code. None where it says no figure."""
    return {None: said.get("before_cost_percent")} | {
        one["code"]: one.get("before_cost_percent") for one in said["over"]
    }


def test_today_says_what_each_food_cost_was_in_the_seven_days_before():
    h = tuesday(aiming(thursday_before(bar_and_kitchen()), 30, {"sides": 20, "beer": 31}))
    cursor = h.store.cursor
    assert on_today(h) == {
        "first": "2026-11-10",
        "last": "2026-11-16",
        "cost_percent": "29.1",
        "before_cost_percent": "23.3",  # 21.25 of the 91.25 the Thursday before sold for
        "held": 2,
        "over_count": 2,
        "over": [
            on_card("sides", "Appetizers", "9.17", 20, "27.9", "20.3"),
            on_card("beer", "Beer", "0.26", 31, "31.5", "25.5"),
        ],
    }
    assert h.store.cursor == cursor  # reading changes nothing
    # every figure is the list's own for "7 days": the days it holds beside, and what each row says of them
    report = dishes(h, *WEEK)
    assert (report["before"]["first"], report["before"]["last"]) == BEFORE
    assert on_today(h) == food_cost_of(report)
    assert on_today(h)["before_cost_percent"] == report["before"]["cost_percent"]
    for one in on_today(h)["over"]:
        its = category(report, one["code"])
        assert (one["cost_percent"], one["before_cost_percent"]) == (its["cost_percent"], its["before_cost_percent"])
        assert one["aim_percent"] == its["whole"]["aim_percent"]
    # what sold before plays no part in what is over now, by how much, or in the food cost of the seven days
    alone = on_today(tuesday(aiming(bar_and_kitchen(), 30, {"sides": 20, "beer": 31})))
    assert before_of(alone) == {None: None, "sides": None, "beer": None}
    assert {key: value for key, value in on_today(h).items() if key not in ("over", "before_cost_percent")} == {
        key: value for key, value in alone.items() if key != "over"
    }
    assert [{k: v for k, v in one.items() if k != "before_cost_percent"} for one in on_today(h)["over"]] == alone[
        "over"
    ]


def test_the_days_before_are_the_seven_before_the_seven_and_no_other():
    h = aiming(bar_and_kitchen(), 30, {})
    nothing = {None: None, "beer": None}
    assert before_of(on_today(tuesday(h))) == nothing
    # the Monday two weeks back is the eighth day before the seven: it plays no part
    thursday_before(h, "b0", day=2)
    assert before_of(on_today(tuesday(h))) == nothing
    # the first of the seven before, and the last of them, are read
    thursday_before(h, "b1", day=3, draft=1)
    assert before_of(on_today(tuesday(h))) == {None: "42.9", "beer": "42.9"}
    thursday_before(h, "b2", day=9, beer=3)
    assert before_of(on_today(tuesday(h))) == {None: "25.5", "beer": "25.5"}  # 3.00 and 3.75 of 7.00 and 19.50
    # a table of the Tuesday that opens the seven days is of them, not of the days before
    thursday_before(h, "b3", day=10, beer=1)
    said = on_today(tuesday(h))
    assert before_of(said) == {None: "25.5", "beer": "25.5"} and said["cost_percent"] == "28.7"
    # what is rung today is of neither
    thursday_before(h, "b4", day=17, draft=40)
    assert on_today(tuesday(h, 21)) == said
    # the day after, each span begins a day later: the table of the 3rd is read no more (3.75 of 19.50),
    # and the one of the 10th is of the days before
    h.now = at(12, day=18)
    said = on_today(h)
    assert (said["first"], said["last"]) == ("2026-11-11", "2026-11-17")
    assert said["before_cost_percent"] == "19.2"  # 3.75 and 1.25 of 19.50 and 6.50: bottles alone
    assert said == food_cost_of(dishes(h, "2026-11-11", "2026-11-17"))


def test_a_category_held_without_a_dish_is_held_so_in_the_days_before_too():
    # the spring roll aims for its own 90: the appetizers are held without it in both spans, by today's numbers
    h = tuesday(aiming(thursday_before(bar_and_kitchen()), 30, {"sides": 20, "beer": 31}, {"SPRINGROLL": 90}))
    said = on_today(h)
    # before: the ten egg rolls alone, 5.00 of 35.00, where with the spring roll they were 20.3
    assert said["over"][0] == on_card("sides", "Appetizers", "2.87", 20, "22.7", "14.3")
    assert said["over"][1] == on_card("beer", "Beer", "0.26", 31, "31.5", "25.5")
    # the food cost of all the dishes is every dish's, the spring roll too, in both
    assert (said["cost_percent"], said["before_cost_percent"]) == ("29.1", "23.3")
    # it is the row of the list: what the others came to, not the category's own figures
    report = dishes(h, *WEEK)
    rest = left_out(report, "sides")[1]
    assert (rest["cost_percent"], rest["before_cost_percent"]) == ("22.7", "14.3")
    assert category(report, "sides")["before_cost_percent"] == "20.3"
    assert said == food_cost_of(report)


def test_today_says_no_figure_before_where_nothing_with_a_cost_sold_then():
    # only the bar sold in the days before: the appetizers have nothing to be held beside
    h = tuesday(aiming(thursday_before(bar_and_kitchen(), draft=2, beer=6), 30, {"sides": 20, "beer": 31}))
    said = on_today(h)
    assert before_of(said) == {None: "25.5", "sides": None, "beer": "25.5"}
    assert "before_cost_percent" not in said["over"][0]
    # a dish with no cost typed sold before, and nothing else: not a figure anywhere
    quiet = aiming(bar_and_kitchen(), 30, {"sides": 20, "beer": 31})
    quiet.table("b1", at(18, day=5), table="3")
    quiet.ring("b1", "L0", QUART, at(18, 1, day=5), qty=2)
    said = on_today(tuesday(quiet))
    assert dishes(quiet, *WEEK)["before"]["count"] == 2
    assert before_of(said) == {None: None, "sides": None, "beer": None}
    assert "before_cost_percent" not in said


def test_what_today_says_of_a_named_category_is_its_row_of_the_report():
    def its(place: int, over: str | None = "5.00", **more: object) -> dict:
        whole = {"aim_percent": 30, "place": place} | ({"over_by": over} if over else {})
        return {
            "menu": "dinner",
            "menu_name": "Dinner",
            "code": f"c{place}",
            "name": f"C{place}",
            "whole": whole,
        } | more

    def told(*categories: dict, before: dict | None = None) -> dict:
        span = {"first": "2026-11-10", "last": "2026-11-16", "cost_percent": "31.0"}
        report = {"span": span, "dishes": [], "categories": list(categories), "aim_percent": 30}
        return food_cost_of(report | ({} if before is None else {"before": before}))

    plain = {"menu": "dinner", "code": "c1", "name": "C1", "over_by": "5.00", "aim_percent": 30}
    # its own figures where every dish of it was held
    said = told(its(1, cost_percent="36.0", before_cost_percent="33.0"))
    assert said["over"] == [plain | {"cost_percent": "36.0", "before_cost_percent": "33.0"}]
    # the others' where it was held without a dish that aims for its own, also where those say no figure
    rest = {"cost_percent": "34.0", "before_cost_percent": "35.5"}
    said = told(its(1, cost_percent="36.0", before_cost_percent="33.0", apart=1, rest=rest))
    assert said["over"] == [plain | rest]
    said = told(its(1, cost_percent="36.0", before_cost_percent="33.0", apart=1, rest={"cost_percent": "34.0"}))
    assert said["over"] == [plain | {"cost_percent": "34.0"}]
    # a figure the row does not say, or says there is none of, is left out: never a null
    assert told(its(1, cost_percent="36.0", before_cost_percent=None))["over"] == [plain | {"cost_percent": "36.0"}]
    assert told(its(1))["over"] == [plain]
    # a category within its number is not named, whatever it was before
    said = told(its(1, None, cost_percent="29.0", before_cost_percent="40.0"))
    assert (said["held"], said["over_count"], said["over"]) == (1, 0, [])
    # the food cost of all the dishes in the days before is the report's, where it says one
    assert told(its(1), before={"first": "a", "last": "b", "cost_percent": "28.4"})["before_cost_percent"] == "28.4"
    for nothing in (None, {}, {"first": "a", "last": "b"}, {"cost_percent": None}):
        assert "before_cost_percent" not in told(its(1), before=nothing)
    # and no more are named for it: three, the furthest over first
    many = told(*(its(n, cost_percent=f"{40 - n}.0", before_cost_percent="30.0") for n in range(1, 6)))
    assert [one["cost_percent"] for one in many["over"]] == ["39.0", "38.0", "37.0"] and many["over_more"] == 2


def test_with_no_number_today_reads_no_day_it_did_not_read(monkeypatch: pytest.MonkeyPatch):
    import pos.api.today as its

    asked: list[tuple[int, int]] = []
    real = its.orders_between

    def spied(app: object, since: int, until: int) -> list:
        asked.append((since, until))
        return real(app, since, until)

    monkeypatch.setattr(its, "orders_between", spied)
    h = tuesday(thursday_before(bar_and_kitchen()))
    week_ago = localtime.service_day(date(2026, 11, 10))[0]
    assert "food_cost" not in today(h)
    # one look, from the Tuesday a week ago: what Today always read
    assert [since for since, _ in asked] == [week_ago]
    # nor with a number for a dish alone
    asked.clear()
    assert "food_cost" not in today(aiming(h, None, {}, {"DRAFT": 30}))
    assert [since for since, _ in asked] == [week_ago]
    # with a number the fourteen days are read for it, up to the end of yesterday, as Dishes sold reads them
    asked.clear()
    assert on_today(aiming(h, 30, {}))["before_cost_percent"] == "23.3"
    assert asked[0][0] == week_ago
    assert asked[1:] == [(localtime.service_day(date(2026, 11, 3))[0], localtime.service_day(date(2026, 11, 16))[1])]
    # and the rest of Today is what it was without one
    with_it = today(h)
    assert {key: value for key, value in with_it.items() if key != "food_cost"} == today(aiming(h, None, {}))


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_today_says_the_same_food_cost_from_postgres():
    import psycopg

    def drop() -> None:
        with psycopg.connect(DSN) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")

    def rung(**more: object) -> Hub:
        h = night(type_costs(hub(**more), APPS | BAR), eggroll=10, spring=3, wings=6, pupu=1, draft=4, beer=4)
        return tuesday(aiming(thursday_before(h), 30, {"sides": 20}, {"SPRINGROLL": 90}))

    drop()
    h = rung(postgres=DSN)
    try:
        assert today(h) == today(rung())
        # (the appetizers without the spring roll that aims for its own: over their 20 by 2.87, not by 9.17)
        assert [(one["code"], one["over_by"]) for one in on_today(h)["over"]] == [("sides", "2.87"), ("beer", "0.80")]
        # and what each was in the seven days before those, read from the same tables
        assert before_of(on_today(h)) == {None: "23.3", "sides": "14.3", "beer": "25.5"}
    finally:
        h.store.close()
    drop()
