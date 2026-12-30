"""A name for prices kept for a day (docs/prices-ahead.md, "A name for a holiday's prices"): whoever keeps
prices may say what they are called, "New Year's Eve", and every list says it beside the days. A name is a
label and no more: it changes no price and no day, it is no change of the set, and it can be given, changed
and taken away at any time, also once the prices ran. The prices that come back after a stretch of days are
called what the stretch is called, so naming either names both.

The rule first (`pos.menu.ahead.name_asked`), then what is kept in memory, then a hub that keeps its menu in
memory (the call that keeps prices, and `PUT /admin/menu/prices-ahead/{id}/name`), the paper, "the prices
that changed", and the same on PostgreSQL. What the column is on the databases it meets is in
`tests/migrations/test_m012_prices_ahead_name.py`.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import date, datetime, timedelta
from typing import Any

import pytest

from pos.menu import ahead
from pos.menu.ahead import InMemory
from pos.menu.defs import ReadOnlyError
from pos.menu.price_changes import saves
from pos.printing.prices import ahead_paper

from ..conftest import server
from .test_price_changes import MORNING, menu
from .test_price_changes import size as logged
from .test_prices_ahead import NEW_YEAR, SAVED, refused, size
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    EASTERN,
    QUART,
    ROLL,
    TEA,
    Hub,
    a_set,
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
from .test_prices_ran import as_listed, over, ran, read

NAME = "New Year's Eve"

# --- the rule: what a name is ------------------------------------------------------------------------------------


def test_a_name_is_kept_as_it_was_typed_on_one_line():
    assert ahead.name_asked(NAME) == NAME
    assert ahead.name_asked("  New   Year's\tEve \n") == NAME  # room at the ends goes, room between is one blank
    assert ahead.name_asked("春节 2027") == "春节 2027"  # the restaurant's own words, in its own letters
    assert ahead.name_asked("Mother’s Day, brunch & dinner") == "Mother’s Day, brunch & dinner"


@pytest.mark.parametrize("typed", [None, "", "   ", "\n\t "])
def test_nothing_typed_is_no_name(typed: object):
    assert ahead.name_asked(typed) is None


def test_a_name_is_forty_letters_at_the_most_as_it_is_kept():
    longest = "N" * 40
    assert ahead.MOST_NAME == 40 and ahead.name_asked(longest) == longest
    with refused("bad_name") as said:
        ahead.name_asked("N" * 41)
    assert said.value.message == "Use a name of 40 letters at the most."
    # the room around a name is not kept, and does not count against it
    assert ahead.name_asked(" " * 30 + longest + " " * 30) == longest
    assert ahead.name_asked("New    " * 9 + "Year") == "New " * 9 + "Year"  # 40 as it is kept, 67 as typed
    with refused("bad_name"):
        ahead.name_asked("New " * 9 + "Years")


@pytest.mark.parametrize("typed", [5, 1.5, True, ["New Year's Eve"], {"name": "Eve"}, b"Eve"])
def test_what_is_no_words_is_refused(typed: object):
    with refused("bad_name") as said:
        ahead.name_asked(typed)
    assert said.value.message == "A name is a few words, like New Year's Eve."


def test_what_cannot_be_printed_is_room_and_never_kept():
    """A character pasted in with the rest that no screen shows and no printer prints: a blank stands for
    it, as in every name the hub keeps (`pos.words.one_line`)."""
    assert ahead.name_asked("Lunar\x07New Year") == "Lunar New Year"
    assert ahead.name_asked("\x07\x1b") is None


def test_a_set_says_its_name_in_every_list_and_none_where_it_has_none():
    named = replace(stretch(4), name=NAME)
    plain = stretch(5, size("WINGS:6pc", "9.00"))
    assert [one["name"] for one in ahead.listed([named, plain], menu())] == [NAME, None]
    assert [one["name"] for one in ahead.ran([named, plain], menu())] == [NAME, None]
    # and nothing else of what a list says is another for a name
    (with_name,), (without,) = ahead.listed([named], menu()), ahead.listed([replace(named, name=None)], menu())
    assert with_name != without and {**with_name, "name": None} == without


# --- kept in memory ----------------------------------------------------------------------------------------------


def nothing(waiting: Any) -> None:
    """Nothing is held against the sets that wait."""


def asked(*prices: dict[str, object]) -> list[dict[str, Any]]:
    return ahead.asked(menu(), list(prices) or [size("GTC:quart", "32.00")])


def test_in_memory_a_set_keeps_its_name_and_one_kept_without_has_none():
    held = InMemory()
    one = held.ahead_keep(EVE, "Mike (s3)", asked(), SAVED, nothing, last=LAST, name=NAME)
    other = held.ahead_keep(NEW_YEAR, "Mike (s3)", asked(), SAVED, nothing)
    assert (one.name, one.last, other.name) == (NAME, LAST, None)
    assert held.ahead_waiting() == [one, other]


def test_in_memory_what_comes_back_is_called_what_the_stretch_is_called():
    held = InMemory()
    one = held.ahead_keep(EVE, "Mike (s3)", asked(), SAVED, nothing, last=LAST, name=NAME)
    held.ahead_started(one.id, SAVED, 12, ahead.before(menu(), one.prices))
    (back,) = held.ahead_waiting()
    assert (back.name, back.back_from, back.day) == (NAME, EVE, AFTER)
    # and a stretch nobody named leaves prices with no name
    plain = held.ahead_keep(
        date(2027, 2, 13), "Mike (s3)", asked(size("WINGS:6pc", "9.00")), SAVED, nothing, last=date(2027, 2, 14)
    )
    held.ahead_started(plain.id, SAVED, 13, ahead.before(menu(), plain.prices))
    assert [(kept.day, kept.name) for kept in held.ahead_waiting()] == [(AFTER, NAME), (date(2027, 2, 15), None)]


def test_in_memory_naming_a_stretch_names_what_comes_back_and_the_other_way_round():
    held = InMemory()
    one = held.ahead_keep(EVE, "Mike (s3)", asked(), SAVED, nothing, last=LAST)
    held.ahead_started(one.id, SAVED, 12, ahead.before(menu(), one.prices))
    (back,) = held.ahead_waiting()
    other = held.ahead_keep(date(2027, 3, 1), "Mike (s3)", asked(size("WINGS:6pc", "9.00")), SAVED, nothing)
    assert held.ahead_name(one.id, NAME) is True
    assert [(kept.id, kept.name) for kept in held.ahead_waiting()] == [(back.id, NAME), (other.id, None)]
    assert [(kept.id, kept.name) for kept in held.ahead_ran(AFTER, 12)] == [(one.id, NAME)]
    # named from the prices that come back, the stretch they end is named with them
    assert held.ahead_name(back.id, "NYE") is True
    assert [kept.name for kept in held.ahead_ran(AFTER, 12)] == ["NYE"]
    assert [kept.name for kept in held.ahead_waiting()] == ["NYE", None]
    # and with no name, both have none again
    assert held.ahead_name(one.id, None) is True
    assert [kept.name for kept in (*held.ahead_ran(AFTER, 12), *held.ahead_waiting())] == [None, None, None]


def test_in_memory_a_name_changes_no_price_and_no_day_and_is_no_change_of_the_set():
    held = InMemory()
    one = held.ahead_keep(EVE, "Mike (s3)", asked(), SAVED, nothing, last=LAST)
    assert held.ahead_name(one.id, NAME) is True
    (after,) = held.ahead_waiting()
    assert after == replace(one, name=NAME) and after.changes == ()
    assert held.ahead_due(EVE) == [after] and held.ahead_due(EVE - timedelta(days=1)) == []


def test_in_memory_a_set_that_was_taken_back_or_never_was_is_not_named():
    held = InMemory()
    gone = held.ahead_keep(EVE, "Mike (s3)", asked(), SAVED, nothing)
    stays = held.ahead_keep(NEW_YEAR, "Mike (s3)", asked(size("WINGS:6pc", "9.00")), SAVED, nothing)
    assert held.ahead_back(gone.id, "Mike (s3)", SAVED) == ahead.BACK
    assert held.ahead_name(gone.id, NAME) is False and held.ahead_name(99, NAME) is False
    assert held.ahead_waiting() == [stays]  # (and nothing else was named for it)


# --- on a hub: keeping with a name -------------------------------------------------------------------------------


def name(h: Hub, set_id: int, called: object) -> Any:
    """Asks for a set to be called this from now on (None: no name)."""
    return h.c.put(f"/admin/menu/prices-ahead/{set_id}/name", json={"name": called}, headers=h.manager)


def named(h: Hub, set_id: int, called: object) -> dict[str, Any]:
    answer = name(h, set_id, called)
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_prices_are_kept_with_a_name_and_the_list_says_it_beside_one_that_has_none():
    h = Hub()
    revision = h.menu.revision
    kept = held_for_the_holiday(h, name=NAME)
    assert (kept["name"], kept["day"], kept["last"]) == (NAME, NEW_YEARS_EVE, THE_FIRST)
    plain = h.kept("2027-02-01", ROLL)
    assert plain["name"] is None
    assert [(one["id"], one["name"]) for one in h.waiting()] == [(kept["id"], NAME), (plain["id"], None)]
    # the menu rings as it did: a name is kept with prices that wait, like their day
    assert h.menu.revision == revision and h.rings() == "25.95"


def test_a_name_is_kept_on_one_line_and_only_room_is_no_name():
    h = Hub()
    assert h.kept(NEW_YEARS_EVE, QUART, name="  New   Year's \n Eve ")["name"] == NAME
    assert h.kept("2027-02-01", ROLL, name="   ")["name"] is None
    assert h.kept("2027-03-01", TEA, name=None)["name"] is None


def test_a_name_that_is_too_long_is_refused_in_words_and_nothing_is_kept():
    h = Hub()
    assert refusal(h.keep(NEW_YEARS_EVE, QUART, name="N" * 41)) == (
        422,
        "bad_name",
        "Use a name of 40 letters at the most.",
    )
    assert h.waiting() == [] and h.heard == []
    assert h.kept(NEW_YEARS_EVE, QUART, name="N" * 40)["name"] == "N" * 40


def test_what_is_no_name_at_all_is_not_read_and_nothing_is_kept():
    h = Hub()
    assert h.keep(NEW_YEARS_EVE, QUART, name="N" * 401).status_code == 422  # longer than a name is ever written
    assert h.keep(NEW_YEARS_EVE, QUART, name=7).status_code == 422
    assert h.keep(NEW_YEARS_EVE, QUART, name=["New Year's Eve"]).status_code == 422
    assert h.waiting() == [] and h.heard == []


def test_a_name_changes_nothing_of_what_the_prices_do():
    """Two hubs keep the same prices for the same days, one of them under a name: on every day of the
    stretch and after it both ring the same, and wait for the same."""

    def unnamed(sets: list[dict[str, Any]]) -> list[dict[str, Any]]:
        return [{**one, "name": None} for one in sets]

    plain, called = Hub(), Hub()
    held_for_the_holiday(plain)
    held_for_the_holiday(called, name=NAME)
    for at in (EVE_DAWN - timedelta(days=1), EVE_DAWN, EVE_DAWN + timedelta(days=1), SECOND_DAWN):
        plain.at = called.at = at
        assert plain.prices() == called.prices() and plain.rings() == called.rings()
        assert unnamed(called.waiting()) == plain.waiting()
    assert plain.rings() == "25.95" and unnamed(ran(called)) == ran(plain)


# --- on a hub: naming afterwards ---------------------------------------------------------------------------------


def test_a_set_that_waits_is_named_and_the_answer_is_what_the_screen_reads_with_the_name_in_it():
    h = Hub()
    kept = held_for_the_holiday(h)
    revision = h.menu.revision
    del h.heard[:]
    answer = named(h, kept["id"], NAME)
    assert sorted(answer) == ["kinds", "name", "named", "ran", "revision", "waiting"]
    assert (answer["named"], answer["name"], answer["revision"], answer["ran"]) == (kept["id"], NAME, revision, [])
    assert answer["waiting"] == [{**kept, "name": NAME}] == h.waiting()
    # a label: no price and no day is another, and the set does not count as changed while it waited
    (after,) = answer["waiting"]
    assert (after["changed_at"], after["changed_by"]) == (None, None)
    # the list is told to the screens that show it; the menu did not move, and no screen reads it again
    assert h.heard == ["prices_ahead"] and h.told == 0
    assert h.menu.revision == revision and h.rings() == "25.95"


def test_a_name_is_changed_and_taken_away():
    h = Hub()
    kept = held_for_the_holiday(h, name=NAME)
    assert named(h, kept["id"], "  NYE   2026 ")["name"] == "NYE 2026"  # kept on one line, as with the prices
    assert h.waiting() == [{**kept, "name": "NYE 2026"}]
    for none in (None, "", "   "):
        assert named(h, kept["id"], "NYE")["name"] == "NYE"
        assert named(h, kept["id"], none)["name"] is None
        assert h.waiting() == [{**kept, "name": None}]


def test_the_name_a_set_has_already_names_it_again_and_changes_nothing():
    h = Hub()
    kept = held_for_the_holiday(h, name=NAME)
    assert named(h, kept["id"], NAME)["waiting"] == [kept]


def test_a_name_that_will_not_do_is_refused_and_the_name_stays():
    h = Hub()
    kept = held_for_the_holiday(h, name=NAME)
    del h.heard[:]
    assert refusal(name(h, kept["id"], "N" * 41)) == (422, "bad_name", "Use a name of 40 letters at the most.")
    assert name(h, kept["id"], "N" * 401).status_code == 422
    assert name(h, kept["id"], 7).status_code == 422
    # a body that says nothing of a name takes no name away
    said_nothing = h.c.put(f"/admin/menu/prices-ahead/{kept['id']}/name", json={}, headers=h.manager)
    assert said_nothing.status_code == 422
    assert h.heard == [] and h.waiting() == [kept]


def test_a_set_that_was_taken_back_or_never_was_is_not_named_and_no_screen_is_told():
    h = Hub()
    kept = h.kept(NEW_YEARS_EVE, QUART)
    assert h.back(kept["id"]).status_code == 200
    del h.heard[:]
    assert refusal(name(h, kept["id"], NAME)) == (404, "no_such_set", "Those prices are not kept here.")
    assert refusal(name(h, 99, NAME))[:2] == (404, "no_such_set")
    assert refusal(name(h, 99, None))[:2] == (404, "no_such_set")
    assert h.heard == [] and h.waiting() == []


def test_only_whoever_may_change_the_menu_names_prices():
    h = Hub()
    kept = h.kept(NEW_YEARS_EVE, QUART)
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    for headers in ({}, amy):
        answer = h.c.put(f"/admin/menu/prices-ahead/{kept['id']}/name", json={"name": NAME}, headers=headers)
        assert answer.status_code == 401
    assert h.waiting() == [kept]


def test_the_prices_that_come_back_are_called_what_the_stretch_is_called():
    h = Hub()
    kept = held_for_the_holiday(h, name=NAME)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert (back["name"], back["back_from"], back["day"]) == (NAME, NEW_YEARS_EVE, THE_SECOND)
    h.at = SECOND_DAWN
    assert h.waiting() == []
    (said,) = ran(h)
    assert (said["id"], said["name"], said["day"], said["last"]) == (kept["id"], NAME, NEW_YEARS_EVE, THE_FIRST)


def test_a_stretch_that_runs_is_named_by_the_prices_that_come_back_after_it():
    """While its prices ring, a stretch is in neither list: what is listed is the prices that come back
    after it. Naming those names the stretch, so its name is there once its days are over."""
    h = Hub()
    kept = held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert back["name"] is None
    answer = named(h, back["id"], NAME)
    assert answer["waiting"] == [{**back, "name": NAME}] and answer["ran"] == []
    assert h.rings() == "28.95"  # the stretch rings on, at its prices
    h.at = SECOND_DAWN
    (said,) = ran(h)
    assert (said["id"], said["name"]) == (kept["id"], NAME)
    assert h.rings() == "25.95" and h.waiting() == []  # and ended on its day, as it would have with no name


def test_a_stretch_whose_days_are_over_is_named_and_the_list_of_what_ran_says_it():
    h = Hub()
    kept = over(h)
    (said,) = ran(h)
    assert said["name"] is None
    revision = h.menu.revision
    del h.heard[:]
    answer = named(h, kept["id"], NAME)
    assert answer["ran"] == [{**said, "name": NAME}] and answer["waiting"] == []
    assert (answer["named"], answer["name"]) == (kept["id"], NAME)
    assert h.heard == ["prices_ahead"] and h.menu.revision == revision and h.rings() == "25.95"
    assert named(h, kept["id"], None)["ran"] == [said]


def test_a_stretch_kept_again_is_kept_under_the_name_sent_with_it_and_is_a_set_of_its_own():
    h = Hub()
    first = over(h)
    named(h, first["id"], NAME)
    answer = read(h)
    (said,) = answer["ran"]
    again = h.kept("2027-12-31", *as_listed(said), last="2028-01-01", name=said["name"], revision=answer["revision"])
    assert (again["name"], again["day"], again["last"]) == (NAME, "2027-12-31", "2028-01-01")
    # the two share a name because it was sent, and for no other reason: naming one leaves the other
    named(h, again["id"], "NYE 2027")
    answer = read(h)
    assert [(one["id"], one["name"]) for one in answer["ran"]] == [(first["id"], NAME)]
    assert [(one["id"], one["name"]) for one in answer["waiting"]] == [(again["id"], "NYE 2027")]


# --- on paper ----------------------------------------------------------------------------------------------------


def test_the_paper_of_a_set_with_a_name_says_it_under_the_day():
    paper = ahead_paper(
        a_set(day="2026-12-31", last="2027-01-01", name=NAME),
        at=datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN),
        by="Holly",
    )
    assert (paper.title, paper.day) == ("PRICES TO START", "Thursday, December 31, 2026")
    assert paper.notes == (
        "New Year's Eve",
        "The prices start that day by themselves",
        "Last day: Friday, January 1, 2027",
        "After it the prices from before come back",
        "Kept December 11 at 10:30 PM by Mike",
        "1 price goes up",
        "Printed December 20 at 4:30 PM by Holly",
    )
    back = ahead_paper(a_set(day="2027-01-02", back_from="2026-12-31", name=NAME, up=0, down=1))
    assert back.title == "PRICES TO COME BACK" and back.notes[:3] == (
        "New Year's Eve",
        "The prices from before come back that day",
        "They end the prices of December 31",
    )


def test_the_paper_of_a_set_with_no_name_is_the_paper_it_was():
    """Whether the hub says it has none, says an empty one, or is too old to say anything of a name."""
    plain = ahead_paper(a_set(), at=datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN))
    for none in ({"name": None}, {"name": ""}):
        assert ahead_paper(a_set(**none), at=datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN)) == plain
    assert plain.notes[0] == "The prices start that day by themselves" and len(plain.notes) == 4


def test_the_longest_name_is_one_line_of_the_narrowest_printer():
    """42 columns: what a line of the bill printer's ordinary type holds at the least."""
    assert ahead.MOST_NAME <= 42
    assert ahead_paper(a_set(name="N" * ahead.MOST_NAME)).notes[0] == "N" * ahead.MOST_NAME


def test_a_named_stretch_and_what_comes_back_print_their_name_where_the_bills_print():
    h = Hub()
    kept = held_for_the_holiday(h, name=NAME)
    text = h.paper(h.print(kept["id"]).json()["job_id"])
    assert text[:4] == [
        "PRICES TO START",
        "Thursday, December 31, 2026",
        "New Year's Eve",
        "The prices start that day by themselves",
    ]
    h.at = EVE_DAWN
    (back,) = h.waiting()
    text = h.paper(h.print(back["id"]).json()["job_id"])
    assert text[:4] == [
        "PRICES TO COME BACK",
        "Saturday, January 2, 2027",
        "New Year's Eve",
        "The prices from before come back that day",
    ]
    # named anew, the next paper says the new name
    named(h, back["id"], "NYE")
    assert h.paper(h.print(back["id"]).json()["job_id"])[2] == "NYE"


# --- the prices that changed ---------------------------------------------------------------------------------------


def test_a_save_that_started_named_prices_says_the_name():
    later = MORNING + timedelta(days=2)
    made = saves(
        [
            logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
            logged(21, later, "WINGS", "6pc", "6 pieces", "10.95", "9.95"),
            logged(30, later + timedelta(days=1), "EGGROLL", "regular", "Regular", "5.45", "5.5"),
        ],
        menu(),
        ahead={12: SAVED, 21: SAVED},
        back={21: EVE},
        named={12: NAME, 21: NAME, 30: "Somebody's"},
    )
    assert [(save["save"], save["ahead_name"], save["ahead_back_from"]) for save in made] == [
        (30, None, None),  # no start at all: a name of it means nothing
        (21, NAME, "2026-12-31"),  # the save that ended the stretch
        (12, NAME, None),  # and the one that started it
    ]
    # where nobody says which saves had a name, none did
    (plain,) = saves([logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95")], menu(), ahead={12: SAVED})
    assert plain["ahead_name"] is None


# --- on a database -----------------------------------------------------------------------------------------------


def names() -> list[tuple[int, str | None]]:
    """Every set of the table with its name, in the order they were kept."""
    return [(row["id"], row["name"]) for row in rows("SELECT id, name FROM prices_ahead ORDER BY id")]


@needs_database
def test_on_a_database_a_name_is_kept_in_the_row_and_a_set_without_has_none(stored: Hub):  # noqa: F811
    h = stored
    kept = held_for_the_holiday(h, name="  New   Year's Eve ")
    plain = h.kept("2027-02-01", ROLL)
    assert names() == [(kept["id"], NAME), (plain["id"], None)]
    assert [(one["id"], one["name"]) for one in h.waiting()] == [(kept["id"], NAME), (plain["id"], None)]
    assert refusal(h.keep("2027-03-01", TEA, name="N" * 41))[:2] == (422, "bad_name")
    assert len(names()) == 2


@needs_database
def test_on_a_database_a_stretch_and_what_comes_back_are_named_together_and_no_other_set(stored: Hub):  # noqa: F811
    h = stored
    kept = held_for_the_holiday(h, name=NAME)
    other = h.kept("2027-02-13", ROLL, last="2027-02-14")
    h.at = EVE_DAWN
    back, waits = h.waiting()
    assert (back["back_from"], back["name"], waits["id"]) == (NEW_YEARS_EVE, NAME, other["id"])
    assert names() == [(kept["id"], NAME), (other["id"], None), (back["id"], NAME)]
    before = rows("SELECT id, starts_on, ends_on, prices, changes, saved_at FROM prices_ahead ORDER BY id")
    # named from the prices that come back: the stretch they end is named in the same statement
    answer = named(h, back["id"], "NYE")
    assert names() == [(kept["id"], "NYE"), (other["id"], None), (back["id"], "NYE")]
    assert [(one["id"], one["name"]) for one in answer["waiting"]] == [(back["id"], "NYE"), (other["id"], None)]
    # and from the stretch, with no name: both have none
    assert named(h, kept["id"], None)["name"] is None
    assert names() == [(kept["id"], None), (other["id"], None), (back["id"], None)]
    named(h, kept["id"], NAME)
    assert names() == [(kept["id"], NAME), (other["id"], None), (back["id"], NAME)]
    # four names on, no day and no price is another, and no set says it was changed while it waited
    assert rows("SELECT id, starts_on, ends_on, prices, changes, saved_at FROM prices_ahead ORDER BY id") == before
    assert [row["changes"] for row in before] == [[], [], []]
    # the stretch ends on its day, under its name
    h.at = SECOND_DAWN
    (said,) = ran(h)
    assert (said["id"], said["name"]) == (kept["id"], NAME) and h.rings() == "25.95"


@needs_database
def test_on_a_database_a_stretch_whose_days_are_over_is_named(stored: Hub):  # noqa: F811
    h = stored
    kept = over(h)
    (said,) = ran(h)
    assert said["name"] is None
    answer = named(h, kept["id"], NAME)
    assert answer["ran"] == [{**said, "name": NAME}] and answer["revision"] == h.menu.revision
    # the prices that came back are the stretch's: they say its name where a save is told (below)
    assert [called for _, called in names()] == [NAME, NAME]


@needs_database
def test_on_a_database_the_saves_of_named_prices_say_the_name(stored: Hub):  # noqa: F811
    """ "Prices that changed" lists the save that started a stretch and the one that ended it under the
    stretch's name, and a start of prices nobody named under none."""
    h = stored
    kept = held_for_the_holiday(h, name=NAME)
    h.kept(NEW_YEARS_EVE, ROLL)
    h.at = EVE_DAWN
    h.waiting()
    h.at = SECOND_DAWN
    h.waiting()

    def told() -> list[tuple[str | None, str | None]]:
        changed = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
        return [(save["ahead_name"], save["ahead_back_from"]) for save in changed]

    assert told() == [(NAME, NEW_YEARS_EVE), (None, None), (NAME, None)]  # the newest save first
    assert sorted(h.menu.store.ahead_names().values()) == [NAME, NAME]
    # named anew once it is over, both saves say the new name; with none, neither says any
    named(h, kept["id"], "NYE")
    assert told() == [("NYE", NEW_YEARS_EVE), (None, None), ("NYE", None)]
    named(h, kept["id"], None)
    assert told() == [(None, NEW_YEARS_EVE), (None, None), (None, None)] and h.menu.store.ahead_names() == {}


@needs_database
def test_on_a_database_a_set_that_was_taken_back_or_never_was_is_not_named(stored: Hub):  # noqa: F811
    h = stored
    kept = h.kept(NEW_YEARS_EVE, QUART, BROWN, name="Was")
    assert h.back(kept["id"]).status_code == 200
    del h.heard[:]
    assert refusal(name(h, kept["id"], NAME)) == (404, "no_such_set", "Those prices are not kept here.")
    assert refusal(name(h, kept["id"] + 1000, NAME))[:2] == (404, "no_such_set")
    assert names() == [(kept["id"], "Was")] and h.heard == []


@needs_database
def test_a_database_that_takes_no_writes_reads_a_name_and_names_nothing(stored: Hub):  # noqa: F811
    """A standby answers a write with PostgreSQL's own error: the store says it as the menu's
    (`ReadOnlyError`), the call answers 503 `read_only`, and the screen goes to the hub in charge."""
    from psycopg.rows import dict_row

    from pos import db
    from pos.menu.store import MenuStore

    h = stored
    kept = held_for_the_holiday(h, name=NAME)
    standby = MenuStore.__new__(MenuStore)  # reads, and is refused every write, as a standby is
    standby._pool = db.pool(f"{DSN}?options=-c%20default_transaction_read_only%3Don", row_factory=dict_row)
    writer = h.menu.store
    try:
        assert [one.name for one in standby.ahead_waiting()] == [NAME]
        with pytest.raises(ReadOnlyError):
            standby.ahead_name(kept["id"], "NYE")
        with pytest.raises(ReadOnlyError):
            standby.ahead_name(kept["id"], None)
        with pytest.raises(ReadOnlyError):
            standby.ahead_keep(date(2027, 2, 1), "Mike (s3)", [dict(ROLL)], check=lambda waiting: None, name="NYE")
        h.menu.store = standby
        del h.heard[:]
        answer = name(h, kept["id"], "NYE")
        assert (answer.status_code, answer.json()["detail"]["error"]) == (503, "read_only") and h.heard == []
    finally:
        h.menu.store = writer
        standby.close()
    assert names() == [(kept["id"], NAME)]
