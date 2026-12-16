"""The prices that saves of the menu changed (docs/price-changes.md): what the hub makes of the audit log's
rows for the screen and the paper. The rows here are made up as `MenuStore.price_rows` gives them; that
call itself is tried against PostgreSQL at the foot of the file."""

from __future__ import annotations

import os
from datetime import UTC, datetime
from decimal import Decimal as D

import pytest

from pos.menu.defs import Category, Definitions, Group, Item, Option, Variant
from pos.menu.price_changes import by_whom, saves

MORNING = datetime(2026, 12, 8, 14, 5, 0, 123456, tzinfo=UTC)
NOON = datetime(2026, 12, 8, 17, 30, tzinfo=UTC)
EVENING = datetime(2026, 12, 8, 23, 0, tzinfo=UTC)


def menu() -> Definitions:
    """A small menu, with its order on the menu not the order of its codes: Crab Rangoon is the last of
    the appetizers and the spice level the first of the groups, each against its code."""
    return Definitions().add(
        Category("mains", {"en": "Chef's Specials"}, sort=1),
        Category("apps", {"en": "Appetizers"}, sort=0),
        Category("drinks", {"en": "Drinks"}, sort=2),
        Item("WINGS", "apps", {"en": "Chicken Wings"}, sort=1),
        Item("EGGROLL", "apps", {"en": "Egg Roll (2)"}, sort=0),
        Item("CRAB", "apps", {"en": "Crab Rangoon"}, sort=2),
        Item("GTC", "mains", {"en": "General Tso's Chicken", "kitchen": "GEN TSO"}, sort=0),
        Item("TSINGTAO", "drinks", {"en": "Tsingtao"}, sort=0),
        Variant("EGGROLL:regular", "EGGROLL", "regular", {"en": "Regular"}, D("5.45")),
        Variant("CRAB:regular", "CRAB", "regular", {"en": "Regular"}, D("9.25")),
        Variant("WINGS:12pc", "WINGS", "12pc", {"en": "12 pieces"}, D("19.75"), sort=1),
        Variant("WINGS:6pc", "WINGS", "6pc", {"en": "6 pieces"}, D("10.95"), sort=0),
        Variant("GTC:quart", "GTC", "quart", {"en": "Quart"}, D("27.45"), sort=2),
        Variant("GTC:pint", "GTC", "pint", {"en": "Pint"}, D("15.35"), sort=1),
        Variant("TSINGTAO:bottle", "TSINGTAO", "bottle", {"en": "Bottle"}, D("7.15")),
        Group("rice", {"en": "Rice"}, sort=2),
        Group("addons", {"en": "Add-ons"}, sort=1),
        Group("spice", {"en": "Spice level"}, sort=0),
        Option("addons:shrimp", "addons", "shrimp", {"en": "Extra shrimp"}, price=D("3.50"), sort=1),
        Option("addons:sauce", "addons", "sauce", {"en": "Extra sauce"}, price=D("0.75"), sort=0),
        Option("rice:fried", "rice", "fried", {"en": "Fried rice"}, price=D("2.50")),
        Option("spice:hot", "spice", "hot", {"en": "Extra hot"}, price=D("0.50")),
    )


def size(row_id, at, dish, code, name, was, now, *, actor="Mike (s3)"):
    return {
        "id": row_id, "at": at, "actor": actor, "kind": "size", "owner": dish, "code": code,
        "names": {"en": name}, "was": D(was), "now": D(now),
    }  # fmt: skip


def option(row_id, at, group, code, name, was, now, *, actor="Mike (s3)"):
    return {
        "id": row_id, "at": at, "actor": actor, "kind": "option", "owner": group, "code": code,
        "names": {"en": name}, "was": D(was), "now": D(now),
    }  # fmt: skip


def test_a_save_lists_each_price_it_changed_old_and_new():
    rows = [
        size(11, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
        size(12, MORNING, "GTC", "quart", "Quart", "24.95", "27.45"),
    ]
    assert saves(rows, menu()) == [
        {
            "save": 12,
            "at": "2026-12-08T14:05:00.123456+00:00",
            "ahead": None,
            "ahead_changed": None,
            "ahead_changed_by": None,
            "ahead_back_from": None,
            "ahead_early": False,
            "ahead_name": None,
            "by": "Mike",
            "up": 2,
            "down": 0,
            "sizes": [
                {"category": "Appetizers", "dish": "Egg Roll (2)", "size": None, "was": "4.95", "now": "5.45"},
                {
                    "category": "Chef's Specials",
                    "dish": "General Tso's Chicken",
                    "size": "Quart",
                    "was": "24.95",
                    "now": "27.45",
                },
            ],
            "options": [],
        }
    ]


def test_the_saves_come_newest_first_each_with_its_own_prices():
    rows = [
        size(31, EVENING, "TSINGTAO", "bottle", "Bottle", "6.5", "7.15", actor="Holly (s4)"),
        size(21, NOON, "EGGROLL", "regular", "Regular", "5.2", "5.45"),
        size(11, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.2"),
        size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10"),
    ]
    got = saves(rows, menu())
    assert [(save["save"], save["by"], len(save["sizes"])) for save in got] == [
        (31, "Holly", 1),
        (21, "Mike", 1),
        (12, "Mike", 2),
    ]
    # an amount is dollars to the cent however the log wrote it
    assert [(line["was"], line["now"]) for line in got[0]["sizes"]] == [("6.50", "7.15")]
    assert [(line["was"], line["now"]) for line in got[2]["sizes"]] == [("4.95", "5.20"), ("9.95", "10.00")]
    # the same size changed in two saves is in each, with what that save did
    assert [(line["was"], line["now"]) for line in got[1]["sizes"]] == [("5.20", "5.45")]


def test_the_rows_may_come_in_any_order():
    rows = [
        size(11, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.2"),
        size(31, EVENING, "TSINGTAO", "bottle", "Bottle", "6.5", "7.15"),
        size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10"),
    ]
    assert [save["save"] for save in saves(rows, menu())] == [31, 12]


def test_the_prices_of_a_save_are_in_menu_order():
    rows = [
        size(1, MORNING, "TSINGTAO", "bottle", "Bottle", "6.5", "7.15"),
        size(2, MORNING, "GTC", "quart", "Quart", "24.95", "27.45"),
        size(3, MORNING, "WINGS", "12pc", "12 pieces", "17.95", "19.75"),
        size(4, MORNING, "GTC", "pint", "Pint", "13.95", "15.35"),
        size(5, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
        size(6, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
        size(7, MORNING, "CRAB", "regular", "Regular", "8.95", "9.25"),
    ]
    (save,) = saves(rows, menu())
    assert [(line["category"], line["dish"], line["size"]) for line in save["sizes"]] == [
        ("Appetizers", "Egg Roll (2)", None),  # a dish with one size has no size to name
        ("Appetizers", "Chicken Wings", "6 pieces"),
        ("Appetizers", "Chicken Wings", "12 pieces"),
        ("Appetizers", "Crab Rangoon", None),  # where the menu has it, not where its code would put it
        ("Chef's Specials", "General Tso's Chicken", "Pint"),
        ("Chef's Specials", "General Tso's Chicken", "Quart"),
        ("Drinks", "Tsingtao", None),
    ]


def test_what_an_option_adds_is_listed_apart_by_its_group():
    rows = [
        option(1, MORNING, "rice", "fried", "Fried rice", "2", "2.5"),
        option(2, MORNING, "addons", "shrimp", "Extra shrimp", "3", "3.5"),
        option(3, MORNING, "addons", "sauce", "Extra sauce", "0.5", "0.75"),
        size(4, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
        option(5, MORNING, "spice", "hot", "Extra hot", "0.25", "0.5"),
    ]
    (save,) = saves(rows, menu())
    assert save["options"] == [
        {"group": "Spice level", "option": "Extra hot", "was": "0.25", "now": "0.50"},  # the menu's first group
        {"group": "Add-ons", "option": "Extra sauce", "was": "0.50", "now": "0.75"},
        {"group": "Add-ons", "option": "Extra shrimp", "was": "3.00", "now": "3.50"},
        {"group": "Rice", "option": "Fried rice", "was": "2.00", "now": "2.50"},
    ]
    assert len(save["sizes"]) == 1
    assert (save["up"], save["down"]) == (5, 0)


def test_how_many_went_up_and_how_many_down():
    rows = [
        size(1, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
        size(2, MORNING, "WINGS", "6pc", "6 pieces", "11.95", "10.95"),
        option(3, MORNING, "addons", "sauce", "Extra sauce", "1", "0.75"),
    ]
    (save,) = saves(rows, menu())
    assert (save["up"], save["down"]) == (1, 2)


def test_a_size_whose_dish_is_gone_is_still_listed_by_the_name_it_had():
    rows = [
        size(1, MORNING, None, "regular", "Regular", "8", "9"),  # the dish was deleted since
        size(2, MORNING, "DUCK", "half", "Half", "21.95", "23.95"),  # the hub's menu no longer knows it
        size(3, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
        option(4, MORNING, None, "tofu", "Add tofu", "2", "2.5"),
    ]
    (save,) = saves(rows, menu())
    # what is on the menu first, in its order; what is gone after it, as the log has it
    assert [(line["category"], line["dish"], line["size"]) for line in save["sizes"]] == [
        ("Appetizers", "Egg Roll (2)", None),
        (None, None, "Regular"),
        (None, None, "Half"),
    ]
    assert save["options"] == [{"group": None, "option": "Add tofu", "was": "2.00", "now": "2.50"}]


def test_a_size_renamed_since_is_listed_by_the_name_the_menu_has_now():
    rows = [size(1, MORNING, "WINGS", "6pc", "Half dozen", "9.95", "10.95")]
    (save,) = saves(rows, menu())
    assert save["sizes"][0]["size"] == "6 pieces"
    # one that is gone from its dish keeps the name the log has
    rows = [size(1, MORNING, "WINGS", "24pc", "Party tray", "30", "33")]
    (save,) = saves(rows, menu())
    assert (save["sizes"][0]["dish"], save["sizes"][0]["size"]) == ("Chicken Wings", "Party tray")


def test_who_saved_is_a_name_without_the_number():
    assert by_whom("Mike (s3)") == "Mike"
    assert by_whom("Ann Marie (Annie) (s12)") == "Ann Marie (Annie)"
    assert by_whom("import") == "an import of the menu"
    assert by_whom("import (pos.menu.seed)") == "an import of the menu"
    assert by_whom(None) == "nobody named"
    assert by_whom("") == "nobody named"


def test_no_rows_no_saves():
    assert saves([], menu()) == []


DSN = os.environ.get("POS_TEST_DATABASE_URL")


@pytest.fixture
def stored():
    """A hub's menu kept in PostgreSQL, the example menu just read in."""
    import psycopg

    from pos.menu.service import MenuService, load_definitions
    from pos.menu.store import MenuStore

    from .test_store import TABLES

    with psycopg.connect(DSN) as conn:
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")
    store = MenuStore(DSN)
    try:
        yield MenuService(load_definitions("example"), store=store)
    finally:
        store.close()


def reprice(stored, actor, *puts):
    """One save by `actor`: each of `puts` is a size's or an option's id and what is other about it."""
    from pos.menu import admin

    defs = stored.defs
    changes = [
        {"kind": kind, "op": "put", "data": {**admin.encode(getattr(defs, kind + "s")[key]), **fields}}
        for kind, key, fields in puts
    ]
    stored.save(admin.apply(defs, changes), actor=actor)


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_store_picks_the_price_rows_of_the_last_saves(stored):
    store = stored.store
    assert store.price_rows() == []  # reading the menu in changes no price: every row of it is new
    was = {key: stored.defs.variants[key].base_price for key in ("GTC:quart", "GTC:pint")}
    reprice(
        stored,
        "Mike (s3)",
        ("variant", "GTC:quart", {"base_price": "30"}),
        ("variant", "GTC:pint", {"base_price": "16.00"}),
        ("variant", "BB:regular", {"names": {"en": "Big one"}}),  # a row of the save whose price is the same
    )
    reprice(stored, "Holly (s4)", ("variant", "GTC:quart", {"names": {"en": "Family"}}))  # no price: no save here
    reprice(
        stored,
        "Holly (s4)",
        ("variant", "GTC:quart", {"base_price": "31.50"}),
        ("option", "addons:shrimp", {"price": "3.75"}),
        ("option", "addons:sauce", {"names": {"en": "More sauce"}}),
    )
    rows = store.price_rows()

    def told(some):
        return sorted((r["actor"], r["kind"], r["owner"], r["code"], r["was"], r["now"]) for r in some)

    # newest save first, and the rows of one save were written at one moment
    assert told(rows[:2]) == [
        ("Holly (s4)", "option", "addons", "shrimp", D("3.00"), D("3.75")),
        ("Holly (s4)", "size", "GTC", "quart", D("30"), D("31.50")),
    ]
    assert told(rows[2:]) == [
        ("Mike (s3)", "size", "GTC", "pint", was["GTC:pint"], D("16.00")),
        ("Mike (s3)", "size", "GTC", "quart", was["GTC:quart"], D("30")),
    ]
    assert len({r["at"] for r in rows[:2]}) == 1 and len({r["at"] for r in rows[2:]}) == 1
    assert rows[0]["at"] > rows[2]["at"]
    assert [r["id"] for r in rows[:2]] == sorted(r["id"] for r in rows[:2])
    # the last save alone, however many rows it has
    assert [r["actor"] for r in store.price_rows(saves=1)] == ["Holly (s4)", "Holly (s4)"]
    # and what the hub makes of them
    listed = saves(rows, stored.defs)
    assert [(save["by"], len(save["sizes"]), len(save["options"]), save["up"]) for save in listed] == [
        ("Holly", 1, 1, 2),
        ("Mike", 2, 0, 2),
    ]
    assert listed[0]["save"] == max(r["id"] for r in rows)
    assert listed[0]["sizes"] == [
        {
            "category": "Chef's Specials",
            "dish": "General Tso's Chicken",
            "size": "Family",
            "was": "30.00",
            "now": "31.50",
        }
    ]
    assert listed[0]["options"] == [{"group": "Add-ons", "option": "Add shrimp", "was": "3.00", "now": "3.75"}]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_price_of_a_dish_deleted_since_is_in_the_rows_with_no_dish(stored):
    from pos.menu import admin

    reprice(stored, "Mike (s3)", ("variant", "PUPU:regular", {"base_price": "40"}))
    catalog = admin.catalog(stored.defs)
    gone = [
        {"kind": kind, "op": "delete", "key": row["key"]}
        for kind, of in (("recipe", "owner"), ("entry", "item"), ("variant", "item"), ("item", "code"))
        for row in catalog[kind]
        if row.get(of) == "PUPU"
    ]
    assert [change["kind"] for change in gone] == ["recipe", "entry", "variant", "item"]
    stored.save(admin.apply(stored.defs, gone), actor="Mike (s3)")
    (row,) = stored.store.price_rows()
    assert (row["owner"], row["code"], row["now"]) == (None, "regular", D("40"))
    (save,) = saves([row], stored.defs)
    assert [(line["category"], line["dish"], line["size"], line["now"]) for line in save["sizes"]] == [
        (None, None, "Regular", "40.00")
    ]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_number_the_menu_does_not_charge_is_no_price(stored):
    """An option that is free still keeps a number, and a save may move it: nobody paid it, so no price
    changed. Neither is a save that changed how an option is priced one: what it was free at, or added, and
    what it adds now are not one price before and after."""
    assert stored.defs.options["addons:shrimp"].price_mode == "delta"
    reprice(stored, "Mike (s3)", ("option", "addons:shrimp", {"price_mode": "free"}))
    reprice(stored, "Mike (s3)", ("option", "addons:shrimp", {"price": "3.75"}))  # free still
    assert stored.store.price_rows() == []
    reprice(stored, "Mike (s3)", ("option", "addons:shrimp", {"price_mode": "delta", "price": "4.00"}))
    assert stored.store.price_rows() == []  # it adds 4.00 from here on: it was free, not 3.75
    reprice(stored, "Mike (s3)", ("option", "addons:shrimp", {"price_mode": "absolute", "price": "12.00"}))
    assert stored.store.price_rows() == []  # and now it sets the price: 4.00 to 12.00 would say it tripled
    reprice(stored, "Mike (s3)", ("option", "addons:shrimp", {"price": "12.50"}))
    (row,) = stored.store.price_rows()
    assert (row["kind"], row["code"], row["was"], row["now"]) == ("option", "shrimp", D("12.00"), D("12.50"))


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_list_names_things_as_a_save_through_the_other_hub_left_them(stored):
    """A location's two hubs keep one menu. A save made through the other one is in this hub's list at
    once, under the names that save left, though this hub has not looked at the menu again by itself."""
    from pos.menu.service import MenuService
    from pos.menu.store import MenuStore

    elsewhere = MenuStore(DSN)
    try:
        other = MenuService(store=elsewhere)
        reprice(other, "Holly (s4)", ("variant", "GTC:quart", {"base_price": "31.50", "names": {"en": "Family"}}))
    finally:
        elsewhere.close()
    assert stored.defs.localizer.text(stored.defs.variants["GTC:quart"].names, "en") == "Quart"  # not read yet
    (save,) = stored.price_changes()
    assert [(line["dish"], line["size"], line["now"]) for line in save["sizes"]] == [
        ("General Tso's Chicken", "Family", "31.50")
    ]
    assert save["by"] == "Holly"
