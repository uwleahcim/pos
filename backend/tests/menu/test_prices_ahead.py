"""New prices that start on a day (docs/prices-ahead.md): the rules, with no database and no hub in them
(`pos.menu.ahead`). What a hub does with them is in `tests/menu/test_prices_ahead_api.py`."""

from __future__ import annotations

from dataclasses import replace
from datetime import UTC, date, datetime
from decimal import Decimal as D
from zoneinfo import ZoneInfo

import pytest

from pos.menu import ahead
from pos.menu.ahead import InMemory, Kept, Refused
from pos.menu.defs import Category, Group, Item, Option, Variant

from .test_price_changes import menu

EASTERN = ZoneInfo("America/New_York")
TODAY = date(2026, 12, 11)
NEW_YEAR = date(2027, 1, 1)
SAVED = datetime(2026, 12, 11, 20, 15, tzinfo=UTC)


def size(key: str, price: object) -> dict[str, object]:
    return {"kind": "size", "id": key, "price": price}


def option(key: str, price: object) -> dict[str, object]:
    return {"kind": "option", "id": key, "price": price}


def kept(number: int, day: date, *prices: dict[str, object], by: str | None = "Mike (s3)") -> Kept:
    return Kept(number, day, SAVED, by, tuple(ahead.asked(menu(), list(prices))))


def refused(code: str):
    return pytest.raises(Refused, check=lambda err: err.code == code)


# --- the day -------------------------------------------------------------------------------------------------


def test_a_day_after_today_is_taken_as_it_is_written():
    assert ahead.day_asked("2026-12-12", TODAY) == date(2026, 12, 12)
    assert ahead.day_asked("2027-01-01", TODAY) == NEW_YEAR


@pytest.mark.parametrize("day", ["2026-12-11", "2026-12-10", "2025-01-01"])
def test_today_and_a_day_that_is_over_are_refused_and_the_words_say_what_to_do(day: str):
    with refused("bad_day") as err:
        ahead.day_asked(day, TODAY)
    assert err.value.message == "Pick a day after today. Prices that start today are saved with Save."


def test_a_day_is_a_year_ahead_at_the_most():
    assert ahead.day_asked("2027-12-12", TODAY) == date(2027, 12, 12)  # 366 days on
    with refused("bad_day") as err:
        ahead.day_asked("2027-12-13", TODAY)
    assert err.value.message == "Pick a day within a year from now."


@pytest.mark.parametrize("day", ["", "soon", "2027-13-01", "01/01/2027", None, 20270101, ["2027-01-01"]])
def test_what_is_no_day_is_refused(day: object):
    with refused("bad_day") as err:
        ahead.day_asked(day, TODAY)
    assert err.value.message == "Pick the day the new prices start."


def test_a_day_begins_when_its_service_does_not_at_midnight():
    """A check opened at one in the morning belongs to the night before, and is rung at that night's prices."""
    assert ahead.service_day(datetime(2027, 1, 1, 3, 59, 59, tzinfo=EASTERN)) == date(2026, 12, 31)
    assert ahead.service_day(datetime(2027, 1, 1, 4, 0, tzinfo=EASTERN)) == NEW_YEAR
    assert ahead.service_day(datetime(2027, 1, 1, 23, 59, tzinfo=EASTERN)) == NEW_YEAR
    # whatever zone the moment is said in: 08:59 in London is 03:59 in the restaurant
    assert ahead.service_day(datetime(2027, 1, 1, 8, 59, tzinfo=UTC)) == date(2026, 12, 31)


def test_a_day_is_said_with_its_year_only_where_that_is_another():
    assert ahead.day_words(date(2026, 12, 24), TODAY) == "December 24"
    assert ahead.day_words(NEW_YEAR, TODAY) == "January 1, 2027"
    assert ahead.day_words(NEW_YEAR) == "January 1, 2027"


# --- what is asked ---------------------------------------------------------------------------------------------


def test_what_is_asked_comes_back_in_dollars_and_cents_with_the_names_of_now():
    rows = ahead.asked(menu(), [size("WINGS:6pc", "11.9"), size("GTC:quart", 30), option("addons:shrimp", 4.25)])
    assert rows == [
        {"kind": "size", "id": "WINGS:6pc", "price": "11.90", "names": {"en": "6 pieces"}},
        {"kind": "size", "id": "GTC:quart", "price": "30.00", "names": {"en": "Quart"}},
        {"kind": "option", "id": "addons:shrimp", "price": "4.25", "names": {"en": "Extra shrimp"}},
    ]


def test_a_price_the_menu_has_already_is_no_new_price_and_is_left_out():
    rows = ahead.asked(
        menu(), [size("EGGROLL:regular", "5.450"), size("WINGS:6pc", " 11.95 "), option("rice:fried", "2.5")]
    )
    assert [(row["id"], row["price"]) for row in rows] == [("WINGS:6pc", "11.95")]


def test_nothing_new_at_all_is_refused():
    with refused("nothing_new") as err:
        ahead.asked(menu(), [size("EGGROLL:regular", "5.45"), option("rice:fried", "2.50")])
    assert err.value.message == "None of these is another price than the menu has now."
    with refused("nothing_new"):
        ahead.asked(menu(), [])


def test_a_price_may_be_nothing_and_as_much_as_the_box_takes():
    rows = ahead.asked(menu(), [size("EGGROLL:regular", "0"), size("WINGS:6pc", "99999.99")])
    assert [row["price"] for row in rows] == ["0.00", "99999.99"]


@pytest.mark.parametrize(
    "price", ["", "abc", "-1", "-0.01", "1.234", "100000", "1e3", "NaN", "Infinity", None, True, [5]]
)
def test_what_is_no_price_is_refused_and_the_words_name_the_dish(price: object):
    """ "1e3" is a thousand to a program; nobody types a price so, and the boxes of the app take digits."""
    with refused("bad_price") as err:
        ahead.asked(menu(), [size("EGGROLL:regular", "6.00"), size("WINGS:6pc", price)])
    assert err.value.message == f"Chicken Wings, 6 pieces: {price!r} is not a price."


def test_a_size_or_an_option_the_menu_does_not_have_is_refused():
    with refused("bad_price") as err:
        ahead.asked(menu(), [size("WINGS:24pc", "30.00")])
    assert err.value.message == "The menu has no size 'WINGS:24pc' any more. Reload the menu."
    with refused("bad_price") as err:
        ahead.asked(menu(), [option("addons:lobster", "9.00")])
    assert err.value.message == "The menu has no option 'addons:lobster' any more. Reload the menu."


@pytest.mark.parametrize(
    "row",
    [
        {"kind": "dish", "id": "WINGS", "price": "1"},
        {"id": "WINGS:6pc", "price": "1"},
        "WINGS:6pc",
        None,
        {"kind": "size", "id": 7, "price": "1"},
    ],
)
def test_a_row_that_is_of_neither_a_size_nor_an_option_is_refused(row: object):
    with refused("bad_price") as err:
        ahead.asked(menu(), [row])
    assert err.value.message == "A price was sent for neither a size nor an option."


@pytest.mark.parametrize("prices", [None, "WINGS:6pc", {"kind": "size"}, 5])
def test_what_is_no_list_of_prices_is_refused(prices: object):
    with refused("bad_price") as err:
        ahead.asked(menu(), prices)
    assert err.value.message == "No prices were sent."


def test_the_same_size_twice_is_refused_whatever_the_two_prices():
    with refused("bad_price") as err:
        ahead.asked(menu(), [size("EGGROLL:regular", "6.00"), size("EGGROLL:regular", "6.00")])
    assert err.value.message == "Egg Roll (2) was sent twice."
    with refused("bad_price"):  # also where the first of them is the price the menu has
        ahead.asked(menu(), [option("rice:fried", "2.50"), option("rice:fried", "3.00")])


@pytest.mark.parametrize("mode", ["free", "linked"])
def test_an_option_whose_number_nobody_is_charged_has_no_price_to_keep(mode: str):
    defs = menu()
    defs.options["rice:fried"] = replace(defs.options["rice:fried"], price_mode=mode)
    with refused("bad_price") as err:
        ahead.asked(defs, [option("rice:fried", "3.00")])
    assert err.value.message == "Fried rice has no price of its own to change."


def test_an_option_that_sets_the_price_has_one_to_keep_as_one_that_adds_to_it():
    defs = menu()
    defs.options["rice:fried"] = replace(defs.options["rice:fried"], price_mode="absolute")
    assert [row["price"] for row in ahead.asked(defs, [option("rice:fried", "3.00")])] == ["3.00"]


# --- one new price at a time ------------------------------------------------------------------------------------


def test_what_waits_for_nothing_yet_is_free_to_be_kept():
    rows = ahead.asked(menu(), [size("WINGS:6pc", "11.95"), option("rice:fried", "3.00")])
    ahead.free_of(rows, [], menu(), TODAY)
    ahead.free_of(
        rows, [kept(1, NEW_YEAR, size("WINGS:12pc", "21.00"), option("addons:shrimp", "4.00"))], menu(), TODAY
    )


def test_a_size_that_waits_already_is_refused_and_the_words_say_which_and_for_what_day():
    rows = ahead.asked(menu(), [size("EGGROLL:regular", "6.00"), size("WINGS:6pc", "11.95")])
    with refused("already_waits") as err:
        ahead.free_of(rows, [kept(1, date(2026, 12, 24), size("WINGS:6pc", "12.50"))], menu(), TODAY)
    assert err.value.message == (
        "Chicken Wings, 6 pieces already has a new price that waits for December 24. "
        "Take those prices back first, then keep these."
    )


def test_several_that_wait_already_are_counted_after_the_first_and_another_year_is_said():
    waiting = [
        kept(1, NEW_YEAR, size("WINGS:6pc", "12.50"), option("rice:fried", "3.00")),
        kept(2, date(2027, 2, 1), size("GTC:quart", "29.00")),
    ]
    asking = [
        size("GTC:quart", "30.00"),
        size("EGGROLL:regular", "6.00"),
        option("rice:fried", "2.75"),
        size("WINGS:6pc", "12.00"),
    ]
    rows = ahead.asked(menu(), asking)
    with refused("already_waits") as err:
        ahead.free_of(rows, waiting, menu(), TODAY)
    # the first as they were asked, with its own day; the others whatever day they wait for
    assert err.value.message == (
        "General Tso's Chicken, Quart and 2 more already have a new price that waits for February 1, 2027. "
        "Take those prices back first, then keep these."
    )


def test_an_option_and_a_size_with_one_code_are_not_one_thing():
    defs = menu().add(Group("WINGS", {"en": "Wings"}), Option("WINGS:6pc", "WINGS", "6pc", {"en": "Six"}, price=D(1)))
    rows = ahead.asked(defs, [option("WINGS:6pc", "2.00")])
    ahead.free_of(rows, [kept(1, NEW_YEAR, size("WINGS:6pc", "12.50"))], defs, TODAY)


# --- the day's doing ----------------------------------------------------------------------------------------------


def test_the_prices_are_put_on_a_copy_and_the_menu_sold_from_is_not_touched():
    defs = menu()
    rows = ahead.asked(defs, [size("WINGS:6pc", "11.95"), option("addons:shrimp", "4.00")])
    new = ahead.applied(defs, rows)
    assert (new.variants["WINGS:6pc"].base_price, new.options["addons:shrimp"].price) == (D("11.95"), D("4.00"))
    assert (defs.variants["WINGS:6pc"].base_price, defs.options["addons:shrimp"].price) == (D("10.95"), D("3.50"))


def test_nothing_else_of_the_menu_is_another():
    defs = menu()
    new = ahead.applied(defs, ahead.asked(defs, [size("WINGS:6pc", "11.95"), option("addons:shrimp", "4.00")]))
    assert new.variants["WINGS:6pc"] == replace(defs.variants["WINGS:6pc"], base_price=D("11.95"))
    assert new.options["addons:shrimp"] == replace(defs.options["addons:shrimp"], price=D("4.00"))
    for held in ("categories", "items", "groups", "attachments", "menus", "sections", "entries", "recipes"):
        assert getattr(new, held) == getattr(defs, held)
    assert {k: v for k, v in new.variants.items() if k != "WINGS:6pc"} == {
        k: v for k, v in defs.variants.items() if k != "WINGS:6pc"
    }
    assert {k: v for k, v in new.options.items() if k != "addons:shrimp"} == {
        k: v for k, v in defs.options.items() if k != "addons:shrimp"
    }
    assert list(new.variants) == list(defs.variants) and list(new.options) == list(defs.options)


def test_what_is_gone_from_the_menu_by_the_day_is_passed_over():
    defs = menu()
    rows = ahead.asked(defs, [size("WINGS:6pc", "11.95"), size("CRAB:regular", "9.95"), option("rice:fried", "3.00")])
    del defs.variants["CRAB:regular"], defs.options["rice:fried"]
    new = ahead.applied(defs, rows)
    assert new.variants["WINGS:6pc"].base_price == D("11.95")
    assert "CRAB:regular" not in new.variants and "rice:fried" not in new.options


def test_an_option_that_became_free_since_keeps_its_number():
    defs = menu()
    rows = ahead.asked(defs, [option("rice:fried", "3.00")])
    defs.options["rice:fried"] = replace(defs.options["rice:fried"], price_mode="free")
    assert ahead.applied(defs, rows).options["rice:fried"] is defs.options["rice:fried"]


def test_a_price_changed_by_hand_meanwhile_is_still_the_day_s():
    """What was kept for the day is a price, not a difference: it is what the size sells for from that day."""
    defs = menu()
    rows = ahead.asked(defs, [size("WINGS:6pc", "11.95")])
    defs.variants["WINGS:6pc"] = replace(defs.variants["WINGS:6pc"], base_price=D("12.50"))
    assert ahead.applied(defs, rows).variants["WINGS:6pc"].base_price == D("11.95")


def test_a_size_that_is_at_the_price_already_is_the_same_size_still():
    defs = menu()
    rows = ahead.asked(defs, [size("WINGS:6pc", "11.95")])
    defs.variants["WINGS:6pc"] = replace(defs.variants["WINGS:6pc"], base_price=D("11.95"))
    assert ahead.applied(defs, rows).variants["WINGS:6pc"] is defs.variants["WINGS:6pc"]


# --- the list -------------------------------------------------------------------------------------------------------

GTC = "General Tso's Chicken"

RAISE = (
    size("TSINGTAO:bottle", "6.95"),
    size("GTC:quart", "29.95"),
    option("rice:fried", "3.00"),
    size("WINGS:12pc", "21.50"),
    size("EGGROLL:regular", "5.95"),
    option("addons:shrimp", "4.00"),
    size("WINGS:6pc", "11.95"),
)
"""Five sizes and two options, not in the order of the menu: four sizes up and one down."""


def test_a_set_is_listed_with_its_day_who_kept_it_and_each_price_now_and_from_the_day():
    (one,) = ahead.listed([kept(7, NEW_YEAR, *RAISE)], menu())
    assert (one["id"], one["day"], one["saved_at"], one["by"]) == (7, "2027-01-01", "2026-12-11T20:15:00+00:00", "Mike")
    assert (one["up"], one["down"]) == (6, 1)
    assert one["sizes"] == [
        {"category": "Appetizers", "dish": "Egg Roll (2)", "size": None, "was": "5.45", "now": "5.95"},
        {"category": "Appetizers", "dish": "Chicken Wings", "size": "6 pieces", "was": "10.95", "now": "11.95"},
        {"category": "Appetizers", "dish": "Chicken Wings", "size": "12 pieces", "was": "19.75", "now": "21.50"},
        {"category": "Chef's Specials", "dish": GTC, "size": "Quart", "was": "27.45", "now": "29.95"},
        {"category": "Drinks", "dish": "Tsingtao", "size": None, "was": "7.15", "now": "6.95"},
    ]  # fmt: skip
    assert one["options"] == [
        {"group": "Add-ons", "option": "Extra shrimp", "was": "3.50", "now": "4.00"},
        {"group": "Rice", "option": "Fried rice", "was": "2.50", "now": "3.00"},
    ]


def test_the_sets_are_listed_in_the_order_they_are_handed_over():
    sets = [kept(2, date(2027, 2, 1), size("GTC:quart", "29.00")), kept(1, NEW_YEAR, size("WINGS:6pc", "12.50"))]
    assert [one["id"] for one in ahead.listed(sets, menu())] == [2, 1]


def test_the_price_now_is_the_menu_s_of_now_not_what_it_was_when_the_set_was_kept():
    defs = menu()
    one = kept(1, NEW_YEAR, size("WINGS:6pc", "11.95"))
    defs.variants["WINGS:6pc"] = replace(defs.variants["WINGS:6pc"], base_price=D("12.50"))
    (listed,) = ahead.listed([one], defs)
    assert [(line["was"], line["now"]) for line in listed["sizes"]] == [("12.50", "11.95")]
    assert (listed["up"], listed["down"]) == (0, 1)  # the day would take it down now, and the list says so


def test_what_is_gone_and_what_the_menu_has_at_that_price_already_is_not_listed():
    defs = menu()
    one = kept(1, NEW_YEAR, *RAISE)
    del defs.variants["TSINGTAO:bottle"], defs.options["rice:fried"]
    defs.variants["WINGS:6pc"] = replace(defs.variants["WINGS:6pc"], base_price=D("11.95"))
    defs.options["addons:shrimp"] = replace(defs.options["addons:shrimp"], price_mode="free")
    (listed,) = ahead.listed([one], defs)
    assert [(line["dish"], line["size"]) for line in listed["sizes"]] == [
        ("Egg Roll (2)", None),
        ("Chicken Wings", "12 pieces"),
        ("General Tso's Chicken", "Quart"),
    ]
    assert listed["options"] == [] and (listed["up"], listed["down"]) == (3, 0)


def test_a_set_of_which_nothing_is_left_is_still_listed_with_no_prices():
    defs = menu()
    one = kept(4, NEW_YEAR, size("CRAB:regular", "9.95"), by=None)
    del defs.variants["CRAB:regular"]
    assert ahead.listed([one], defs) == [
        {
            "id": 4, "day": "2027-01-01", "saved_at": "2026-12-11T20:15:00+00:00", "by": "nobody named",
            "up": 0, "down": 0, "sizes": [], "options": [],
        }
    ]  # fmt: skip


def test_things_are_named_as_the_menu_names_them_now():
    defs = menu()
    one = kept(1, NEW_YEAR, size("WINGS:6pc", "11.95"), option("rice:fried", "3.00"))
    defs.add(
        Category("apps", {"en": "Starters"}, sort=0),
        Item("WINGS", "apps", {"en": "Buffalo Wings"}, sort=1),
        Variant("WINGS:6pc", "WINGS", "6pc", {"en": "Half dozen"}, D("10.95"), sort=0),
        Group("rice", {"en": "Your rice"}, sort=2),
        Option("rice:fried", "rice", "fried", {"en": "Pork fried rice"}, price=D("2.50")),
    )
    (listed,) = ahead.listed([one], defs)
    assert [(line["category"], line["dish"], line["size"]) for line in listed["sizes"]] == [
        ("Starters", "Buffalo Wings", "Half dozen")
    ]
    assert [(line["group"], line["option"]) for line in listed["options"]] == [("Your rice", "Pork fried rice")]


# --- kept in memory ------------------------------------------------------------------------------------------


def book() -> tuple[InMemory, list[list[Kept]]]:
    """A book, and the sets it showed to whoever weighs a new one against those that wait."""
    return InMemory(), []


def test_a_set_is_kept_and_waits_soonest_day_first():
    held, shown = book()
    rows = ahead.asked(menu(), [size("WINGS:6pc", "11.95")])
    later = held.ahead_keep(date(2027, 2, 1), "Mike (s3)", rows, SAVED, shown.append)
    sooner = held.ahead_keep(NEW_YEAR, "Holly (s4)", rows, SAVED, shown.append)
    same_day = held.ahead_keep(NEW_YEAR, None, rows, SAVED, shown.append)
    assert (later.id, sooner.id, same_day.id) == (1, 2, 3)
    assert later == Kept(1, date(2027, 2, 1), SAVED, "Mike (s3)", tuple(rows))
    assert [one.id for one in held.ahead_waiting()] == [2, 3, 1]
    # each was weighed against those that waited when it came
    assert [[one.id for one in sets] for sets in shown] == [[], [1], [1, 2]]


def test_a_set_that_is_refused_is_not_kept():
    held, _ = book()

    def no(waiting):
        raise Refused("already_waits", "no")

    with refused("already_waits"):
        held.ahead_keep(NEW_YEAR, "Mike (s3)", [], SAVED, no)
    assert held.ahead_waiting() == []


def test_a_set_is_due_from_its_day_on():
    held, shown = book()
    rows = ahead.asked(menu(), [size("WINGS:6pc", "11.95")])
    held.ahead_keep(date(2027, 2, 1), "Mike (s3)", rows, SAVED, shown.append)
    held.ahead_keep(NEW_YEAR, "Mike (s3)", rows, SAVED, shown.append)
    assert held.ahead_due(date(2026, 12, 31)) == []
    assert [one.id for one in held.ahead_due(NEW_YEAR)] == [2]
    assert [one.id for one in held.ahead_due(date(2027, 3, 1))] == [2, 1]  # the earlier day first


def test_a_set_that_started_waits_no_longer_and_cannot_be_taken_back():
    held, shown = book()
    one = held.ahead_keep(NEW_YEAR, "Mike (s3)", [], SAVED, shown.append)
    held.ahead_started(one.id, SAVED, 12)
    assert held.ahead_waiting() == [] and held.ahead_due(NEW_YEAR) == []
    assert held.ahead_back(one.id, "Mike (s3)", SAVED) == ahead.STARTED


def test_a_set_taken_back_waits_no_longer_and_taking_it_back_again_is_no_trouble():
    held, shown = book()
    one = held.ahead_keep(NEW_YEAR, "Mike (s3)", [], SAVED, shown.append)
    other = held.ahead_keep(NEW_YEAR, "Mike (s3)", [], SAVED, shown.append)
    assert held.ahead_back(one.id, "Holly (s4)", SAVED) == ahead.BACK
    assert [kept.id for kept in held.ahead_waiting()] == [other.id]
    assert held.ahead_back(one.id, "Mike (s3)", SAVED) == ahead.BACK
    held.ahead_started(one.id, SAVED, 12)  # and what was taken back is not started
    assert held.ahead_back(one.id, "Mike (s3)", SAVED) == ahead.BACK


def test_a_set_nobody_kept_cannot_be_taken_back():
    held, _ = book()
    assert held.ahead_back(1, "Mike (s3)", SAVED) == ahead.UNKNOWN
