"""Odd input at the menu editor's door (the audit of 2026-12-24, third batch: the calls that write, each
sent a body the hub takes whole and then every part of it odd in turn).

A change of the menu is read field by field (`pos.menu.admin.decode`), and four of its fields are free in
form: a menu's `schedule`, what an attachment `overrides`, a dish's `attrs`, how a section is shown. The
first two are read by the engine each time a screen asks for the menu, and were read there as if they were
well made. So a schedule that was no schedule was saved, and from then on no screen could read the menu:
every `GET /menu` was answered 500 until someone put the row back in the database by hand. The same for an
attachment whose `min` was a word, and for a measure so small that no cost could be worked out of it.
Nothing of the kind is kept now: each is refused in words that name the field, and the menu is as it was."""

from __future__ import annotations

import os
from datetime import datetime
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.staff import Directory, Staff
from pos.identity.tokens import Tokens
from pos.menu import admin
from pos.menu.defs import Menu, menu_open
from pos.menu.service import MenuService, load_definitions
from pos.sync.oplog import OpStore


@pytest.fixture
def client():
    staff = Directory([Staff.with_pin("s3", "Mike", "manager", "9999")])
    menu = MenuService(load_definitions("example"))
    return TestClient(create_app(OpStore(), staff=staff, menu=menu, tokens=Tokens("test")))


def signed(client) -> dict[str, str]:
    token = client.post("/admin/session", json={"device": "mac1", "pin": "9999"}).json()["token"]
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
def auth(client):
    return signed(client)


DSN = os.environ.get("POS_TEST_DATABASE_URL")
on_postgres = pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")


@pytest.fixture
def stored():
    """A hub whose menu is kept in PostgreSQL, as the restaurant's is."""
    import psycopg

    from pos.menu.store import MenuStore

    from .test_store import TABLES

    with psycopg.connect(DSN) as conn:
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")
    store = MenuStore(DSN)
    staff = Directory([Staff.with_pin("s3", "Mike", "manager", "9999")])
    menu = MenuService(load_definitions("example"), store=store)
    yield TestClient(create_app(OpStore(), staff=staff, menu=menu, tokens=Tokens("test")))
    store.close()


def row(client, auth, kind: str, key: str) -> dict[str, Any]:
    """A definition as the editor reads it, ready to be sent back."""
    rows = client.get("/admin/menu", headers=auth).json()["catalog"][kind]
    return {k: v for k, v in next(r for r in rows if r["key"] == key).items() if k != "key"}


def put(kind: str, data: Any) -> dict[str, Any]:
    return {"kind": kind, "op": "put", "data": data}


def every_screen_reads(client) -> None:
    for path in ("/menu", "/menu?channel=phone&locale=zh", "/menu/items", "/menu/search?q=chicken"):
        assert client.get(path).status_code == 200, path
    for size in ("GTC:quart", "C5:regular", "WINGS:6pc"):
        assert client.post("/menu/price", json={"variant_id": size}).status_code == 200, size
    with_shrimp = {"variant_id": "GTC:quart", "selections": [{"group_id": "addons", "option_id": "addons:shrimp"}]}
    assert client.post("/menu/price", json=with_shrimp).status_code == 200, "a dish with a choice that adds to it"


def answered(client, auth, error: str, *changes: dict[str, Any]) -> dict[str, Any]:
    """What the editor is told of changes that are not saved: the same on a dry run as on a save where the
    change itself cannot be read, and the menu is as it was for every screen."""
    rev = client.get("/admin/menu", headers=auth).json()["revision"]
    tried = client.post("/admin/menu/changes", json={"changes": list(changes), "dry_run": True}, headers=auth)
    r = client.post("/admin/menu/changes", json={"changes": list(changes), "revision": rev}, headers=auth)
    assert r.status_code == 422 and r.json()["detail"]["error"] == error, r.text
    if error == "bad_change":
        assert tried.status_code == 422 and tried.json() == r.json(), tried.text
    else:  # a dry run makes every check but the database's own, which only a save asks (`store`)
        checked = [p for p in r.json()["detail"]["errors"] if p["code"] != "store"]
        assert tried.status_code == 200 and tried.json()["errors"] == checked, tried.text
    assert client.get("/admin/menu", headers=auth).json()["revision"] == rev, "nothing of it was saved"
    every_screen_reads(client)
    return r.json()["detail"]


def not_read(client, auth, *changes: dict[str, Any]) -> str:
    """The words for a change that cannot be read at all (`bad_change`)."""
    return answered(client, auth, "bad_change", *changes)["message"]


def saved(client, auth, *changes: dict[str, Any]) -> None:
    rev = client.get("/admin/menu", headers=auth).json()["revision"]
    r = client.post("/admin/menu/changes", json={"changes": list(changes), "revision": rev}, headers=auth)
    assert r.status_code == 200 and r.json()["revision"] == rev + 1, r.text
    every_screen_reads(client)


# --- what a change says is an object ---------------------------------------------------------------------


@pytest.mark.parametrize("data", [True, 5, 1.5, "a dish", [1, 2], ["ab"], [["code", "X"], ["category", "sides"]]])
def test_a_change_whose_data_is_no_object_is_refused(client, auth, data):
    """It was answered 500: the data was made into an object whatever it was (`dict(data)`), and a list of
    pairs was read as one."""
    assert not_read(client, auth, put("item", data)) == "change 1: data: expected an object"
    with pytest.raises(admin.ChangeError, match="change 2: data: expected an object"):
        admin.apply(
            load_definitions("example"), [{"kind": "entry", "op": "delete", "key": "dinner:2"}, put("unit", data)]
        )


def test_a_change_with_no_data_still_says_what_is_missing(client, auth):
    assert "code" in not_read(client, auth, {"kind": "unit", "op": "put"})
    assert "code" in not_read(client, auth, put("unit", None))


# --- when a menu is open ---------------------------------------------------------------------------------

LUNCH = {"days": [1, 2, 3, 4, 5], "from": "11:00", "to": "15:00"}

NO_SCHEDULE = [
    ({"from": "yesterday"}, "Menu.schedule.from: expected a day like 2026-11-21"),
    ({"from": 5}, "Menu.schedule.from: expected a day like 2026-11-21"),
    ({"from": True}, "Menu.schedule.from: expected a day like 2026-11-21"),
    ({"to": "2026-13-45"}, "Menu.schedule.to: expected a day like 2026-11-21"),
    ({"to": ["2026-11-21"]}, "Menu.schedule.to: expected a day like 2026-11-21"),
    # a day is read where every call's day is (`localtime.a_day`): from 1900 to 2999
    ({"from": "9999-12-31"}, "Menu.schedule.from: expected a day like 2026-11-21"),
    ({"to": "0001-01-01"}, "Menu.schedule.to: expected a day like 2026-11-21"),
    ({"weekly": 5}, "Menu.schedule.weekly: expected a list of opening times"),
    ({"weekly": "always"}, "Menu.schedule.weekly: expected a list of opening times"),
    ({"weekly": LUNCH}, "Menu.schedule.weekly: expected a list of opening times"),
    ({"weekly": [5]}, "Menu.schedule.weekly: an opening time is an object with from and to"),
    ({"weekly": [LUNCH, ["11:00", "15:00"]]}, "Menu.schedule.weekly: an opening time is an object with from and to"),
    ({"weekly": [{"days": [1, 2]}]}, "Menu.schedule.weekly.from: expected a time of day like 11:00"),
    ({"weekly": [LUNCH | {"to": None}]}, "Menu.schedule.weekly.to: expected a time of day like 11:00"),
    ({"weekly": [{"from": "11:00"}]}, "Menu.schedule.weekly.to: expected a time of day like 11:00"),
    ({"weekly": [LUNCH | {"from": "25:00"}]}, "Menu.schedule.weekly.from: expected a time of day like 11:00"),
    ({"weekly": [LUNCH | {"to": "noon"}]}, "Menu.schedule.weekly.to: expected a time of day like 11:00"),
    ({"weekly": [LUNCH | {"from": 11}]}, "Menu.schedule.weekly.from: expected a time of day like 11:00"),
    # a time that names a zone cannot be held against the restaurant's own clock, which names none
    ({"weekly": [LUNCH | {"from": "11:00+02:00"}]}, "Menu.schedule.weekly.from: expected a time of day like 11:00"),
    ({"weekly": [LUNCH | {"days": 5}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7 (Sunday)"),
    ({"weekly": [LUNCH | {"days": "weekdays"}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7"),
    ({"weekly": [LUNCH | {"days": None}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7"),
    ({"weekly": [LUNCH | {"days": [0, 1]}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7"),
    ({"weekly": [LUNCH | {"days": [8]}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7"),
    ({"weekly": [LUNCH | {"days": ["1"]}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7"),
    ({"weekly": [LUNCH | {"days": [True]}]}, "Menu.schedule.weekly.days: expected a list of days, 1 (Monday) to 7"),
]


@pytest.mark.parametrize(("schedule", "said"), NO_SCHEDULE, ids=[str(s) for s, _ in NO_SCHEDULE])
def test_a_schedule_that_is_no_schedule_is_not_saved(client, auth, schedule, said):
    """Each of these was saved, and most stopped every screen's menu from then on (`menu_open`): a day that
    is none at once, an opening time that is none on the days it names."""
    dinner = row(client, auth, "menu", "dinner") | {"schedule": schedule}
    assert not_read(client, auth, put("menu", dinner)).startswith(f"change 1: {said}")


def test_a_schedule_as_it_is_meant_is_saved_and_read(client, auth):
    late = {"from": "2026-11-21", "to": "2026-12-31", "weekly": [LUNCH, {"from": "22:00", "to": "02:00"}], "note": "x"}
    saved(client, auth, put("menu", row(client, auth, "menu", "dinner") | {"schedule": late}))
    kept = row(client, auth, "menu", "dinner")["schedule"]
    assert kept == late, "what the hub does not read of a schedule is kept as it came"
    menu = Menu("dinner", {}, ("pos",), kept)
    assert menu_open(menu, datetime(2026, 12, 4, 23, 30)) and menu_open(menu, datetime(2026, 12, 5, 1, 59))
    assert menu_open(menu, datetime(2026, 12, 4, 12, 0)) and not menu_open(menu, datetime(2026, 12, 5, 12, 0))
    assert not menu_open(menu, datetime(2026, 11, 20, 23, 30)) and not menu_open(menu, datetime(2027, 1, 1, 23, 30))
    # no day, no times: always open, as a schedule left empty is
    for open_always in ({}, {"from": None, "to": "", "weekly": None}, {"weekly": []}):
        saved(client, auth, put("menu", row(client, auth, "menu", "dinner") | {"schedule": open_always}))


# --- what a dish changes of a question it asks -----------------------------------------------------------

NO_OVERRIDES = [
    ({"hidden": None}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"hidden": 5}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"hidden": True}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"hidden": "mild"}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"hidden": {"mild": True}}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"hidden": [["mild"]]}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"hidden": ["mild", 5]}, "Attachment.overrides.hidden: expected a list of choices"),
    ({"min": "1"}, "Attachment.overrides.min: expected a whole number, 0 or more"),
    ({"min": None}, "Attachment.overrides.min: expected a whole number, 0 or more"),
    ({"min": [1]}, "Attachment.overrides.min: expected a whole number, 0 or more"),
    ({"min": 1.5}, "Attachment.overrides.min: expected a whole number, 0 or more"),
    ({"min": True}, "Attachment.overrides.min: expected a whole number, 0 or more"),
    ({"min": -1}, "Attachment.overrides.min: expected a whole number, 0 or more"),
    ({"max": "1"}, "Attachment.overrides.max: expected a whole number, 0 or more, or none"),
    ({"max": [1]}, "Attachment.overrides.max: expected a whole number, 0 or more, or none"),
    ({"max": {"most": 1}}, "Attachment.overrides.max: expected a whole number, 0 or more, or none"),
    ({"max": False}, "Attachment.overrides.max: expected a whole number, 0 or more, or none"),
    ({"max": -1}, "Attachment.overrides.max: expected a whole number, 0 or more, or none"),
    ({"default": ["medium"]}, "Attachment.overrides.default: expected a choice"),
    ({"default": {"code": "medium"}}, "Attachment.overrides.default: expected a choice"),
    ({"default": 5}, "Attachment.overrides.default: expected a choice"),
    ({"expose_linked_groups": 5}, "Attachment.overrides.expose_linked_groups: expected all, none or a list of groups"),
    ({"expose_linked_groups": None}, "Attachment.overrides.expose_linked_groups: expected all, none or a list of"),
    ({"expose_linked_groups": "some"}, "Attachment.overrides.expose_linked_groups: expected all, none or a list of"),
    ({"expose_linked_groups": [["spice"]]}, "Attachment.overrides.expose_linked_groups: expected all, none or a"),
    ({"child_defaults": 5}, "Attachment.overrides.child_defaults: expected an object of group and choice"),
    ({"child_defaults": ["spice"]}, "Attachment.overrides.child_defaults: expected an object of group and choice"),
    ({"child_defaults": {"spice": ["medium"]}}, "Attachment.overrides.child_defaults: expected an object of group"),
    ({"child_defaults": {"spice": 5}}, "Attachment.overrides.child_defaults: expected an object of group and choice"),
    ({"prices": None}, "Attachment.overrides.prices: expected an object"),
]


@pytest.mark.parametrize(("overrides", "said"), NO_OVERRIDES, ids=[str(o) for o, _ in NO_OVERRIDES])
def test_what_an_attachment_overrides_is_read_before_it_is_kept(client, auth, overrides, said):
    """`hidden` that was no list was answered 500 as it was saved. A `min`, `max` or `default` of another
    kind was saved, and no screen could read the menu after; what a combo shows of the dish in its slot
    (`expose_linked_groups`, `child_defaults`) stopped the menu the same way."""
    slot = row(client, auth, "attachment", "item:C5/entree_slot")
    assert not_read(client, auth, put("attachment", slot | {"overrides": overrides})).startswith(f"change 1: {said}")


def test_overrides_as_they_are_meant_are_saved_and_read(client, auth):
    wings = row(client, auth, "attachment", "item:WINGS/spice")
    mine = {"default": "medium", "hidden": ["mild"], "min": 0, "max": 1, "prices": {"extra": "0.50"}, "note": "x"}
    slot = row(client, auth, "attachment", "item:C5/entree_slot")
    shown = {"expose_linked_groups": ["spice"], "child_defaults": {"spice": "medium"}, "max": None, "default": None}
    saved(client, auth, put("attachment", wings | {"overrides": mine}), put("attachment", slot | {"overrides": shown}))
    assert row(client, auth, "attachment", "item:WINGS/spice")["overrides"] == mine | {"prices": {"extra": "0.50"}}
    assert row(client, auth, "attachment", "item:C5/entree_slot")["overrides"] == shown
    for words in ("all", "none"):
        saved(client, auth, put("attachment", slot | {"overrides": {"expose_linked_groups": words}}))


# --- numbers that count or measure -----------------------------------------------------------------------

BELOW_ZERO = [
    ("group", "spice", {"min_select": -1}, "Group.min_select: expected 0 or more"),
    ("group", "spice", {"max_select": -1}, "Group.max_select: expected 0 or more"),
    ("group", "spice", {"free_count": -2}, "Group.free_count: expected 0 or more"),
    ("option", "spice:mild", {"max_qty": -3}, "Option.max_qty: expected 0 or more"),
    ("category", "entrees", {"prep_minutes": -12}, "Category.prep_minutes: expected 0 or more"),
    ("item", "GTC", {"prep_minutes": -1}, "Item.prep_minutes: expected 0 or more"),
    ("variant", "GTC:quart", {"recipe_scale": "-2"}, "Variant.recipe_scale: '-2' is below zero"),
    ("ingredient", "chicken_thigh", {"yield_pct": -85}, "Ingredient.yield_pct: -85 is below zero"),
    ("ingredient", "chicken_thigh", {"cost_per_base_unit": "-0.0066"}, "Ingredient.cost_per_base_unit: '-0.0066' is"),
    ("ingredient", "chicken_thigh", {"each_grams": -1}, "Ingredient.each_grams: -1 is below zero"),
    ("ingredient", "chicken_thigh", {"grams_per_ml": "-0.5"}, "Ingredient.grams_per_ml: '-0.5' is below zero"),
    ("recipe", "gt_sauce@1", {"yield_qty": -1}, "Recipe.yield_qty: -1 is below zero"),
    ("unit", "oz", {"to_base": "-28.35"}, "Unit.to_base: '-28.35' is below zero"),
    ("unit", "oz", {"to_base": 0}, "Unit.to_base: expected 0.000001 or more"),
    ("unit", "g", {"to_base": "0.0"}, "Unit.to_base: expected 0.000001 or more"),
]


@pytest.mark.parametrize(("kind", "key", "patch", "said"), BELOW_ZERO, ids=[str(p) for _, _, p, _ in BELOW_ZERO])
def test_a_count_or_a_measure_below_zero_is_not_saved(client, auth, kind, key, patch, said):
    """Each was saved. A unit that is 0 of its base stopped the save itself with a 500 (a recipe measured in
    it is divided by it), or, on a menu with no recipe in that unit yet, was kept until one was."""
    assert not_read(client, auth, put(kind, row(client, auth, kind, key) | patch)).startswith(f"change 1: {said}")


def test_an_amount_in_a_recipe_below_zero_is_not_saved(client, auth):
    recipe = row(client, auth, "recipe", "GTC@1")
    less = [recipe["components"][0] | {"qty": "-6"}, *recipe["components"][1:]]
    assert not_read(client, auth, put("recipe", recipe | {"components": less})).startswith(
        "change 1: Component.qty: '-6' is below zero"
    )


def test_a_choice_may_still_take_money_off_and_an_order_of_things_go_below_zero(client, auth):
    """What is below zero on purpose stays: a choice's price (no rice, a dollar off), and the numbers that
    only put things in order."""
    saved(
        client,
        auth,
        put("option", row(client, auth, "option", "rice:none") | {"price": "-1.00", "sort": -5}),
        put("menu", row(client, auth, "menu", "lunch") | {"priority": -10}),
        put(
            "attachment",
            row(client, auth, "attachment", "item:GTC/addons") | {"overrides": {"prices": {"sauce": "-0.50"}}},
        ),
    )


# --- numbers no cost can be worked out of ----------------------------------------------------------------


def unworkable(client, auth, *changes) -> list[dict[str, str]]:
    errors = answered(client, auth, "menu_problems", *changes)["errors"]
    assert {p["code"] for p in errors} == {"bad_measure"}, errors
    return errors


TOO_SMALL = [
    ("ingredient", "chicken_thigh", {"yield_pct": 5e-324}, "Ingredient.yield_pct: 5e-324 is"),
    ("ingredient", "chicken_thigh", {"yield_pct": "0.0000000000000000000000001"}, "Ingredient.yield_pct: '0.000"),
    # only a choice adds shrimp to a dish: every screen's menu read, and pricing a dish with the shrimp was a 500
    ("ingredient", "shrimp_3140", {"yield_pct": 5e-324}, "Ingredient.yield_pct: 5e-324 is"),
    ("ingredient", "chicken_thigh", {"each_grams": "0.0000001"}, "Ingredient.each_grams: '0.0000001' is"),
    ("ingredient", "soy_sauce", {"grams_per_ml": "1e-9"}, "Ingredient.grams_per_ml: '1e-9' is"),
    ("recipe", "gt_sauce@1", {"yield_qty": "1e-30"}, "Recipe.yield_qty: '1e-30' is"),
    ("variant", "GTC:quart", {"recipe_scale": "-0.0000001"}, "Variant.recipe_scale: '-0.0000001' is below zero"),
    ("unit", "g", {"to_base": "0.000000000000000000000000000000001"}, "Unit.to_base: expected 0.000001 or more"),
]


@pytest.mark.parametrize(("kind", "key", "patch", "said"), TOO_SMALL, ids=[str(p) for _, _, p, _ in TOO_SMALL])
def test_a_measure_too_small_to_count_with_is_not_saved(client, auth, kind, key, patch, said):
    """A yield of nearly nothing was saved (5e-324 percent; the sweep's smallest number). A dish's cost is
    what was bought for it, the amount divided by the yield, and that was more than the hub can write as
    money: every `GET /menu` was answered 500 from then on. A measure is nothing, or a millionth or more."""
    words = not_read(client, auth, put(kind, row(client, auth, kind, key) | patch))
    assert words.startswith(f"change 1: {said}"), words
    if "below zero" not in said and "Unit.to_base" not in said:
        assert words.endswith("is too small to count with: 0.000001 or more, or 0")


def test_a_measure_of_nothing_or_of_a_millionth_is_saved(client, auth):
    saved(
        client,
        auth,
        put(
            "ingredient", row(client, auth, "ingredient", "chicken_thigh") | {"yield_pct": 0, "each_grams": "0.000001"}
        ),
        put("ingredient", row(client, auth, "ingredient", "shrimp_3140") | {"yield_pct": "0.000001"}),
    )


def beef_no_cost_comes_of(client, auth) -> list[dict[str, Any]]:
    """Two changes, each a number the menu takes by itself (twelve digits): a great deal of beef, and dear."""
    recipe = row(client, auth, "recipe", "BB@1")
    much = [recipe["components"][0] | {"qty": "999999999999", "unit": "lb"}, *recipe["components"][1:]]
    assert much[0]["ref"] == "beef_flank"
    dear = row(client, auth, "ingredient", "beef_flank") | {"cost_per_base_unit": "999999999999"}
    return [put("ingredient", dear), put("recipe", recipe | {"components": much})]


def test_a_menu_with_a_free_from_claim_says_the_same(client, auth):
    """The check of a save costs the dishes a free-from claim is on (it looks for an ingredient nobody has
    reviewed), so with such a claim on the menu a cost that cannot be written stopped the save itself with a
    500."""
    claim = {"owner_kind": "item", "owner": "BB", "allergen": "crustacean", "level": "free", "reason": "its own pan"}
    saved(client, auth, put("override", claim))
    errors = unworkable(client, auth, *beef_no_cost_comes_of(client, auth))
    assert errors == [
        {"code": "bad_measure", "message": "a measure in a recipe is too large or too small to work a cost out of"}
    ]


def test_two_measures_at_their_largest_are_not_saved_together(client, auth):
    """Each is a number the menu takes by itself. Together they are a cost of more digits than the hub
    counts with, which the sweep, changing one thing at a time, could not send: it was saved, and no screen
    got its menu after."""
    dear, much = beef_no_cost_comes_of(client, auth)
    saved(client, auth, dear)  # dear by itself is only dear
    errors = unworkable(client, auth, much)
    said = "its cost cannot be worked out: a measure in its recipe is too large or too small"
    assert [p["message"] for p in errors] == [f"size BB:regular: {said}", f"size BB:lunch: {said}"]


# --- a time at the calendar's end --------------------------------------------------------------------------

NO_TIME = ["0001-01-01T00:00:00+14:00", "9999-12-31T23:59:59-14:00", "0001-01-01T00:00:00", "3000-01-01T00:00:00+00:00"]


@pytest.mark.parametrize("when", NO_TIME)
def test_a_time_at_the_calendars_end_is_not_saved(client, auth, when):
    """The one time a definition holds is when an ingredient's allergens were reviewed. In memory any time
    was kept. PostgreSQL's store writes a time as the hour it is in London, and the calendar's first day in
    a zone ahead of London has no such hour, nor its last day in a zone behind: a 500. A time is from 1900
    to 2999, as a day in any call is (`localtime.a_day`)."""
    chicken = row(client, auth, "ingredient", "chicken_thigh") | {"allergens_reviewed_at": when}
    said = f"change 1: Ingredient.allergens_reviewed_at: {when!r} is not a time"
    assert not_read(client, auth, put("ingredient", chicken)) == said


@on_postgres
def test_a_time_at_the_calendars_end_is_not_saved_in_postgresql_either(stored):
    auth = signed(stored)
    for when in NO_TIME[:2]:
        chicken = row(stored, auth, "ingredient", "chicken_thigh") | {"allergens_reviewed_at": when}
        assert "is not a time" in not_read(stored, auth, put("ingredient", chicken))
    reviewed = row(stored, auth, "ingredient", "chicken_thigh") | {"allergens_reviewed_at": "2026-12-25T09:30:00-05:00"}
    saved(stored, auth, put("ingredient", reviewed))


# --- what the menu's database keeps ----------------------------------------------------------------------


def test_a_unit_too_small_for_the_database_to_keep_is_not_saved(client, auth):
    """The menu's database keeps a unit to six places. A unit smaller than that was saved there as nothing,
    and what is measured in it is divided by it: no screen got its menu after, and the editor could not be
    opened to put the unit back (`GET /admin/menu` was answered 500 with the rest)."""
    gram = row(client, auth, "unit", "g") | {"to_base": "0.0000001"}
    assert not_read(client, auth, put("unit", gram)) == "change 1: Unit.to_base: expected 0.000001 or more"
    saved(client, auth, put("unit", row(client, auth, "unit", "g") | {"to_base": "0.000001"}))


@on_postgres
def test_a_unit_too_small_is_not_saved_in_postgresql_either(stored):
    auth = signed(stored)
    gram = row(stored, auth, "unit", "g") | {"to_base": "0.0000001"}
    assert not_read(stored, auth, put("unit", gram)) == "change 1: Unit.to_base: expected 0.000001 or more"
    saved(stored, auth, put("unit", row(stored, auth, "unit", "g") | {"to_base": "0.000001"}))
    assert stored.get("/admin/menu", headers=auth).status_code == 200


def test_a_recipe_of_no_kind_of_owner_is_not_saved(client, auth):
    """In memory it was saved. PostgreSQL's store looked the kind up in its three and fell over: a 500."""
    recipe = row(client, auth, "recipe", "GTC@1") | {"owner_kind": "dish"}
    said = "recipe GTC@1: a recipe is an item's, a variant's or an ingredient's, not a 'dish''s"
    assert answered(client, auth, "menu_problems", put("recipe", recipe))["errors"] == [
        {"code": "bad_owner", "message": said}
    ]


MOONROCK = {"allergen": "moonrock", "level": "contains"}  # an allergen the menu does not list

NOT_KEPT = [
    ("category", "entrees", {"sort": 2**31}, "integer out of range"),
    ("category", "entrees", {"prep_minutes": 2**40}, "integer out of range"),
    ("variant", "GTC:quart", {"recipe_scale": "10000"}, "numeric field overflow"),
    ("ingredient", "chicken_thigh", {"yield_pct": "1000"}, "numeric field overflow"),
    ("item", "GTC", {"kind": "special"}, 'new row for relation "item" violates check constraint "item_kind_check"'),
    ("option", "spice:mild", {"price_mode": "odd"}, 'new row for relation "modifier_option" violates check'),
    ("ingredient", "chicken_thigh", {"kind": "bought"}, 'invalid input value for enum ingredient_kind: "bought"'),
    (
        "ingredient",
        "chicken_thigh",
        {"allergens": [MOONROCK]},
        'insert or update on table "ingredient_allergen" violates foreign key',
    ),
]


@on_postgres
@pytest.mark.parametrize(("kind", "key", "patch", "said"), NOT_KEPT, ids=[str(p) for _, _, p, _ in NOT_KEPT])
def test_what_the_menus_tables_refuse_is_said_and_is_no_500(stored, kind, key, patch, said):
    """A whole number wider than its column, a measure of more digits than its column keeps, a word its
    column does not list: PostgreSQL refused each, and the editor was answered 500 with no words. The save
    is undone as before, and the editor is told what the database said."""
    auth = signed(stored)
    errors = answered(stored, auth, "menu_problems", put(kind, row(stored, auth, kind, key) | patch))["errors"]
    assert [p["code"] for p in errors] == ["store"]
    assert errors[0]["message"].startswith(f"the menu's database would not keep it: {said}"), errors
    assert stored.get("/admin/menu", headers=auth).json()["errors"] == []


@on_postgres
def test_a_recipe_of_no_kind_of_owner_is_not_saved_in_postgresql_either(stored):
    auth = signed(stored)
    recipe = row(stored, auth, "recipe", "GTC@1") | {"owner_kind": "dish"}
    assert [p["code"] for p in answered(stored, auth, "menu_problems", put("recipe", recipe))["errors"]] == [
        "bad_owner"
    ]


@on_postgres
def test_a_schedule_and_an_override_are_read_the_same_in_postgresql(stored):
    auth = signed(stored)
    dinner = row(stored, auth, "menu", "dinner") | {"schedule": {"weekly": [LUNCH | {"from": "25:00"}]}}
    assert "Menu.schedule.weekly.from" in not_read(stored, auth, put("menu", dinner))
    slot = row(stored, auth, "attachment", "item:C5/entree_slot") | {"overrides": {"min": "1"}}
    assert "Attachment.overrides.min" in not_read(stored, auth, put("attachment", slot))
    beef = row(stored, auth, "ingredient", "beef_flank") | {"yield_pct": "-85"}
    assert "Ingredient.yield_pct: '-85' is below zero" in not_read(stored, auth, put("ingredient", beef))
