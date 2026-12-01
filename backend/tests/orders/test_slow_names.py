"""A name for a slow time on the bill (docs/points.md, "A name for a slow time").

A slow time of the week can carry a name the owner types, as a date can: "Early bird", "Quiet Mondays". Where
the bills name the slow times they say it first, with the days and hours after it, and a check that earns by
one says it beside "today". No name unless one is typed, and no bill, check or screen changes until then. A
name earns nothing: no check earns more or less by it, an alcoholic drink earns no more whatever the slow
time is called, and a name changed makes no new version of the rules. A screen from before these names, which
saves its slow times whole and says no name, takes none away."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

from pos.orders.points import (
    BILL_LINE,
    DATE_NAME_MOST,
    SLOW_NAME_MOST,
    Points,
    Rule,
    Slow,
    date_of,
    slow_names_kept,
    slow_of,
)

from .test_ask_number_on_bill import nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_date_names import said
from .test_day import BEER, DSN, EGGROLL, Hub, at
from .test_first_visit_points import came
from .test_guests import GTC, LINDA, TODAY, ago
from .test_one_date_points import FRIDAY, TODAYS, versions
from .test_points import another, close, earned, has, put, rules, save
from .test_points_on_bill import bill, sample, with_parties
from .test_slow_days import AFTERNOONS, LAST_MONDAY, LAST_TUESDAY, MON, MONDAYS, THU, TUE, slowed, times_said
from .test_yearly_date_points import walk_in

WEEK = list(range(7))
QUIET = {**MONDAYS, "name": "Quiet Mondays"}  # all of every Monday, double
EARLY_HOURS = {"days": [MON, TUE, 2, THU], "times": "2", "from": "16:00", "until": "18:00"}
EARLY = {**EARLY_HOURS, "name": "Early bird"}
TUESDAYS = {"days": [TUE], "times": "3"}
TREAT = {**TUESDAYS, "name": "Tuesday treat"}
LONGEST = "Customer appreciation week end"  # thirty characters


def named(*slow: dict, since: int = 40, **more) -> Hub:
    """A hub where a point a dollar and these slow times, names and all, were set `since` days ago, read on
    Monday the 16th at nine in the evening."""
    return slowed(*slow, since=since, slow_names=True, **more)


# --- no name unless one is typed --------------------------------------------------------------------------------------


def test_no_slow_time_has_a_name_until_the_owner_types_one():
    assert TODAY == date(2026, 11, 16) and SLOW_NAME_MOST == DATE_NAME_MOST == 30
    h = slowed(TUESDAYS, EARLY_HOURS, on_bill=True, slow_on_bill=True)
    held = rules(h)
    assert held["slow_name_most"] == SLOW_NAME_MOST
    # a slow time says no name at all, as before
    assert held["slow"] == [TUESDAYS, EARLY_HOURS]
    assert all("name" not in one for one in versions(h)[0]["slow"])
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak earns 17 points on this check",
        "Triple points on Tuesdays",
        "Double points on Mondays to Thursdays",
        "from 4 PM to 6 PM",
    ]
    # a manager's to type, and anybody's to read
    assert h.c.put("/settings/points", json={"slow": [TREAT], "slow_names": True}).status_code in (401, 403)
    assert rules(h)["slow"] == [TUESDAYS, EARLY_HOURS]


def test_a_name_is_kept_with_its_slow_time_as_it_was_typed():
    h = Hub(now=at(12))
    told = save(h, per_dollar="1", slow=[TREAT, EARLY, MONDAYS], slow_names=True)
    # in the owner's order, each with what it is called
    assert told["slow"] == [TREAT, EARLY, MONDAYS]
    assert versions(h)[-1]["slow"] == told["slow"]
    # the spaces around it and inside it are put right; capitals stay as typed
    spaced = save(h, slow=[{**MONDAYS, "name": "  quiet   MONDAYS \n"}], slow_names=True)["slow"]
    assert spaced == [{**MONDAYS, "name": "quiet MONDAYS"}]
    # any writing is a name
    assert save(h, slow=[{**MONDAYS, "name": "早鸟"}], slow_names=True)["slow"] == [{**MONDAYS, "name": "早鸟"}]
    # thirty characters at the most
    assert len(LONGEST) == SLOW_NAME_MOST
    assert save(h, slow=[{**MONDAYS, "name": LONGEST}], slow_names=True)["slow"] == [{**MONDAYS, "name": LONGEST}]
    # an empty one, or spaces alone, is no name
    for none in ("", "   ", None):
        assert save(h, slow=[{**MONDAYS, "name": none}], slow_names=True)["slow"] == [MONDAYS]
    # two slow times can be called alike: nothing holds a name to one of them
    twice = [{**MONDAYS, "name": "Slow days"}, {**TUESDAYS, "name": "Slow days"}]
    assert save(h, slow=twice, slow_names=True)["slow"] == twice


@pytest.mark.parametrize(
    ("body", "words"),
    [
        ({"slow": [{**MONDAYS, "name": LONGEST + "s"}]}, "a slow time's name is 30 characters at the most"),
        ({"slow": [{**AFTERNOONS, "name": "x" * 31}]}, "a slow time's name is 30 characters at the most"),
        ({"slow": [{**MONDAYS, "name": 7}]}, "a slow time's name is text, 30 characters at the most"),
        ({"slow": [{**MONDAYS, "name": ["Early bird"]}]}, "a slow time's name is text, 30 characters at the most"),
    ],
)
def test_a_name_that_is_none_is_refused_in_words(body, words):
    h = Hub(now=at(12))
    save(h, per_dollar="1", slow=[QUIET], slow_names=True)
    answer = put(h, slow_names=True, **body)
    assert answer.status_code == 422, answer.text
    assert answer.json()["detail"] == {"error": "bad_value", "message": words}
    assert rules(h)["slow"] == [QUIET]


def test_names_are_read_with_care():
    rule = {
        "from": "2026-01-01",
        "per_dollar": "1",
        "slow": [{**MONDAYS, "name": "x" * 40}, {**TUESDAYS, "name": 7}, {**EARLY_HOURS, "name": " Early   bird "}],
    }
    read = Points.of({"rules": [rule]}).rules[0]
    # a name written by hand that is none is left out or cut, and its slow time stands
    assert [one.stored() for one in read.slow] == [{**MONDAYS, "name": "x" * 30}, TUESDAYS, EARLY]
    assert Points.of(Points.of({"rules": [rule]}).stored()) == Points.of({"rules": [rule]})


def test_a_name_typed_before_a_rate_is_kept_for_when_one_is_set():
    h = Hub(now=at(12))
    assert save(h, slow=[EARLY], slow_names=True)["slow"] == [EARLY]
    assert save(h, per_dollar="1")["slow"] == [EARLY]


# --- how it is said --------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "lines"),
    [
        # one line where the name, the rate and the days fit it
        (QUIET, ("Quiet Mondays: double points on Mondays",)),
        (TREAT, ("Tuesday treat: triple points on Tuesdays",)),  # forty characters: the narrowest paper's line
        ({**MONDAYS, "name": "早鸟"}, ("早鸟: double points on Mondays",)),
        ({"days": WEEK, "times": "2", "name": "Always"}, ("Always: double points every day",)),
        # too long for one: the rate ends the first line, and the days and hours are the next
        (EARLY, ("Early bird: double points", "Mondays to Thursdays, 4 PM to 6 PM")),
        (
            {"days": WEEK, "times": "2", "from": "14:00", "until": "17:00", "name": "Afternoon tea"},
            ("Afternoon tea: double points", "Every day, 2 PM to 5 PM"),
        ),
        (
            {"days": [MON, TUE, 4], "times": "1.5", "name": "Slow start"},
            ("Slow start: 1.5 times the points", "Mondays, Tuesdays and Fridays"),
        ),
        # days and hours too long for one line together: the hours have the third
        (
            {"days": [MON, 2, 4], "times": "2", "from": "11:30", "until": "14:30", "name": "Lunch club"},
            ("Lunch club: double points", "Mondays, Wednesdays and Fridays", "from 11:30 AM to 2:30 PM"),
        ),
        # a long name and a long rate: the name has a line of its own, over the slow time as it always read
        ({**MONDAYS, "times": "1.5", "name": LONGEST}, (LONGEST, "1.5 times the points on Mondays")),
        (
            {**EARLY_HOURS, "times": "2.25", "name": LONGEST},
            (LONGEST, "2.25 times the points on Mondays to Thursdays", "from 4 PM to 6 PM"),
        ),
    ],
)
def test_how_a_slow_time_with_a_name_is_said(given, lines):
    read = slow_of(given)
    assert read.lines() == lines and read.stored() == given and not read.is_date
    # the name is never cut in two: it stands whole on the first line
    assert lines[0].startswith(given["name"])
    assert all(len(line) <= BILL_LINE for line in lines if "2.25" not in line)
    # without its name it is the slow time it was
    bare = read.bare
    assert bare == slow_of({key: value for key, value in given.items() if key != "name"}) and bare.bare is bare
    # as one sentence it is the name, and then the slow time as it always read
    assert read.words() == f"{given['name']}: {bare.words()[0].lower()}{bare.words()[1:]}"


def test_one_with_no_name_is_said_as_it_always_was():
    assert slow_of(MONDAYS).lines() == ("Double points on Mondays",)
    assert slow_of(EARLY_HOURS).lines() == ("Double points on Mondays to Thursdays", "from 4 PM to 6 PM")
    assert slow_of(MONDAYS).name == "" and "name" not in slow_of(MONDAYS).stored()
    # a save that says nothing of names reads none, whatever came with it
    assert slow_of(QUIET, named=False) == slow_of(MONDAYS)


# --- on the bill -----------------------------------------------------------------------------------------------------


def test_the_bill_says_the_name_with_its_days():
    h = named(EARLY, TREAT, {"days": [5, 6], "times": "1.5"}, on_bill=True, slow_on_bill=True, worth="10")
    came(h, "n0", ago(LAST_TUESDAY - 1, 12))  # a Wednesday at noon: the plain rate
    walk_in(h, "w-1")  # Monday at nine in the evening: outside the early hours
    assert said(bill(h)) == [
        "Novak has 17 points",
        "worth $1.70 off a check",
        "This check earns 17 more points",
        "Early bird: double points",
        "Mondays to Thursdays, 4 PM to 6 PM",
        "Tuesday treat: triple points on Tuesdays",
        "1.5 times the points on Saturdays and Sundays",  # one nobody named reads as it did
    ]
    # with the bills not naming the slow days, no bill says the name of one
    save(h, slow_on_bill=False)
    assert said(bill(h))[-1] == "This check earns 17 more points"


def test_on_the_day_itself_the_bill_says_the_name_beside_today():
    h = named(QUIET, TREAT, on_bill=True, slow_on_bill=True)
    walk_in(h, "w-1")
    # the slow time the check earns by is said beside "today" and not named again under it
    assert said(bill(h)) == [
        "Novak earns 34 points on this check",
        "Double points today: Quiet Mondays",
        "Tuesday treat: triple points on Tuesdays",
    ]
    # with the bills not naming the slow days, "today" still says why: it is what the check earns
    save(h, slow_on_bill=False)
    assert said(bill(h)) == ["Novak earns 34 points on this check", "Double points today: Quiet Mondays"]
    # the copy of the paid check says "that day"
    close(h, "w-1")
    assert said(bill(h)) == [
        "Novak has 34 points",
        "This check earned 34 points",
        "Double points that day: Quiet Mondays",
    ]


def test_within_its_hours_the_bill_says_the_name_and_outside_them_it_does_not():
    h = named(EARLY, on_bill=True, slow_on_bill=True)
    h.now = at(16, 30)
    walk_in(h, "w-1")
    assert said(bill(h)) == ["Novak earns 34 points on this check", "Double points today: Early bird"]
    h.now = at(18, 5)  # opened a minute before: after six, when the hours are over
    walk_in(h, "w-2", "B5")
    assert said(bill(h, "w-2")) == [
        "Novak earns 17 points on this check",
        "Early bird: double points",
        "Mondays to Thursdays, 4 PM to 6 PM",
    ]
    # a table seated within the hours earns by them whenever it asks for its bill
    h.now = at(20)
    assert said(bill(h, "w-1")) == ["Novak earns 34 points on this check", "Double points today: Early bird"]


def test_a_name_too_long_to_stand_beside_today_stands_under_it():
    h = named({**MONDAYS, "times": "1.5", "name": LONGEST}, on_bill=True)
    walk_in(h, "w-1")
    assert said(bill(h)) == ["Novak earns 26 points on this check", "1.5 times the points today", LONGEST]
    assert all(len(line) <= BILL_LINE for line in said(bill(h)))


def test_an_order_for_a_later_day_says_that_days_name():
    h = named(TREAT, QUIET, on_bill=True, slow_on_bill=True)
    # rung on Monday evening for Tuesday at noon: Tuesday's rate and Tuesday's name
    another(h, "l1", h.now + 1, GTC, EGGROLL, promised_at=at(12, day=17))
    assert said(bill(h, "l1")) == [
        "Linda earns 52 points on this check",
        "Triple points that day: Tuesday treat",
        "Quiet Mondays: double points on Mondays",
    ]


def test_the_name_is_said_only_where_its_slow_time_is_what_the_check_earns_by():
    birthday = {**TODAYS, "name": "Our birthday"}
    # two slow times hold on a Monday: the one that earns more is the one the check earns by
    h = named(QUIET, {"days": [MON], "times": "3", "name": "Big Mondays"}, on_bill=True)
    walk_in(h, "w-1")
    assert said(bill(h)) == ["Novak earns 52 points on this check", "Triple points today: Big Mondays"]
    # the one that earns more has no name: "today" alone, and not the other's name
    plain = named(QUIET, {"days": [MON], "times": "3"}, on_bill=True)
    walk_in(plain, "w-1")
    assert said(bill(plain)) == ["Novak earns 52 points on this check", "Triple points today"]
    # a date and a slow time that earn alike: the date's name is the one said
    both = named(QUIET, dates=[birthday], names=True, on_bill=True)
    walk_in(both, "w-1")
    assert said(bill(both)) == ["Novak earns 34 points on this check", "Double points today: Our birthday"]
    # a date nobody named, at the rate of a slow time that has a name: the slow time's
    unnamed = named(QUIET, dates=[TODAYS], names=True, on_bill=True)
    walk_in(unnamed, "w-1")
    assert said(bill(unnamed)) == ["Novak earns 34 points on this check", "Double points today: Quiet Mondays"]
    # the slow time earns more than the date: its name
    more = named({**QUIET, "times": "3"}, dates=[birthday], names=True, on_bill=True)
    walk_in(more, "w-1")
    assert said(bill(more))[-1] == "Triple points today: Quiet Mondays"
    # and a slow time nobody named says "today" alone, as before
    old = named(MONDAYS, on_bill=True)
    walk_in(old, "w-1")
    assert said(bill(old))[-1] == "Double points today"


def test_a_bill_that_asks_for_a_number_says_the_name_too():
    h = named(QUIET, EARLY, ask_number=True, slow_on_bill=True, worth="10")
    nobodys(h)
    assert said(bill(h)) == [
        "This check would earn you 34 points",
        "Double points today: Quiet Mondays",
        "worth $3.40 off a later check",
        "Give us your phone number to earn them",
        "Early bird: double points",
        "Mondays to Thursdays, 4 PM to 6 PM",
    ]


def test_a_bill_of_drinks_alone_or_of_a_catering_order_says_no_name():
    h = named(QUIET, TREAT, on_bill=True, slow_on_bill=True, alcohol=True)
    check(h, "w-1", "B4", BEER)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said(bill(h)) == ["Novak earns 6 points on this check"]
    another(h, "c1", h.now + 1, (GTC, 10), channel="catering")
    assert said(bill(h, "c1")) == ["Linda earns 139 points on this check"]


def test_the_sample_bill_names_them_as_a_bill_does():
    h = named(QUIET, EARLY, on_bill=True, slow_on_bill=True)
    lines = said(sample(h))
    # the sample is of no day, so it earns by none of them and names every one
    assert lines[-3:] == [
        "Quiet Mondays: double points on Mondays",
        "Early bird: double points",
        "Mondays to Thursdays, 4 PM to 6 PM",
    ]


# --- a name earns nothing ---------------------------------------------------------------------------------------------


def test_a_name_earns_nothing_and_moves_no_figure():
    plain, called = slowed(MONDAYS, TUESDAYS), named(QUIET, TREAT)
    for h in (plain, called):
        came(h, "n1", at(12))
        came(h, "n2", ago(LAST_TUESDAY, 12), LINDA, "Linda")
    assert earned(plain, NOVAK) == earned(called, NOVAK) == {"n1": (34, "")}
    assert earned(plain, LINDA) == earned(called, LINDA) == {"n2": (52, "")}
    assert times_said(plain, NOVAK) == times_said(called, NOVAK) == {"n1": "2"}
    assert has(plain, NOVAK) == has(called, NOVAK) == 34
    assert called.c.get("/reports/day").json() == plain.c.get("/reports/day").json()
    assert Decimal(called.c.get("/orders/n1/check").json()["total"]) == Decimal(
        plain.c.get("/orders/n1/check").json()["total"]
    )


def test_an_alcoholic_drink_earns_no_more_whatever_the_slow_time_is_called():
    plain, called = slowed(MONDAYS, alcohol=True, on_bill=True), named(QUIET, alcohol=True, on_bill=True)
    for h in (plain, called):
        # dinner with a beer on a slow Monday: the food doubled, the beer at the plain rate
        came(h, "b1", ago(LAST_MONDAY, 19), NOVAK, "Novak", GTC, EGGROLL, BEER)
        # and a tab of beers alone: the plain rate
        came(h, "b2", ago(LAST_MONDAY, 12), LINDA, "Linda", BEER, BEER)
    assert earned(called, NOVAK) == earned(plain, NOVAK) == {"b1": (41, "")}  # 2 x 17.45 + 6.50
    assert earned(called, LINDA) == earned(plain, LINDA) == {"b2": (13, "")}
    assert times_said(called, LINDA) == {"b2": None}
    # its bill says neither a rate nor the name
    check(called, "w-1", "B4", BEER)
    type_number(called, "w-1", LINDA, "Linda")
    assert said(bill(called)) == ["Linda has 13 points", "This check earns 6 more points"]


def test_a_name_makes_no_version_of_the_rules():
    h = slowed(MONDAYS, TUESDAYS)
    came(h, "n1", ago(LAST_TUESDAY, 12))  # the 10th: triple
    came(h, "n2", at(12))  # today: double
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}
    since = rules(h)["from"]
    assert len(versions(h)) == 1
    # names typed today: the rules in force carry them, from the day they always counted from
    told = save(h, slow=[QUIET, TREAT], slow_names=True)
    assert told["slow"] == [QUIET, TREAT]
    assert len(versions(h)) == 1 and told["from"] == since and told["earlier"] == []
    assert versions(h)[0]["slow"] == [QUIET, TREAT]
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}
    # a name changed and a name taken off are no version either
    told = save(h, slow=[{**MONDAYS, "name": "Monday madness"}, TUESDAYS], slow_names=True)
    assert told["slow"] == [{**MONDAYS, "name": "Monday madness"}, TUESDAYS]
    assert len(versions(h)) == 1 and told["from"] == since
    # a change to what earns is one, and takes the names along; the rules before it keep theirs
    told = save(h, slow=[{**MONDAYS, "name": "Monday madness"}, {**TREAT, "times": "2"}], slow_names=True)
    assert len(versions(h)) == 2 and told["from"] == "2026-11-16"
    assert told["slow"] == [{**MONDAYS, "name": "Monday madness"}, {**TREAT, "times": "2"}]
    assert told["earlier"][0]["slow"] == [{**MONDAYS, "name": "Monday madness"}, TUESDAYS]
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}


def test_two_parts_of_one_day_can_each_have_a_name():
    lunch = {"days": [TUE], "times": "2", "from": "11:00", "until": "15:00", "name": "Tuesday lunch"}
    dinner = {"days": [TUE], "times": "3", "from": "17:00", "until": "21:00", "name": "Tuesday dinner"}
    h = named(lunch, dinner, on_bill=True, slow_on_bill=True)
    assert rules(h)["slow"] == [lunch, dinner]
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak earns 17 points on this check",
        "Tuesday lunch: double points",
        "Tuesdays, 11 AM to 3 PM",
        "Tuesday dinner: triple points",
        "Tuesdays, 5 PM to 9 PM",
    ]


# --- a screen from before these names -----------------------------------------------------------------------------


def test_a_screen_from_before_these_names_that_saves_its_slow_times_whole_takes_none_away():
    h = Hub(now=at(12))
    save(h, per_dollar="1", slow=[QUIET, EARLY, TUESDAYS], slow_names=True)
    # it read the slow times, knows of no names, and sends them back as it holds them
    told = save(h, per_dollar="2", slow=[MONDAYS, EARLY_HOURS, TUESDAYS])
    assert told["slow"] == [QUIET, EARLY, TUESDAYS]
    # one that says the names of its dates and nothing of these is such a screen too
    assert save(h, slow=[MONDAYS, EARLY_HOURS, TUESDAYS], dates=[FRIDAY], names=True)["slow"] == [
        QUIET,
        EARLY,
        TUESDAYS,
    ]
    # a rate or the hours changed there: the slow time of those days keeps its name
    told = save(h, slow=[{**MONDAYS, "times": "3"}, {**EARLY_HOURS, "from": "15:00", "until": "17:30"}, TUESDAYS])
    assert told["slow"] == [{**QUIET, "times": "3"}, {**EARLY, "from": "15:00", "until": "17:30"}, TUESDAYS]
    # put in another order there: each name goes with its slow time
    told = save(h, slow=[TUESDAYS, {**EARLY_HOURS, "from": "15:00", "until": "17:30"}, {**MONDAYS, "times": "3"}])
    assert [one.get("name") for one in told["slow"]] == [None, "Early bird", "Quiet Mondays"]
    # one it adds has no name, even on the days of one that has: a name goes to one slow time
    told = save(h, slow=[QUIET, EARLY, {**EARLY_HOURS, "times": "1.5", "from": "20:00", "until": "22:00"}])
    assert [one.get("name") for one in told["slow"]] == ["Quiet Mondays", "Early bird", None]
    # its days changed there: it is another slow time, and has no name
    told = save(h, slow=[{"days": [MON, TUE], "times": "2"}, EARLY_HOURS])
    assert told["slow"] == [{"days": [MON, TUE], "times": "2"}, EARLY]
    # one it takes off is gone with its name, and does not come back with it
    assert save(h, slow=[MONDAYS])["slow"] == [MONDAYS]
    assert save(h, slow=[MONDAYS, EARLY_HOURS])["slow"] == [MONDAYS, EARLY_HOURS]
    # even a name it sends is not taken: it says nothing of these names
    assert save(h, slow=[{**MONDAYS, "name": "Typed elsewhere"}])["slow"] == [MONDAYS]
    # a save that says nothing of the slow times keeps them, names and all
    save(h, slow=[QUIET, EARLY], slow_names=True)
    assert save(h, on_bill=True)["slow"] == [QUIET, EARLY]
    assert save(h, per_dollar="1", dates=[FRIDAY], names=True)["slow"] == [QUIET, EARLY]


def test_a_screen_that_says_its_names_can_take_one_off():
    h = Hub(now=at(12))
    save(h, per_dollar="1", slow=[QUIET, EARLY], slow_names=True)
    assert save(h, slow=[MONDAYS, EARLY], slow_names=True)["slow"] == [MONDAYS, EARLY]
    # `slow_names` is true or false, and false is a screen that says none
    answer = put(h, slow_names="perhaps")
    assert answer.status_code == 422, answer.text
    assert save(h, slow=[MONDAYS, EARLY_HOURS], slow_names=False)["slow"] == [MONDAYS, EARLY]
    # saying the names of the slow times says nothing of the names of the dates
    save(h, dates=[{**FRIDAY, "name": "Snow day"}], names=True)
    assert save(h, slow=[QUIET], dates=[FRIDAY], slow_names=True)["dates"] == [{**FRIDAY, "name": "Snow day"}]


def test_the_name_a_slow_time_keeps_goes_by_its_days_and_its_hours():
    lunch = slow_of({"days": [MON], "times": "2", "from": "11:00", "until": "15:00", "name": "Lunch"})
    dinner = slow_of({"days": [MON], "times": "2", "from": "17:00", "until": "21:00", "name": "Dinner"})
    early, quiet = slow_of(EARLY), slow_of({**TUESDAYS, "name": "Tuesday treat"})
    was = (lunch, dinner, early, quiet)

    def kept(*read: Slow) -> list[str]:
        return [one.name for one in slow_names_kept(read, was)]

    # the same days and hours: its name, whatever its rate and wherever it stands in the list
    assert kept(replace_times(dinner.bare, "3"), lunch.bare, early.bare) == ["Dinner", "Lunch", "Early bird"]
    # the hours of one changed: the one name of its days that nobody took
    assert kept(lunch.bare, slow_of({"days": [MON], "times": "2", "from": "17:00", "until": "22:00"})) == [
        "Lunch",
        "Dinner",
    ]
    assert kept(slow_of({"days": [TUE], "times": "3", "from": "17:00", "until": "21:00"})) == ["Tuesday treat"]
    # the hours of both changed: nobody can say which is which, so neither has a name
    moved = [
        slow_of({"days": [MON], "times": "2", "from": f"{hour}:30", "until": f"{hour + 3}:30"}) for hour in (11, 17)
    ]
    assert kept(*moved) == ["", ""]
    # another one of the same days beside the one that has the name takes none
    assert kept(early.bare, slow_of({**EARLY_HOURS, "from": "20:00", "until": "22:00"})) == ["Early bird", ""]
    # other days: none; and what it was sent with is not read
    assert kept(slow_of({"days": [MON, TUE], "times": "2"}), slow_of(MONDAYS)) == ["", ""]
    assert kept(slow_of({**MONDAYS, "name": "Typed elsewhere"})) == [""]
    # nothing had a name: nothing has one
    assert slow_names_kept((slow_of(QUIET),), ()) == (slow_of(MONDAYS),)
    assert slow_names_kept((), was) == ()


def replace_times(one: Slow, times: str) -> Slow:
    return slow_of({**one.stored(), "times": times})


def test_the_rules_keep_a_slow_times_name_out_of_what_earns():
    plain = Rule(TODAY, Decimal(1), slow=(slow_of(MONDAYS), slow_of(TUESDAYS)))
    called = Rule(TODAY, Decimal(1), slow=(slow_of(QUIET), slow_of(TREAT)))
    assert plain.same_as(called) and called.same_as(plain) and plain != called
    assert plain.named_as(called) == called and called.named_as(plain) == plain
    assert plain.named_as(plain) is plain
    # the slow times stay in the owner's order, whatever order the other has them in
    turned = Rule(TODAY, Decimal(1), slow=(slow_of(TREAT), slow_of(QUIET)))
    assert plain.named_as(turned).slow == called.slow and not plain.same_as(turned)
    # what a check earns by is named
    assert called.named(date(2026, 11, 16), 12 * 60) == "Quiet Mondays"
    assert called.named(date(2026, 11, 17), None) == "Tuesday treat"
    assert called.named(date(2026, 11, 18), 12 * 60) == "" and plain.named(date(2026, 11, 16), 12 * 60) == ""
    # a date before a slow time, where both hold at the rate the check earns
    dated = Rule(TODAY, Decimal(1), slow=(slow_of(QUIET),), dates=(date_of({**TODAYS, "name": "Our birthday"}),))
    assert dated.named(date(2026, 11, 16), 12 * 60) == "Our birthday"
    assert dated.named(date(2026, 11, 23), 12 * 60) == "Quiet Mondays"
    # outside its hours a slow time names nothing
    early = Rule(TODAY, Decimal(1), slow=(slow_of(EARLY),))
    assert early.named(date(2026, 11, 16), 16 * 60) == "Early bird"
    assert early.named(date(2026, 11, 16), 18 * 60) == "" and early.named(date(2026, 11, 20), 16 * 60) == ""


# --- PostgreSQL ------------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_names_are_read_the_same_from_postgres():
    import psycopg

    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
    h = with_parties(Hub(now=ago(40), postgres=DSN))
    settings = PgSettingStore(DSN)
    try:
        h.c.app.state.settings = settings
        save(h, per_dollar="1", slow=[QUIET, EARLY], slow_names=True)
        save(h, on_bill=True, slow_on_bill=True)
        h.now = at(21)
        assert rules(h)["slow"] == [QUIET, EARLY]
        assert settings.get("points")["rules"][0]["slow"] == [QUIET, EARLY]
        walk_in(h, "w-1")
        assert said(bill(h)) == [
            "Novak earns 34 points on this check",
            "Double points today: Quiet Mondays",
            "Early bird: double points",
            "Mondays to Thursdays, 4 PM to 6 PM",
        ]
        # a screen from before these names takes none away here either
        assert save(h, slow=[MONDAYS, EARLY_HOURS])["slow"] == [QUIET, EARLY]
    finally:
        settings.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
