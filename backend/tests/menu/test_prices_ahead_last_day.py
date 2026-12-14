"""Prices for a stretch of days (docs/prices-ahead.md, "Prices that end by themselves"): a set kept with a
last day, and the set the hub keeps by itself as that one starts, of the prices that come back the day after.

The rules first (`pos.menu.ahead`), then a hub that keeps its menu in memory, then the same on PostgreSQL,
where the start and the end are saves in the menu's own log. What a set is without a last day is in
`tests/menu/test_prices_ahead.py` and `tests/menu/test_prices_ahead_api.py`; the columns of migration 11 are
in `tests/migrations/test_m011_prices_ahead_last_day.py`.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal as D
from typing import Any

import pytest

from pos.menu import ahead
from pos.menu.ahead import InMemory, Kept
from pos.menu.price_changes import saves
from pos.printing.prices import ahead_paper

from .test_price_changes import MORNING, menu
from .test_price_changes import size as logged
from .test_prices_ahead import NEW_YEAR, SAVED, TODAY, kept, option, refused, size
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    EASTERN,
    EVENING,
    QUART,
    ROLL,
    Hub,
    a_set,
    needs_database,
    refusal,
    rows,
    stored,  # noqa: F401  (a fixture)
)

EVE = date(2026, 12, 31)
LAST = date(2027, 1, 1)
AFTER = date(2027, 1, 2)
"""New Year's Eve, the last day of its prices, and the day the prices from before come back."""


def stretch(number: int = 1, *prices: dict[str, object], first: date = EVE, last: date = LAST) -> Kept:
    """A set kept for the days from `first` to `last`: the quart at 32.00 where nothing else is asked."""
    return replace(kept(number, first, *(prices or (size("GTC:quart", "32.00"),))), last=last)


def coming_back(number: int = 2, *prices: dict[str, object], day: date = AFTER, of: date = EVE) -> Kept:
    """A set of prices that come back on `day`, after the prices kept for `of`."""
    return replace(kept(number, day, *(prices or (size("GTC:quart", "20.00"),))), back_from=of)


def change(one: Kept, **asked: Any) -> tuple[date, list[dict[str, Any]], dict[str, Any] | None]:
    return ahead.changed(one, menu(), TODAY, **asked)


# --- the last day ------------------------------------------------------------------------------------------------


def test_a_last_day_is_the_first_day_or_one_after_it():
    assert ahead.last_asked("2026-12-31", EVE, TODAY) == EVE  # one night
    assert ahead.last_asked("2027-01-01", EVE, TODAY) == LAST


def test_a_last_day_before_the_first_is_refused_and_the_words_say_why():
    with refused("bad_day") as err:
        ahead.last_asked("2026-12-30", EVE, TODAY)
    assert err.value.message == "Pick a last day that is not before the day the prices start."


def test_a_last_day_is_a_year_ahead_at_the_most():
    assert ahead.last_asked("2027-12-12", EVE, TODAY) == date(2027, 12, 12)  # 366 days on from today
    with refused("bad_day") as err:
        ahead.last_asked("2027-12-13", EVE, TODAY)
    assert err.value.message == "Pick a last day within a year from now."


@pytest.mark.parametrize("day", ["", "soon", "none", "2027-13-01", "01/01/2027", None, 20270101, ["2027-01-01"]])
def test_what_is_no_last_day_is_refused(day: object):
    with refused("bad_day") as err:
        ahead.last_asked(day, EVE, TODAY)
    assert err.value.message == "Pick the last day of these prices."


# --- what comes back ---------------------------------------------------------------------------------------------


def test_what_comes_back_is_what_the_menu_has_for_each_price_in_the_order_they_were_kept():
    one = kept(1, EVE, size("GTC:quart", "32.00"), option("addons:shrimp", "5.00"), size("WINGS:6pc", "9.00"))
    assert ahead.before(menu(), one.prices) == [
        {"kind": "size", "id": "GTC:quart", "price": "27.45", "names": {"en": "Quart"}},
        {"kind": "option", "id": "addons:shrimp", "price": "3.50", "names": {"en": "Extra shrimp"}},
        {"kind": "size", "id": "WINGS:6pc", "price": "10.95", "names": {"en": "6 pieces"}},
    ]


def test_what_comes_back_is_the_menu_s_of_the_start_not_of_the_day_the_prices_were_kept():
    one = kept(1, EVE, size("GTC:quart", "32.00"), size("WINGS:6pc", "12.00"))
    defs = menu()  # by the start somebody saved another price for the quart by hand, and renamed it
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], base_price=D("28"), names={"en": "Large"})
    assert [(row["id"], row["price"], row["names"]) for row in ahead.before(defs, one.prices)] == [
        ("GTC:quart", "28.00", {"en": "Large"}),
        ("WINGS:6pc", "10.95", {"en": "6 pieces"}),
    ]


def test_nothing_comes_back_for_what_the_start_does_not_change():
    one = kept(
        1,
        EVE,
        size("GTC:quart", "32.00"),
        size("CRAB:regular", "9.95"),
        option("addons:shrimp", "5.00"),
        option("rice:fried", "3.00"),
    )
    defs = menu()
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], base_price=D("32.00"))  # it has that price
    del defs.variants["CRAB:regular"]  # gone from the menu
    defs.options["addons:shrimp"] = replace(defs.options["addons:shrimp"], price_mode="free")  # nobody is charged it
    assert [(row["id"], row["price"]) for row in ahead.before(defs, one.prices)] == [("rice:fried", "2.50")]
    del defs.options["rice:fried"]
    assert ahead.before(defs, one.prices) == []


def test_a_row_that_reads_as_no_price_brings_nothing_back():
    wrong = [
        {"kind": "size", "id": "GTC:quart", "price": "a lot"},
        {"kind": "size", "id": "GTC:quart"},
        {"kind": "dish", "id": "GTC:quart", "price": "1.00"},
        {"kind": "size", "id": 7, "price": "1.00"},
    ]
    assert ahead.before(menu(), wrong) == []


def test_the_start_and_then_what_comes_back_leave_the_menu_as_it_was():
    defs = menu()
    one = kept(1, EVE, size("GTC:quart", "32.00"), option("addons:shrimp", "5.00"), size("WINGS:6pc", "9.00"))
    back = ahead.before(defs, one.prices)
    during = ahead.applied(defs, one.prices)
    after = ahead.applied(during, back)
    assert (during.variants["GTC:quart"].base_price, during.options["addons:shrimp"].price) == (D("32.00"), D("5.00"))
    assert during.variants != defs.variants
    assert (after.variants, after.options) == (defs.variants, defs.options)
    # and what comes back is weighed against the menu like any prices: none of it is the menu's of the stretch
    assert ahead.before(during, back) == [
        {**row, "price": price} for row, price in zip(back, ["32.00", "5.00", "9.00"], strict=True)
    ]


# --- a last day, changed -------------------------------------------------------------------------------------------


def test_a_set_that_waits_is_given_a_last_day_and_the_change_says_so():
    one = kept(1, EVE, size("GTC:quart", "32.00"))
    day, prices, entry = change(one, last="2027-01-01")
    assert (day, prices) == (EVE, [dict(price) for price in one.prices])
    assert entry == {"last": {"was": None, "now": "2027-01-01"}}
    assert ahead.last_after(one, entry) == LAST


def test_a_last_day_is_moved_and_is_dropped():
    one = stretch()
    _, _, moved = change(one, last="2027-01-03")
    assert moved == {"last": {"was": "2027-01-01", "now": "2027-01-03"}}
    assert ahead.last_after(one, moved) == date(2027, 1, 3)
    _, _, dropped = change(one, last=ahead.NO_LAST)
    assert dropped == {"last": {"was": "2027-01-01", "now": None}} and ahead.last_after(one, dropped) is None
    assert ahead.NO_LAST == "none"  # what the app sends


def test_the_last_day_a_set_has_already_changes_nothing():
    assert change(stretch(), last="2027-01-01")[2] is None
    assert change(kept(1, EVE, size("GTC:quart", "32.00")), last=ahead.NO_LAST)[2] is None
    assert change(stretch())[2] is None  # nothing asked for: the last day stays as well


def test_a_change_that_names_no_last_day_leaves_the_one_the_set_has():
    one = stretch()
    _, _, entry = change(one, prices=[size("GTC:quart", "33.00")])
    assert entry is not None and "last" not in entry and ahead.last_after(one, entry) == LAST
    day, _, entry = change(one, day="2026-12-30")
    assert day == date(2026, 12, 30) and entry == {"day": {"was": "2026-12-31", "now": "2026-12-30"}}
    assert ahead.last_after(one, entry) == LAST
    # and a set with none has none after a change of something else
    plain = kept(1, EVE, size("GTC:quart", "32.00"))
    assert ahead.last_after(plain, {"day": {"was": "2026-12-31", "now": "2026-12-30"}}) is None


def test_a_last_day_before_the_day_is_refused_in_a_change():
    with refused("bad_day") as err:
        change(stretch(), last="2026-12-30")
    assert err.value.message == "Pick a last day that is not before the day the prices start."
    assert change(stretch(), last="2026-12-31")[2] == {"last": {"was": "2027-01-01", "now": "2026-12-31"}}


def test_a_set_is_not_moved_past_its_last_day_and_the_words_say_what_to_do():
    with refused("bad_day") as err:
        change(stretch(), day="2027-01-02")
    assert err.value.message == (
        "These prices have a last day, January 1, 2027: pick a day on or before it, or change the last day first."
    )
    assert change(stretch(), day="2027-01-01")[0] == LAST  # up to the last day itself it is moved


def test_the_day_and_the_last_day_are_moved_in_one_change():
    day, _, entry = change(stretch(), day="2027-02-13", last="2027-02-14")
    assert day == date(2027, 2, 13)
    assert entry == {
        "day": {"was": "2026-12-31", "now": "2027-02-13"},
        "last": {"was": "2027-01-01", "now": "2027-02-14"},
    }
    # the last day is held against the day asked for, not the one the set had
    with refused("bad_day") as err:
        change(stretch(), day="2027-02-13", last="2027-01-05")
    assert err.value.message == "Pick a last day that is not before the day the prices start."
    # and a set whose end is dropped in the same change is moved wherever a set may be
    day, _, entry = change(stretch(), day="2027-02-13", last=ahead.NO_LAST)
    assert day == date(2027, 2, 13) and entry is not None and entry["last"] == {"was": "2027-01-01", "now": None}


@pytest.mark.parametrize("last", ["", "soon", "2027-13-01", 20270101, ["2027-01-01"]])
def test_what_is_no_last_day_is_refused_in_a_change(last: object):
    with refused("bad_day") as err:
        change(stretch(), last=last)
    assert err.value.message == "Pick the last day of these prices."


def test_a_last_day_and_prices_changed_at_once_are_one_change_and_a_refusal_of_one_part_changes_nothing():
    one = stretch(1, size("GTC:quart", "32.00"), size("WINGS:6pc", "12.00"))
    _, prices, entry = change(one, last="2027-01-02", prices=[size("WINGS:6pc", "12.50")])
    assert [(row["id"], row["price"]) for row in prices] == [("GTC:quart", "32.00"), ("WINGS:6pc", "12.50")]
    assert entry == {
        "last": {"was": "2027-01-01", "now": "2027-01-02"},
        "prices": [{"kind": "size", "id": "WINGS:6pc", "was": "12.00", "now": "12.50"}],
    }
    with refused("bad_price"):
        change(one, last="2027-01-02", prices=[size("CRAB:regular", "9.95")])
    with refused("bad_day"):
        change(one, last="2026-12-01", prices=[size("WINGS:6pc", "12.50")])


def test_prices_that_come_back_have_no_last_day_of_their_own():
    back = coming_back()
    with refused("bad_day") as err:
        change(back, last="2027-01-05")
    assert err.value.message == "These are prices that come back: they have no last day of their own."
    assert change(back, last=ahead.NO_LAST)[2] is None  # and none to drop


def test_the_day_and_the_prices_of_what_comes_back_are_changed_as_any_set_s():
    back = coming_back(2, size("GTC:quart", "20.00"), size("WINGS:6pc", "9.00"))
    day, prices, entry = change(back, day="2027-01-04", prices=[size("GTC:quart", "21.00"), size("WINGS:6pc", None)])
    assert day == date(2027, 1, 4) and [(row["id"], row["price"]) for row in prices] == [("GTC:quart", "21.00")]
    assert entry == {
        "day": {"was": "2027-01-02", "now": "2027-01-04"},
        "prices": [
            {"kind": "size", "id": "GTC:quart", "was": "20.00", "now": "21.00"},
            {"kind": "size", "id": "WINGS:6pc", "was": "9.00", "now": None},
        ],
    }
    assert ahead.last_after(back, entry) is None


# --- the list ----------------------------------------------------------------------------------------------------


def test_a_set_says_its_last_day_and_prices_that_come_back_say_what_they_end():
    sets = [kept(1, NEW_YEAR, size("WINGS:6pc", "12.00")), stretch(2), coming_back(3, size("CRAB:regular", "9.00"))]
    listed = ahead.listed(sets, menu())
    assert [(one["id"], one["day"], one["last"], one["back_from"]) for one in listed] == [
        (1, "2027-01-01", None, None),
        (2, "2026-12-31", "2027-01-01", None),
        (3, "2027-01-02", None, "2026-12-31"),
    ]
    # what comes back is weighed against the menu as it stands, like every set: the crab goes down
    assert (listed[2]["up"], listed[2]["down"]) == (0, 1)
    assert [(line["was"], line["now"]) for line in listed[2]["sizes"]] == [("9.25", "9.00")]


def test_a_size_that_comes_back_waits_and_is_held_for_one_new_price_at_a_time():
    back = coming_back(2, size("GTC:quart", "20.00"))
    with refused("already_waits") as err:
        ahead.free_of(ahead.asked(menu(), [size("GTC:quart", "30.00")]), [back], menu(), TODAY)
    assert err.value.message == (
        "General Tso's Chicken, Quart already has a new price that waits for January 2, 2027. "
        "Take those prices back first, then keep these."
    )


# --- kept in memory ----------------------------------------------------------------------------------------------


def nothing(waiting: Any) -> None:
    """Nothing is held against the sets that wait."""


def test_in_memory_a_set_keeps_its_last_day_and_one_kept_without_has_none():
    held = InMemory()
    asked = ahead.asked(menu(), [size("GTC:quart", "32.00")])
    one = held.ahead_keep(EVE, "Mike (s3)", asked, SAVED, nothing, last=LAST)
    other = held.ahead_keep(NEW_YEAR, "Mike (s3)", asked, SAVED, nothing)
    assert (one.last, one.back_from, other.last, other.back_from) == (LAST, None, None, None)
    assert held.ahead_waiting() == [one, other]


def test_in_memory_the_start_of_a_stretch_keeps_what_comes_back_for_the_day_after_the_last():
    held = InMemory()
    asked = ahead.asked(menu(), [size("GTC:quart", "32.00"), option("addons:shrimp", "5.00")])
    one = held.ahead_keep(EVE, "Mike (s3)", asked, SAVED, nothing, last=LAST)
    back = ahead.before(menu(), one.prices)
    at = datetime(2026, 12, 31, 9, 0, tzinfo=UTC)
    held.ahead_started(one.id, at, 12, back)
    (ends,) = held.ahead_waiting()
    assert ends == Kept(2, AFTER, SAVED, "Mike (s3)", tuple(back), back_from=EVE)
    assert (ends.last, ends.changes) == (None, ()) and ends.id != one.id
    assert held.ahead_due(LAST) == [] and held.ahead_due(AFTER) == [ends]
    # started in its turn it leaves nothing behind: it has no last day
    held.ahead_started(ends.id, at + timedelta(days=2), 13, ahead.before(menu(), ends.prices))
    assert held.ahead_waiting() == []


def test_in_memory_a_start_that_changes_nothing_or_has_no_last_day_keeps_nothing():
    held = InMemory()
    asked = ahead.asked(menu(), [size("GTC:quart", "32.00")])
    ends, stays = (
        held.ahead_keep(EVE, "Mike (s3)", asked, SAVED, nothing, last=LAST),
        held.ahead_keep(EVE, "Mike (s3)", asked, SAVED, nothing),
    )
    held.ahead_started(ends.id, SAVED, None, [])  # the menu had those prices already
    held.ahead_started(stays.id, SAVED, 12, ahead.before(menu(), stays.prices))  # no last day: they stay
    assert held.ahead_waiting() == []


def test_in_memory_a_set_that_waits_no_longer_keeps_nothing_when_it_is_said_to_have_started():
    held = InMemory()
    one = held.ahead_keep(
        EVE, "Mike (s3)", ahead.asked(menu(), [size("GTC:quart", "32.00")]), SAVED, nothing, last=LAST
    )
    assert held.ahead_back(one.id, "Mike (s3)", SAVED) == ahead.BACK
    held.ahead_started(one.id, SAVED, 12, ahead.before(menu(), one.prices))
    held.ahead_started(99, SAVED, 12, ahead.before(menu(), one.prices))
    assert held.ahead_waiting() == []


def test_in_memory_a_last_day_is_changed_and_the_change_is_written_down():
    held = InMemory()
    one = held.ahead_keep(EVE, "Mike (s3)", ahead.asked(menu(), [size("GTC:quart", "32.00")]), SAVED, nothing)
    at = datetime(2026, 12, 20, 21, 30, tzinfo=UTC)
    given = held.ahead_change(one.id, "Holly (s4)", at, lambda kept: change(kept, last="2027-01-01"))
    assert isinstance(given, Kept) and (given.day, given.last) == (EVE, LAST)
    assert given.changes == ({"at": at.isoformat(), "by": "Holly (s4)", "last": {"was": None, "now": "2027-01-01"}},)
    moved = held.ahead_change(one.id, "Mike (s3)", at, lambda kept: change(kept, day="2026-12-30"))
    assert isinstance(moved, Kept) and (moved.day, moved.last) == (date(2026, 12, 30), LAST)  # the last day stays
    dropped = held.ahead_change(one.id, "Mike (s3)", at, lambda kept: change(kept, last=ahead.NO_LAST))
    assert isinstance(dropped, Kept) and dropped.last is None and len(dropped.changes) == 3
    assert held.ahead_waiting() == [dropped]


# --- on a hub: keeping -------------------------------------------------------------------------------------------

NEW_YEARS_EVE = "2026-12-31"
THE_FIRST = "2027-01-01"
THE_SECOND = "2027-01-02"

EVE_DAWN = datetime(2026, 12, 31, 4, 0, tzinfo=EASTERN)
"""When the service of New Year's Eve begins, and with it the prices kept for that day."""

SECOND_DAWN = datetime(2027, 1, 2, 4, 0, tzinfo=EASTERN)
"""When the service of January 2 begins: the day after the last, when the prices from before come back."""


def held_for_the_holiday(h: Hub, *prices: dict[str, Any], **more: Any) -> dict[str, Any]:
    """Prices kept for New Year's Eve and New Year's Day: the quart and the brown rice where none are named."""
    return h.kept(NEW_YEARS_EVE, *(prices or (QUART, BROWN)), last=THE_FIRST, **more)


def test_prices_are_kept_with_a_last_day_and_the_menu_rings_as_it_did():
    h = Hub()
    revision = h.menu.revision
    kept_ = held_for_the_holiday(h)
    assert (kept_["day"], kept_["last"], kept_["back_from"]) == (NEW_YEARS_EVE, THE_FIRST, None)
    assert (kept_["by"], kept_["up"], kept_["down"]) == ("Mike", 2, 0)
    assert h.waiting() == [kept_] and h.menu.revision == revision and h.told == 0
    assert h.prices() == (D("24.95"), D("1.00")) and h.rings() == "25.95"
    # and a set kept as before has no last day
    plain = h.kept("2027-02-01", ROLL)
    assert (plain["last"], plain["back_from"]) == (None, None)


def test_a_stretch_may_be_one_day():
    h = Hub()
    kept_ = h.kept(NEW_YEARS_EVE, QUART, last=NEW_YEARS_EVE)
    assert (kept_["day"], kept_["last"]) == (NEW_YEARS_EVE, NEW_YEARS_EVE)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert (back["day"], back["back_from"]) == (THE_FIRST, NEW_YEARS_EVE) and h.prices()[0] == D("27.45")
    h.at = datetime(2027, 1, 1, 4, 0, tzinfo=EASTERN)
    assert h.prices()[0] == D("24.95") and h.waiting() == []


@pytest.mark.parametrize(
    ("last", "message"),
    [
        ("2026-12-30", "Pick a last day that is not before the day the prices start."),
        ("2027-12-13", "Pick a last day within a year from now."),
        ("soon", "Pick the last day of these prices."),
        ("none", "Pick the last day of these prices."),
        ("", "Pick the last day of these prices."),
    ],
)
def test_a_last_day_that_will_not_do_is_refused_and_nothing_is_kept(last: str, message: str):
    h = Hub()
    assert refusal(h.keep(NEW_YEARS_EVE, QUART, last=last)) == (422, "bad_day", message)
    assert h.waiting() == [] and h.heard == []


def test_a_last_day_longer_than_a_day_is_written_is_not_read():
    h = Hub()
    assert h.keep(NEW_YEARS_EVE, QUART, last="2027-01-01T00:00").status_code == 422
    kept_ = h.kept(NEW_YEARS_EVE, QUART)
    assert h.change(kept_["id"], last="2027-01-01T00:00").status_code == 422
    assert h.waiting() == [kept_]


# --- on a hub: the start and the end -----------------------------------------------------------------------------


def test_on_the_first_day_the_prices_start_and_the_prices_from_before_wait_for_the_day_after_the_last():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    h.at = EVE_DAWN - timedelta(seconds=1)
    assert h.rings() == "25.95" and h.waiting() == [kept_]
    h.at = EVE_DAWN
    assert h.rings() == "28.95" and h.prices() == (D("27.45"), D("1.50")) and h.told == 1
    (back,) = h.waiting()
    assert (back["day"], back["back_from"], back["last"]) == (THE_SECOND, NEW_YEARS_EVE, None)
    # it is his: kept in his name, as of when he kept the stretch, and nobody changed it
    assert (back["by"], back["saved_at"], back["changed_at"]) == ("Mike", EVENING.isoformat(), None)
    assert back["id"] != kept_["id"] and (back["up"], back["down"]) == (0, 2)
    (quart,) = back["sizes"]
    assert (quart["id"], quart["dish"], quart["was"], quart["now"]) == (
        "GTC:quart",
        "General Tso's Chicken",
        "27.45",
        "24.95",
    )
    assert [(line["id"], line["was"], line["now"]) for line in back["options"]] == [("rice:brown", "1.50", "1.00")]
    # the screens were told the menu moved; the list is another too, and a list that is up is told
    assert h.heard == ["prices_ahead", "menu"]


def test_through_the_last_day_the_prices_ring_and_the_day_after_the_prices_from_before_are_back():
    h = Hub()
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    assert h.rings() == "28.95"
    h.at = SECOND_DAWN - timedelta(seconds=1)  # late in the night of the first: still its service
    assert h.rings() == "28.95" and len(h.waiting()) == 1 and h.told == 1
    h.at = SECOND_DAWN
    assert h.rings() == "25.95" and h.prices() == (D("24.95"), D("1.00"))
    assert h.waiting() == [] and h.told == 2
    # and nothing more happens after it
    h.at = SECOND_DAWN + timedelta(days=30)
    assert h.rings() == "25.95" and h.waiting() == [] and h.told == 2


def test_what_comes_back_is_what_the_menu_had_when_the_prices_started():
    """A price saved by hand between the keeping and the start is the price from before: it comes back."""
    h = Hub()
    held_for_the_holiday(h)
    by_hand = ahead.copy_of(h.menu.defs)
    by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D("25.95"))
    h.menu.save(by_hand, actor="Mike (s3)")
    h.at = EVE_DAWN
    assert h.prices() == (D("27.45"), D("1.50"))
    assert [(line["was"], line["now"]) for line in h.waiting()[0]["sizes"]] == [("27.45", "25.95")]
    h.at = SECOND_DAWN
    assert h.prices() == (D("25.95"), D("1.00"))


def test_at_the_end_what_comes_back_replaces_whatever_the_menu_has_then():
    """A price saved by hand during the stretch is replaced at its end, as a start replaces what is there;
    the list says so all the while (`was` is the menu's of now)."""
    h = Hub()
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    assert h.prices()[0] == D("27.45")
    by_hand = ahead.copy_of(h.menu.defs)
    by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D("30.00"))
    h.menu.save(by_hand, actor="Mike (s3)")
    assert [(line["was"], line["now"]) for line in h.waiting()[0]["sizes"]] == [("30.00", "24.95")]
    h.at = SECOND_DAWN
    assert h.prices() == (D("24.95"), D("1.00"))


def test_taken_back_during_the_stretch_the_prices_stay():
    h = Hub()
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    answer = h.back(back["id"])
    assert answer.status_code == 200 and answer.json() == {"taken_back": back["id"], "waiting": []}
    h.at = SECOND_DAWN + timedelta(days=3)
    assert h.prices() == (D("27.45"), D("1.50")) and h.rings() == "28.95" and h.told == 1


def test_taken_back_before_it_starts_a_stretch_neither_starts_nor_ends():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    assert h.back(kept_["id"]).status_code == 200
    h.at = SECOND_DAWN
    assert h.prices() == (D("24.95"), D("1.00")) and h.waiting() == [] and h.told == 0


def test_a_hub_that_was_off_for_the_whole_stretch_starts_and_ends_it_in_order():
    h = Hub()
    held_for_the_holiday(h)
    h.kept(THE_FIRST, ROLL)  # and a set with no end, for a day inside the stretch
    h.at = SECOND_DAWN + timedelta(days=2)
    assert h.prices() == (D("24.95"), D("1.00")) and h.waiting() == []
    assert h.menu.defs.variants["EGGROLL:regular"].base_price == D("3.95")
    assert h.told == 3  # the start, the egg roll's day, the end: each a save of its own


def test_a_start_that_changes_nothing_leaves_nothing_to_come_back():
    h = Hub()
    held_for_the_holiday(h)
    by_hand = ahead.copy_of(h.menu.defs)  # by the first day the menu has those very prices, saved by hand
    by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D("27.45"))
    by_hand.options["rice:brown"] = replace(by_hand.options["rice:brown"], price=D("1.50"))
    h.menu.save(by_hand, actor="Mike (s3)")
    h.at = EVE_DAWN
    assert h.waiting() == [] and h.prices() == (D("27.45"), D("1.50"))
    told = h.told
    h.at = SECOND_DAWN
    assert h.prices() == (D("27.45"), D("1.50")) and h.told == told


def test_only_what_the_start_changed_comes_back():
    h = Hub()
    held_for_the_holiday(h, QUART, BROWN, ROLL)
    by_hand = ahead.copy_of(h.menu.defs)
    by_hand.options["rice:brown"] = replace(by_hand.options["rice:brown"], price=D("1.50"))  # the menu has it
    del by_hand.variants["EGGROLL:regular"]  # and the egg roll is gone from it
    by_hand.entries = [entry for entry in by_hand.entries if entry.item != "EGGROLL"]
    h.menu.save(by_hand, actor="Mike (s3)")
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert [line["id"] for line in back["sizes"]] == ["GTC:quart"] and back["options"] == []
    h.at = SECOND_DAWN
    assert h.prices() == (D("24.95"), D("1.50"))  # the rice was not the stretch's to put back


def test_a_size_of_a_stretch_is_held_until_the_end_has_run():
    h = Hub()
    held_for_the_holiday(h)
    waits = refusal(h.keep("2027-02-01", QUART))
    assert waits[:2] == (409, "already_waits") and "waits for December 31." in waits[2]
    h.at = EVE_DAWN
    again = refusal(h.keep("2027-02-01", {**QUART, "price": "29.95"}))
    assert again == (
        409,
        "already_waits",
        "General Tso's Chicken, Quart already has a new price that waits for January 2, 2027. "
        "Take those prices back first, then keep these.",
    )
    assert h.keep("2027-02-01", ROLL).status_code == 201  # what the stretch does not hold is free
    h.at = SECOND_DAWN
    assert h.keep("2027-03-01", {**QUART, "price": "29.95"}).status_code == 201


# --- on a hub: changing ------------------------------------------------------------------------------------------


def test_a_set_that_waits_is_given_a_last_day_which_is_moved_and_dropped():
    h = Hub()
    kept_ = h.kept(NEW_YEARS_EVE, QUART)
    given = h.changed(kept_["id"], last=THE_FIRST)
    assert (given["day"], given["last"], given["changed_by"]) == (NEW_YEARS_EVE, THE_FIRST, "Mike")
    assert h.waiting() == [given]
    moved = h.changed(kept_["id"], last=THE_SECOND)
    assert moved["last"] == THE_SECOND
    same = h.changed(kept_["id"], last=THE_SECOND)
    assert same == moved  # what changes nothing is answered as done
    dropped = h.changed(kept_["id"], last="none")
    assert (dropped["day"], dropped["last"]) == (NEW_YEARS_EVE, None)
    h.at = EVE_DAWN
    assert h.prices()[0] == D("27.45") and h.waiting() == []  # no last day: nothing comes back


def test_the_last_day_as_it_stands_at_the_start_is_the_one_that_counts():
    h = Hub()
    kept_ = held_for_the_holiday(h, QUART)
    h.changed(kept_["id"], last="2027-01-03")
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert (back["day"], back["back_from"]) == ("2027-01-04", NEW_YEARS_EVE)


def test_a_change_of_the_day_or_a_price_leaves_the_last_day():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    moved = h.changed(kept_["id"], {**QUART, "price": "27.95"}, day="2026-12-30")
    assert (moved["day"], moved["last"]) == ("2026-12-30", THE_FIRST)
    h.at = datetime(2026, 12, 30, 4, 0, tzinfo=EASTERN)
    (back,) = h.waiting()
    assert (back["day"], back["back_from"]) == (THE_SECOND, "2026-12-30") and h.prices()[0] == D("27.95")


def test_a_set_is_not_moved_past_its_last_day_and_a_last_day_not_before_the_day():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    assert refusal(h.change(kept_["id"], day=THE_SECOND)) == (
        422,
        "bad_day",
        "These prices have a last day, January 1, 2027: pick a day on or before it, or change the last day first.",
    )
    assert refusal(h.change(kept_["id"], last="2026-12-30")) == (
        422,
        "bad_day",
        "Pick a last day that is not before the day the prices start.",
    )
    assert h.waiting() == [kept_]
    both = h.changed(kept_["id"], day="2027-02-13", last="2027-02-14")  # the two together are in order
    assert (both["day"], both["last"]) == ("2027-02-13", "2027-02-14")


def test_what_comes_back_is_changed_like_any_set_but_has_no_last_day():
    h = Hub()
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert refusal(h.change(back["id"], last="2027-01-05")) == (
        422,
        "bad_day",
        "These are prices that come back: they have no last day of their own.",
    )
    # a day later, another price for the quart, and the rice stays at the price of the stretch
    after = h.changed(back["id"], {**QUART, "price": "25.45"}, {**BROWN, "price": None}, day="2027-01-04")
    assert (after["day"], after["back_from"], after["changed_by"]) == ("2027-01-04", NEW_YEARS_EVE, "Mike")
    assert [(line["was"], line["now"]) for line in after["sizes"]] == [("27.45", "25.45")] and after["options"] == []
    h.at = SECOND_DAWN + timedelta(days=1)
    assert h.prices() == (D("27.45"), D("1.50"))  # January 3: not yet
    h.at = SECOND_DAWN + timedelta(days=2)
    assert h.prices() == (D("25.45"), D("1.50")) and h.waiting() == []


def test_the_price_of_the_stretch_typed_into_what_comes_back_takes_it_out():
    """What the menu has already is no new price: that one stays, and the rest comes back."""
    h = Hub()
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    after = h.changed(back["id"], {**QUART, "price": "27.45"})
    assert after["sizes"] == [] and [line["id"] for line in after["options"]] == ["rice:brown"]
    h.at = SECOND_DAWN
    assert h.prices() == (D("27.45"), D("1.00"))


# --- on paper ----------------------------------------------------------------------------------------------------


def test_the_paper_of_a_set_with_a_last_day_says_it_and_that_the_prices_from_before_come_back():
    paper = ahead_paper(
        a_set(day="2026-12-31", last="2027-01-01"), at=datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN), by="Holly"
    )
    assert (paper.title, paper.day) == ("PRICES TO START", "Thursday, December 31, 2026")
    assert paper.notes == (
        "The prices start that day by themselves",
        "Last day: Friday, January 1, 2027",
        "After it the prices from before come back",
        "Kept December 11 at 10:30 PM by Mike",
        "1 price goes up",
        "Printed December 20 at 4:30 PM by Holly",
    )
    # a set with none is the paper it was, whether the hub says so or is too old to
    assert len(ahead_paper(a_set(last=None, back_from=None)).notes) == 4 and len(ahead_paper(a_set()).notes) == 4


def test_the_paper_of_prices_that_come_back_says_so_under_a_title_of_its_own():
    back = a_set(day="2027-01-02", back_from="2026-12-31", last=None, up=0, down=1)
    paper = ahead_paper(back, at=datetime(2026, 12, 31, 16, 30, tzinfo=EASTERN))
    assert (paper.title, paper.sort, paper.day) == ("PRICES TO COME BACK", "prices", "Saturday, January 2, 2027")
    assert paper.notes == (
        "The prices from before come back that day",
        "They end the prices of December 31",
        "Kept December 11 at 10:30 PM by Mike",
        "1 price goes down",
        "Printed December 31 at 4:30 PM",
    )
    changed = ahead_paper({**back, "changed_at": "2026-12-31T21:30:00+00:00", "changed_by": "Holly"})
    assert changed.notes[2:4] == ("Kept December 11 at 10:30 PM by Mike", "Changed December 31 at 4:30 PM by Holly")


def test_no_line_of_either_paper_is_wider_than_the_narrowest_printer_prints():
    """42 columns: what a line of the bill printer's ordinary type holds at the least."""
    longest = a_set(day="2027-09-29", last="2027-09-29")  # a Wednesday in September: the longest day to write
    back = a_set(day="2027-09-30", back_from="2027-09-29")
    for paper in (ahead_paper(longest), ahead_paper(back)):
        assert [note for note in paper.notes[:3] if len(note) > 42] == []


def test_a_stretch_and_what_comes_back_print_where_the_bills_print():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    text = h.paper(h.print(kept_["id"]).json()["job_id"])
    assert text[:5] == [
        "PRICES TO START",
        "Thursday, December 31, 2026",
        "The prices start that day by themselves",
        "Last day: Friday, January 1, 2027",
        "After it the prices from before come back",
    ]
    h.at = EVE_DAWN
    (back,) = h.waiting()
    text = h.paper(h.print(back["id"]).json()["job_id"])
    assert text[:6] == [
        "PRICES TO COME BACK",
        "Saturday, January 2, 2027",
        "The prices from before come back that day",
        "They end the prices of December 31",
        "Kept December 11 at 7:00 PM by Mike",
        "2 prices go down",
    ]
    (quart,) = [line for line in text if line.startswith("General Tso's Chicken, Quart")]
    assert quart.endswith("27.45 to 24.95")


# --- the prices that changed ---------------------------------------------------------------------------------------


def test_a_save_that_put_prices_back_says_the_day_its_stretch_began():
    later = MORNING + timedelta(days=2)
    made = saves(
        [
            logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
            logged(21, later, "WINGS", "6pc", "6 pieces", "10.95", "9.95"),
            logged(30, later + timedelta(days=1), "EGGROLL", "regular", "Regular", "5.45", "5.5"),
        ],
        menu(),
        ahead={12: SAVED, 21: SAVED},
        back={21: EVE, 30: EVE},
    )
    assert [(save["save"], save["ahead"] is not None, save["ahead_back_from"]) for save in made] == [
        (30, False, None),  # no start at all: that it ended something means nothing
        (21, True, "2026-12-31"),
        (12, True, None),  # the start of the stretch itself
    ]
    # and where nobody says which saves put prices back, none did
    assert [save["ahead_back_from"] for save in saves([], menu(), ahead={}, back=None)] == []
    (plain,) = saves([logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95")], menu(), ahead={12: SAVED})
    assert plain["ahead_back_from"] is None


# --- on a database -----------------------------------------------------------------------------------------------


def revised(h: Hub, **prices: str) -> None:
    """A save by hand of these prices: `quart=` and `brown=`."""
    by_hand = ahead.copy_of(h.menu.defs)
    if "quart" in prices:
        by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D(prices["quart"]))
    if "brown" in prices:
        by_hand.options["rice:brown"] = replace(by_hand.options["rice:brown"], price=D(prices["brown"]))
    h.menu.save(by_hand, actor="Mike (s3)")


@needs_database
def test_on_a_database_a_stretch_is_kept_with_its_last_day_and_starts_with_its_end_waiting(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    assert (kept_["day"], kept_["last"], kept_["back_from"]) == (NEW_YEARS_EVE, THE_FIRST, None)
    (row,) = rows("SELECT * FROM prices_ahead")
    assert (row["starts_on"], row["ends_on"], row["back_of"], row["back_from"]) == (EVE, LAST, None, None)
    before = h.menu.revision
    h.at = EVE_DAWN
    assert h.prices() == (D("27.45"), D("1.50")) and h.rings() == "28.95"
    first, second = rows("SELECT * FROM prices_ahead ORDER BY id")
    assert first["started_at"] is not None and first["started_save"] == h.menu.revision
    # the end is a row like any other, which waits: his, as of when he kept the stretch
    assert (second["starts_on"], second["ends_on"], second["back_of"], second["back_from"]) == (
        AFTER,
        None,
        first["id"],
        EVE,
    )
    assert (second["saved_at"], second["saved_by"]) == (first["saved_at"], "Mike (s3)")
    assert (second["started_at"], second["back_at"], second["changes"]) == (None, None, [])
    assert [(one["kind"], one["id"], one["price"], one["names"]["en"]) for one in second["prices"]] == [
        ("size", "GTC:quart", "24.95", "Quart"),
        ("option", "rice:brown", "1.00", "Brown rice"),
    ]
    (back,) = h.waiting()
    assert (back["id"], back["day"], back["back_from"], back["by"]) == (second["id"], THE_SECOND, NEW_YEARS_EVE, "Mike")
    assert (back["up"], back["down"], back["saved_at"]) == (0, 2, kept_["saved_at"])
    # the end is a save in the menu's log, in his name, and "the prices that changed" says what it was
    middle = h.menu.revision
    h.at = SECOND_DAWN
    assert h.prices() == (D("24.95"), D("1.00")) and h.rings() == "25.95" and h.waiting() == []
    log = rows("SELECT * FROM audit_log WHERE id > %s ORDER BY id", middle)
    assert [(entry["actor"], entry["table_name"], entry["action"]) for entry in log] == [
        ("Mike (s3)", "item_variant", "update"),
        ("Mike (s3)", "modifier_option", "update"),
    ]
    ended, began = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert (ended["save"], ended["ahead_back_from"], ended["up"], ended["down"]) == (log[-1]["id"], "2026-12-31", 0, 2)
    assert (began["save"], began["ahead_back_from"], began["up"], began["down"]) == (middle, None, 2, 0)
    assert ended["ahead"] == began["ahead"] == first["saved_at"].isoformat() and ended["by"] == "Mike"
    assert middle > before and h.menu.store.ahead_backs() == {log[-1]["id"]: EVE}


@needs_database
def test_on_a_database_a_hub_that_was_off_for_the_whole_stretch_starts_and_ends_it_in_one_look(stored: Hub):  # noqa: F811
    h = stored
    held_for_the_holiday(h)
    before = h.menu.revision
    h.at = SECOND_DAWN + timedelta(days=2)
    assert h.prices() == (D("24.95"), D("1.00")) and h.waiting() == []
    log = rows("SELECT * FROM audit_log WHERE id > %s ORDER BY id", before)
    assert [(entry["after"]["code"], entry["before"] != entry["after"]) for entry in log] == [
        ("quart", True),
        ("brown", True),
        ("quart", True),
        ("brown", True),
    ]
    assert len({entry["at"] for entry in log}) == 2  # two saves: the start, then the end
    assert [row["started_save"] for row in rows("SELECT * FROM prices_ahead ORDER BY id")] == [
        log[1]["id"],
        log[3]["id"],
    ]


@needs_database
def test_on_a_database_what_comes_back_is_the_menu_of_the_start_read_under_its_lock(stored: Hub):  # noqa: F811
    h = stored
    held_for_the_holiday(h)
    revised(h, quart="25.95")  # between the keeping and the start
    h.at = EVE_DAWN
    assert h.prices() == (D("27.45"), D("1.50"))
    (back,) = rows("SELECT * FROM prices_ahead WHERE back_of IS NOT NULL")
    assert [(one["id"], one["price"]) for one in back["prices"]] == [("GTC:quart", "25.95"), ("rice:brown", "1.00")]
    revised(h, quart="30.00")  # and during the stretch: replaced at its end
    h.at = SECOND_DAWN
    assert h.prices() == (D("25.95"), D("1.00"))


@needs_database
def test_on_a_database_a_start_that_changes_nothing_keeps_no_end(stored: Hub):  # noqa: F811
    h = stored
    held_for_the_holiday(h)
    revised(h, quart="27.45", brown="1.50")
    h.at = EVE_DAWN
    assert h.waiting() == [] and h.prices() == (D("27.45"), D("1.50"))
    (row,) = rows("SELECT * FROM prices_ahead")
    assert row["started_at"] is not None and row["started_save"] is None


@needs_database
def test_on_a_database_only_what_the_start_changed_comes_back(stored: Hub):  # noqa: F811
    h = stored
    held_for_the_holiday(h)
    revised(h, brown="1.50")
    h.at = EVE_DAWN
    assert h.prices() == (D("27.45"), D("1.50"))
    (back,) = rows("SELECT * FROM prices_ahead WHERE back_of IS NOT NULL")
    assert [(one["id"], one["price"]) for one in back["prices"]] == [("GTC:quart", "24.95")]
    h.at = SECOND_DAWN
    assert h.prices() == (D("24.95"), D("1.50"))  # the rice was not the stretch's to put back


@needs_database
def test_on_a_database_taken_back_during_the_stretch_the_prices_stay_and_the_row_says_who(stored: Hub):  # noqa: F811
    h = stored
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert h.back(back["id"]).status_code == 200
    h.at = SECOND_DAWN + timedelta(days=1)
    assert h.prices() == (D("27.45"), D("1.50")) and h.waiting() == []
    (row,) = rows("SELECT * FROM prices_ahead WHERE back_of IS NOT NULL")
    assert (row["back_by"], row["started_at"]) == ("Mike (s3)", None) and row["back_at"] is not None
    (save,) = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert save["ahead_back_from"] is None and h.menu.store.ahead_backs() == {}


@needs_database
def test_on_a_database_a_last_day_is_changed_in_the_row_and_the_change_is_written_down(stored: Hub):  # noqa: F811
    h = stored
    kept_ = h.kept(NEW_YEARS_EVE, QUART)
    given = h.changed(kept_["id"], last=THE_FIRST)
    assert (given["day"], given["last"]) == (NEW_YEARS_EVE, THE_FIRST)
    (row,) = rows("SELECT * FROM prices_ahead")
    assert (row["starts_on"], row["ends_on"]) == (EVE, LAST)
    assert [{k: v for k, v in entry.items() if k != "at"} for entry in row["changes"]] == [
        {"by": "Mike (s3)", "last": {"was": None, "now": "2027-01-01"}}
    ]
    # a change of something else leaves it; one that changes nothing writes nothing
    h.changed(kept_["id"], day="2026-12-30")
    h.changed(kept_["id"], last=THE_FIRST)
    (row,) = rows("SELECT * FROM prices_ahead")
    assert (row["starts_on"], row["ends_on"], len(row["changes"])) == (date(2026, 12, 30), LAST, 2)
    assert refusal(h.change(kept_["id"], day=THE_SECOND))[:2] == (422, "bad_day")
    dropped = h.changed(kept_["id"], last="none")
    (row,) = rows("SELECT * FROM prices_ahead")
    assert dropped["last"] is None and row["ends_on"] is None and len(row["changes"]) == 3
    assert row["changes"][-1]["last"] == {"was": "2027-01-01", "now": None}


@needs_database
def test_on_a_database_what_comes_back_is_changed_and_started_like_any_set(stored: Hub):  # noqa: F811
    h = stored
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert refusal(h.change(back["id"], last="2027-01-05"))[:2] == (422, "bad_day")
    after = h.changed(back["id"], {**QUART, "price": "25.45"}, day="2027-01-04")
    assert (after["day"], after["back_from"]) == ("2027-01-04", NEW_YEARS_EVE)
    (row,) = rows("SELECT * FROM prices_ahead WHERE back_of IS NOT NULL")
    assert (row["starts_on"], row["ends_on"], row["back_from"]) == (date(2027, 1, 4), None, EVE)
    h.at = SECOND_DAWN + timedelta(days=1)
    assert h.prices() == (D("27.45"), D("1.50"))
    h.at = SECOND_DAWN + timedelta(days=2)
    assert h.prices() == (D("25.45"), D("1.00")) and h.waiting() == []
    assert len(rows("SELECT * FROM prices_ahead")) == 2  # the end of an end is nothing: no third set


@needs_database
def test_on_a_database_a_stretch_the_menu_cannot_take_keeps_no_end_until_it_starts(stored: Hub, caplog):  # noqa: F811
    """The start and its end are one transaction: a start the tables refuse leaves no prices to come back,
    and the one that then succeeds leaves them once."""
    import psycopg

    h = stored
    kept_ = held_for_the_holiday(h)
    with psycopg.connect(DSN) as conn:
        conn.execute("ALTER TABLE item_variant ADD CONSTRAINT under_27 CHECK (base_price < 27)")
    try:
        h.at = EVE_DAWN
        with caplog.at_level("ERROR", logger="pos.menu.service"):
            assert h.rings() == "25.95"
        assert [one["id"] for one in h.waiting()] == [kept_["id"]]
        assert len(rows("SELECT * FROM prices_ahead")) == 1
    finally:
        with psycopg.connect(DSN) as conn:
            conn.execute("ALTER TABLE item_variant DROP CONSTRAINT under_27")
    h.menu._ahead_after = 0.0  # a minute on
    assert h.rings() == "28.95"
    assert [(row["back_of"] is None, row["starts_on"]) for row in rows("SELECT * FROM prices_ahead ORDER BY id")] == [
        (True, EVE),
        (False, AFTER),
    ]


@needs_database
def test_on_a_database_two_hubs_that_look_at_once_keep_one_end(stored: Hub):  # noqa: F811
    from pos.menu.store import MenuStore

    h = stored
    held_for_the_holiday(h)
    second = MenuStore(DSN)
    try:
        started = [store.ahead_start(EVE, None, ahead.applied) for store in (second, h.menu.store, second)]
        assert [one is not None for one in started] == [True, False, False]
        assert [one.last for one in started if one is not None] == [LAST]
        (waits,) = second.ahead_waiting()
        assert (waits.day, waits.back_from, waits.last) == (AFTER, EVE, None)
    finally:
        second.close()
    assert len(rows("SELECT * FROM prices_ahead")) == 2
