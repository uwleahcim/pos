"""What a dish costs to make, and what the dishes and the days leave after it (docs/cost-per-dish.md).

The owner types a cost for a size of a dish in the menu editor. Each dish sold from then on keeps the cost it
had, the reports a manager reads say what the dishes cost and leave, and no screen is told. A dish with no
cost is left out of those figures, never counted as free, and no sale and no other figure moves. These tests
ring a few evenings through the hub the way the screens do, with a menu that has no recipe behind any dish
(as the restaurant's own has none) unless a test says otherwise."""

from __future__ import annotations

import io
from decimal import Decimal

import pytest
from openpyxl import load_workbook

from pos.menu.defs import Definitions
from pos.menu.service import load_definitions

from .test_day import DRAGON, DSN, WINGS, Hub, at, evening, money
from .test_dishes import COMBO, chicken_night, dish, dishes, picks
from .test_sales import sales, sheet, week_before

QUART = {"variant_id": "GTC:quart", "entry_id": "dinner:87"}  # 24.95
COSTS = {"WINGS:6pc": "2.50", "EGGROLL:regular": "0.50", "PUPU:regular": "4.00", "TSINGTAO:bottle": "1.25"}
COST_KEYS = ("cost", "costed_count", "costed_amount", "left", "cost_percent")
# what the costs let the list of dishes say besides (docs/dishes-sold.md, "Push or fix")
ADVICE_KEYS = ("advice", "advice_why", "often", "much", "left_each", "often_from", "left_each_from")


def bare() -> Definitions:
    """The sample menu with no recipe behind any dish: nothing says what a dish costs until somebody types it."""
    defs = load_definitions("restaurant")
    defs.recipes = []
    return defs


def hub(defs: Definitions | None = None, **more) -> Hub:
    """A hub on the evening of Sunday the 15th, as `evening` begins, selling from a menu with no recipes."""
    return Hub(now=at(19, day=15), defs=defs or bare(), **more)


def catalog(h: Hub) -> dict:
    answer = h.c.get("/admin/menu", headers=h.manager())
    assert answer.status_code == 200, answer.text
    return answer.json()


def size(h: Hub, variant_id: str) -> dict:
    return next(v for v in catalog(h)["catalog"]["variant"] if v["key"] == variant_id)


def save_costs(h: Hub, costs: dict[str, object]):
    """What the menu editor sends when a manager types a cost for these sizes (None: the box emptied)."""
    read = catalog(h)
    rows = {v["key"]: {k: value for k, value in v.items() if k != "key"} for v in read["catalog"]["variant"]}
    changes = [{"kind": "variant", "op": "put", "data": rows[key] | {"cost": cost}} for key, cost in costs.items()]
    return h.c.post("/admin/menu/changes", json={"changes": changes, "revision": read["revision"]}, headers=h.manager())


def type_costs(h: Hub, costs: dict[str, object]) -> Hub:
    saved = save_costs(h, costs)
    assert saved.status_code == 200, saved.text
    return h


def kept(h: Hub, order_id: str, line_id: str) -> str | None:
    """What the dish on this line cost to make when it was rung, as the hub's own log has it."""
    return (h.store.view(order_id).lines[line_id].priced or {}).get("cost")


def costs_of(row: dict, prefix: str = "") -> tuple:
    return tuple(row.get(prefix + key) for key in COST_KEYS)


def no_cost_in(report: dict) -> bool:
    """Whether a report says nothing of any cost, at any depth."""
    if isinstance(report, dict):
        return not any("cost" in key for key in report) and all(no_cost_in(value) for value in report.values())
    if isinstance(report, list):
        return all(no_cost_in(value) for value in report)
    return True


# --- typing a cost ------------------------------------------------------------------------------------------


def test_until_a_cost_is_typed_no_dish_has_one_and_every_report_reads_as_it_did():
    h = week_before(evening(hub()))
    assert all(v["cost"] is None for v in catalog(h)["catalog"]["variant"])
    assert kept(h, "o1", "L1") is None
    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        assert no_cost_in(sales(h, first, last)) and no_cost_in(dishes(h, first, last))
    assert no_cost_in(h.c.get("/reports/today", headers=h.manager()).json())


def test_a_manager_types_what_a_size_costs_and_the_editor_reads_it_back():
    h = type_costs(hub(), {"GTC:pint": "4.10", "GTC:quart": "7.5"})
    assert (size(h, "GTC:pint")["cost"], size(h, "GTC:quart")["cost"]) == ("4.10", "7.5")
    assert size(h, "GTC:lunch")["cost"] is None and size(h, "WINGS:6pc")["cost"] is None  # a size at a time
    assert size(h, "GTC:pint")["base_price"] == "13.95"  # nothing else of the size moved
    # the box emptied is nobody having said
    assert size(type_costs(h, {"GTC:pint": None}), "GTC:pint")["cost"] is None
    # a size sent without the field at all (an app from before it adding a size) is saved with none
    read = catalog(h)
    new = {k: v for k, v in size(h, "GTC:quart").items() if k not in ("key", "cost")} | {
        "id": "GTC:half",
        "code": "half",
    }
    body = {"changes": [{"kind": "variant", "op": "put", "data": new}], "revision": read["revision"]}
    assert h.c.post("/admin/menu/changes", json=body, headers=h.manager()).status_code == 200
    assert size(h, "GTC:half")["cost"] is None and size(h, "GTC:quart")["cost"] == "7.5"


def test_one_dishs_cost_saved_by_itself_moves_nothing_else_and_a_box_that_read_before_it_is_turned_away():
    """What the box under a dish in Dishes sold does ("A dish's cost from Dishes sold"): it reads the menu,
    and puts the sizes typed in, each with its cost, at the revision it read."""
    h = type_costs(hub(), {"WINGS:6pc": "2.50"})
    before = catalog(h)
    rows = {v["key"]: {k: value for k, value in v.items() if k != "key"} for v in before["catalog"]["variant"]}
    put = {"kind": "variant", "op": "put", "data": rows["GTC:pint"] | {"cost": "4.10"}}
    saved = h.c.post(
        "/admin/menu/changes", json={"changes": [put], "revision": before["revision"]}, headers=h.manager()
    )
    assert saved.status_code == 200 and saved.json()["revision"] == before["revision"] + 1, saved.text
    after = catalog(h)
    # the one size says its cost, and nothing else of the menu is other than it was: no price, no other size
    assert size(h, "GTC:pint") == {"key": "GTC:pint"} | rows["GTC:pint"] | {"cost": "4.10"}
    for kind, was in before["catalog"].items():
        assert [row for row in after["catalog"][kind] if row["key"] != "GTC:pint"] == [
            row for row in was if row["key"] != "GTC:pint"
        ], kind
    # A box that read the menu before that save holds the old revision. It is told so in a word a screen
    # knows, with the revision the menu has now, and nothing of what it sent is kept.
    late = {"kind": "variant", "op": "put", "data": rows["GTC:quart"] | {"cost": "7.50"}}
    refused = h.c.post(
        "/admin/menu/changes", json={"changes": [late], "revision": before["revision"]}, headers=h.manager()
    )
    assert refused.status_code == 409, refused.text
    assert refused.json()["detail"] == {"error": "stale", "revision": before["revision"] + 1}
    assert size(h, "GTC:quart")["cost"] is None and catalog(h) == after
    # read again, the same cost is kept at the revision the menu has now
    again = h.c.post(
        "/admin/menu/changes", json={"changes": [late], "revision": after["revision"]}, headers=h.manager()
    )
    assert again.status_code == 200 and size(h, "GTC:quart")["cost"] == "7.50"
    assert size(h, "GTC:pint")["cost"] == "4.10" and size(h, "WINGS:6pc")["cost"] == "2.50"


def test_one_sizes_price_saved_by_itself_counts_from_the_next_ring_and_moves_nothing_else():
    """What the other box under a dish in Dishes sold does ("A dish's price from Dishes sold"): it puts the
    sizes typed in, each with its price, at the revision it read. What was rung keeps the price it was rung
    at, and so do the days already sold."""
    h = type_costs(hub(), {"WINGS:6pc": "2.50"})
    h.table("c1", at(18))
    h.ring("c1", "L1", WINGS, at(18, 1))
    before = catalog(h)
    rows = {v["key"]: {k: value for k, value in v.items() if k != "key"} for v in before["catalog"]["variant"]}
    assert rows["WINGS:6pc"]["base_price"] == "8.95"
    put = {"kind": "variant", "op": "put", "data": rows["WINGS:6pc"] | {"base_price": "9.95"}}
    saved = h.c.post(
        "/admin/menu/changes", json={"changes": [put], "revision": before["revision"]}, headers=h.manager()
    )
    assert saved.status_code == 200 and saved.json()["revision"] == before["revision"] + 1, saved.text
    after = catalog(h)
    # the one size says its price, its cost is what it was, and nothing else of the menu is other than it was
    assert size(h, "WINGS:6pc") == {"key": "WINGS:6pc"} | rows["WINGS:6pc"] | {"base_price": "9.95"}
    assert size(h, "WINGS:6pc")["cost"] == "2.50"
    for kind, was in before["catalog"].items():
        assert [row for row in after["catalog"][kind] if row["key"] != "WINGS:6pc"] == [
            row for row in was if row["key"] != "WINGS:6pc"
        ], kind
    # the wings rung before it are 8.95 still, on the check and in the report; the next are 9.95
    assert dish(dishes(h), "Chicken wings")["amount"] == "8.95"
    h.ring("c1", "L2", WINGS, at(19, 1))
    lines = h.store.view("c1").lines
    assert (lines["L1"].priced["unit_price"], lines["L2"].priced["unit_price"]) == ("8.95", "9.95")
    assert (dish(dishes(h), "Chicken wings")["count"], dish(dishes(h), "Chicken wings")["amount"]) == (2, "18.90")
    # a price that is no amount, or below nothing, is turned away in a word a screen knows, and nothing is kept
    for none in ["-1.00", "9.955", "ten", ""]:
        bad = {"kind": "variant", "op": "put", "data": rows["WINGS:6pc"] | {"base_price": none}}
        refused = h.c.post(
            "/admin/menu/changes", json={"changes": [bad], "revision": after["revision"]}, headers=h.manager()
        )
        assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_change", (none, refused.text)
        assert "Variant.base_price" in refused.json()["detail"]["message"], none
    assert catalog(h) == after


@pytest.mark.parametrize("cost", ["-1.00", "2.555", "four", "", True, [], {}])
def test_a_cost_that_is_not_an_amount_or_is_below_zero_is_refused_and_nothing_is_saved(cost):
    h = type_costs(hub(), {"WINGS:6pc": "2.50"})
    revision = catalog(h)["revision"]
    refused = save_costs(h, {"WINGS:6pc": cost})
    assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_change", refused.text
    assert "Variant.cost" in refused.json()["detail"]["message"]
    assert size(h, "WINGS:6pc")["cost"] == "2.50" and catalog(h)["revision"] == revision


def test_a_cost_for_every_size_of_the_menu_is_typed_in_one_sitting_and_saved_in_one_go():
    """The page of every cost (docs/cost-per-dish.md): the editor sends every size it changed in one save."""
    h = hub()
    before = catalog(h)
    sizes = [v["key"] for v in before["catalog"]["variant"]]
    assert len(sizes) > 20  # the whole sample menu, not a dish of it
    typed = {key: f"{1 + n % 7}.{(n * 13) % 100:02d}" for n, key in enumerate(sizes)}
    saved = save_costs(h, typed)
    assert saved.status_code == 200, saved.text
    after = catalog(h)
    assert {v["key"]: v["cost"] for v in after["catalog"]["variant"]} == typed

    # and nothing else of the menu moved: without its costs it is the menu it was
    def uncosted(read: dict) -> dict:
        variants = [{k: value for k, value in v.items() if k != "cost"} for v in read["catalog"]["variant"]]
        return read["catalog"] | {"variant": variants}

    assert uncosted(after) == uncosted(before)
    assert after["revision"] == before["revision"] + 1  # one save, whatever the number of sizes


def test_one_cost_that_is_no_amount_among_many_saves_none_of_them():
    h = type_costs(hub(), {"WINGS:6pc": "2.50"})
    read = catalog(h)
    sizes = [v["key"] for v in read["catalog"]["variant"]]
    typed = {key: "1.00" for key in sizes} | {sizes[len(sizes) // 2]: "1.0.0"}
    refused = save_costs(h, typed)
    assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_change", refused.text
    after = catalog(h)
    assert after["revision"] == read["revision"]
    assert {v["key"]: v["cost"] for v in after["catalog"]["variant"]} == {
        key: ("2.50" if key == "WINGS:6pc" else None) for key in sizes
    }


def test_only_whoever_may_edit_the_menu_types_a_cost_or_reads_one():
    h = type_costs(hub(), {"WINGS:6pc": "2.37"})
    server = h.c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    for headers in ({}, {"authorization": "Bearer nobody"}, {"authorization": f"Bearer {server.get('token', 'x')}"}):
        assert h.c.get("/admin/menu", headers=headers).status_code in (401, 403)
        body = {"changes": [{"kind": "variant", "op": "put", "data": {"id": "WINGS:6pc", "cost": "0.01"}}]}
        assert h.c.post("/admin/menu/changes", json=body, headers=headers).status_code in (401, 403)
        for report in ("/reports/sales", "/reports/dishes"):
            assert h.c.get(report, headers=headers).status_code in (401, 403)
    assert size(h, "WINGS:6pc")["cost"] == "2.37"


# --- no screen is told --------------------------------------------------------------------------------------


def test_no_screen_is_told_what_a_dish_costs_and_the_hub_keeps_it():
    h = type_costs(hub(), {"WINGS:6pc": "2.37", "GTC:quart": "6.37"})
    h.table("c1", at(18))
    h.ring("c1", "L1", WINGS, at(18, 1), qty=2)
    h.ring("c1", "L2", {**QUART, "selections": picks(("spice", "extra"))}, at(18, 2))
    h.op("c1", "fire", at(18, 3))
    assert (kept(h, "c1", "L1"), kept(h, "c1", "L2")) == ("2.37", "6.37")
    price = h.c.post("/menu/price", json={**WINGS, "qty": 1})
    assert price.status_code == 200 and price.json()["unit_price"] == "8.95"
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
        assert '"cost"' not in answer.text and "2.37" not in answer.text and "6.37" not in answer.text, (
            answer.request.url
        )
    line = h.c.get("/orders/c1").json()["lines"]["L1"]
    assert line["priced"]["unit_price"] == "8.95" and "cost" not in line["priced"]  # the rest of it is all there
    # the log as it was written is a manager's to read, and has it
    assert h.c.get("/ops").status_code == 401
    ops = h.c.get("/ops", headers=h.manager()).json()["ops"]
    assert [op["data"]["priced"]["cost"] for op in ops if op["kind"] == "add_line"] == ["2.37", "6.37"]


def test_a_cost_a_screen_sends_with_a_dish_is_not_believed():
    h = type_costs(hub(), {"WINGS:6pc": "2.50"})
    h.table("c1", at(18))
    h.op("c1", "add_line", at(18, 1), line_id="L1", item="?", qty=1, request={**WINGS, "qty": 1}, priced={"cost": "0"})
    h.op("c1", "add_line", at(18, 2), line_id="L2", item="?", qty=1, request={**DRAGON, "qty": 1}, priced={"cost": "9"})
    assert (kept(h, "c1", "L1"), kept(h, "c1", "L2")) == ("2.50", None)


# --- each dish sold keeps its cost ----------------------------------------------------------------------------


def test_each_dish_sold_keeps_the_cost_it_had_whatever_is_typed_later():
    h = type_costs(hub(), {"WINGS:6pc": "2.00"})
    h.table("c1", at(18))
    h.ring("c1", "L1", WINGS, at(18, 1), qty=2)
    type_costs(h, {"WINGS:6pc": "3.00"})
    h.ring("c1", "L2", WINGS, at(19, 1))
    assert (kept(h, "c1", "L1"), kept(h, "c1", "L2")) == ("2.00", "3.00")
    # two at 2.00 and one at 3.00, of three sold for 26.85
    assert costs_of(dish(dishes(h), "Chicken wings")) == ("7.00", 3, "26.85", "19.85", "26.1")
    # the box emptied: the three keep what they were sold with, and the next has none
    type_costs(h, {"WINGS:6pc": None})
    h.ring("c1", "L3", WINGS, at(20, 1))
    assert kept(h, "c1", "L3") is None
    assert costs_of(dish(dishes(h), "Chicken wings")) == ("7.00", 3, "26.85", "19.85", "26.1")
    assert dish(dishes(h), "Chicken wings")["count"] == 4


def test_a_dish_sold_before_any_cost_was_typed_is_reckoned_at_what_its_size_costs_today():
    h = week_before(hub())  # Monday the 9th: two wings, a beer and a platter, nothing typed yet
    h.now = at(21)
    assert no_cost_in(dishes(h, "2026-11-09", "2026-11-09"))
    type_costs(h, {"WINGS:6pc": "2.50"})
    wings = dish(dishes(h, "2026-11-09", "2026-11-09"), "Chicken wings")
    assert costs_of(wings) == ("5.00", 2, "17.90", "12.90", "27.9")
    assert kept(h, "w1", "L1") is None  # nothing was written on the sale: it is read at today's figure
    # so a figure corrected later corrects them, as it never does a dish that kept its own
    h.table("c1", at(18))
    h.ring("c1", "L1", WINGS, at(18, 1))
    type_costs(h, {"WINGS:6pc": "3.00"})
    week = dishes(h, "2026-11-09", "2026-11-16")
    assert costs_of(dish(week, "Chicken wings")) == ("8.50", 3, "26.85", "18.35", "31.7")  # 2 x 3.00 + 2.50
    # the box emptied: the earlier two are not known again, the one that kept its own still is
    type_costs(h, {"WINGS:6pc": None})
    assert costs_of(dish(dishes(h, "2026-11-09", "2026-11-16"), "Chicken wings")) == ("2.50", 1, "8.95", "6.45", "27.9")


def test_a_typed_cost_counts_over_a_recipe_and_a_recipe_alone_still_says_one():
    h = hub(load_definitions("restaurant"))  # the sample menu's wings have a recipe that comes to 2.80
    h.table("c1", at(18))
    h.ring("c1", "L1", WINGS, at(18, 1))
    h.ring("c1", "L2", DRAGON, at(18, 2))  # no recipe and nothing typed: not known
    assert (kept(h, "c1", "L1"), kept(h, "c1", "L2")) == ("2.80", None)
    type_costs(h, {"WINGS:6pc": "2.00", "DRAGON:roll": "5.00"})
    h.ring("c1", "L3", WINGS, at(18, 3))
    assert kept(h, "c1", "L3") == "2.00"
    report = dishes(h)
    assert costs_of(dish(report, "Chicken wings")) == ("4.80", 2, "17.90", "13.10", "26.8")
    assert costs_of(dish(report, "Dragon roll")) == (
        "5.00",
        1,
        "15.95",
        "10.95",
        "31.3",
    )  # today's, for the earlier one


def test_a_cost_of_nothing_is_a_cost_and_no_cost_is_not():
    h = type_costs(hub(), {"TEA:pot": "0.00"})
    h.table("c1", at(18))
    h.ring("c1", "L1", {"variant_id": "TEA:pot", "entry_id": "dinner:D1"}, at(18, 1), qty=2)
    h.ring("c1", "L2", DRAGON, at(18, 2))
    assert kept(h, "c1", "L1") == "0.00"
    report = dishes(h)
    tea = next(row for row in report["dishes"] if row["item"] == "TEA")
    assert costs_of(tea) == ("0.00", 2, "5.00", "5.00", "0.0")
    assert "cost" not in dish(report, "Dragon roll")  # not known is not free
    assert costs_of(report["span"]) == ("0.00", 2, "5.00", "5.00", "0.0") and report["span"]["amount"] == "20.95"


def test_with_no_cost_typed_for_an_option_the_cost_is_the_dish_as_it_comes_whatever_is_chosen_on_it():
    h = type_costs(hub(), {"GTC:quart": "6.00", "GTC:lunch": "1.50"})
    h.table("c1", at(18))
    h.ring("c1", "L1", QUART, at(18, 1))
    extras = picks(("addons", "shrimp", "extra"), ("rice", "brown"))
    h.ring("c1", "L2", {**QUART, "selections": extras}, at(18, 2))
    assert (kept(h, "c1", "L1"), kept(h, "c1", "L2")) == ("6.00", "6.00")  # no option has a cost typed: none adds any
    check = {row["line_id"]: row["total"] for row in h.check("c1")["lines"]}
    assert money(check["L2"]) > money(check["L1"])  # though it is in what the dish sold for
    quart = dish(dishes(h), "General Tso's Chicken")
    assert quart["cost"] == "12.00" and quart["costed_count"] == 2
    assert money(quart["left"]) == money(quart["amount"]) - 12
    assert "cost" not in quart["options"][0]  # and no option is given a cost of its own


def test_a_dish_chosen_inside_another_adds_no_cost_of_its_own():
    h = type_costs(hub(), {"GTC:lunch": "1.50", "PFR:side": "0.60"})
    h.table("c1", at(18))
    h.ring("c1", "L1", COMBO, at(18, 1))  # a combination plate: an entree, a side and a rice inside it
    assert kept(h, "c1", "L1") is None  # the plate itself has no cost typed
    type_costs(h, {"C5:regular": "4.25"})
    h.ring("c1", "L2", COMBO, at(18, 2))
    assert kept(h, "c1", "L2") == "4.25"


def test_a_dish_moved_to_another_check_takes_its_cost_along():
    h = type_costs(hub(), {"WINGS:6pc": "2.50"})
    h.table("c1", at(18), table="3")
    h.ring("c1", "L1", WINGS, at(18, 1))
    type_costs(h, {"WINGS:6pc": "9.00"})  # typed since: the dish that moves keeps what it was sold with
    h.table("c2", at(18, 5), table="4")
    h.op("c2", "add_line", at(18, 6), line_id="M1", item="?", **{"from": {"order_id": "c1", "line_id": "L1"}})
    h.op("c1", "move_line", at(18, 7), line_id="L1", to={"order_id": "c2", "line_id": "M1"}, by="Amy", by_id="s1")
    assert kept(h, "c2", "M1") == "2.50"
    assert "cost" not in h.c.get("/orders/c2").text
    assert costs_of(dish(dishes(h), "Chicken wings")) == ("2.50", 1, "8.95", "6.45", "27.9")  # sold once


# --- what the reports say -------------------------------------------------------------------------------------


def costed_evening(**more) -> Hub:
    """`evening` and the Monday before it, with a cost typed beforehand for the wings, the egg roll, the
    platter and the beer; the dragon roll, the spring roll, the tea and the soda have none."""
    return week_before(evening(type_costs(hub(**more), COSTS)))


def test_the_sales_say_what_the_dishes_of_the_days_cost_and_leave():
    h = costed_evening()
    report = sales(h)  # Monday the 16th beside Monday the 9th
    # the 16th: wings 2.50, two egg rolls 1.00, a platter 4.00, a beer 1.25; the dragon roll (15.95) and
    # the spring roll (3.25) have no cost and are in none of it
    assert report["span"]["food_cost"] == {
        "cost": "8.75",
        "costed_count": 5,
        "costed_amount": "39.40",
        "left": "30.65",
        "cost_percent": "22.2",
    }
    assert report["span"]["sales"]["gross"] == "58.60"  # 39.40 and the 19.20 with no cost
    # the 9th: two wings 5.00, a beer 1.25, a platter 4.00
    assert costs_of(report["before"]["food_cost"]) == ("10.25", 4, "41.35", "31.10", "24.8")
    assert report["span"]["days"][0]["food_cost"] == report["span"]["food_cost"]


def test_each_day_says_its_own_and_the_days_add_up_to_the_span():
    h = costed_evening()
    report = sales(h, "2026-11-09", "2026-11-17")["span"]
    days = {day["day"]: day.get("food_cost") for day in report["days"]}
    assert costs_of(days["2026-11-09"]) == ("10.25", 4, "41.35", "31.10", "24.8")
    assert costs_of(days["2026-11-15"]) == ("1.25", 1, "6.50", "5.25", "19.2")  # a beer; the tea has no cost
    assert costs_of(days["2026-11-16"]) == ("8.75", 5, "39.40", "30.65", "22.2")
    assert costs_of(days["2026-11-17"]) == ("8.00", 2, "33.90", "25.90", "23.6")  # two platters rung ahead
    assert all(days[f"2026-11-{n}"] is None for n in (10, 11, 12, 13, 14))  # nothing sold: nothing said
    said = [cost for cost in days.values() if cost]
    for key in ("cost", "costed_amount", "left"):
        assert sum(money(cost[key]) for cost in said) == money(report["food_cost"][key]), key
    assert sum(cost["costed_count"] for cost in said) == report["food_cost"]["costed_count"] == 12
    assert report["food_cost"]["cost_percent"] == "23.3"  # 28.25 of 121.15


def test_the_dishes_say_what_each_cost_and_leaves_and_add_up_to_the_sales():
    h = costed_evening()
    for first, last in ((None, None), ("2026-11-09", "2026-11-17"), ("2026-11-15", "2026-11-15")):
        report, the_sales = dishes(h, first, last), sales(h, first, last)
        for part, prefix in (("span", ""), ("before", "before_")):
            whole = the_sales[part].get("food_cost")
            assert {key: report[part].get(key) for key in COST_KEYS} == (whole or dict.fromkeys(COST_KEYS)), part
            rows = [row for row in report["dishes"] if row.get(prefix + "costed_count")]
            for key in ("cost", "costed_amount", "left"):
                assert sum(money(row[prefix + key]) for row in rows) == money((whole or {}).get(key, "0")), (part, key)
            assert sum(row[prefix + "costed_count"] for row in rows) == (whole or {}).get("costed_count", 0)
        for row in report["dishes"]:
            if "cost" in row:
                assert money(row["left"]) == money(row["costed_amount"]) - money(row["cost"])
                assert money(row["costed_amount"]) <= money(row["amount"]) and row["costed_count"] <= row["count"]
        for category in report["categories"]:
            its = [
                row
                for row in report["dishes"]
                if (row["menu"], row["category"]) == (category["menu"], category["code"]) and "cost" in row
            ]
            assert ("cost" in category) == bool(its), category["name"]
            if its:
                assert money(category["cost"]) == sum(money(row["cost"]) for row in its)
                assert category["costed_count"] == sum(row["costed_count"] for row in its)
                assert category["before_costed_count"] == sum(row["before_costed_count"] for row in its)


def test_each_size_of_a_dish_says_its_own_and_the_sizes_add_up_to_the_dish():
    # two quarts and two pints of General Tso's on the 16th (`chicken_night`), some with choices on them
    h = chicken_night(type_costs(hub(), {"GTC:pint": "4.10", "GTC:quart": "7.50"}))
    h.now = at(21)
    chicken = dish(dishes(h), "General Tso's Chicken")
    sizes = {row["name"]: row for row in chicken["sizes"]}
    assert (sizes["Quart"]["cost"], sizes["Quart"]["costed_count"]) == ("15.00", 2)
    assert (sizes["Pint"]["cost"], sizes["Pint"]["costed_count"]) == ("8.20", 2)
    assert (chicken["cost"], chicken["costed_count"], chicken["count"]) == ("23.20", 4, 4)
    for key in ("cost", "costed_amount", "left"):
        assert sum(money(row[key]) for row in sizes.values()) == money(chicken[key]), key
    assert chicken["costed_amount"] == chicken["amount"]  # every one of them has a cost
    # a size with no cost is left out of the dish's, and says nothing itself
    h = chicken_night(type_costs(hub(), {"GTC:pint": "4.10"}))
    h.now = at(21)
    chicken = dish(dishes(h), "General Tso's Chicken")
    sizes = {row["name"]: row for row in chicken["sizes"]}
    assert not any("cost" in key for key in sizes["Quart"]) and sizes["Quart"]["count"] == 2
    assert (chicken["cost"], chicken["costed_count"], chicken["count"]) == ("8.20", 2, 4)
    assert chicken["costed_amount"] == sizes["Pint"]["amount"] == sizes["Pint"]["costed_amount"]


def test_a_dish_with_no_cost_is_left_out_and_said_so_never_counted_as_free():
    report = dishes(costed_evening())
    wings, roll = dish(report, "Chicken wings"), dish(report, "Dragon roll")
    assert costs_of(wings) == ("2.50", 1, "8.95", "6.45", "27.9")
    assert costs_of(wings, "before_") == ("5.00", 2, "17.90", "12.90", "27.9")
    assert roll["count"] == 1 and roll["amount"] == "15.95" and not any("cost" in key for key in roll)
    appetizers = next(row for row in report["categories"] if row["name"] == "Appetizers")
    # of the five appetizers sold for 36.15, a cost is known for four that sold for 32.90: the spring roll has none
    assert (appetizers["count"], appetizers["amount"]) == (5, "36.15")
    assert costs_of(appetizers) == ("7.50", 4, "32.90", "25.40", "22.8")
    assert not any("cost" in key for key in next(row for row in report["categories"] if row["name"] == "Rolls"))
    # a dish that sold none in the span but did before says the days before alone
    type_costs(h := costed_evening(), {"SODA:glass": "0.40"})
    h.to_go("s1", at(12, day=9))
    h.ring("s1", "L1", {"variant_id": "SODA:glass", "entry_id": "dinner:D2"}, at(12, 1, day=9))
    soda = dish(dishes(h), "Soda")
    assert (soda["count"], soda["before_count"]) == (0, 1)
    assert costs_of(soda) == ("0.00", 0, "0.00", "0.00", None)
    assert costs_of(soda, "before_") == ("0.40", 1, "2.95", "2.55", "13.6")


def test_a_comp_takes_nothing_off_what_a_dish_cost_and_a_voided_dish_is_not_counted():
    # in `evening`: $2 comes off the check with the egg rolls; another egg roll is sent and voided; a soda is
    # on a check voided whole
    h = type_costs(hub(), {"EGGROLL:regular": "0.50", "SODA:glass": "0.40"})
    report = dishes(evening(h))
    assert costs_of(dish(report, "Egg roll")) == ("1.00", 2, "7.00", "6.00", "14.3")
    assert "cost" not in dish(report, "Soda")
    assert costs_of(report["span"]) == ("1.00", 2, "7.00", "6.00", "14.3")


def test_typing_costs_moves_no_sale_and_no_other_figure():
    plain, costed = week_before(evening(hub())), costed_evening()

    def without(report):
        if isinstance(report, dict):
            return {
                key: without(value)
                for key, value in report.items()
                if "cost" not in key and not key.endswith("left") and key not in ADVICE_KEYS
            }
        return [without(value) for value in report] if isinstance(report, list) else report

    for first, last in ((None, None), ("2026-11-09", "2026-11-17")):
        assert without(sales(costed, first, last)) == sales(plain, first, last)
        assert without(dishes(costed, first, last)) == dishes(plain, first, last)
        # the table for the accountant says nothing of a cost: it is the sales, as it was
        assert sheet(costed, first, last) == sheet(plain, first, last)
    for day in ("2026-11-09", "2026-11-15", "2026-11-16"):
        assert costed.report(day) == plain.report(day)  # nor the day's own report
    for order_id in ("o1", "o2", "o4", "w1"):
        # (each hub numbered its payments as they came: everything else of the check, to the cent)
        ours, theirs = costed.check(order_id), plain.check(order_id)
        assert {k: v for k, v in ours.items() if k != "payments"} == {
            k: v for k, v in theirs.items() if k != "payments"
        }
        assert [p["amount"] for p in ours["payments"]] == [p["amount"] for p in theirs["payments"]]


def test_the_reports_read_the_same_reckoned_straight_from_the_orders():
    from datetime import date

    from pos.orders.sales import comparison

    from .test_sales import afresh

    h = costed_evening()
    week = (date(2026, 11, 10), date(2026, 11, 16))
    answer = sales(h, "2026-11-10", "2026-11-16")
    assert afresh(h, *week) == {k: v for k, v in answer["span"].items() if k != "clock"}
    assert afresh(h, *comparison(*week)) == {k: v for k, v in answer["before"].items() if k != "clock"}
    assert "food_cost" in answer["span"] and "food_cost" in answer["before"]
    # and read a second time, from what the hub remembers of each check, they read the same
    assert sales(h, "2026-11-10", "2026-11-16") == answer


# --- the menu keeps it ------------------------------------------------------------------------------------------


def test_the_menus_spreadsheet_says_no_cost_and_bringing_it_back_keeps_every_cost():
    h = type_costs(hub(), {"GTC:quart": "6.25", "WINGS:6pc": "2.50"})
    out = h.c.get("/admin/menu/workbook", headers=h.manager())
    assert out.status_code == 200
    book = load_workbook(io.BytesIO(out.content))
    assert "cost" not in [cell.value for cell in book["Variants"][1]]
    for row in book["Variants"].iter_rows(min_row=2):
        if row[0].value == "GTC:quart":
            row[5].value = "26.50"
    edited = io.BytesIO()
    book.save(edited)
    params = {"dry_run": "false", "revision": out.headers["x-menu-revision"]}
    saved = h.c.post("/admin/menu/workbook", params=params, content=edited.getvalue(), headers=h.manager())
    assert saved.status_code == 200, saved.text
    quart = size(h, "GTC:quart")
    assert (quart["base_price"], quart["cost"]) == ("26.50", "6.25") and size(h, "WINGS:6pc")["cost"] == "2.50"


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_costs_are_kept_in_postgres_and_a_hub_from_before_gains_the_column():
    import psycopg

    from pos.menu.store import MenuStore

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
        assert all(v.cost is None for v in loaded.variants.values())
        from dataclasses import replace

        loaded.variants["GTC:quart"] = replace(loaded.variants["GTC:quart"], cost=Decimal("6.25"))
        loaded.variants["GTC:pint"] = replace(loaded.variants["GTC:pint"], cost=Decimal("0"))
        result = store.save(loaded, actor="mike")
        assert (result.inserted, result.updated, result.deleted) == (0, 2, 0)
        assert {row["table_name"] for row in store.audit(2)} == {"item_variant"}
        again = store.load(defs.localizer)
        same(again, loaded)
        assert (again.variants["GTC:quart"].cost, again.variants["GTC:pint"].cost) == (Decimal("6.25"), Decimal("0"))
        assert again.variants["GTC:lunch"].cost is None
        assert store.save(again).changed == 0  # 6.25 read back is 6.25: nothing to write
    finally:
        store.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("ALTER TABLE item_variant DROP COLUMN cost")  # a database from before costs were kept
        conn.execute("DROP TABLE schema_migrations")  # which is from before the migrations
    upgraded = MenuStore(DSN)  # a hub adds the column on start
    try:
        fresh = upgraded.load(defs.localizer)
        assert all(v.cost is None for v in fresh.variants.values())
        assert upgraded.save(fresh).changed == 0
    finally:
        upgraded.close()
    drop()


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_reports_say_the_same_costs_from_postgres():
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = costed_evening(postgres=DSN)
    try:
        memory = costed_evening()
        for first, last in ((None, None), ("2026-11-09", "2026-11-17"), ("2026-11-15", "2026-11-15")):
            assert sales(h, first, last) == sales(memory, first, last)
            assert dishes(h, first, last) == dishes(memory, first, last)
        assert costs_of(sales(h)["span"]["food_cost"]) == ("8.75", 5, "39.40", "30.65", "22.2")
        assert kept(h, "o1", "L1") == "2.50"
    finally:
        h.store.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
