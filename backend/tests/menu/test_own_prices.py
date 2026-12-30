"""The prices menus have of their own (docs/menus.md, "A price of its own on a menu") where prices are kept for
a day (docs/prices-ahead.md), listed as the saves changed them and put back (docs/price-changes.md): Lunch's
price for a dish waits, starts, comes back, is listed and is put back beside the usual one, and neither
moves the other.

First the rules with no hub in them (`pos.menu.priced`, `pos.menu.ahead`, `pos.menu.price_changes`,
`pos.menu.put_back`), then a hub with its menu in memory, and at the foot of the file a hub on PostgreSQL,
where the list is read from the log of its saves.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal as D
from typing import Any
from zoneinfo import ZoneInfo

import pytest

from pos.menu import admin, ahead, put_back
from pos.menu.ahead import Kept, Refused
from pos.menu.defs import Definitions, Entry, Menu, Section, Variant
from pos.menu.price_changes import NO_MENU, saves
from pos.menu.priced import KINDS, Priced, own_key
from pos.printing.prices import ahead_paper, price_paper

from .test_price_changes import EVENING, MORNING, menu, size
from .test_prices_ahead import NEW_YEAR, SAVED, TODAY, option, refused
from .test_prices_ahead import size as usual
from .test_prices_ahead_api import (  # noqa: F401 - `stored` is a fixture
    DAWN,
    GTC_QUART,
    QUART,
    Hub,
    needs_database,
    refusal,
    rows,
    stored,
)

EASTERN = ZoneInfo("America/New_York")
GTC = "General Tso's Chicken"

LUNCH_PINT = "lunch:GTC@GTC:pint"
LUNCH_QUART = "lunch:GTC@GTC:quart"
LUNCH_WINGS = "lunch:WINGS@WINGS:6pc"
LATE_PINT = "late:GTC@GTC:pint"
LUNCH_ROLL = "lunch:EGGROLL@EGGROLL:regular"


def own(key: str, price: object) -> dict[str, object]:
    """A menu's own price as a screen asks for it."""
    return {"kind": "menu", "id": key, "price": price}


def tabs() -> Definitions:
    """The small menu of these tests with three tabs. Lunch, the first of them, rings four sizes at prices
    of its own, one of them as a workbook writes it ("9.5"); Late night rings one, and Food none."""
    defs = menu()
    for code, name, priority in (("food", "Food", 0), ("late", "Late night", 5), ("lunch", "Lunch", 10)):
        defs.add(Menu(code, {"en": name}, ("pos",), priority=priority), Section(f"{code}/all", code, {"en": "All"}))
    return defs.add(
        Entry("food:GTC", "food", "food/all", "GTC", None),
        Entry("late:GTC", "late", "late/all", "GTC", None, price_overrides={"GTC:pint": D("11.95")}),
        Entry(
            "lunch:GTC", "lunch", "lunch/all", "GTC", None, price_overrides={"GTC:pint": D("9.95"), "GTC:quart": D(19)}
        ),
        Entry("lunch:WINGS", "lunch", "lunch/all", "WINGS", None, price_overrides={"WINGS:6pc": D("9.5")}),
        Entry("lunch:EGGROLL", "lunch", "lunch/all", "EGGROLL", None, price_overrides={"EGGROLL:regular": D("4.50")}),
    )


def without(defs: Definitions, entry: str, key: str) -> Definitions:
    """`defs` once that menu rings the size at its usual price again."""
    for n, one in enumerate(defs.entries):
        if one.id == entry:
            defs.entries[n] = replace(one, price_overrides={k: v for k, v in one.price_overrides.items() if k != key})
    return defs


def kept(number: int, day: date, *prices: dict[str, object], defs: Definitions | None = None, **more: Any) -> Kept:
    return Kept(number, day, SAVED, "Mike (s3)", tuple(ahead.asked(defs or tabs(), list(prices))), **more)


def prices_of(defs: Definitions) -> dict[str, D]:
    """Every price a menu has of its own, by what it is called."""
    return {key: one.price for key, one in Priced(defs).own.items()}


# --- what it is called ----------------------------------------------------------------------------------------


def test_a_menus_own_price_is_called_by_the_dishs_place_on_the_menu_and_the_size():
    assert own_key("lunch:GTC", "GTC:quart") == "lunch:GTC@GTC:quart"
    assert KINDS == ("size", "option", "menu")
    assert prices_of(tabs()) == {
        LATE_PINT: D("11.95"),
        LUNCH_PINT: D("9.95"),
        LUNCH_QUART: D(19),
        LUNCH_WINGS: D("9.5"),
        LUNCH_ROLL: D("4.50"),
    }


def test_a_sentence_says_the_dish_the_size_and_the_menu():
    menus = Priced(tabs())
    assert menus.what("menu", LUNCH_QUART) == "General Tso's Chicken, Quart, on Lunch"
    assert menus.what("menu", LATE_PINT) == "General Tso's Chicken, Pint, on Late night"
    assert menus.what("menu", LUNCH_ROLL) == "Egg Roll (2), on Lunch"  # a dish with one size has none to say
    assert menus.what("size", "GTC:quart") == "General Tso's Chicken, Quart"
    # a menu with no name is called by its code
    nameless = tabs()
    nameless.menus["lunch"] = replace(nameless.menus["lunch"], names={})
    assert Priced(nameless).what("menu", LUNCH_ROLL) == "Egg Roll (2), on lunch"


def test_a_price_for_a_size_of_another_dish_is_no_price_of_the_menus():
    """A workbook can hold one: the dish is never rung at that size, so it rings nowhere."""
    odd = tabs().add(
        Entry("lunch:CRAB", "lunch", "lunch/all", "CRAB", None, price_overrides={"GTC:pint": D("1.00")}),
        Entry("lunch:TSINGTAO", "lunch", "lunch/all", "TSINGTAO", None, price_overrides={"TSINGTAO:can": D("2.00")}),
    )
    assert prices_of(odd) == prices_of(tabs())


# --- what is asked to be kept -----------------------------------------------------------------------------------


def test_what_is_asked_of_a_menus_own_price_is_kept_beside_the_usual_one():
    got = ahead.asked(tabs(), [usual("GTC:quart", "30"), own(LUNCH_QUART, "20.9"), option("rice:fried", "3.00")])
    assert got == [
        {"kind": "size", "id": "GTC:quart", "price": "30.00", "names": {"en": "Quart"}},
        {"kind": "menu", "id": LUNCH_QUART, "price": "20.90", "names": {"en": f"{GTC}, Quart, on Lunch"}},
        {"kind": "option", "id": "rice:fried", "price": "3.00", "names": {"en": "Fried rice"}},
    ]


def test_the_price_that_menu_has_already_is_no_new_one_however_it_is_written():
    got = ahead.asked(tabs(), [own(LUNCH_WINGS, "9.50"), own(LUNCH_QUART, "19.00"), own(LUNCH_PINT, "10.45")])
    assert [row["id"] for row in got] == [LUNCH_PINT]
    with refused("nothing_new"):
        ahead.asked(tabs(), [own(LUNCH_WINGS, "9.50")])
    # the usual price is no price of Lunch's: that one is new there
    (row,) = ahead.asked(tabs(), [own(LUNCH_QUART, "27.45")])
    assert row["price"] == "27.45"


@pytest.mark.parametrize("key", ["food:GTC@GTC:pint", "lunch:GTC@GTC:tray", "lunch:CRAB@CRAB:regular", "GTC:pint", "@"])
def test_a_price_a_menu_has_not_of_its_own_is_refused(key: str):
    """The first price a menu is given for a size is a save's to make: until then that menu rings the usual
    one, and there is no price of its own to take the place of."""
    with refused("bad_price") as err:
        ahead.asked(tabs(), [own(key, "9.00")])
    assert err.value.message == f"The menu has no price {key!r} of a menu's own any more. Reload the menu."


def test_one_that_is_no_price_or_there_twice_is_refused_by_its_name():
    with refused("bad_price") as err:
        ahead.asked(tabs(), [own(LUNCH_QUART, "20.999")])
    assert err.value.message == "General Tso's Chicken, Quart, on Lunch: '20.999' is not a price."
    with refused("bad_price") as err:
        ahead.asked(tabs(), [own(LUNCH_QUART, "20"), own(LUNCH_QUART, "21")])
    assert err.value.message == "General Tso's Chicken, Quart, on Lunch was sent twice."


def test_a_size_and_its_price_on_lunch_wait_for_a_new_price_each():
    defs, waiting = tabs(), [kept(1, NEW_YEAR, own(LUNCH_QUART, "20.95"))]
    ahead.free_of(ahead.asked(defs, [usual("GTC:quart", "29")]), waiting, defs, TODAY)  # the usual one is free
    ahead.free_of(ahead.asked(defs, [own(LUNCH_PINT, "10.95"), own(LATE_PINT, "12")]), waiting, defs, TODAY)
    with refused("already_waits") as err:
        ahead.free_of(ahead.asked(defs, [own(LUNCH_QUART, "21")]), waiting, defs, TODAY)
    assert err.value.message == (
        "General Tso's Chicken, Quart, on Lunch already has a new price that waits for January 1, 2027. "
        "Take those prices back first, then keep these."
    )


# --- the day ----------------------------------------------------------------------------------------------------


def test_on_the_day_lunch_has_its_new_prices_and_nothing_else_is_another():
    before = tabs()
    new = ahead.applied(before, [own(LUNCH_PINT, "10.95"), own(LUNCH_QUART, "20.95"), own(LATE_PINT, "12.45")])
    assert prices_of(new) == {
        LATE_PINT: D("12.45"),
        LUNCH_PINT: D("10.95"),
        LUNCH_QUART: D("20.95"),  # (two prices of one dish on one menu)
        LUNCH_WINGS: D("9.5"),
        LUNCH_ROLL: D("4.50"),
    }
    assert {key: one.base_price for key, one in new.variants.items()} == {
        key: one.base_price for key, one in before.variants.items()
    }
    assert [(one.id, one.menu, one.section, one.item) for one in new.entries] == [
        (one.id, one.menu, one.section, one.item) for one in before.entries
    ]
    assert prices_of(before) == prices_of(tabs())  # the menu it was made of stands as it stood
    # and a new usual price moves none of the menus' own
    usual_only = ahead.applied(before, [usual("GTC:quart", "30.00")])
    assert (usual_only.variants["GTC:quart"].base_price, prices_of(usual_only)) == (D("30.00"), prices_of(tabs()))


def test_a_price_lunch_has_at_that_amount_already_is_the_same_price_still():
    """As the workbook wrote it, too ("19" and "9.5"): there is nothing to change, and nothing is written."""
    before = tabs()
    same = ahead.applied(before, [own(LUNCH_QUART, "19.00"), own(LUNCH_WINGS, "9.50")])
    assert all(new is old for new, old in zip(same.entries, before.entries, strict=True))
    # beside one that is another, only that one's place on the menu is
    one = ahead.applied(before, [own(LUNCH_QUART, "19.00"), own(LATE_PINT, "12.45")])
    assert [new.id for new, old in zip(one.entries, before.entries, strict=True) if new is not old] == ["late:GTC"]


def test_a_size_lunch_rings_at_its_usual_price_again_by_that_day_stays_so():
    """Whoever emptied the box on the dish's page meant the usual price: a set kept before does not bring the
    price of Lunch's own back."""
    changed = without(tabs(), "lunch:GTC", "GTC:quart")
    after = ahead.applied(changed, [own(LUNCH_QUART, "20.95"), own(LUNCH_PINT, "10.95")])
    assert LUNCH_QUART not in prices_of(after) and prices_of(after)[LUNCH_PINT] == D("10.95")
    assert ahead.moves(changed, [own(LUNCH_QUART, "20.95"), own(LUNCH_PINT, "10.95")]) == {
        ("menu", LUNCH_PINT): D("10.95")
    }
    (listed,) = ahead.listed([kept(1, NEW_YEAR, own(LUNCH_QUART, "20.95"), own(LUNCH_PINT, "10.95"))], changed)
    assert [line["id"] for line in listed["sizes"]] == [LUNCH_PINT]


def test_what_lunch_had_before_a_stretch_of_days_comes_back_after_it():
    prices = [usual("GTC:pint", "16.00"), own(LUNCH_PINT, "10.95"), own(LUNCH_WINGS, "10"), own(LUNCH_ROLL, "4.50")]
    back = ahead.before(tabs(), prices)
    assert [(row["kind"], row["id"], row["price"]) for row in back] == [
        ("size", "GTC:pint", "15.35"),
        ("menu", LUNCH_PINT, "9.95"),
        ("menu", LUNCH_WINGS, "9.50"),
        # (the egg roll sells at that price there already: the start changes nothing of it)
    ]
    assert back[1]["names"] == {"en": "General Tso's Chicken, Pint, on Lunch"}
    during = ahead.applied(tabs(), prices)
    assert prices_of(ahead.applied(during, back)) == prices_of(tabs())


# --- how a set is listed ------------------------------------------------------------------------------------------


def test_the_menus_own_prices_are_listed_after_the_sizes_under_the_name_of_their_menu():
    """The order of the tabs (Lunch is the first), then of the menu; what is kept is in neither."""
    (listed,) = ahead.listed(
        [
            kept(
                1,
                NEW_YEAR,
                own(LATE_PINT, "12.45"),
                own(LUNCH_QUART, "18.00"),
                option("rice:fried", "3.00"),
                own(LUNCH_PINT, "10.95"),
                own(LUNCH_ROLL, "4.75"),
                usual("GTC:quart", "30.00"),
                usual("EGGROLL:regular", "5.95"),
            )
        ],
        tabs(),
    )
    assert (listed["up"], listed["down"]) == (6, 1)
    assert [(line["category"], line["dish"], line["size"], line["was"], line["now"]) for line in listed["sizes"]] == [
        ("Appetizers", "Egg Roll (2)", None, "5.45", "5.95"),
        ("Chef's Specials", GTC, "Quart", "27.45", "30.00"),
        ("On Lunch", "Egg Roll (2)", None, "4.50", "4.75"),
        ("On Lunch", GTC, "Pint", "9.95", "10.95"),
        ("On Lunch", GTC, "Quart", "19.00", "18.00"),
        ("On Late night", GTC, "Pint", "11.95", "12.45"),
    ]
    assert [line["id"] for line in listed["sizes"]] == [
        "EGGROLL:regular",
        "GTC:quart",
        LUNCH_ROLL,
        LUNCH_PINT,
        LUNCH_QUART,
        LATE_PINT,
    ]
    # a line says its menu where it is a menu's own, and a size's usual price has no word of one
    assert [line.get("menu") for line in listed["sizes"]] == [None, None, "Lunch", "Lunch", "Lunch", "Late night"]
    assert ["menu" in line for line in listed["sizes"]] == [False, False, True, True, True, True]
    assert [line["option"] for line in listed["options"]] == ["Fried rice"]


def test_a_price_lunch_has_by_now_is_not_listed():
    one = kept(1, NEW_YEAR, own(LUNCH_QUART, "20.95"), own(LUNCH_PINT, "10.95"))
    by_now = ahead.applied(tabs(), [own(LUNCH_QUART, "20.95")])
    (listed,) = ahead.listed([one], by_now)
    assert [line["id"] for line in listed["sizes"]] == [LUNCH_PINT]


# --- a set that waits, changed --------------------------------------------------------------------------------------


def test_a_price_of_lunchs_own_that_waits_is_changed_and_taken_out_like_any_other():
    one = kept(1, NEW_YEAR, own(LUNCH_QUART, "20.95"), own(LUNCH_PINT, "10.95"), usual("GTC:quart", "30.00"))
    _, left, entry = ahead.changed(one, tabs(), TODAY, prices=[own(LUNCH_QUART, "21.5")])
    assert [(row["id"], row["price"]) for row in left] == [
        (LUNCH_QUART, "21.50"),
        (LUNCH_PINT, "10.95"),
        ("GTC:quart", "30.00"),
    ]
    assert entry == {"prices": [{"kind": "menu", "id": LUNCH_QUART, "was": "20.95", "now": "21.50"}]}
    _, left, _ = ahead.changed(one, tabs(), TODAY, prices=[own(LUNCH_QUART, None)])
    assert [row["id"] for row in left] == [LUNCH_PINT, "GTC:quart"]
    # the price Lunch has now is no new price: it takes it out; the usual one is
    _, left, _ = ahead.changed(one, tabs(), TODAY, prices=[own(LUNCH_QUART, "19")])
    assert [row["id"] for row in left] == [LUNCH_PINT, "GTC:quart"]
    _, left, _ = ahead.changed(one, tabs(), TODAY, prices=[own(LUNCH_QUART, "27.45")])
    assert left[0]["price"] == "27.45"


def test_the_words_of_a_change_that_is_refused_name_the_menu():
    one = kept(1, NEW_YEAR, own(LUNCH_QUART, "20.95"), own(LUNCH_PINT, "10.95"))
    with refused("bad_price") as err:
        ahead.changed(one, tabs(), TODAY, prices=[own(LUNCH_QUART, "x")])
    assert err.value.message == "General Tso's Chicken, Quart, on Lunch: 'x' is not a price."
    # rung at the usual price there by now: the name it had when it was kept says which it is
    with refused("bad_price") as err:
        ahead.changed(one, without(tabs(), "lunch:GTC", "GTC:quart"), TODAY, prices=[own(LUNCH_QUART, "21")])
    assert err.value.message == (
        "General Tso's Chicken, Quart, on Lunch is not on the menu any more: its price can only be taken out."
    )
    # a menu that is called something else by now is said as it is called now, not as it was when it was kept
    renamed = tabs()
    renamed.menus["lunch"] = replace(renamed.menus["lunch"], names={"en": "Midday"})
    with refused("bad_price") as err:
        ahead.changed(one, renamed, TODAY, prices=[own(LUNCH_QUART, "x")])
    assert err.value.message == "General Tso's Chicken, Quart, on Midday: 'x' is not a price."
    # an app from before asks for it as a size: there is none of that name in the set, and nothing is changed
    with refused("bad_price") as err:
        ahead.changed(one, tabs(), TODAY, prices=[usual(LUNCH_QUART, "21")])
    assert err.value.message == f"These prices have none for size {LUNCH_QUART!r}. Read the list again."


def test_a_price_of_lunchs_own_is_added_to_prices_that_wait():
    one = kept(1, NEW_YEAR, usual("GTC:quart", "30.00"))
    new = ahead.asked(tabs(), [own(LUNCH_QUART, "20.95")])
    prices, entry = ahead.added(one, new, [one], tabs(), TODAY, day="2027-01-01")
    assert [(row["kind"], row["id"]) for row in prices] == [("size", "GTC:quart"), ("menu", LUNCH_QUART)]
    assert entry == {"prices": [{"kind": "menu", "id": LUNCH_QUART, "was": None, "now": "20.95"}]}
    both = replace(one, prices=tuple(prices))
    with refused("already_waits") as err:
        ahead.added(both, new, [both], tabs(), TODAY, day="2027-01-01")
    assert err.value.message.startswith("General Tso's Chicken, Quart, on Lunch already has a new price among these")


def test_what_a_screen_showed_of_it_is_read_and_held_against_the_menu():
    one = kept(1, NEW_YEAR, own(LUNCH_QUART, "20.95"), usual("GTC:quart", "30.00"))
    shown = [own(LUNCH_QUART, "20.95"), usual("GTC:quart", "30.00")]
    assert ahead.shown_of(shown) == {("menu", LUNCH_QUART): D("20.95"), ("size", "GTC:quart"): D("30.00")}
    ahead.started_early(one, tabs(), shown)
    with pytest.raises(ahead.NotAsShown):
        ahead.started_early(one, tabs(), shown[1:])  # Lunch's was not shown
    with pytest.raises(ahead.NotAsShown):
        # an app from before names it as a size: what it shows is not what would be put on the menu
        ahead.started_early(one, tabs(), [usual(LUNCH_QUART, "20.95"), usual("GTC:quart", "30.00")])
    with pytest.raises(Refused):
        ahead.shown_of([{"kind": "tab", "id": LUNCH_QUART, "price": "1"}])


# --- the prices that changed ----------------------------------------------------------------------------------------


def changed(number: int, at: datetime, entry: str, dish: str | None, code: str | None, was: str, now: str, **more: Any):
    """A row of the log as `MenuStore.price_rows` gives one of a menu's own prices."""
    name = {"quart": "Quart", "pint": "Pint", "6pc": "6 pieces", "regular": "Regular"}.get(code or "")
    row = size(number, at, dish, code, name, was, now)
    names = {"en": name} if name else None
    return {**row, "kind": "menu", "names": names, "menu": entry.split(":")[0], "entry": entry, **more}


def test_a_save_lists_the_prices_it_changed_of_a_menus_own_after_the_sizes():
    (save,) = saves(
        [
            changed(20, MORNING, "late:GTC", "GTC", "pint", "10.95", "11.95"),
            changed(21, MORNING, "lunch:GTC", "GTC", "quart", "20", "19"),
            changed(21, MORNING, "lunch:GTC", "GTC", "pint", "8.95", "9.95"),
            size(12, MORNING, "GTC", "quart", "Quart", "24.95", "27.45"),
            changed(22, MORNING, "lunch:EGGROLL", "EGGROLL", "regular", "4", "4.5"),
            size(11, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
        ],
        tabs(),
    )
    assert (save["save"], save["up"], save["down"]) == (22, 5, 1)
    assert [(line["category"], line["dish"], line["size"], line["was"], line["now"]) for line in save["sizes"]] == [
        ("Appetizers", "Egg Roll (2)", None, "4.95", "5.45"),
        ("Chef's Specials", GTC, "Quart", "24.95", "27.45"),
        ("On Lunch", "Egg Roll (2)", None, "4.00", "4.50"),
        ("On Lunch", GTC, "Pint", "8.95", "9.95"),
        ("On Lunch", GTC, "Quart", "20.00", "19.00"),
        ("On Late night", GTC, "Pint", "10.95", "11.95"),
    ]
    assert [line.get("menu") for line in save["sizes"]] == [None, None, "Lunch", "Lunch", "Lunch", "Late night"]


def test_what_is_gone_from_the_menu_since_is_listed_last_and_says_its_menu():
    """The menu itself is gone, the dish is gone, or the size is: each keeps what can still be said of it."""
    (save,) = saves(
        [
            changed(20, MORNING, "brunch:GTC", "GTC", "quart", "20", "21", menu=None),
            changed(21, MORNING, "lunch:DUCK", None, None, "9", "10"),
            changed(22, MORNING, "lunch:GTC", "GTC", None, "9", "10"),
            size(23, MORNING, None, "half", "Half", "21.95", "23.95"),
            size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
        ],
        tabs(),
    )
    assert [(line["category"], line["dish"], line["size"], line.get("menu")) for line in save["sizes"]] == [
        ("Appetizers", "Chicken Wings", "6 pieces", None),
        ("On Lunch", GTC, "", "Lunch"),
        (None, None, "Half", None),
        (None, GTC, "Quart", NO_MENU),
        (None, None, "", "Lunch"),
    ]


# --- put back -------------------------------------------------------------------------------------------------------


def test_a_price_lunch_still_has_goes_back_to_what_it_was():
    row = changed(21, MORNING, "lunch:GTC", "GTC", "quart", "17.95", "19")
    assert put_back.line(row, tabs()) == {"id": LUNCH_QUART, "has": "19.00", "back": "17.95"}
    assert put_back.would([row], tabs()) == {("menu", LUNCH_QUART): D("17.95")}
    went = put_back.held([row], tabs(), [own(LUNCH_QUART, "17.95")], None)
    assert went == [{"kind": "menu", "id": LUNCH_QUART, "price": "17.95"}]
    after = ahead.applied(tabs(), went)
    assert prices_of(after)[LUNCH_QUART] == D("17.95") and after.variants["GTC:quart"].base_price == D("27.45")
    with pytest.raises(ahead.NotAsShown):
        put_back.held([row], tabs(), [usual("GTC:quart", "17.95")], None)


@pytest.mark.parametrize(
    ("row", "line"),
    [
        # a later save priced it again on Lunch (what the usual price is counts for nothing here)
        (
            changed(21, MORNING, "lunch:GTC", "GTC", "quart", "17.95", "27.45"),
            {"id": LUNCH_QUART, "has": "19.00", "back": None},
        ),
        # that menu rings it at its usual price now, and so does the food menu
        (changed(21, MORNING, "lunch:CRAB", "CRAB", "regular", "8", "9.25"), {"id": None, "has": None, "back": None}),
        (changed(21, MORNING, "food:GTC", "GTC", "quart", "8", "27.45"), {"id": None, "has": None, "back": None}),
        # the size, the dish and the menu are gone
        (changed(21, MORNING, "lunch:GTC", "GTC", None, "8", "9"), {"id": None, "has": None, "back": None}),
        (changed(21, MORNING, "lunch:DUCK", None, None, "8", "9"), {"id": None, "has": None, "back": None}),
        (
            changed(21, MORNING, "gone:GTC", "GTC", "quart", "8", "19", menu=None),
            {"id": None, "has": None, "back": None},
        ),
    ],
)
def test_a_price_of_a_menus_own_that_is_another_by_now_stays_as_it_is(row: dict[str, Any], line: dict[str, Any]):
    assert put_back.line(row, tabs()) == line
    assert put_back.would([row], tabs()) == {}


# --- on paper -------------------------------------------------------------------------------------------------------


def test_the_paper_has_a_block_for_each_menu_after_the_categories():
    (save,) = saves(
        [
            size(12, MORNING, "GTC", "quart", "Quart", "24.95", "27.45"),
            changed(21, MORNING, "lunch:GTC", "GTC", "quart", "18", "19"),
            changed(22, MORNING, "late:GTC", "GTC", "pint", "10.95", "11.95"),
            changed(23, MORNING, "brunch:GTC", "GTC", "quart", "20", "21", menu=None),
        ],
        tabs(),
    )
    assert [(block.title, block.rows) for block in price_paper(save).blocks] == [
        ("CHEF'S SPECIALS", ((f"{GTC}, Quart", "24.95 to 27.45"),)),
        ("ON LUNCH", ((f"{GTC}, Quart", "18.00 to 19.00"),)),
        ("ON LATE NIGHT", ((f"{GTC}, Pint", "10.95 to 11.95"),)),
        ("NO LONGER ON THE MENU", ((f"{GTC}, Quart, on a menu that is gone", "20.00 to 21.00"),)),
    ]
    (listed,) = ahead.listed([kept(1, NEW_YEAR, own(LUNCH_ROLL, "4.75"))], tabs())
    assert [(block.title, block.rows) for block in ahead_paper(listed).blocks] == [
        ("ON LUNCH", (("Egg Roll (2)", "4.50 to 4.75"),))
    ]


# --- on a hub ---------------------------------------------------------------------------------------------------------

L12 = "lunch:L12@GTC:lunch"
"""The example menu's lunch special of General Tso's: 10.95 on Lunch, and 10.95 its usual price."""

LUNCH_NEW = own(L12, "11.45")


def rung(h: Hub, entry: str | None) -> str:
    """What the lunch size of General Tso's rings at from a tab's place, or from none."""
    asked = {"variant_id": "GTC:lunch", **({"entry_id": entry} if entry else {})}
    answer = h.c.post("/menu/price", json=asked)
    assert answer.status_code == 200, answer.text
    return answer.json()["unit_price"]


def test_the_hub_says_what_it_can_keep_a_price_of():
    h = Hub()
    read = h.c.get("/admin/menu/prices-ahead", headers=h.manager).json()
    assert read["kinds"] == ["size", "option", "menu"]


def test_a_price_kept_for_lunch_starts_on_its_day_and_rings_from_lunch_alone():
    h = Hub()
    kept_now = h.kept("2027-01-01", LUNCH_NEW, QUART)
    assert (kept_now["up"], [line["category"] for line in kept_now["sizes"]]) == (2, ["Chef's Specials", "On Lunch"])
    h.at = DAWN - timedelta(seconds=1)
    assert (rung(h, "lunch:L12"), rung(h, None)) == ("10.95", "10.95")
    h.at = DAWN
    assert (rung(h, "lunch:L12"), rung(h, None)) == ("11.45", "10.95")
    assert h.c.post("/menu/price", json=GTC_QUART).json()["unit_price"] == "28.45"  # the quart's new 27.45, and rice


def test_a_stretch_of_days_ends_on_lunch_as_well():
    h = Hub()
    h.kept("2027-01-01", LUNCH_NEW, last="2027-01-02")
    h.at = DAWN
    assert rung(h, "lunch:L12") == "11.45"
    (back,) = h.waiting()
    assert (back["back_from"], back["day"]) == ("2027-01-01", "2027-01-03")
    assert [(line["id"], line["was"], line["now"]) for line in back["sizes"]] == [(L12, "11.45", "10.95")]
    h.at = DAWN + timedelta(days=2)
    assert rung(h, "lunch:L12") == "10.95" and h.waiting() == []
    # and it can be kept again for new days
    ran = h.c.get("/admin/menu/prices-ahead", headers=h.manager).json()["ran"]
    assert [(line["id"], line["now"]) for line in ran[0]["sizes"]] == [(L12, "11.45")] and ran[0]["of"] == 1


def test_a_press_starts_and_ends_them_early_where_the_screen_showed_them():
    h = Hub()
    kept_now = h.kept("2027-01-01", LUNCH_NEW, last="2027-01-02")

    def press(which: str, number: int, *shown: dict[str, object]) -> Any:
        body = {"revision": h.menu.revision, "prices": list(shown)}
        return h.c.post(f"/admin/menu/prices-ahead/{number}/{which}", json=body, headers=h.manager)

    # an app from before sends it as the size it takes it for: nothing is started that nobody saw
    assert refusal(press("start", kept_now["id"], {**LUNCH_NEW, "kind": "size"}))[:2] == (409, "stale")
    assert rung(h, "lunch:L12") == "10.95"
    assert press("start", kept_now["id"], LUNCH_NEW).status_code == 200
    assert rung(h, "lunch:L12") == "11.45"
    (back,) = h.waiting()
    assert press("now", back["id"], own(L12, "10.95")).status_code == 200
    assert rung(h, "lunch:L12") == "10.95"


def test_a_price_of_lunchs_own_that_waits_is_changed_at_the_hub_and_named_in_its_refusals():
    h = Hub()
    one = h.kept("2027-01-01", LUNCH_NEW, QUART)
    after = h.changed(one["id"], own(L12, "11.95"))
    assert [(line["id"], line["now"]) for line in after["sizes"]] == [("GTC:quart", "27.45"), (L12, "11.95")]
    assert [line["id"] for line in h.changed(one["id"], own(L12, None))["sizes"]] == ["GTC:quart"]
    gone = own("lunch:L99@GTC:lunch", "9")
    assert refusal(h.keep("2027-01-02", gone)) == (
        422,
        "bad_price",
        "The menu has no price 'lunch:L99@GTC:lunch' of a menu's own any more. Reload the menu.",
    )
    h.kept("2027-01-02", LUNCH_NEW)
    assert refusal(h.keep("2027-01-03", own(L12, "12"))) == (
        409,
        "already_waits",
        "General Tso's Chicken, Lunch, on Lunch already has a new price that waits for January 2, 2027. "
        "Take those prices back first, then keep these.",
    )


# --- on a database, where the list is read from the log of the saves -------------------------------------------------


def lunch_saved(h: Hub, *puts: tuple[str, str, dict[str, Any]], by: str = "Mike (s3)") -> None:
    """One save by `by`: each of `puts` is a definition by its kind and its key, and what is other about it."""
    defs = h.menu.defs
    held = {"entry": {one.id: one for one in defs.entries}, "variant": defs.variants, "menu": defs.menus}
    changes = [
        {"kind": kind, "op": "put", "data": {**admin.encode(held[kind][key]), **fields}} for kind, key, fields in puts
    ]
    h.menu.save(admin.apply(defs, changes), actor=by)


def listed(h: Hub) -> list[dict[str, Any]]:
    answer = h.c.get("/admin/menu/price-changes", headers=h.manager)
    assert answer.status_code == 200, answer.text
    return answer.json()["saves"]


@needs_database
def test_on_a_database_a_save_lists_the_prices_of_lunchs_own_it_changed(stored: Hub):  # noqa: F811
    h = stored
    lunch_saved(
        h,
        ("entry", "lunch:L12", {"price_overrides": {"GTC:lunch": "11.45"}}),
        ("entry", "lunch:L13", {"price_overrides": {"BB:lunch": "10.45"}}),
        ("variant", "GTC:quart", {"base_price": "26.00"}),
    )
    (save,) = listed(h)
    assert (save["by"], save["up"], save["down"], save["options"]) == ("Mike", 2, 1, [])
    assert [(line["category"], line.get("menu"), line["dish"], line["was"], line["now"]) for line in save["sizes"]] == [
        ("Chef's Specials", None, GTC, "24.95", "26.00"),
        ("On Lunch", "Lunch", GTC, "10.95", "11.45"),
        ("On Lunch", "Lunch", "Beef with Broccoli", "10.95", "10.45"),
    ]
    assert [(line["id"], line["has"], line["back"]) for line in save["sizes"][1:]] == [
        (L12, "11.45", "10.95"),
        ("lunch:L13@BB:lunch", "10.45", "10.95"),
    ]
    # the save is named by its last row: the paper of it is asked for by that
    printed = h.c.post("/admin/menu/price-changes/print", json={"save": save["save"]}, headers=h.manager)
    assert printed.status_code == 202, printed.text
    text = h.paper(printed.json()["job_id"])
    assert "ON LUNCH" in text and "2 prices went up, 1 went down" in text


@needs_database
def test_on_a_database_one_place_on_a_menu_can_hold_several_prices_that_changed(stored: Hub):  # noqa: F811
    """A dish has one row on a menu, and every size's price on that menu is in it: each that is another is a
    line of its own, and the ones that stay are none."""
    h = stored
    lunch_saved(
        h,
        ("entry", "dinner:87", {"price_overrides": {"GTC:quart": "24.00", "GTC:pint": "13.00", "GTC:lunch": "11.00"}}),
    )
    assert listed(h) == []  # the first price a menu is given for a size: there was none to change
    lunch_saved(
        h,
        ("entry", "dinner:87", {"price_overrides": {"GTC:quart": "25.00", "GTC:pint": "12.50", "GTC:lunch": "11"}}),
    )
    (save,) = listed(h)
    assert [(line["category"], line["size"], line["was"], line["now"]) for line in save["sizes"]] == [
        ("On Dinner", "Pint", "13.00", "12.50"),
        ("On Dinner", "Quart", "24.00", "25.00"),
    ]
    assert (save["up"], save["down"]) == (1, 1)


@needs_database
def test_on_a_database_the_first_price_and_one_taken_away_are_no_change_of_a_price(stored: Hub):  # noqa: F811
    h = stored
    lunch_saved(h, ("entry", "lunch:L12", {"price_overrides": {}}))  # the usual price again
    lunch_saved(h, ("entry", "lunch:L12", {"price_overrides": {"GTC:lunch": "9.5"}}))  # and one of its own
    lunch_saved(h, ("entry", "lunch:L12", {"price_overrides": {"GTC:lunch": "9.50"}}))  # the same, written again
    lunch_saved(h, ("entry", "lunch:L12", {"visible": False}))  # and off that menu for now
    assert listed(h) == []
    lunch_saved(h, ("entry", "lunch:L12", {"price_overrides": {"GTC:lunch": "9.95"}}))
    (save,) = listed(h)
    assert [(line["id"], line["was"], line["now"]) for line in save["sizes"]] == [(L12, "9.50", "9.95")]


@needs_database
def test_on_a_database_old_prices_go_back_on_lunch_and_nowhere_else(stored: Hub):  # noqa: F811
    h = stored
    lunch_saved(
        h,
        ("entry", "lunch:L12", {"price_overrides": {"GTC:lunch": "11.45"}}),
        ("variant", "GTC:lunch", {"base_price": "12.00"}),
    )
    save = listed(h)[0]
    shown = [
        {"kind": "menu" if "menu" in line else "size", "id": line["id"], "price": line["back"]}
        for line in save["sizes"]
    ]
    assert shown == [usual("GTC:lunch", "10.95"), own(L12, "10.95")]

    def put(prices: list[dict[str, Any]]) -> Any:
        body = {"revision": h.menu.revision, "prices": prices}
        return h.c.post(f"/admin/menu/price-changes/{save['save']}/back", json=body, headers=h.manager)

    # an app from before sends every line as a size: what it showed is not what would go back
    assert refusal(put([{**one, "kind": "size"} for one in shown]))[:2] == (409, "stale")
    done = put(shown)
    assert done.status_code == 200, done.text
    assert done.json()["prices"] == 2
    assert (rung(h, "lunch:L12"), rung(h, None)) == ("10.95", "10.95")
    newest = done.json()["saves"][0]
    assert [(line["id"], line["was"], line["now"]) for line in newest["sizes"]] == [
        ("GTC:lunch", "12.00", "10.95"),
        (L12, "11.45", "10.95"),
    ]
    # the row of the menu keeps the amount as every price is kept, to the cent
    (row,) = rows("SELECT price_overrides FROM menu_entry WHERE code = 'lunch:L12'")
    assert list(row["price_overrides"].values()) == ["10.95"]


@needs_database
def test_on_a_database_a_raise_kept_for_a_day_is_one_save_of_both_kinds(stored: Hub):  # noqa: F811
    h = stored
    before = h.menu.revision
    h.kept("2027-01-01", LUNCH_NEW, QUART, last="2027-01-01")
    h.at = DAWN
    assert rung(h, "lunch:L12") == "11.45"
    log = rows("SELECT * FROM audit_log WHERE id > %s ORDER BY id", before)
    assert [(entry["table_name"], entry["action"]) for entry in log] == [
        ("item_variant", "update"),
        ("menu_entry", "update"),
    ]
    (save,) = listed(h)
    # (the start of kept prices is found by the number of its last row: it says when they were kept)
    assert (save["save"], save["ahead"] is not None, save["ends"]) == (log[-1]["id"], True, "2027-01-02")
    assert [line["id"] for line in save["sizes"]] == ["GTC:quart", L12]
    h.at = DAWN + timedelta(days=1)
    assert rung(h, "lunch:L12") == "10.95"
    assert [line["now"] for line in listed(h)[0]["sizes"]] == ["24.95", "10.95"]


def without_rows(h: Hub, *of: tuple[str, str, str]) -> None:
    """A save that deletes from the menu every row of a kind whose field is the one given, in the order given."""
    menus = admin.catalog(h.menu.defs)
    gone = [
        {"kind": kind, "op": "delete", "key": row["key"]}
        for kind, field, value in of
        for row in menus[kind]
        if row.get(field) == value
    ]
    assert {change["kind"] for change in gone} == {kind for kind, _, _ in of}, "each names a row there is"
    h.menu.save(admin.apply(h.menu.defs, gone), actor="Mike (s3)")


@needs_database
def test_on_a_database_what_is_gone_since_is_listed_by_what_can_still_be_said(stored: Hub):  # noqa: F811
    """The menu is gone, and one of the two dishes has lost the size: the lines say the dish, and that the
    menu is gone; a price of nobody's any more goes back to nothing."""
    h = stored
    lunch_saved(
        h,
        ("entry", "lunch:L12", {"price_overrides": {"GTC:lunch": "11.45"}}),
        ("entry", "lunch:L13", {"price_overrides": {"BB:lunch": "11.45"}}),
    )
    without_rows(
        h,
        ("entry", "menu", "lunch"),
        ("section", "menu", "lunch"),
        ("menu", "code", "lunch"),
        ("option", "linked_variant", "BB:lunch"),
        ("variant", "id", "BB:lunch"),
    )
    (save,) = listed(h)
    assert [(line["category"], line["menu"], line["dish"], line["size"]) for line in save["sizes"]] == [
        (None, NO_MENU, GTC, "Lunch"),
        (None, NO_MENU, "Beef with Broccoli", ""),
    ]
    assert [(line["id"], line["has"], line["back"]) for line in save["sizes"]] == [(None, None, None)] * 2
    printed = h.c.post("/admin/menu/price-changes/print", json={"save": save["save"]}, headers=h.manager)
    text = h.paper(printed.json()["job_id"])
    assert "NO LONGER ON THE MENU" in text
    # and none of it can be put back
    body = {"revision": h.menu.revision, "prices": []}
    answer = h.c.post(f"/admin/menu/price-changes/{save['save']}/back", json=body, headers=h.manager)
    assert refusal(answer)[:2] == (422, "nothing_new")


@needs_database
def test_on_a_database_a_dish_that_is_gone_has_no_name_and_its_menu_has(stored: Hub):  # noqa: F811
    h = stored
    lunch_saved(h, ("entry", "lunch:L13", {"price_overrides": {"BB:lunch": "11.45"}}))
    without_rows(
        h,
        ("entry", "item", "BB"),
        ("option", "linked_variant", "BB:lunch"),
        ("variant", "item", "BB"),
        ("item", "code", "BB"),
    )
    (save,) = listed(h)
    assert [(line["category"], line["menu"], line["dish"], line["size"]) for line in save["sizes"]] == [
        (None, "Lunch", None, "")
    ]


def test_the_two_moments_of_the_made_up_log_are_two():
    """(The rows of one save are one moment: a row of the evening is another save.)"""
    both = [
        changed(20, MORNING, "lunch:GTC", "GTC", "pint", "8.95", "9.95"),
        changed(30, EVENING, "lunch:GTC", "GTC", "pint", "9.95", "10.45"),
    ]
    assert [save["save"] for save in saves(both, tabs())] == [30, 20]
    assert MORNING < EVENING and MORNING.tzinfo is UTC


def test_a_new_size_of_the_dish_has_no_price_on_lunch_until_it_is_given_one():
    defs = tabs().add(Variant("GTC:tray", "GTC", "tray", {"en": "Party tray"}, D("60.00"), sort=9))
    assert "lunch:GTC@GTC:tray" not in Priced(defs).own
    assert Priced(defs).has("menu", "lunch:GTC@GTC:tray") is None
