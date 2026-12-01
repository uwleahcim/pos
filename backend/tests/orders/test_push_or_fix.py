"""Which dishes to push and which to fix (docs/dishes-sold.md, "Push or fix").

Once the menu says what its dishes cost to make, the list of dishes sold puts each dish the menu shows into
one of four, beside the other dishes of its own category: it sells often or seldom, and one of it leaves
much or little. Keep, raise the price, promote, rethink. These tests type costs and ring an evening through
the hub the way the screens do, and read what a manager gets."""

from __future__ import annotations

from dataclasses import replace
from decimal import Decimal

from pos.menu.defs import Entry, Item, Variant
from pos.menu.defs import money as price

from .test_cost_per_dish import ADVICE_KEYS, bare, hub, no_cost_in, type_costs
from .test_day import BEER, EGGROLL, PUPU, SPRING, WINGS, Hub, at, evening
from .test_dishes import dish, dishes

DRAFT = {"variant_id": "DRAFT:pint", "entry_id": "dinner:B2"}  # 7.00, Beer; a pitcher is 22.00
# the four appetizers: an egg roll (3.50) leaves 3.00, a spring roll (3.25) 0.50, wings (8.95) 6.45 and a
# platter (16.95) 12.95
APPS = {"EGGROLL:regular": "0.50", "SPRINGROLL:regular": "2.75", "WINGS:6pc": "2.50", "PUPU:regular": "4.00"}
ASKED = {"Egg roll": EGGROLL, "Spring roll": SPRING, "Chicken wings": WINGS, "Pu Pu Platter": PUPU}


def night(h: Hub, order_id: str = "a1", *, day: int = 16, **sold: int) -> Hub:
    """One table that evening with so many of each dish (`eggroll=10`), read at nine."""
    asked = {"eggroll": EGGROLL, "spring": SPRING, "wings": WINGS, "pupu": PUPU, "beer": BEER, "draft": DRAFT}
    h.table(order_id, at(18, day=day), table="3")
    for n, (name, qty) in enumerate(sold.items()):
        h.ring(order_id, f"L{n}", asked[name], at(18, n + 1, day=day), qty=qty)
    h.now = at(21)
    return h


def said(row: dict) -> dict:
    return {key: row[key] for key in ADVICE_KEYS if key in row}


def advice(report: dict, name: str) -> tuple:
    row = dish(report, name)
    return (row.get("advice"), row.get("often"), row.get("much"), row.get("left_each"))


def category(report: dict, name: str) -> dict:
    return next(row for row in report["categories"] if row["name"] == name)


def four() -> Hub:
    """Ten egg rolls, three spring rolls, six wings and one platter: twenty appetizers. An even share of
    them is five, so a dish sells often from four (seven tenths of it). Together they leave 83.15, so one
    leaves 4.16 on average."""
    return night(type_costs(hub(), APPS), eggroll=10, spring=3, wings=6, pupu=1)


def test_each_dish_of_a_category_is_one_of_four_by_how_often_it_sold_and_what_one_leaves():
    report = dishes(four())
    assert advice(report, "Chicken wings") == ("keep", True, True, "6.45")
    assert advice(report, "Egg roll") == ("raise_price", True, False, "3.00")
    assert advice(report, "Pu Pu Platter") == ("promote", False, True, "12.95")
    assert advice(report, "Spring roll") == ("rethink", False, False, "0.50")
    apps = category(report, "Appetizers")
    assert (apps["often_from"], apps["left_each_from"]) == (4, "4.16")
    # what one leaves is what the list says the dish left, by how many it was
    for name in ASKED:
        row = dish(report, name)
        assert Decimal(row["left_each"]) * row["costed_count"] == Decimal(row["left"]), name
    assert sum(Decimal(dish(report, name)["left"]) for name in ASKED) == Decimal("83.15")


def test_a_dish_on_the_line_sells_often_and_leaves_much():
    # an egg roll and a spring roll that each leave 3.00: the line is 3.00 and both are on it
    costs = {"EGGROLL:regular": "0.50", "SPRINGROLL:regular": "0.25"}
    # 8 of 4 dishes: an even share is 2, often from 1.4, so from 2
    report = dishes(night(type_costs(hub(), costs), eggroll=6, spring=2))
    apps = category(report, "Appetizers")
    assert (apps["often_from"], apps["left_each_from"]) == (2, "3.00")
    assert advice(report, "Spring roll") == ("keep", True, True, "3.00")
    assert advice(report, "Egg roll") == ("keep", True, True, "3.00")
    # one fewer and it sells seldom; a cent less and it leaves little
    costs["SPRINGROLL:regular"] = "0.26"
    report = dishes(night(type_costs(hub(), costs), eggroll=7, spring=1))
    assert category(report, "Appetizers")["often_from"] == 2
    assert advice(report, "Spring roll") == ("rethink", False, False, "2.99")
    assert category(report, "Appetizers")["left_each_from"] == "3.00"  # 23.99 of 8


def test_a_dish_stands_beside_its_own_category_never_the_whole_menu():
    apps_only = dishes(four())
    # the same evening with forty beers beside it: a bottle (6.50) leaves 5.25, a pint of draft (7.00) 4.00
    costs = APPS | {"TSINGTAO:bottle": "1.25", "DRAFT:pint": "3.00"}
    h = night(type_costs(hub(), costs), eggroll=10, spring=3, wings=6, pupu=1)
    both = dishes(night(h, "b1", beer=30, draft=10))
    for name in ASKED:
        assert said(dish(both, name)) == said(dish(apps_only, name)), name
    assert said(category(both, "Appetizers")) == said(category(apps_only, "Appetizers")) != {}
    beer = category(both, "Beer")
    assert (beer["often_from"], beer["left_each_from"]) == (14, "4.94")  # 40 of 2 dishes; 197.50 of 40
    assert advice(both, "Tsingtao") == ("keep", True, True, "5.25")
    assert advice(both, "House draft") == ("rethink", False, False, "4.00")


def test_a_dish_that_sold_none_goes_by_its_menu_price_and_the_cost_typed_for_it():
    # the platter and the spring roll sold none; they have a cost all the same
    report = dishes(night(type_costs(hub(), APPS), eggroll=10, wings=6))
    assert (category(report, "Appetizers")["often_from"], category(report, "Appetizers")["left_each_from"]) == (
        3,
        "4.29",  # 16 of 4 dishes; 68.70 of 16: what sold none is in neither
    )
    assert advice(report, "Pu Pu Platter") == ("promote", False, True, "12.95")
    assert advice(report, "Spring roll") == ("rethink", False, False, "0.50")
    assert "left" not in dish(report, "Pu Pu Platter")  # it left nothing these days: none was sold
    # a dish of two sizes that sold none: one of each, evenly (a pint leaves 4.00, a pitcher 14.00)
    costs = {"TSINGTAO:bottle": "1.25", "DRAFT:pint": "3.00", "DRAFT:pitcher": "8.00"}
    report = dishes(night(type_costs(hub(), costs), beer=5))
    assert advice(report, "House draft") == ("promote", False, True, "9.00")
    # with a cost for the pint alone it is the pint
    report = dishes(night(type_costs(hub(), costs | {"DRAFT:pitcher": None}), beer=5))
    assert advice(report, "House draft") == ("rethink", False, False, "4.00")


def test_a_dish_with_no_cost_is_none_of_the_four_and_says_so_but_counts_for_how_often():
    costs = {key: cost for key, cost in APPS.items() if key != "SPRINGROLL:regular"}
    report = dishes(night(type_costs(hub(), costs), eggroll=10, spring=3, wings=6, pupu=1))
    assert said(dish(report, "Spring roll")) == {"advice_why": "no_cost"}
    # it is one of the four dishes people chose between: often is still from four. What it left is not
    # known, so the line is of the other three: 81.65 of 17
    assert said(category(report, "Appetizers")) == {"often_from": 4, "left_each_from": "4.80"}
    assert advice(report, "Egg roll") == ("raise_price", True, False, "3.00")
    # a dish sold none of and with no cost says the same
    assert said(dish(report, "Dragon roll")) == {"advice_why": "no_cost"}


def test_a_category_with_nothing_to_hold_a_dish_against_says_so():
    # one beer with a cost: there is no other to stand it beside
    report = dishes(night(type_costs(hub(), APPS | {"TSINGTAO:bottle": "1.25"}), eggroll=4, wings=2, beer=3))
    assert said(dish(report, "Tsingtao")) == {"advice_why": "nothing_beside"}
    assert said(dish(report, "House draft")) == {"advice_why": "no_cost"}
    assert said(category(report, "Beer")) == {}
    assert advice(report, "Egg roll")[0] == "raise_price"  # the appetizers are sorted all the same
    # two beers with a cost and none of either sold in these days: nothing to go by
    costs = APPS | {"TSINGTAO:bottle": "1.25", "DRAFT:pint": "3.00"}
    report = dishes(night(type_costs(hub(), costs), eggroll=4, wings=2))
    assert said(dish(report, "Tsingtao")) == said(dish(report, "House draft")) == {"advice_why": "nothing_beside"}


def test_every_dish_the_menu_shows_says_one_or_the_other_and_no_other_dish_says_anything():
    h = four()
    report = dishes(h)
    for row in report["dishes"]:
        assert row["on_menu"] and ("advice" in row) != ("advice_why" in row), row["name"]
        assert ("advice" in row) == ("often" in row) == ("much" in row) == ("left_each" in row), row["name"]
    # a dish taken off the menu since: its row says nothing, and the others stand as if it had never been
    today = h.c.app.state.menu.defs
    today.items["PUPU"] = replace(today.items["PUPU"], active=False)
    report = dishes(h)
    gone = dish(report, "Pu Pu Platter")
    assert (gone["on_menu"], gone["count"], said(gone)) == (False, 1, {})
    # nineteen of three dishes: an even share is 6.33, often from 4.43, so from five; 70.20 of 19
    assert said(category(report, "Appetizers")) == {"often_from": 5, "left_each_from": "3.69"}
    assert advice(report, "Egg roll") == ("raise_price", True, False, "3.00")
    assert advice(report, "Chicken wings") == ("keep", True, True, "6.45")


def test_until_a_dish_can_be_sorted_the_list_says_none_of_it():
    # no cost typed at all
    plain = dishes(evening(hub()))
    assert no_cost_in(plain)
    assert all(said(row) == {} for row in plain["dishes"] + plain["categories"])
    # a cost for one dish only: nothing can be held against anything, so nothing is said of any dish
    one = dishes(night(type_costs(hub(), {"WINGS:6pc": "2.50"}), eggroll=4, wings=2))
    assert dish(one, "Chicken wings")["left"] == "12.90"
    assert all(said(row) == {} for row in one["dishes"] + one["categories"])


def test_the_days_before_and_what_is_voided_or_comped_play_no_part():
    h = four()
    before = dishes(h)
    # the Monday before: forty platters. This Monday's four stand as they stood
    night(h, "w1", day=9, pupu=40)
    assert dish(dishes(h), "Pu Pu Platter")["before_count"] == 40
    assert [said(row) for row in dishes(h)["dishes"]] == [said(row) for row in before["dishes"]]
    # five platters rung and voided are no sale: the platter still sells seldom
    h.table("v1", at(19), table="9")
    h.ring("v1", "L1", PUPU, at(19, 1), qty=5)
    h.op("v1", "void_line", at(19, 2), line_id="L1", reason="rung-in-wrong")
    h.now = at(21)
    assert advice(dishes(h), "Pu Pu Platter") == ("promote", False, True, "12.95")
    # money taken off the check takes nothing off what a dish leaves here, as in the rest of the list
    h.op(
        "a1", "discount", at(19, 5), discount_id="D1", reason="loyalty", kind="amount", value="20.00", applied_by="Amy"
    )
    h.now = at(21)
    assert advice(dishes(h), "Chicken wings") == ("keep", True, True, "6.45")


def market_menu():
    """The sample menu with the platter at market price (typed when it is rung) and an off-menu dish."""
    defs = bare()
    defs.items["PUPU"] = replace(defs.items["PUPU"], attrs={"asks_price": True})
    defs.add(
        Item("OPEN", "sides", {"en": "Open Appetizer"}, attrs={"asks_name": True}),
        Variant("OPEN:regular", "OPEN", "regular", {"en": "Regular"}, price(0)),
        Entry("dinner:OPEN", "dinner", "dinner/apps", "OPEN", "OPEN"),
    )
    return defs


def test_a_price_typed_when_the_dish_is_rung_goes_by_what_was_rung_and_an_off_menu_dish_is_never_sorted():
    h = night(type_costs(hub(market_menu()), APPS), eggroll=10, spring=3, wings=6)
    # none rung: there is no price to take the cost from
    report = dishes(h)
    assert said(dish(report, "Pu Pu Platter")) == {"advice_why": "no_price"}
    # one rung at 20.00: it leaves 16.00
    h.ring("a1", "L9", {**PUPU, "price": "20.00"}, at(18, 30))
    h.ring(
        "a1",
        "L10",
        {"variant_id": "OPEN:regular", "entry_id": "dinner:OPEN", "price": "9", "name": "Crab puffs"},
        at(18, 31),
        qty=30,
    )
    h.now = at(21)
    report = dishes(h)
    assert advice(report, "Pu Pu Platter") == ("promote", False, True, "16.00")
    # thirty of an off-menu dish: it says why it is not sorted, and the dishes of the menu are held against
    # each other alone (twenty of four dishes, as before)
    assert said(dish(report, "Open Appetizer")) == {"advice_why": "typed"}
    assert category(report, "Appetizers")["often_from"] == 4
