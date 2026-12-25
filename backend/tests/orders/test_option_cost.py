"""What an option costs to make (docs/cost-per-dish.md, "What an option costs").

The owner types beside an option what one portion of it adds to what a dish costs: the extra shrimp, the
brown rice. From then on what a dish leaves counts the options it went out with, in Sales, in Dishes sold
and in Push or fix; each choice sold keeps the cost it had; an option with no cost adds nothing, and the
choices on a dish with no cost of its own are not known any more than the dish is. No screen is told. These
tests type costs and ring dishes through the hub the way the screens do, on the sample menu with no recipe
behind any dish unless a test says otherwise."""

from __future__ import annotations

import io
from dataclasses import replace
from datetime import date
from decimal import Decimal

import pytest
from openpyxl import load_workbook

from pos.menu import linked
from pos.menu.defs import Attachment, Group, Option, portions
from pos.menu.service import load_definitions
from pos.orders.sales import Picked, comparison, cost_of, options_cost, sale_of

from .test_cost_per_dish import QUART, bare, catalog, costs_of, hub, kept, no_cost_in, size, type_costs
from .test_day import DSN, EGGROLL, PUPU, SPRING, WINGS, Hub, at, evening, money
from .test_dishes import COMBO, chicken_night, dish, dishes, picks
from .test_push_or_fix import APPS, advice, category
from .test_sales import afresh, sales, sheet, week_before

# what the kitchen puts on a plate for each: three ounces of shrimp, a ladle of sauce, brown rice for white
OPTIONS = {"addons:shrimp": "1.20", "addons:sauce": "0.15", "rice:brown": "0.30"}
SHRIMP = picks(("addons", "shrimp"))


def option(h: Hub, option_id: str) -> dict:
    return next(o for o in catalog(h)["catalog"]["option"] if o["key"] == option_id)


def save_option_costs(h: Hub, costs: dict[str, object]):
    """What the menu editor sends when a manager types a cost beside these options (None: the box emptied)."""
    read = catalog(h)
    rows = {o["key"]: {k: value for k, value in o.items() if k != "key"} for o in read["catalog"]["option"]}
    changes = [{"kind": "option", "op": "put", "data": rows[key] | {"cost": cost}} for key, cost in costs.items()]
    return h.c.post("/admin/menu/changes", json={"changes": changes, "revision": read["revision"]}, headers=h.manager())


def type_option_costs(h: Hub, costs: dict[str, object]) -> Hub:
    saved = save_option_costs(h, costs)
    assert saved.status_code == 200, saved.text
    return h


def kept_options(h: Hub, order_id: str, line_id: str) -> list | None:
    """What each choice on this line added to the dish's cost when it was rung, as the hub's own log has it:
    in step with the choices the check lists, None for a choice whose option had no cost."""
    return (h.store.view(order_id).lines[line_id].priced or {}).get("option_costs")


def chosen(h: Hub, order_id: str, line_id: str) -> list[str]:
    return [row["option_id"] for row in h.store.view(order_id).lines[line_id].priced["modifiers"]]


def costed(dish_costs: dict[str, str] | None = None, options: dict[str, object] | None = None, **more) -> Hub:
    """A hub where a quart of General Tso's costs 6.00 to make, and the options cost what `OPTIONS` says."""
    h = type_costs(hub(**more), dish_costs if dish_costs is not None else {"GTC:quart": "6.00"})
    return type_option_costs(h, OPTIONS if options is None else options)


def holds(answer: object, *words: str) -> bool:
    """Whether a JSON answer has one of these as a key or as a whole value, at any depth."""
    if isinstance(answer, dict):
        return any(key in words for key in answer) or any(holds(value, *words) for value in answer.values())
    if isinstance(answer, list):
        return any(holds(value, *words) for value in answer)
    return answer in words


# --- typing a cost ------------------------------------------------------------------------------------------


def test_until_a_cost_is_typed_for_an_option_none_has_one_and_a_dish_costs_what_it_did():
    h = chicken_night(type_costs(hub(), {"GTC:pint": "4.10", "GTC:quart": "7.50"}))
    h.now = at(21)
    assert all(o["cost"] is None for o in catalog(h)["catalog"]["option"])
    for order_id, line_id in (("c1", "L1"), ("c1", "L2"), ("c2", "L1")):
        assert kept_options(h, order_id, line_id) is None and kept(h, order_id, line_id) in ("4.10", "7.50")
    chicken = dish(dishes(h), "General Tso's Chicken")
    assert costs_of(chicken)[:2] == ("23.20", 4)  # two quarts and two pints, whatever was chosen on them
    assert costs_of(sales(h)["span"]["food_cost"])[:2] == ("23.20", 4)


def test_a_manager_types_what_an_option_costs_and_the_editor_reads_it_back():
    h = type_option_costs(hub(), {"addons:shrimp": "1.20", "rice:brown": "0.3"})
    assert (option(h, "addons:shrimp")["cost"], option(h, "rice:brown")["cost"]) == ("1.20", "0.3")
    assert option(h, "addons:sauce")["cost"] is None and option(h, "rice:white")["cost"] is None  # one at a time
    assert option(h, "addons:shrimp")["price"] == "3.00"  # nothing else of the option moved
    assert all(v["cost"] is None for v in catalog(h)["catalog"]["variant"])  # nor any dish's own cost
    # the box emptied is nobody having said
    assert option(type_option_costs(h, {"addons:shrimp": None}), "addons:shrimp")["cost"] is None
    # an option sent without the field at all (an app from before it adding an option) is saved with none
    read = catalog(h)
    new = {k: v for k, v in option(h, "rice:brown").items() if k not in ("key", "cost")} | {
        "id": "rice:fried",
        "code": "fried",
        "names": {"en": "Fried rice"},
    }
    body = {"changes": [{"kind": "option", "op": "put", "data": new}], "revision": read["revision"]}
    assert h.c.post("/admin/menu/changes", json=body, headers=h.manager()).status_code == 200
    assert option(h, "rice:fried")["cost"] is None and option(h, "rice:brown")["cost"] == "0.3"


@pytest.mark.parametrize("cost", ["-0.01", "1.234", "some", "", True, [], {}])
def test_an_options_cost_that_is_not_an_amount_or_is_below_zero_is_refused_and_nothing_is_saved(cost):
    h = type_option_costs(hub(), {"addons:shrimp": "1.20"})
    revision = catalog(h)["revision"]
    refused = save_option_costs(h, {"addons:shrimp": cost, "addons:sauce": "0.15"})
    assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_change", refused.text
    assert "Option.cost" in refused.json()["detail"]["message"]
    assert option(h, "addons:shrimp")["cost"] == "1.20" and option(h, "addons:sauce")["cost"] is None
    assert catalog(h)["revision"] == revision


def test_only_whoever_may_edit_the_menu_types_an_options_cost_or_reads_one():
    h = type_option_costs(hub(), {"addons:shrimp": "1.37"})
    server = h.c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    for headers in ({}, {"authorization": "Bearer nobody"}, {"authorization": f"Bearer {server.get('token', 'x')}"}):
        assert h.c.get("/admin/menu", headers=headers).status_code in (401, 403)
        body = {"changes": [{"kind": "option", "op": "put", "data": {"id": "addons:shrimp", "cost": "0.01"}}]}
        assert h.c.post("/admin/menu/changes", json=body, headers=headers).status_code in (401, 403)
    assert option(h, "addons:shrimp")["cost"] == "1.37"


# --- no screen is told --------------------------------------------------------------------------------------


def test_no_screen_is_told_what_an_option_costs_and_the_hub_keeps_it():
    h = costed({"GTC:quart": "6.37"}, {"addons:shrimp": "1.37", "rice:brown": "0.43"})
    h.table("c1", at(18))
    asked = {**QUART, "selections": picks(("addons", "shrimp", "extra"), ("rice", "brown"))}
    h.ring("c1", "L1", asked, at(18, 1), qty=2)
    h.op("c1", "fire", at(18, 2))
    assert chosen(h, "c1", "L1") == ["spice:medium", "rice:brown", "addons:shrimp"]
    assert kept_options(h, "c1", "L1") == [None, "0.43", "2.74"] and kept(h, "c1", "L1") == "6.37"
    price = h.c.post("/menu/price", json={**asked, "qty": 1})
    assert price.status_code == 200 and price.json()["unit_price"] == "33.95"
    screens = [
        price,
        h.c.get("/menu"),
        h.c.get("/orders", params={"hours": 24}),
        h.c.get("/orders", params={"brief": "true", "hours": 24}),
        h.c.get("/orders/c1"),
        h.c.get("/orders/c1/check"),
        h.c.get("/kitchen/pass"),
        h.c.get("/kitchen/screen", params={"stations": "fryer,wok"}),
        h.c.get("/orders/c1/history", headers=h.manager()),
    ]
    for answer in screens:
        assert answer.status_code == 200, answer.request.url
        assert '"cost"' not in answer.text and "option_costs" not in answer.text, answer.request.url
        assert not holds(answer.json(), "cost", "option_costs", "1.37", "2.74", "0.43", "6.37"), answer.request.url
    line = h.c.get("/orders/c1").json()["lines"]["L1"]
    # the rest of it is all there: the choices, and what each added to the price
    assert [row["price"] for row in line["priced"]["modifiers"]] == ["0.00", "1.00", "8.00"]
    assert line["priced"]["unit_price"] == "33.95"
    # the log as it was written is a manager's to read, and has it
    assert h.c.get("/ops").status_code == 401
    ops = h.c.get("/ops", headers=h.manager()).json()["ops"]
    assert [op["data"]["priced"]["option_costs"] for op in ops if op["kind"] == "add_line"] == [[None, "0.43", "2.74"]]


def test_a_cost_a_screen_sends_with_a_choice_is_not_believed():
    h = costed()
    h.table("c1", at(18))
    asked = {**QUART, "selections": SHRIMP, "qty": 1}
    lied = {"cost": "0", "option_costs": ["0", "0", "0"]}
    h.op("c1", "add_line", at(18, 1), line_id="L1", item="?", qty=1, request=asked, priced=lied)
    h.op("c1", "add_line", at(18, 2), line_id="L2", item="?", qty=1, request={**WINGS, "qty": 1}, priced=lied)
    assert (kept(h, "c1", "L1"), kept_options(h, "c1", "L1")) == ("6.00", [None, None, "1.20"])
    assert (kept(h, "c1", "L2"), kept_options(h, "c1", "L2")) == (None, None)


# --- what a dish leaves counts the options sold with it -----------------------------------------------------------


def test_what_a_dish_leaves_counts_the_options_it_went_out_with():
    h = costed()
    h.table("c1", at(18))
    extras = picks(("addons", "shrimp", "extra"), ("rice", "brown"))
    h.ring("c1", "L1", {**QUART, "selections": extras}, at(18, 1), qty=2)  # 33.95 each
    h.ring("c1", "L2", QUART, at(18, 2))  # 24.95, as it comes
    h.now = at(21)
    # each of the two: the quart 6.00, shrimp twice 2.40, brown rice 0.30; the third 6.00 alone
    quart = dish(dishes(h), "General Tso's Chicken")
    assert costs_of(quart) == ("23.40", 3, "92.85", "69.45", "25.2")
    assert costs_of(quart["sizes"][0]) == costs_of(quart)
    # the sales say the same of the day, and of the span
    report = sales(h)
    assert costs_of(report["span"]["food_cost"]) == ("23.40", 3, "92.85", "69.45", "25.2")
    assert report["span"]["days"][0]["food_cost"] == report["span"]["food_cost"]
    assert costs_of(dishes(h)["span"]) == ("23.40", 3, "92.85", "69.45", "25.2")
    # the choices are listed as they were, and none is given a cost of its own
    assert [row["name"] for row in quart["options"]] == ["Medium", "Brown rice", "White rice", "EXTRA Add shrimp"]
    assert no_cost_in(quart["options"])
    # and the dish as it was sold has not moved
    assert (quart["count"], quart["amount"]) == (3, "92.85")


def test_each_portion_counts_extra_twice_on_the_side_and_light_once_and_no_not_at_all():
    assert [portions(1, None), portions(3, None), portions(1, "side"), portions(1, "light")] == [1, 3, 1, 1]
    assert [portions(1, "extra"), portions(2, "extra"), portions(1, "no"), portions(4, "no")] == [2, 4, 0, 0]
    h = costed(options=OPTIONS | {"rice:white": "0.20"})
    h.table("c1", at(18))
    h.ring("c1", "L1", {**QUART, "selections": picks(("addons", "shrimp", "extra"))}, at(18, 1))
    h.ring("c1", "L2", {**QUART, "selections": picks(("addons", "sauce", "side"))}, at(18, 2))
    h.ring("c1", "L3", {**QUART, "selections": picks(("addons", "shrimp", "light"))}, at(18, 3))
    h.ring("c1", "L4", {**QUART, "selections": picks(("addons", "shrimp"), qty=3)}, at(18, 4))
    h.ring("c1", "L5", {**QUART, "selections": picks(("rice", "white", "no"))}, at(18, 5))
    lines = {
        f"L{n}": dict(zip(chosen(h, "c1", f"L{n}"), kept_options(h, "c1", f"L{n}"), strict=True)) for n in range(1, 6)
    }
    assert lines["L1"]["addons:shrimp"] == "2.40"  # the shrimp again
    assert lines["L2"]["addons:sauce"] == "0.15"
    assert lines["L3"]["addons:shrimp"] == "1.20"
    assert lines["L4"]["addons:shrimp"] == "3.60"  # three of it
    assert lines["L5"]["rice:white"] == "0.00"  # left off: nothing of it went on the plate
    assert all(lines[f"L{n}"]["rice:white"] == "0.20" for n in range(1, 5))  # the rice the dish comes with
    h.now = at(21)
    # five quarts 30.00; rice on four 0.80; 2.40 + 0.15 + 1.20 + 3.60
    assert dish(dishes(h), "General Tso's Chicken")["cost"] == "38.15"


def test_an_option_with_no_cost_adds_nothing_and_a_cost_of_nothing_is_a_cost():
    h = costed(options={"spice:extra": "0.00"})
    h.table("c1", at(18))
    h.ring("c1", "L1", {**QUART, "selections": picks(("spice", "extra"), ("rice", "brown"))}, at(18, 1))
    assert kept_options(h, "c1", "L1") == ["0.00", None] and kept(h, "c1", "L1") == "6.00"
    h.now = at(21)
    assert costs_of(dish(dishes(h), "General Tso's Chicken"))[:2] == ("6.00", 1)
    # typed since: the spice kept the nothing it cost when it was rung; the rice had no cost and goes by today's
    type_option_costs(h, {"spice:extra": "0.50", "rice:brown": "0.30"})
    assert costs_of(dish(dishes(h), "General Tso's Chicken"))[:2] == ("6.30", 1)


def test_the_choices_on_a_dish_with_no_cost_add_nothing_and_the_dish_is_still_not_known():
    h = costed(dish_costs={})
    h.table("c1", at(18))
    h.ring("c1", "L1", {**QUART, "selections": SHRIMP}, at(18, 1))
    h.ring("c1", "L2", WINGS, at(18, 2))
    h.now = at(21)
    assert kept(h, "c1", "L1") is None and kept_options(h, "c1", "L1") == [None, None, "1.20"]
    assert no_cost_in(dishes(h)) and no_cost_in(sales(h))  # the shrimp is not what the dish costs
    state = h.c.app.state
    rung = sale_of(h.store.view("c1"), state.taxes, state.pricing).lines
    assert [cost_of(line, state.menu.defs) for line in rung] == [(0, 0, 0), (0, 0, 0)]  # nothing, of either
    # a cost typed for the wings says nothing of the chicken
    type_costs(h, {"WINGS:6pc": "2.50"})
    report = dishes(h)
    assert "cost" not in dish(report, "General Tso's Chicken")
    assert costs_of(report["span"]) == ("2.50", 1, "8.95", "6.45", "27.9")
    # once the dish has one, the shrimp it went out with counts at what it cost that evening
    type_option_costs(type_costs(h, {"GTC:quart": "6.00"}), {"addons:shrimp": "9.00"})
    assert costs_of(dish(dishes(h), "General Tso's Chicken")) == ("7.20", 1, "28.95", "21.75", "24.9")


# --- each choice sold keeps its cost ------------------------------------------------------------------------------


def test_each_choice_sold_keeps_the_cost_it_had_whatever_is_typed_later():
    h = costed()
    h.table("c1", at(18))
    h.ring("c1", "L1", {**QUART, "selections": SHRIMP}, at(18, 1))
    type_option_costs(h, {"addons:shrimp": "2.00"})
    h.ring("c1", "L2", {**QUART, "selections": SHRIMP}, at(19, 1))
    assert (kept_options(h, "c1", "L1")[-1], kept_options(h, "c1", "L2")[-1]) == ("1.20", "2.00")
    h.now = at(21)
    assert costs_of(dish(dishes(h), "General Tso's Chicken"))[:2] == ("15.20", 2)  # 7.20 and 8.00
    # the box emptied: the two keep what they were sold with, and the next adds nothing
    type_option_costs(h, {"addons:shrimp": None})
    h.ring("c1", "L3", {**QUART, "selections": SHRIMP}, at(20, 1))
    assert kept_options(h, "c1", "L3") is None and kept(h, "c1", "L3") == "6.00"
    assert costs_of(dish(dishes(h), "General Tso's Chicken"))[:2] == ("21.20", 3)


def test_a_choice_sold_before_its_option_had_a_cost_is_reckoned_at_what_the_option_costs_today():
    h = type_costs(hub(), {"GTC:quart": "6.00"})
    h.table("c1", at(18))
    h.ring("c1", "L1", {**QUART, "selections": picks(("addons", "shrimp", "extra"))}, at(18, 1), qty=2)
    h.now = at(21)
    assert kept_options(h, "c1", "L1") is None
    assert costs_of(dish(dishes(h), "General Tso's Chicken"))[:2] == ("12.00", 2)
    type_option_costs(h, {"addons:shrimp": "1.20"})
    assert kept_options(h, "c1", "L1") is None  # nothing was written on the sale: it is read at today's figure
    assert costs_of(dish(dishes(h), "General Tso's Chicken"))[:2] == ("16.80", 2)  # shrimp twice on each of two
    assert costs_of(sales(h)["span"]["food_cost"])[:2] == ("16.80", 2)
    # so a figure corrected later corrects it, and the box emptied takes it out again
    type_option_costs(h, {"addons:shrimp": "1.50"})
    assert dish(dishes(h), "General Tso's Chicken")["cost"] == "18.00"
    type_option_costs(h, {"addons:shrimp": None})
    assert dish(dishes(h), "General Tso's Chicken")["cost"] == "12.00"
    # a dish rung before its own cost was typed goes by today's for both
    plain = hub()
    plain.table("c1", at(18))
    plain.ring("c1", "L1", {**QUART, "selections": SHRIMP}, at(18, 1))
    plain.now = at(21)
    assert no_cost_in(dishes(plain))
    type_option_costs(type_costs(plain, {"GTC:quart": "6.00"}), {"addons:shrimp": "1.20"})
    assert costs_of(dish(dishes(plain), "General Tso's Chicken"))[:2] == ("7.20", 1)


def test_a_dish_chosen_inside_another_goes_by_the_cost_typed_on_the_choice_and_its_own_choices_count():
    # the combination plate: General Tso's (medium, white rice) as its entree, an egg roll, pork fried rice
    h = type_costs(hub(), {"C5:regular": "4.25", "GTC:lunch": "1.50", "EGGROLL:regular": "0.50"})
    h.table("c1", at(18))
    h.ring("c1", "L1", COMBO, at(18, 1))
    h.now = at(21)
    # what the dishes inside it cost when they are rung by themselves is no part of the plate's cost
    assert kept(h, "c1", "L1") == "4.25" and kept_options(h, "c1", "L1") is None
    assert dish(dishes(h), "Combination Plate")["cost"] == "4.25"
    type_option_costs(h, {"entree_slot:gtc": "1.80", "side_slot:eggroll": "0.40", "rice:white": "0.20"})
    h.ring("c1", "L2", COMBO, at(18, 2), qty=2)
    assert dict(zip(chosen(h, "c1", "L2"), kept_options(h, "c1", "L2"), strict=True)) == {
        "entree_slot:gtc": "1.80",
        "spice:medium": None,
        "rice:white": "0.20",  # the rice of the entree inside it: a choice of a choice
        "side_slot:eggroll": "0.40",
        "rice_slot:pfr": None,
    }
    # three plates at 4.25 and 2.40 of choices on each (the first is read at today's figures)
    assert costs_of(dish(dishes(h), "Combination Plate"))[:2] == ("19.95", 3)


def test_a_choice_of_a_choice_counts_once_for_each_of_the_choice_it_stands_under():
    def pick(option_id: str, qty: int, depth: int, cost: str | None, word: str = "") -> Picked:
        kept_cost = Decimal(cost) if cost is not None else None
        return Picked(option_id.split(":")[0], option_id, word, qty, option_id, Decimal(0), depth, kept_cost)

    # two tuna rolls in a combination (kept: 2.00 for the two), each with spicy mayo (0.25) and, under the
    # mayo, a choice of its own three times (0.30 for the three); then one salmon roll with nothing typed
    rolls = (
        pick("rolls:tuna", 2, 0, "2.00"),
        pick("sauce:mayo", 1, 1, "0.25"),
        pick("heat:hot", 3, 2, "0.30"),
        pick("rolls:salmon", 1, 0, None),
        pick("sauce:mayo", 1, 1, "0.25"),
    )
    assert options_cost(rolls, None) == Decimal("3.35")  # 2.00 + 2 x 0.25 + 2 x 0.30 + 0.25
    assert options_cost((), None) == 0
    # a choice that kept none goes by the menu's figure of today for its portions; with no menu, by nothing
    defs = bare()
    defs.options["addons:shrimp"] = replace(defs.options["addons:shrimp"], cost=Decimal("1.20"))
    unkept = (pick("addons:shrimp", 2, 0, None, "extra"), pick("addons:sauce", 1, 0, None))
    assert options_cost(unkept, defs) == Decimal("4.80") and options_cost(unkept, None) == 0
    # and one that kept its own never does
    assert options_cost((pick("addons:shrimp", 1, 0, "0.90"),), defs) == Decimal("0.90")


def test_a_dish_costed_from_its_recipe_takes_no_typed_cost_of_a_choice():
    h = hub(load_definitions("restaurant"))  # the sample menu's General Tso's has a recipe, its choices in it
    type_option_costs(h, {"addons:shrimp": "1.20"})
    h.table("c1", at(18))
    h.ring("c1", "L1", QUART, at(18, 1))
    h.ring("c1", "L2", {**QUART, "selections": SHRIMP}, at(18, 2))
    plain, shrimp = Decimal(kept(h, "c1", "L1")), Decimal(kept(h, "c1", "L2"))
    assert shrimp > plain > 0  # the recipe's own figure has the shrimp in it
    assert set(kept_options(h, "c1", "L2")) == {"0.00"}  # so no choice adds any more, then or later
    h.now = at(21)
    assert money(dish(dishes(h), "General Tso's Chicken")["cost"]) == plain + shrimp
    type_option_costs(h, {"addons:shrimp": "5.00", "rice:white": "0.20"})
    assert money(dish(dishes(h), "General Tso's Chicken")["cost"]) == plain + shrimp
    # a cost typed for the size counts over the recipe, and then the choices count as on any dish
    type_costs(h, {"GTC:quart": "6.00"})
    h.ring("c1", "L3", {**QUART, "selections": SHRIMP}, at(18, 3))
    assert (kept(h, "c1", "L3"), kept_options(h, "c1", "L3")) == ("6.00", [None, "0.20", "5.00"])
    assert money(dish(dishes(h), "General Tso's Chicken")["cost"]) == plain + shrimp + Decimal("11.20")


def test_a_dish_moved_to_another_check_takes_the_cost_of_its_choices_along():
    h = costed()
    h.table("c1", at(18), table="3")
    h.ring("c1", "L1", {**QUART, "selections": SHRIMP}, at(18, 1))
    type_option_costs(h, {"addons:shrimp": "9.00"})  # typed since: what moves keeps what it was sold with
    h.table("c2", at(18, 5), table="4")
    h.op("c2", "add_line", at(18, 6), line_id="M1", item="?", **{"from": {"order_id": "c1", "line_id": "L1"}})
    h.op("c1", "move_line", at(18, 7), line_id="L1", to={"order_id": "c2", "line_id": "M1"}, by="Amy", by_id="s1")
    assert (kept(h, "c2", "M1"), kept_options(h, "c2", "M1")) == ("6.00", [None, None, "1.20"])
    assert "cost" not in h.c.get("/orders/c2").text
    h.now = at(21)
    assert costs_of(dish(dishes(h), "General Tso's Chicken")) == ("7.20", 1, "28.95", "21.75", "24.9")  # sold once


# --- what the reports say -------------------------------------------------------------------------------------


def shrimp_week(**more) -> Hub:
    """`evening`, the Monday before it and `chicken_night`, with a cost typed beforehand for the wings, the
    beer, both sizes of General Tso's and the options of `OPTIONS`."""
    dish_costs = {"WINGS:6pc": "2.50", "TSINGTAO:bottle": "1.25", "GTC:pint": "4.10", "GTC:quart": "7.50"}
    h = week_before(chicken_night(evening(costed(dish_costs, **more))))
    h.now = at(21)
    return h


def test_the_sales_and_the_dishes_say_the_same_and_every_part_adds_up():
    h = shrimp_week()
    # `chicken_night`: two quarts with brown rice (0.30 each), a pint as it comes, a pint with extra shrimp
    # (2.40) and the sauce on the side (0.15)
    chicken = dish(dishes(h), "General Tso's Chicken")
    assert costs_of(chicken)[:2] == ("26.35", 4)  # 15.00 + 8.20 + 0.60 + 2.55
    sizes = {row["name"]: row for row in chicken["sizes"]}
    assert (sizes["Quart"]["cost"], sizes["Pint"]["cost"]) == ("15.60", "10.75")
    for first, last in ((None, None), ("2026-11-09", "2026-11-17"), ("2026-11-15", "2026-11-15")):
        report, the_sales = dishes(h, first, last), sales(h, first, last)
        for part, prefix in (("span", ""), ("before", "before_")):
            whole = the_sales[part].get("food_cost") or {}
            assert costs_of(report[part]) == costs_of(whole), part
            rows = [row for row in report["dishes"] if row.get(prefix + "costed_count")]
            for key in ("cost", "costed_amount", "left"):
                assert sum(money(row[prefix + key]) for row in rows) == money(whole.get(key, "0")), (part, key)
        for row in report["dishes"]:
            if "cost" in row:
                assert money(row["left"]) == money(row["costed_amount"]) - money(row["cost"])
                for key in ("cost", "costed_amount", "left"):
                    if row["sizes"]:
                        assert sum(money(one.get(key, "0")) for one in row["sizes"]) == money(row[key]), row["name"]
        days = [day["food_cost"] for day in the_sales["span"]["days"] if day.get("food_cost")]
        for key in ("cost", "costed_amount", "left"):
            assert sum(money(day[key]) for day in days) == money((the_sales["span"].get("food_cost") or {}).get(key, 0))
        for group in report["categories"]:
            its = [
                row
                for row in report["dishes"]
                if (row["menu"], row["category"]) == (group["menu"], group["code"]) and "cost" in row
            ]
            if its:
                assert money(group["cost"]) == sum(money(row["cost"]) for row in its)


def test_push_or_fix_goes_by_what_a_dish_leaves_with_its_options():
    def night(options: dict) -> dict:
        """Ten egg rolls, three spring rolls, a platter and six wings, the wings extra spicy."""
        h = type_option_costs(type_costs(hub(), APPS), options)
        h.table("a1", at(18), table="3")
        h.ring("a1", "L1", EGGROLL, at(18, 1), qty=10)
        h.ring("a1", "L2", SPRING, at(18, 2), qty=3)
        h.ring("a1", "L3", {**WINGS, "selections": picks(("spice", "extra"))}, at(18, 3), qty=6)
        h.ring("a1", "L4", PUPU, at(18, 4))
        h.now = at(21)
        return dishes(h)

    plain = night({})
    assert advice(plain, "Chicken wings") == ("keep", True, True, "6.45")
    assert advice(plain, "Egg roll") == ("raise_price", True, False, "3.00")
    assert category(plain, "Appetizers")["left_each_from"] == "4.16"
    # what makes them extra spicy costs 5.00 a plate: the wings leave 1.45, and the appetizers 30.00 less
    report = night({"spice:extra": "5.00"})
    wings = dish(report, "Chicken wings")
    assert (wings["amount"], wings["cost"], wings["left"]) == ("53.70", "45.00", "8.70")
    assert advice(report, "Chicken wings") == ("raise_price", True, False, "1.45")
    assert category(report, "Appetizers")["left_each_from"] == "2.66"  # 53.15 of 20
    assert advice(report, "Egg roll") == ("keep", True, True, "3.00")  # it now leaves more than the average
    assert category(report, "Appetizers")["often_from"] == category(plain, "Appetizers")["often_from"] == 4


def test_typing_the_cost_of_an_option_moves_no_sale_and_no_other_figure():
    def week(options: dict) -> Hub:
        return shrimp_week(options=options)

    plain, with_options = week({}), week(OPTIONS)

    def without(report):
        if isinstance(report, dict):
            return {
                key: without(value)
                for key, value in report.items()
                if "cost" not in key and not key.endswith("left") and not key.startswith("left_each")
            }
        return [without(value) for value in report] if isinstance(report, list) else report

    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        assert without(sales(with_options, first, last)) == without(sales(plain, first, last))
        assert without(dishes(with_options, first, last)) == without(dishes(plain, first, last))
        assert sales(with_options, first, last) != sales(plain, first, last)  # the costs themselves did move
        # the table for the accountant says nothing of a cost: it is the sales, as it was
        assert sheet(with_options, first, last) == sheet(plain, first, last)
    for day in ("2026-11-09", "2026-11-15", "2026-11-16"):
        assert with_options.report(day) == plain.report(day)  # nor the day's own report
    for order_id in ("c1", "c2", "o1", "w1"):
        ours, theirs = with_options.check(order_id), plain.check(order_id)
        assert {k: v for k, v in ours.items() if k != "payments"} == {
            k: v for k, v in theirs.items() if k != "payments"
        }
    # only the dishes and the days that went out with a costed option cost any more
    ours, theirs = dishes(with_options), dishes(plain)
    moved = [row["name"] for row in ours["dishes"] if row.get("cost") != dish(theirs, row["name"]).get("cost")]
    assert moved == ["General Tso's Chicken"]


def test_the_reports_read_the_same_reckoned_straight_from_the_orders():
    h = shrimp_week()
    week = (date(2026, 11, 10), date(2026, 11, 16))
    answer = sales(h, "2026-11-10", "2026-11-16")
    assert afresh(h, *week) == {k: v for k, v in answer["span"].items() if k != "clock"}
    assert afresh(h, *comparison(*week)) == {k: v for k, v in answer["before"].items() if k != "clock"}
    # the chicken 26.35, the wings and the beer of the 16th 3.75, the beer of the 15th 1.25
    assert answer["span"]["food_cost"]["cost"] == "31.35"
    # and read a second time, from what the hub remembers of each check, they read the same
    assert sales(h, "2026-11-10", "2026-11-16") == answer


# --- the menu keeps it ------------------------------------------------------------------------------------------


def test_the_menus_spreadsheet_says_no_cost_and_bringing_it_back_keeps_the_cost_of_every_option():
    h = costed()
    out = h.c.get("/admin/menu/workbook", headers=h.manager())
    assert out.status_code == 200
    book = load_workbook(io.BytesIO(out.content))
    for page in book.worksheets:
        assert "cost" not in [cell.value for cell in page[1]], page.title
    for row in book["Variants"].iter_rows(min_row=2):
        if row[0].value == "GTC:quart":
            row[5].value = "26.50"
    edited = io.BytesIO()
    book.save(edited)
    params = {"dry_run": "false", "revision": out.headers["x-menu-revision"]}
    saved = h.c.post("/admin/menu/workbook", params=params, content=edited.getvalue(), headers=h.manager())
    assert saved.status_code == 200, saved.text
    assert size(h, "GTC:quart")["base_price"] == "26.50"
    assert {key: option(h, key)["cost"] for key in OPTIONS} == OPTIONS


def test_a_choice_that_is_a_dish_of_a_category_keeps_its_cost_when_the_category_changes():
    defs = bare()
    defs.add(
        Group("side_pick", {"en": "Pick a side"}, 1, 1, source_category="sides"),
        Option("side_pick:none", "side_pick", "none", {"en": "No side"}, sort=99),
        Attachment("item", "GTC", "side_pick", sort=9),
    )
    linked.sync(defs)
    wings = next(o for o in defs.options_of("side_pick") if o.linked_variant == "WINGS:6pc")
    defs.options[wings.id] = replace(wings, cost=Decimal("2.10"))
    defs.items["EGGROLL"] = replace(defs.items["EGGROLL"], active=False)  # a dish of the category goes
    assert linked.sync(defs) != []
    assert defs.options[wings.id].cost == Decimal("2.10")
    h = hub(defs)
    assert option(h, wings.id)["cost"] == "2.10"
    # and through the editor: a change to another dish of the category leaves it as typed
    type_costs(h, {"PUPU:regular": "4.00"})
    assert option(h, wings.id)["cost"] == "2.10"


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_costs_of_the_options_are_kept_in_postgres_and_a_hub_from_before_gains_the_column():
    import psycopg

    from pos.menu.store import MenuStore
    from pos.migrations import MIGRATIONS

    from ..menu.test_store import TABLES, same

    def drop() -> None:
        with psycopg.connect(DSN) as conn:
            for table in TABLES:
                conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")

    drop()
    store = MenuStore(DSN)
    try:
        defs = load_definitions("example")
        store.save(defs, actor="import")
        loaded = store.load(defs.localizer)
        assert all(o.cost is None for o in loaded.options.values())
        loaded.options["addons:shrimp"] = replace(loaded.options["addons:shrimp"], cost=Decimal("1.20"))
        loaded.options["spice:extra"] = replace(loaded.options["spice:extra"], cost=Decimal("0"))
        result = store.save(loaded, actor="mike")
        assert (result.inserted, result.updated, result.deleted) == (0, 2, 0)
        assert {row["table_name"] for row in store.audit(2)} == {"modifier_option"}
        again = store.load(defs.localizer)
        same(again, loaded)
        assert (again.options["addons:shrimp"].cost, again.options["spice:extra"].cost) == (Decimal("1.20"), 0)
        assert again.options["rice:brown"].cost is None
        assert all(v.cost is None for v in again.variants.values())  # no dish's own cost moved
        assert store.save(again).changed == 0  # 1.20 read back is 1.20: nothing to write
    finally:
        store.close()
    with psycopg.connect(DSN) as conn:
        # a hub's database from before options had a cost: at the step before, and without the column
        conn.execute("ALTER TABLE modifier_option DROP COLUMN cost")
        conn.execute("DELETE FROM schema_migrations WHERE name = 'what an option costs'")
    upgraded = MenuStore(DSN)  # the hub that starts on it applies the step (pos/migrations)
    try:
        fresh = upgraded.load(defs.localizer)
        assert all(o.cost is None for o in fresh.options.values())
        assert fresh.options["addons:shrimp"].price == loaded.options["addons:shrimp"].price  # the rows are kept
        assert upgraded.save(fresh).changed == 0
        fresh.options["addons:shrimp"] = replace(fresh.options["addons:shrimp"], cost=Decimal("1.20"))
        assert upgraded.save(fresh, actor="mike").updated == 1
        assert upgraded.load(defs.localizer).options["addons:shrimp"].cost == Decimal("1.20")
    finally:
        upgraded.close()
    with psycopg.connect(DSN) as conn:
        written = conn.execute("SELECT version, name FROM schema_migrations ORDER BY version").fetchall()
    assert written == [(step.version, step.name) for step in MIGRATIONS]
    drop()


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_reports_say_the_same_costs_of_options_from_postgres():
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = shrimp_week(postgres=DSN)
    try:
        memory = shrimp_week()
        for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
            assert sales(h, first, last) == sales(memory, first, last)
            assert dishes(h, first, last) == dishes(memory, first, last)
        assert dish(dishes(h), "General Tso's Chicken")["cost"] == "26.35"
        assert kept_options(h, "c2", "L1") == kept_options(memory, "c2", "L1") != None  # noqa: E711
    finally:
        h.store.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
