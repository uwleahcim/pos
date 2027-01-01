"""Prices of a stretch of days, kept again (docs/prices-ahead.md, "Use holiday prices again"): the hub lists
the sets that were kept with a last day, started, and whose last day is over, each as what keeping it again
would do to the menu as it stands. Keeping one again is the call that keeps any prices for a day, sent with
the prices listed and the revision they were listed against: nothing here is a call of its own.

The rules first (`pos.menu.ahead.ran`), then what is kept in memory, then a hub that keeps its menu in
memory, then the same on PostgreSQL. What a stretch is, and how it starts and ends, is in
`tests/menu/test_prices_ahead_last_day.py`.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import date, datetime, timedelta
from decimal import Decimal as D
from typing import Any

from pos.menu import ahead
from pos.menu.ahead import InMemory
from pos.menu.priced import KINDS

from .test_price_changes import menu
from .test_prices_ahead import NEW_YEAR, SAVED, option, size
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    EASTERN,
    QUART,
    ROLL,
    TEA,
    Hub,
    needs_database,
    refusal,
    rows,
    stored,  # noqa: F401  (a fixture)
)
from .test_prices_ahead_last_day import (
    AFTER,
    EVE,
    EVE_DAWN,
    LAST,
    NEW_YEARS_EVE,
    SECOND_DAWN,
    THE_FIRST,
    THE_SECOND,
    held_for_the_holiday,
    stretch,
)

# --- the rule: what ran, said against the menu as it stands -------------------------------------------------------


def test_what_ran_is_said_like_a_set_that_waits_with_how_many_prices_it_had():
    one = stretch(4, size("GTC:quart", "32.00"), option("addons:shrimp", "5.00"), size("WINGS:6pc", "9.00"))
    (said,) = ahead.ran([one], menu())
    assert (said["id"], said["day"], said["last"], said["back_from"], said["by"]) == (
        4,
        "2026-12-31",
        "2027-01-01",
        None,
        "Mike",
    )
    # the menu's price of now, and the price of those days: what keeping it again would change
    assert [(line["id"], line["dish"], line["size"], line["was"], line["now"]) for line in said["sizes"]] == [
        ("WINGS:6pc", "Chicken Wings", "6 pieces", "10.95", "9.00"),
        ("GTC:quart", "General Tso's Chicken", "Quart", "27.45", "32.00"),
    ]
    assert [(line["id"], line["option"], line["was"], line["now"]) for line in said["options"]] == [
        ("addons:shrimp", "Extra shrimp", "3.50", "5.00")
    ]
    assert (said["up"], said["down"], said["of"]) == (2, 1, 3)
    # everything else of it is what the list of what waits says of a set
    assert {key: value for key, value in said.items() if key != "of"} == ahead.listed([one], menu())[0]


def test_what_is_gone_from_the_menu_or_at_that_price_already_is_left_out_and_still_counted():
    one = stretch(1, size("GTC:quart", "32.00"), size("WINGS:6pc", "9.00"), option("addons:shrimp", "5.00"))
    defs = menu()
    del defs.variants["WINGS:6pc"]  # off the menu since
    defs.options["addons:shrimp"] = replace(defs.options["addons:shrimp"], price=D("5.00"))  # typed by hand since
    (said,) = ahead.ran([one], defs)
    assert [line["id"] for line in said["sizes"]] == ["GTC:quart"] and said["options"] == []
    assert (said["up"], said["down"], said["of"]) == (1, 0, 3)


def test_a_stretch_of_which_nothing_is_left_is_listed_all_the_same_with_no_price():
    one = stretch(1, size("GTC:quart", "32.00"), size("WINGS:6pc", "9.00"))
    defs = menu()
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], base_price=D("32.00"))  # the menu's by now
    del defs.variants["WINGS:6pc"]
    (said,) = ahead.ran([one], defs)
    assert (said["id"], said["sizes"], said["options"], said["up"], said["down"], said["of"]) == (1, [], [], 0, 0, 2)


def test_stretches_are_said_in_the_order_given_each_with_its_own_count():
    later = stretch(7, size("GTC:quart", "32.00"), size("WINGS:6pc", "9.00"), first=date(2027, 2, 13))
    earlier = stretch(3, size("CRAB:regular", "11.00"))
    said = ahead.ran(iter([later, earlier]), menu())  # (whatever can be gone through once will do)
    assert [(one["id"], one["day"], one["of"], len(one["sizes"])) for one in said] == [
        (7, "2027-02-13", 2, 2),
        (3, "2026-12-31", 1, 1),
    ]
    assert ahead.ran([], menu()) == []


def test_the_latest_twelve_are_listed_at_the_most():
    assert ahead.RAN_MOST == 12


# --- kept in memory ----------------------------------------------------------------------------------------------


def nothing(waiting: Any) -> None:
    """Nothing is held against the sets that wait."""


def keeper(*sets: tuple[date, date | None, bool]) -> InMemory:
    """Sets of one price each, kept in this order: the day each starts, its last day or None, and whether
    it has started."""
    held = InMemory()
    asked = ahead.asked(menu(), [size("GTC:quart", "32.00")])
    for day, last, started in sets:
        one = held.ahead_keep(day, "Mike (s3)", asked, SAVED, nothing, last=last)
        if started:
            held.ahead_started(one.id, SAVED, 10 + one.id, ahead.before(menu(), one.prices))
    return held


def test_in_memory_a_stretch_ran_once_it_started_and_its_last_day_is_over():
    held = keeper((EVE, LAST, True))
    assert held.ahead_ran(EVE, 12) == []  # its first day
    assert held.ahead_ran(LAST, 12) == []  # its last day is not over while it is that day
    (one,) = held.ahead_ran(AFTER, 12)
    assert (one.id, one.day, one.last) == (1, EVE, LAST)
    assert held.ahead_ran(date(2028, 6, 1), 12) == [one]  # and stays what ran


def test_in_memory_what_waits_what_stays_and_what_came_back_did_not_run():
    held = keeper(
        (EVE, LAST, False),  # 1: a stretch that still waits (a hub that was off: nothing started)
        (NEW_YEAR, None, True),  # 2: a set kept with no last day: its prices stayed
        (EVE, EVE, True),  # 3: a stretch of one night, which ran; its start kept what comes back as 4
    )
    back = held.ahead_waiting()[-1]
    assert (back.id, back.day, back.back_from, back.last) == (4, NEW_YEAR, EVE, None)
    held.ahead_started(back.id, SAVED, 20, ahead.before(menu(), back.prices))  # the end of 3 ran too
    pint = ahead.asked(menu(), [size("GTC:pint", "9")])
    taken = held.ahead_keep(date(2026, 12, 20), "Mike (s3)", pint, SAVED, nothing, last=LAST)
    assert held.ahead_back(taken.id, "Mike (s3)", SAVED) == ahead.BACK  # 5: a stretch taken back before its day
    assert [one.id for one in held.ahead_ran(date(2027, 3, 1), 12)] == [3]


def test_in_memory_the_latest_stretch_is_first_and_no_more_than_asked_are_given():
    held = keeper(
        (date(2026, 11, 26), date(2026, 11, 26), True),
        (date(2027, 2, 13), date(2027, 2, 14), True),
        (EVE, LAST, True),
        (EVE, EVE, True),  # the same first day as the one before: the one kept later is first
    )
    today = date(2027, 3, 1)
    assert [(one.day, one.last) for one in held.ahead_ran(today, 12)] == [
        (date(2027, 2, 13), date(2027, 2, 14)),
        (EVE, EVE),
        (EVE, LAST),
        (date(2026, 11, 26), date(2026, 11, 26)),
    ]
    assert [one.last for one in held.ahead_ran(today, 2)] == [date(2027, 2, 14), EVE]
    assert held.ahead_ran(today, 0) == []
    # a stretch that is not over yet takes no place among them
    assert [one.last for one in held.ahead_ran(date(2027, 2, 14), 2)] == [EVE, LAST]


# --- on a hub: what is listed ------------------------------------------------------------------------------------

VALENTINES_EVE = "2027-02-13"
VALENTINES = "2027-02-14"
VALENTINES_DAWN = datetime(2027, 2, 13, 4, 0, tzinfo=EASTERN)
AFTER_VALENTINES = datetime(2027, 2, 15, 4, 0, tzinfo=EASTERN)
"""The next stretch the holiday prices are kept for, when its service begins, and when it is over."""


def read(h: Hub) -> dict[str, Any]:
    """What the screen of the prices that wait reads."""
    answer = h.c.get("/admin/menu/prices-ahead", headers=h.manager)
    assert answer.status_code == 200, answer.text
    return answer.json()


def ran(h: Hub) -> list[dict[str, Any]]:
    return read(h)["ran"]


def over(h: Hub, *prices: dict[str, Any]) -> dict[str, Any]:
    """Prices kept for New Year's Eve and New Year's Day that started and ended: the hub stands at the
    morning of January 2, the menu as it was before them."""
    kept_ = held_for_the_holiday(h, *prices)
    h.at = EVE_DAWN
    h.waiting()
    h.at = SECOND_DAWN
    h.waiting()
    return kept_


def as_listed(one: dict[str, Any]) -> list[dict[str, Any]]:
    """The prices of a listed stretch as a screen sends them to keep it again: every line it was shown."""
    return [
        *({"kind": "size", "id": line["id"], "price": line["now"]} for line in one["sizes"]),
        *({"kind": "option", "id": line["id"], "price": line["now"]} for line in one["options"]),
    ]


def by_hand(h: Hub, key: str, price: str) -> None:
    """Somebody types a price for a size in the menu editor and saves."""
    typed = ahead.copy_of(h.menu.defs)
    typed.variants[key] = replace(typed.variants[key], base_price=D(price))
    h.menu.save(typed, actor="Holly (s4)")


def test_a_hub_no_stretch_has_run_on_lists_none_and_says_the_revision_of_its_menu():
    h = Hub()
    assert read(h) == {"waiting": [], "ran": [], "revision": h.menu.revision, "kinds": list(KINDS)}
    waits = h.kept("2027-01-05", ROLL)
    assert read(h) == {"waiting": [waits], "ran": [], "revision": h.menu.revision, "kinds": list(KINDS)}


def test_a_stretch_is_listed_from_the_day_after_its_last_day_and_not_before():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    assert ran(h) == []  # it waits
    h.at = EVE_DAWN
    assert ran(h) == [] and h.rings() == "28.95"  # it runs
    h.at = SECOND_DAWN - timedelta(seconds=1)
    assert ran(h) == []  # late in the night of its last day: still that day's service
    h.at = SECOND_DAWN
    (one,) = ran(h)
    assert (one["id"], one["day"], one["last"]) == (kept_["id"], NEW_YEARS_EVE, THE_FIRST)
    h.at = SECOND_DAWN + timedelta(days=200)
    assert [again["id"] for again in ran(h)] == [kept_["id"]]


def test_a_stretch_that_ran_is_listed_as_what_keeping_it_again_would_do_to_the_menu_now():
    h = Hub()
    kept_ = over(h)
    answer = read(h)
    (one,) = answer["ran"]
    assert answer["waiting"] == [] and answer["revision"] == h.menu.revision
    assert one == {
        "id": kept_["id"],
        "day": NEW_YEARS_EVE,
        "last": THE_FIRST,
        "back_from": None,
        "name": None,
        "saved_at": kept_["saved_at"],
        "by": "Mike",
        "changed_at": None,
        "changed_by": None,
        "up": 2,
        "down": 0,
        "sizes": [
            {
                "id": "GTC:quart",
                "category": "Chef's Specials",
                "dish": "General Tso's Chicken",
                "size": "Quart",
                "was": "24.95",  # the menu now: the price from before came back
                "now": "27.45",  # the price of those days
            }
        ],
        "options": [
            {"id": "rice:brown", "group": "Choice of rice", "option": "Brown rice", "was": "1.00", "now": "1.50"}
        ],
        "of": 2,
    }
    assert h.prices() == (D("24.95"), D("1.00"))  # reading it changed no price


def test_a_hub_that_was_off_across_the_whole_stretch_lists_it_at_its_first_look():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    h.at = SECOND_DAWN + timedelta(days=2)
    answer = read(h)  # the start and the end both happen in this look, and then it is listed
    assert [one["id"] for one in answer["ran"]] == [kept_["id"]] and answer["waiting"] == []
    assert answer["revision"] == h.menu.revision and h.prices() == (D("24.95"), D("1.00"))
    assert [(line["was"], line["now"]) for line in answer["ran"][0]["sizes"]] == [("24.95", "27.45")]


def test_only_a_stretch_is_listed_never_prices_that_stayed_came_back_or_were_taken_back():
    h = Hub()
    h.kept("2026-12-20", ROLL)  # prices with no last day: they stay
    gone = h.kept("2026-12-22", TEA, last="2026-12-23")
    assert h.back(gone["id"]).status_code == 200  # a stretch taken back before its day: it never ran
    stretch_ = over(h)  # and one that ran, whose end (prices that came back) ran too
    assert h.prices() == (D("24.95"), D("1.00")) and h.menu.defs.variants["EGGROLL:regular"].base_price == D("3.95")
    assert [one["id"] for one in ran(h)] == [stretch_["id"]]


def test_a_price_typed_by_hand_since_is_what_the_list_says_the_menu_has():
    h = Hub()
    over(h)
    by_hand(h, "GTC:quart", "26.00")
    (one,) = ran(h)
    assert [(line["was"], line["now"]) for line in one["sizes"]] == [("26.00", "27.45")]
    by_hand(h, "GTC:quart", "29.00")  # above the price of those days: keeping it again would bring it down
    (one,) = ran(h)
    assert [(line["was"], line["now"]) for line in one["sizes"]] == [("29.00", "27.45")]
    assert (one["up"], one["down"], one["of"]) == (1, 1, 2)


def test_a_price_the_menu_has_already_and_a_dish_that_is_gone_are_not_listed_but_counted():
    h = Hub()
    over(h, QUART, BROWN, TEA)
    assert [len(one["sizes"]) + len(one["options"]) for one in ran(h)] == [3]
    by_hand(h, "GTC:quart", "27.45")  # the price of those days, typed by hand since
    without = ahead.copy_of(h.menu.defs)
    del without.variants["TEA:pot"]
    h.menu.save(without, actor="Mike (s3)")
    (one,) = ran(h)
    assert one["sizes"] == [] and [line["id"] for line in one["options"]] == ["rice:brown"]
    assert (one["up"], one["down"], one["of"]) == (1, 0, 3)


def test_a_stretch_whose_end_was_taken_back_is_listed_with_no_price_left_to_keep():
    """The holiday prices stayed, so keeping them again would change nothing: it ran, and says so."""
    h = Hub()
    kept_ = held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert h.back(back["id"]).status_code == 200
    h.at = SECOND_DAWN
    assert h.prices() == (D("27.45"), D("1.50"))
    (one,) = ran(h)
    assert (one["id"], one["sizes"], one["options"], one["up"], one["down"], one["of"]) == (
        kept_["id"],
        [],
        [],
        0,
        0,
        2,
    )


def test_the_latest_stretch_is_listed_first_and_no_more_than_the_latest_few(monkeypatch):
    h = Hub()
    h.kept("2026-12-15", TEA, last="2026-12-16")
    h.kept("2026-12-20", ROLL, last="2026-12-20")
    held_for_the_holiday(h)
    h.at = SECOND_DAWN  # all three started and ended on the way
    assert [(one["day"], one["last"]) for one in ran(h)] == [
        (NEW_YEARS_EVE, THE_FIRST),
        ("2026-12-20", "2026-12-20"),
        ("2026-12-15", "2026-12-16"),
    ]
    monkeypatch.setattr(ahead, "RAN_MOST", 2)
    assert [one["day"] for one in ran(h)] == [NEW_YEARS_EVE, "2026-12-20"]


def test_reading_what_ran_tells_no_screen_anything():
    h = Hub()
    over(h)
    told, heard = h.told, list(h.heard)
    assert len(ran(h)) == 1 and len(ran(h)) == 1
    assert (h.told, h.heard) == (told, heard)


# --- on a hub: keeping one again ---------------------------------------------------------------------------------


def test_a_stretch_is_kept_again_for_new_days_by_the_call_that_keeps_any_prices():
    h = Hub()
    first = over(h)
    answer = read(h)
    (one,) = answer["ran"]
    kept_ = h.kept(VALENTINES_EVE, *as_listed(one), last=VALENTINES, revision=answer["revision"])
    # a set of its own that waits: new days, the same dishes at the same holiday prices
    assert kept_["id"] != first["id"] and (kept_["day"], kept_["last"], kept_["back_from"]) == (
        VALENTINES_EVE,
        VALENTINES,
        None,
    )
    assert (kept_["sizes"], kept_["options"], kept_["up"], kept_["down"]) == (one["sizes"], one["options"], 2, 0)
    # nothing of the menu changed, and the stretch that ran is listed as before, beside the one that waits
    assert h.prices() == (D("24.95"), D("1.00")) and h.rings() == "25.95"
    after = read(h)
    assert (after["waiting"], after["ran"], after["revision"]) == ([kept_], [one], answer["revision"])


def test_a_stretch_kept_again_starts_and_ends_on_its_own_days_and_is_then_listed_first():
    h = Hub()
    first = over(h)
    answer = read(h)
    again = h.kept(VALENTINES_EVE, *as_listed(answer["ran"][0]), last=VALENTINES, revision=answer["revision"])
    h.at = VALENTINES_DAWN - timedelta(seconds=1)
    assert h.rings() == "25.95"
    h.at = VALENTINES_DAWN
    assert h.rings() == "28.95" and h.prices() == (D("27.45"), D("1.50"))
    (back,) = h.waiting()
    assert (back["day"], back["back_from"]) == ("2027-02-15", VALENTINES_EVE)
    assert [one["id"] for one in ran(h)] == [first["id"]]  # the new one runs: only the first is over
    h.at = AFTER_VALENTINES
    assert h.rings() == "25.95" and h.waiting() == []
    assert [(one["id"], one["day"], one["last"]) for one in ran(h)] == [
        (again["id"], VALENTINES_EVE, VALENTINES),
        (first["id"], NEW_YEARS_EVE, THE_FIRST),
    ]


def test_a_stretch_can_be_kept_again_for_good_or_for_one_night():
    h = Hub()
    over(h)
    answer = read(h)
    quart, rice = as_listed(answer["ran"][0])
    night = h.kept(VALENTINES, quart, last=VALENTINES, revision=answer["revision"])  # one of its prices, one night
    assert (night["day"], night["last"]) == (VALENTINES, VALENTINES) and night["options"] == []
    stays = h.kept("2027-03-01", rice, revision=answer["revision"])  # the other with no last day: it stays
    assert (stays["day"], stays["last"]) == ("2027-03-01", None) and stays["sizes"] == []


def test_prices_shown_against_a_menu_that_moved_since_are_not_kept_again():
    h = Hub()
    over(h)
    shown = read(h)
    by_hand(h, "GTC:quart", "26.00")
    stale = h.keep(VALENTINES_EVE, *as_listed(shown["ran"][0]), last=VALENTINES, revision=shown["revision"])
    assert stale.status_code == 409 and stale.json()["detail"] == {"error": "stale", "revision": h.menu.revision}
    fresh = read(h)
    assert fresh["waiting"] == [] and fresh["revision"] == h.menu.revision != shown["revision"]
    # read again, the list says the menu's price of now, and what it shows is kept
    assert [(line["was"], line["now"]) for line in fresh["ran"][0]["sizes"]] == [("26.00", "27.45")]
    kept_ = h.kept(VALENTINES_EVE, *as_listed(fresh["ran"][0]), last=VALENTINES, revision=fresh["revision"])
    assert [(line["was"], line["now"]) for line in kept_["sizes"]] == [("26.00", "27.45")]


def test_a_stretch_kept_again_holds_its_dishes_until_it_has_run():
    h = Hub()
    over(h)
    answer = read(h)
    (one,) = answer["ran"]
    kept_ = h.kept(VALENTINES_EVE, *as_listed(one), last=VALENTINES, revision=answer["revision"])
    twice = h.keep("2027-03-17", *as_listed(one), last="2027-03-17", revision=answer["revision"])
    assert refusal(twice) == (
        409,
        "already_waits",
        "General Tso's Chicken, Quart and 1 more already have a new price that waits for February 13. "
        "Take those prices back first, then keep these.",
    )
    assert read(h)["waiting"] == [kept_]
    # taken back before its day it never ran, and the same stretch is kept for other days
    assert h.back(kept_["id"]).status_code == 200
    moved = h.kept("2027-03-17", *as_listed(one), last="2027-03-17", revision=answer["revision"])
    assert (moved["day"], moved["last"]) == ("2027-03-17", "2027-03-17")
    assert [left["id"] for left in ran(h)] == [one["id"]]


def test_days_that_will_not_do_and_a_stretch_with_nothing_left_are_refused_as_for_any_prices():
    h = Hub()
    over(h)
    answer = read(h)
    (one,) = answer["ran"]
    today = h.keep(THE_SECOND, *as_listed(one), last="2027-01-03", revision=answer["revision"])
    assert refusal(today)[:2] == (422, "bad_day")
    backwards = h.keep(VALENTINES, *as_listed(one), last=VALENTINES_EVE, revision=answer["revision"])
    assert refusal(backwards) == (422, "bad_day", "Pick a last day that is not before the day the prices start.")
    # the menu has the holiday prices already (typed by hand): nothing is left of it to keep
    by_hand(h, "GTC:quart", "27.45")
    typed = ahead.copy_of(h.menu.defs)
    typed.options["rice:brown"] = replace(typed.options["rice:brown"], price=D("1.50"))
    h.menu.save(typed, actor="Holly (s4)")
    fresh = read(h)
    assert as_listed(fresh["ran"][0]) == [] and fresh["ran"][0]["of"] == 2
    nothing_new = h.keep(VALENTINES_EVE, *as_listed(one), last=VALENTINES, revision=fresh["revision"])
    assert refusal(nothing_new)[:2] == (422, "nothing_new")
    assert read(h)["waiting"] == []


# --- on a database -----------------------------------------------------------------------------------------------


@needs_database
def test_on_a_database_a_stretch_that_ran_is_listed_and_kept_again_as_a_row_of_its_own(stored: Hub):  # noqa: F811
    h = stored
    assert read(h) == {"waiting": [], "ran": [], "revision": h.menu.revision, "kinds": list(KINDS)}
    first = held_for_the_holiday(h)
    assert ran(h) == []
    h.at = EVE_DAWN
    assert ran(h) == [] and h.prices() == (D("27.45"), D("1.50"))
    h.at = SECOND_DAWN - timedelta(seconds=1)
    assert ran(h) == []
    h.at = SECOND_DAWN
    answer = read(h)
    (one,) = answer["ran"]
    assert answer["waiting"] == [] and answer["revision"] == h.menu.revision
    assert (one["id"], one["day"], one["last"], one["by"], one["of"]) == (
        first["id"],
        NEW_YEARS_EVE,
        THE_FIRST,
        "Mike",
        2,
    )
    assert [(line["id"], line["was"], line["now"]) for line in one["sizes"]] == [("GTC:quart", "24.95", "27.45")]
    assert [(line["id"], line["was"], line["now"]) for line in one["options"]] == [("rice:brown", "1.00", "1.50")]
    # kept again: a third row (after the stretch and its end), his, with its own days; the first is untouched
    was = rows("SELECT * FROM prices_ahead WHERE id = %s", first["id"])
    kept_ = h.kept(VALENTINES_EVE, *as_listed(one), last=VALENTINES, revision=answer["revision"])
    stretch_, back, again = rows("SELECT * FROM prices_ahead ORDER BY id")
    assert [stretch_] == was and back["back_of"] == stretch_["id"]
    assert (again["id"], again["starts_on"], again["ends_on"], again["back_of"], again["back_from"]) == (
        kept_["id"],
        date(2027, 2, 13),
        date(2027, 2, 14),
        None,
        None,
    )
    assert (again["saved_by"], again["started_at"], again["back_at"]) == ("Mike (s3)", None, None)
    assert [(price["kind"], price["id"], price["price"]) for price in again["prices"]] == [
        ("size", "GTC:quart", "27.45"),
        ("option", "rice:brown", "1.50"),
    ]
    assert h.menu.revision == answer["revision"] and h.prices() == (D("24.95"), D("1.00"))  # no save of the menu
    after = read(h)
    assert (after["waiting"], after["ran"]) == ([kept_], [one])
    # it runs on its own days, and is then the first of what ran
    h.at = VALENTINES_DAWN
    assert h.prices() == (D("27.45"), D("1.50")) and [left["id"] for left in ran(h)] == [first["id"]]
    h.at = AFTER_VALENTINES
    assert h.prices() == (D("24.95"), D("1.00"))
    assert [left["id"] for left in ran(h)] == [kept_["id"], first["id"]]


@needs_database
def test_on_a_database_prices_shown_against_a_menu_that_moved_since_are_not_kept_again(stored: Hub):  # noqa: F811
    h = stored
    over(h)
    shown = read(h)
    by_hand(h, "GTC:quart", "26.00")
    stale = h.keep(VALENTINES_EVE, *as_listed(shown["ran"][0]), last=VALENTINES, revision=shown["revision"])
    assert stale.status_code == 409 and stale.json()["detail"] == {"error": "stale", "revision": h.menu.revision}
    assert rows("SELECT count(*) AS n FROM prices_ahead WHERE started_at IS NULL") == [{"n": 0}]
    fresh = read(h)
    assert fresh["revision"] == h.menu.revision != shown["revision"]
    assert [(line["was"], line["now"]) for line in fresh["ran"][0]["sizes"]] == [("26.00", "27.45")]
    again = h.keep(VALENTINES_EVE, *as_listed(fresh["ran"][0]), last=VALENTINES, revision=fresh["revision"])
    assert again.status_code == 201
    twice = h.keep("2027-03-17", *as_listed(fresh["ran"][0]), last="2027-03-17", revision=fresh["revision"])
    assert refusal(twice)[:2] == (409, "already_waits")


@needs_database
def test_on_a_database_only_stretches_that_started_and_are_over_are_read_the_latest_first(stored: Hub):  # noqa: F811
    h = stored
    store = h.menu.store
    asked = ahead.asked(h.menu.defs, [QUART])

    def keep(day: date, last: date | None = None) -> int:
        return store.ahead_keep(day, "Mike (s3)", asked, check=nothing, last=last).id

    thanksgiving = keep(date(2026, 11, 26), date(2026, 11, 26))
    valentines = keep(date(2027, 2, 13), date(2027, 2, 14))
    new_year = keep(EVE, LAST)
    one_night = keep(EVE, EVE)  # the same first day as the one before: the one kept later is first
    waits = keep(date(2026, 12, 1), date(2026, 12, 2))  # a hub that was off: it never started
    stays = keep(date(2026, 12, 5))  # no last day
    taken = keep(date(2026, 12, 8), date(2026, 12, 9))
    assert store.ahead_back(taken, "Mike (s3)") == ahead.BACK
    started = (thanksgiving, valentines, new_year, one_night, stays)
    with_psycopg(f"UPDATE prices_ahead SET started_at = now() WHERE id IN {started}")
    # prices that came back after the one night: started, a day behind them, and no last day
    with_psycopg(
        "INSERT INTO prices_ahead (starts_on, saved_by, prices, back_of, back_from, started_at)"
        f" SELECT '2027-01-01', saved_by, prices, id, starts_on, now() FROM prices_ahead WHERE id = {one_night}"
    )
    today = date(2027, 3, 1)
    assert [(one.id, one.day, one.last) for one in store.ahead_ran(today, 12)] == [
        (valentines, date(2027, 2, 13), date(2027, 2, 14)),
        (one_night, EVE, EVE),
        (new_year, EVE, LAST),
        (thanksgiving, date(2026, 11, 26), date(2026, 11, 26)),
    ]
    assert [one.id for one in store.ahead_ran(today, 2)] == [valentines, one_night]
    assert store.ahead_ran(today, 0) == []
    # the last day itself is not over: on February 14 the Valentine's prices still run
    assert [one.id for one in store.ahead_ran(date(2027, 2, 14), 12)] == [one_night, new_year, thanksgiving]
    assert [one.id for one in store.ahead_ran(date(2027, 2, 15), 12)][0] == valentines
    assert [one.id for one in store.ahead_ran(LAST, 12)] == [one_night, thanksgiving]
    assert store.ahead_ran(date(2026, 11, 26), 12) == []
    # each is the set as it was kept: what the list of what waits would read of it
    (first,) = store.ahead_ran(date(2026, 11, 27), 12)
    assert (first.saved_by, first.back_from, first.changes) == ("Mike (s3)", None, ())
    assert [(price["kind"], price["id"], price["price"]) for price in first.prices] == [("size", "GTC:quart", "27.45")]
    assert waits not in [one.id for one in store.ahead_ran(date(2028, 1, 1), 12)]


@needs_database
def test_on_a_database_the_columns_or_the_table_have_not_reached_none_ran_and_nothing_fails(stored: Hub):  # noqa: F811
    """A standby reads its primary's tables: updated before its primary, it finds `prices_ahead` without the
    columns of a stretch for a moment, or (a primary from before migration 9) no such table at all."""
    from pos.migrations import m009_prices_ahead, m010_prices_ahead_changes, m011_prices_ahead_last_day

    h = stored
    over(h)
    waits = h.kept("2027-03-01", ROLL)
    assert len(ran(h)) == 1
    try:
        with_psycopg("ALTER TABLE prices_ahead DROP COLUMN ends_on, DROP COLUMN back_of, DROP COLUMN back_from")
        answer = read(h)
        assert answer["ran"] == [] and [one["id"] for one in answer["waiting"]] == [waits["id"]]
        assert answer["revision"] == h.menu.revision and h.menu.store.ahead_ran(date(2028, 1, 1), 12) == []
        with_psycopg("DROP TABLE prices_ahead, schema_migrations")
        assert read(h) == {"waiting": [], "ran": [], "revision": h.menu.revision, "kinds": list(KINDS)}
        assert h.menu.store.ahead_ran(date(2028, 1, 1), 12) == []
    finally:
        with_psycopg("DROP TABLE IF EXISTS prices_ahead, schema_migrations")
        for step in (m009_prices_ahead, m010_prices_ahead_changes, m011_prices_ahead_last_day):
            with_psycopg(step.SQL)
    assert read(h) == {
        "waiting": [],
        "ran": [],
        "revision": h.menu.revision,
        "kinds": list(KINDS),
    }  # the steps arrive: read as before


def with_psycopg(sql: str) -> None:
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute(sql)  # type: ignore[arg-type]
