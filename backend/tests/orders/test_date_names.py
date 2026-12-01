"""A name for a date on the bill (docs/points.md, "A name for a date").

A date that earns more, one of a single year or one that comes back every year, can carry a name the owner
types: "Our birthday", "Christmas Eve". Where the bills name the dates they say it beside the day, and on
the day itself the bill says it beside "today". No name unless one is typed, and no bill, check or screen
changes until then. A name earns nothing: no check earns more or less by it, and a name changed makes no
new version of the rules. A screen from before names, which saves its dates whole and says no name, takes
none away."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

from pos.orders.points import (
    BILL_LINE,
    DATE_NAME_MOST,
    Points,
    Rule,
    Slow,
    date_of,
    names_held,
    yearly_date_of,
)

from .test_ask_number_on_bill import nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, Hub, at
from .test_first_visit_points import came
from .test_guests import GTC, TODAY, ago
from .test_one_date_points import CHRISTMAS_EVE, FRIDAY, NEW_YEAR, TODAYS, dated, versions
from .test_points import another, close, earned, has, put, rules, save
from .test_points_on_bill import bill, sample, with_parties
from .test_slow_days import LAST_TUESDAY, MONDAYS
from .test_yearly_date_points import EVERY_16TH, EVERY_20TH, EVERY_CHRISTMAS_EVE, OPENING_DAY, walk_in, yearly

SNOW_DAY = {**FRIDAY, "name": "Snow day"}  # the 20th, four days from the test's today
THE_EVE = {**CHRISTMAS_EVE, "name": "Christmas Eve"}  # a single date, 38 days off
BIRTHDAY = {**EVERY_20TH, "name": "Our birthday"}  # every November 20
EVERY_EVE = {**EVERY_CHRISTMAS_EVE, "name": "Christmas Eve"}
LONGEST = "Customer appreciation week end"  # thirty characters


def said(lines: list[str]) -> list[str]:
    """What a bill says about points, whole: from its first line that speaks of them to the rule or the
    gap that ends them. A name can stand on a line with no other word on it."""
    stripped = [line.strip() for line in lines]
    first = next((at_ for at_, line in enumerate(stripped) if "point" in line.lower()), None)
    if first is None:
        return []
    found = []
    for line in stripped[first:]:
        if not line or set(line) <= {"-", "="}:
            break
        found.append(line)
    return found


def named(*dates: dict, since: int = 40, **more) -> Hub:
    """A hub where a point a dollar and these single dates, names and all, were set `since` days ago, read
    on Monday the 16th at nine in the evening."""
    return dated(*dates, since=since, names=True, **more)


# --- no name unless one is typed --------------------------------------------------------------------------------------


def test_no_date_has_a_name_until_the_owner_types_one():
    assert TODAY == date(2026, 11, 16) and DATE_NAME_MOST == 30
    h = dated(FRIDAY, CHRISTMAS_EVE, yearly=[OPENING_DAY], on_bill=True, slow_on_bill=True)
    held = rules(h)
    assert held["date_name_most"] == DATE_NAME_MOST
    # a date says no name at all, as before
    assert held["dates"] == [FRIDAY, CHRISTMAS_EVE] and held["yearly"] == [OPENING_DAY]
    assert all("name" not in one for one in (*versions(h)[0]["dates"], *versions(h)[0]["yearly"]))
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak earns 17 points on this check",
        "Double points on Fri, Nov 20",
        "Triple points on Thu, Dec 24",
    ]
    # a manager's to type, and anybody's to read
    assert h.c.put("/settings/points", json={"dates": [SNOW_DAY], "names": True}).status_code in (401, 403)
    assert rules(h)["dates"] == [FRIDAY, CHRISTMAS_EVE]


def test_a_name_is_kept_with_its_date_as_it_was_typed():
    h = Hub(now=at(12))
    told = save(h, per_dollar="1", dates=[THE_EVE, SNOW_DAY, NEW_YEAR], yearly=[BIRTHDAY, OPENING_DAY], names=True)
    assert told["dates"] == [SNOW_DAY, THE_EVE, NEW_YEAR]
    assert told["yearly"] == [OPENING_DAY, BIRTHDAY]
    assert versions(h)[-1]["dates"] == told["dates"] and versions(h)[-1]["yearly"] == told["yearly"]
    # the spaces around it and inside it are put right; capitals stay as typed
    spaced = save(h, dates=[{**FRIDAY, "name": "  our   BIG  day \n"}], names=True)["dates"]
    assert spaced == [{**FRIDAY, "name": "our BIG day"}]
    # any writing is a name
    assert save(h, dates=[{**FRIDAY, "name": "春节"}], names=True)["dates"] == [{**FRIDAY, "name": "春节"}]
    # thirty characters at the most
    assert len(LONGEST) == DATE_NAME_MOST
    assert save(h, dates=[{**FRIDAY, "name": LONGEST}], names=True)["dates"] == [{**FRIDAY, "name": LONGEST}]
    # an empty one, or spaces alone, is no name
    for none in ("", "   ", None):
        assert save(h, dates=[{**FRIDAY, "name": none}], names=True)["dates"] == [FRIDAY]
    # a slow time's name is said another way (test_slow_names.py): this save says nothing of those
    assert save(h, slow=[{**MONDAYS, "name": "Mondays!"}])["slow"] == [MONDAYS]


@pytest.mark.parametrize(
    ("dates", "words"),
    [
        ({"dates": [{**FRIDAY, "name": LONGEST + "s"}]}, "a date's name is 30 characters at the most"),
        ({"yearly": [{**EVERY_20TH, "name": "x" * 31}]}, "a date's name is 30 characters at the most"),
        ({"dates": [{**FRIDAY, "name": 7}]}, "a date's name is text, 30 characters at the most"),
        ({"yearly": [{**EVERY_20TH, "name": ["Our birthday"]}]}, "a date's name is text, 30 characters at the most"),
    ],
)
def test_a_name_that_is_none_is_refused_in_words(dates, words):
    h = Hub(now=at(12))
    save(h, per_dollar="1", dates=[SNOW_DAY], names=True)
    answer = put(h, names=True, **dates)
    assert answer.status_code == 422, answer.text
    assert answer.json()["detail"] == {"error": "bad_value", "message": words}
    assert rules(h)["dates"] == [SNOW_DAY] and rules(h)["yearly"] == []


def test_names_are_read_with_care():
    rule = {
        "from": "2026-01-01",
        "per_dollar": "1",
        "dates": [{**FRIDAY, "name": "x" * 40}, {**NEW_YEAR, "name": 7}, {**CHRISTMAS_EVE, "name": " Christmas  Eve "}],
        "yearly": [{**EVERY_20TH, "name": ["no"]}, {**OPENING_DAY, "name": "The day we opened, long ago, in March"}],
    }
    read = Points.of({"rules": [rule]}).rules[0]
    # a name written by hand that is none is left out or cut, and its date stands
    assert [one.stored() for one in read.dates] == [
        {**FRIDAY, "name": "x" * 30},
        {**CHRISTMAS_EVE, "name": "Christmas Eve"},
        NEW_YEAR,
    ]
    assert [one.stored() for one in read.yearly] == [
        {**OPENING_DAY, "name": "The day we opened, long ago, i"},
        EVERY_20TH,
    ]
    assert Points.of(Points.of({"rules": [rule]}).stored()) == Points.of({"rules": [rule]})
    # the same day, hours and rate twice is one date, and the one with a name
    twice = Points.of({"rules": [{**rule, "dates": [FRIDAY, SNOW_DAY, {**FRIDAY, "name": "Other"}], "yearly": []}]})
    assert [one.stored() for one in twice.rules[0].dates] == [SNOW_DAY]


def test_a_name_typed_before_a_rate_is_kept_for_when_one_is_set():
    h = Hub(now=at(12))
    assert save(h, dates=[SNOW_DAY], yearly=[BIRTHDAY], names=True)["dates"] == [SNOW_DAY]
    told = save(h, per_dollar="1")
    assert (told["dates"], told["yearly"]) == ([SNOW_DAY], [BIRTHDAY])


# --- how it is said --------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "lines"),
    [
        # one line where the rate, the name and the day fit it
        (SNOW_DAY, ("Double points on Snow day, Fri, Nov 20",)),
        ({**NEW_YEAR, "name": "New Year"}, ("Double points on New Year, Fri, Jan 1",)),
        ({**NEW_YEAR, "name": "Reopening"}, ("Double points on Reopening, Fri, Jan 1",)),
        # too long for one: the name ends the first line, and the day is the next
        ({**CHRISTMAS_EVE, "name": "Our birthday"}, ("Triple points on Our birthday", "Thu, Dec 24")),
        (THE_EVE, ("Triple points on Christmas Eve", "Thu, Dec 24")),
        ({**CHRISTMAS_EVE, "name": "春节"}, ("Triple points on 春节, Thu, Dec 24",)),
        # hours go with the day
        (
            {**SNOW_DAY, "from": "14:00", "until": "17:00"},
            ("Double points on Snow day", "Fri, Nov 20, 2 PM to 5 PM"),
        ),
        (
            {**THE_EVE, "from": "17:00", "until": "24:00"},
            ("Triple points on Christmas Eve", "Thu, Dec 24, 5 PM to midnight"),
        ),
        # a long rate and a long name: the name has a line of its own
        (
            {"date": "2027-09-29", "times": "2.25", "name": LONGEST, "from": "12:30", "until": "23:30"},
            ("2.25 times the points", f"on {LONGEST}", "Wed, Sep 29, 12:30 PM to 11:30 PM"),
        ),
        ({**FRIDAY, "name": LONGEST}, ("Double points", f"on {LONGEST}", "Fri, Nov 20")),
    ],
)
def test_how_a_date_with_a_name_is_said(given, lines):
    read = date_of(given)
    assert read.lines() == lines and read.stored() == given
    # no line is longer than the narrowest paper, so no paper cuts a name in two
    assert all(len(line) <= BILL_LINE for line in read.lines())
    # as one sentence it is the rate, the name, the day and the hours
    assert read.words().startswith(f"{lines[0].split(' on ')[0]} on {given['name']}, ")
    # without its name it is the date it was
    bare = read.bare
    assert bare == date_of({key: value for key, value in given.items() if key != "name"}) and bare.bare is bare


def test_one_that_comes_back_every_year_is_said_by_the_day_it_falls_on():
    read = yearly_date_of(EVERY_EVE)
    assert read.name == "Christmas Eve" and read.stored() == EVERY_EVE
    assert read.words() == "Triple points on Christmas Eve, every Dec 24"
    falls = read.dated(read.next_on(date(2026, 11, 17)))
    assert falls.lines() == ("Triple points on Christmas Eve", "Thu, Dec 24")
    assert yearly_date_of(BIRTHDAY).dated(date(2027, 11, 20)).lines() == (
        "Double points on Our birthday",
        "Sat, Nov 20",
    )
    assert yearly_date_of({**OPENING_DAY, "name": "Opening"}).dated(date(2027, 3, 17)).lines() == (
        "1.5 times the points on Opening",
        "Wed, Mar 17",
    )


# --- on the bill -----------------------------------------------------------------------------------------------------


def test_the_bill_says_the_name_beside_the_day():
    h = named(SNOW_DAY, THE_EVE, NEW_YEAR, on_bill=True, slow_on_bill=True, worth="10")
    came(h, "n0", ago(LAST_TUESDAY, 12))
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak has 17 points",
        "worth $1.70 off a check",
        "This check earns 17 more points",
        "Double points on Snow day, Fri, Nov 20",
        "Triple points on Christmas Eve",
        "Thu, Dec 24",
        "Double points on Fri, Jan 1",  # one nobody named reads as it did
    ]
    # with the bills not naming the days to come, no bill says a name of one
    save(h, slow_on_bill=False)
    assert said(bill(h))[-1] == "This check earns 17 more points"


def test_one_that_comes_back_every_year_is_named_in_the_thirty_days_before():
    h = yearly(BIRTHDAY, EVERY_EVE, names=True, on_bill=True, slow_on_bill=True)
    walk_in(h, "w-1")
    # the 20th is four days off; Christmas Eve is 38 days off, so no bill names it yet
    assert said(bill(h)) == ["Novak earns 17 points on this check", "Double points on Our birthday", "Fri, Nov 20"]
    h.now = at(12, day=25)
    walk_in(h, "w-2", "B5")
    assert said(bill(h, "w-2")) == [
        "Novak earns 17 points on this check",
        "Triple points on Christmas Eve",
        "Thu, Dec 24",
    ]


def test_three_dates_at_the_most_are_named_and_a_name_takes_no_place():
    tuesdays = {"days": [1], "times": "3"}
    hours = {**SNOW_DAY, "from": "14:00", "until": "17:00"}
    far = {"date": "2027-03-17", "times": "1.5", "name": "St. Patrick's Day"}
    h = named(far, NEW_YEAR, THE_EVE, hours, slow=[tuesdays], on_bill=True, slow_on_bill=True)
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak earns 17 points on this check",
        "Triple points on Tuesdays",
        "Double points on Snow day",
        "Fri, Nov 20, 2 PM to 5 PM",
        "Triple points on Christmas Eve",
        "Thu, Dec 24",
        "Double points on Fri, Jan 1",
    ]
    # once Friday is over the next three are named, the far one with its name on a line of its own
    h.now = at(12, day=21)
    walk_in(h, "w-2", "B5")
    assert said(bill(h, "w-2"))[-4:] == [
        "Double points on Fri, Jan 1",
        "1.5 times the points",
        "on St. Patrick's Day",
        "Wed, Mar 17",
    ]


def test_on_the_day_itself_the_bill_says_the_name_beside_today():
    h = named({**TODAYS, "name": "Our birthday"}, SNOW_DAY, on_bill=True, slow_on_bill=True)
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak earns 34 points on this check",
        "Double points today: Our birthday",
        "Double points on Snow day, Fri, Nov 20",
    ]
    # with the bills not naming the days to come, "today" still says why: it is what the check earns
    save(h, slow_on_bill=False)
    assert said(bill(h)) == ["Novak earns 34 points on this check", "Double points today: Our birthday"]
    # the copy of the paid check says "that day"
    close(h, "w-1")
    assert said(bill(h)) == [
        "Novak has 34 points",
        "This check earned 34 points",
        "Double points that day: Our birthday",
    ]
    # one that comes back every year says its name on its day too
    every = yearly({**EVERY_16TH, "name": "Our birthday"}, names=True, on_bill=True)
    walk_in(every, "w-1")
    assert said(bill(every))[-1] == "Double points today: Our birthday"


def test_a_name_too_long_to_stand_beside_today_stands_under_it():
    h = named({**TODAYS, "times": "1.5", "name": LONGEST}, on_bill=True)
    walk_in(h, "w-1")
    assert said(bill(h)) == ["Novak earns 26 points on this check", "1.5 times the points today", LONGEST]
    assert all(len(line) <= BILL_LINE for line in said(bill(h)))


def test_outside_its_hours_and_on_another_day_no_bill_says_today_or_the_name():
    late = named({**TODAYS, "name": "Our birthday", "from": "14:00", "until": "17:00"}, SNOW_DAY, on_bill=True)
    walk_in(late, "w-1")  # opened at nine in the evening
    assert said(bill(late)) == ["Novak earns 17 points on this check"]
    # an order rung today for Friday earns by Friday, and says Friday's name
    h = named(SNOW_DAY, THE_EVE, on_bill=True, slow_on_bill=True)
    another(h, "l1", h.now + 1, GTC, EGGROLL, promised_at=at(12, day=20))
    assert said(bill(h, "l1")) == [
        "Linda earns 34 points on this check",
        "Double points that day: Snow day",
        "Triple points on Christmas Eve",
        "Thu, Dec 24",
    ]


def test_the_name_is_said_only_where_its_date_is_what_the_check_earns_by():
    mondays_triple = {"days": [0], "times": "3"}
    # a slow time of the week earns more today than the date does: the check earns by the Mondays
    h = named({**TODAYS, "name": "Our birthday"}, slow=[mondays_triple], on_bill=True)
    walk_in(h, "w-1")
    assert said(bill(h)) == ["Novak earns 52 points on this check", "Triple points today"]
    # where both earn alike the date's name is said
    same = named({**TODAYS, "name": "Our birthday"}, slow=[MONDAYS], on_bill=True)
    walk_in(same, "w-1")
    assert said(bill(same)) == ["Novak earns 34 points on this check", "Double points today: Our birthday"]
    # of a single date and one of every year on one day, the one that earns more
    both = named(
        {**TODAYS, "name": "Snow day"}, yearly=[{**EVERY_16TH, "times": "3", "name": "Our birthday"}], on_bill=True
    )
    walk_in(both, "w-1")
    assert said(bill(both))[-1] == "Triple points today: Our birthday"
    # and a date nobody named says "today" alone, as before
    plain = named(TODAYS, on_bill=True)
    walk_in(plain, "w-1")
    assert said(bill(plain))[-1] == "Double points today"


def test_a_bill_that_asks_for_a_number_says_the_name_too():
    h = named({**TODAYS, "name": "Our birthday"}, SNOW_DAY, ask_number=True, slow_on_bill=True, worth="10")
    nobodys(h)
    assert said(bill(h)) == [
        "This check would earn you 34 points",
        "Double points today: Our birthday",
        "worth $3.40 off a later check",
        "Give us your phone number to earn them",
        "Double points on Snow day, Fri, Nov 20",
    ]


def test_a_bill_of_drinks_alone_or_of_a_catering_order_says_no_name():
    h = named({**TODAYS, "name": "Our birthday"}, SNOW_DAY, on_bill=True, slow_on_bill=True, alcohol=True)
    check(h, "w-1", "B4", BEER)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said(bill(h)) == ["Novak earns 6 points on this check"]
    another(h, "c1", h.now + 1, (GTC, 10), channel="catering")
    assert said(bill(h, "c1")) == ["Linda earns 139 points on this check"]


def test_the_sample_bill_names_them_as_a_bill_does():
    h = named({**TODAYS, "name": "Our birthday"}, SNOW_DAY, THE_EVE, on_bill=True, slow_on_bill=True)
    lines = said(sample(h))
    assert lines[-3:] == ["Double points on Snow day, Fri, Nov 20", "Triple points on Christmas Eve", "Thu, Dec 24"]
    assert not any("Our birthday" in line for line in lines)  # today's own is on no bill but its own


# --- a name earns nothing ---------------------------------------------------------------------------------------------


def test_a_name_earns_nothing_and_moves_no_figure():
    plain, called = dated(TODAYS, FRIDAY), named({**TODAYS, "name": "Our birthday"}, SNOW_DAY)
    for h in (plain, called):
        came(h, "n1", at(12))
    assert earned(plain, NOVAK) == earned(called, NOVAK) == {"n1": (34, "")}
    assert has(plain, NOVAK) == has(called, NOVAK) == 34
    day = called.c.get("/reports/day").json()
    assert day == plain.c.get("/reports/day").json()
    assert Decimal(called.c.get("/orders/n1/check").json()["total"]) == Decimal(
        plain.c.get("/orders/n1/check").json()["total"]
    )


def test_a_name_makes_no_version_of_the_rules():
    h = named(TODAYS, FRIDAY, {"date": "2026-11-10", "times": "3"}, yearly=[EVERY_20TH])
    came(h, "n1", ago(LAST_TUESDAY, 12))  # the 10th: triple
    came(h, "n2", at(12))  # today: double
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}
    since = rules(h)["from"]
    assert len(versions(h)) == 1
    # names typed today: the rules in force carry them, from the day they always counted from
    told = save(h, dates=[{**TODAYS, "name": "Our birthday"}, SNOW_DAY], yearly=[BIRTHDAY], names=True)
    assert told["dates"] == [{**TODAYS, "name": "Our birthday"}, SNOW_DAY] and told["yearly"] == [BIRTHDAY]
    assert len(versions(h)) == 1 and told["from"] == since and told["earlier"] == []
    # the date that is past stands in them as it was, and every check keeps what it earned
    assert {"date": "2026-11-10", "times": "3"} in versions(h)[0]["dates"]
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}
    # a name changed and a name taken off are no version either
    told = save(h, dates=[{**TODAYS, "name": "Opening day"}, FRIDAY], yearly=[EVERY_20TH], names=True)
    assert told["dates"] == [{**TODAYS, "name": "Opening day"}, FRIDAY] and told["yearly"] == [EVERY_20TH]
    assert len(versions(h)) == 1 and told["from"] == since
    # a change to what earns is one, and takes the names along
    told = save(h, dates=[{**TODAYS, "name": "Opening day"}, {**SNOW_DAY, "times": "3"}], names=True)
    assert len(versions(h)) == 2 and told["from"] == "2026-11-16"
    assert told["dates"] == [{**TODAYS, "name": "Opening day"}, {**SNOW_DAY, "times": "3"}]
    assert told["earlier"][0]["dates"][-2:] == [{**TODAYS, "name": "Opening day"}, FRIDAY]
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}


def test_two_parts_of_one_day_can_each_have_a_name():
    lunch = {**FRIDAY, "from": "11:00", "until": "15:00", "name": "Snow day lunch"}
    dinner = {**FRIDAY, "times": "3", "from": "17:00", "until": "21:00", "name": "Snow day dinner"}
    h = named(lunch, dinner, on_bill=True, slow_on_bill=True)
    assert rules(h)["dates"] == [lunch, dinner]
    walk_in(h, "w-1")
    assert said(bill(h)) == [
        "Novak earns 17 points on this check",
        "Double points on Snow day lunch",
        "Fri, Nov 20, 11 AM to 3 PM",
        "Triple points on Snow day dinner",
        "Fri, Nov 20, 5 PM to 9 PM",
    ]
    # the same day, hours and rate said twice is one date, and the one with a name
    told = save(h, dates=[{**FRIDAY, "name": "Snow day"}, FRIDAY, {**FRIDAY, "name": "Other"}], names=True)
    assert told["dates"] == [SNOW_DAY]


# --- a screen from before names -----------------------------------------------------------------------------------


def test_a_screen_from_before_names_that_saves_its_dates_whole_takes_no_name_away():
    h = Hub(now=at(12))
    save(h, per_dollar="1", dates=[SNOW_DAY, THE_EVE, NEW_YEAR], yearly=[BIRTHDAY, OPENING_DAY], names=True)
    # it read the dates, knows of no names, and sends them back as it holds them
    told = save(h, per_dollar="2", dates=[FRIDAY, CHRISTMAS_EVE, NEW_YEAR], yearly=[EVERY_20TH, OPENING_DAY])
    assert told["dates"] == [SNOW_DAY, THE_EVE, NEW_YEAR] and told["yearly"] == [OPENING_DAY, BIRTHDAY]
    # a rate or the hours changed there: the date of that day keeps its name
    told = save(h, dates=[{**FRIDAY, "times": "3", "from": "17:00", "until": "21:00"}, CHRISTMAS_EVE])
    assert told["dates"] == [{**SNOW_DAY, "times": "3", "from": "17:00", "until": "21:00"}, THE_EVE]
    # ticked Every year there: the name goes with the day to the other list, and back
    told = save(h, dates=[CHRISTMAS_EVE], yearly=[{"month": 11, "day": 20, "times": "3"}, OPENING_DAY])
    assert told["yearly"] == [OPENING_DAY, {"month": 11, "day": 20, "times": "3", "name": "Our birthday"}]
    # a date it adds on a day that has none has no name, and one it takes off is gone with its name
    told = save(h, dates=[NEW_YEAR], yearly=[OPENING_DAY])
    assert (told["dates"], told["yearly"]) == ([NEW_YEAR], [OPENING_DAY])
    assert save(h, dates=[CHRISTMAS_EVE])["dates"] == [CHRISTMAS_EVE]
    # even a name it sends is not taken: it says nothing of names
    assert save(h, dates=[{**CHRISTMAS_EVE, "name": "Typed elsewhere"}])["dates"] == [CHRISTMAS_EVE]
    # a save that says nothing of the dates keeps them, names and all
    save(h, dates=[SNOW_DAY], names=True)
    assert save(h, on_bill=True)["dates"] == [SNOW_DAY]
    assert save(h, per_dollar="1")["dates"] == [SNOW_DAY]


def test_a_screen_that_says_its_names_can_take_one_off():
    h = Hub(now=at(12))
    save(h, per_dollar="1", dates=[SNOW_DAY, THE_EVE], yearly=[BIRTHDAY], names=True)
    told = save(h, dates=[FRIDAY, THE_EVE], yearly=[EVERY_20TH], names=True)
    assert told["dates"] == [FRIDAY, THE_EVE] and told["yearly"] == [EVERY_20TH]
    # `names` is true or false, and false is a screen that says none
    assert put(h, names="perhaps").status_code == 422
    assert save(h, dates=[FRIDAY, CHRISTMAS_EVE], names=False)["dates"] == [FRIDAY, THE_EVE]


def test_the_names_a_date_keeps_go_by_its_day_and_its_hours():
    lunch = {**FRIDAY, "from": "11:00", "until": "15:00", "name": "Lunch"}
    dinner = {**FRIDAY, "from": "17:00", "until": "21:00", "name": "Dinner"}
    rule = Points.of({"rules": [{"from": "2026-01-01", "per_dollar": "1", "dates": [lunch, dinner, THE_EVE]}]}).rules[0]
    names = names_held(rule)
    # the hours it had before, else the first name of its day; a day with no name has none
    assert date_of({**FRIDAY, "from": "17:00", "until": "21:00"}, names).name == "Dinner"
    assert date_of({**FRIDAY, "from": "11:00", "until": "15:00", "times": "3"}, names).name == "Lunch"
    assert date_of(FRIDAY, names).name == "Lunch"
    assert date_of(NEW_YEAR, names).name == "" and names_held(None) == {} and names_held(Rule(TODAY)) == {}
    # a date of every year takes the name of the single date of its day, where no yearly one has one
    assert yearly_date_of(EVERY_CHRISTMAS_EVE, names).name == "Christmas Eve"
    # and where the same day is both, each keeps its own
    both = Points.of({"rules": [{"from": "2026-01-01", "per_dollar": "1", "dates": [SNOW_DAY], "yearly": [BIRTHDAY]}]})
    names = names_held(both.rules[0])
    assert (date_of(FRIDAY, names).name, yearly_date_of(EVERY_20TH, names).name) == ("Snow day", "Our birthday")


def test_the_rules_keep_a_name_out_of_what_earns():
    plain = Rule(TODAY, Decimal(1), dates=(date_of(FRIDAY),), yearly=(yearly_date_of(EVERY_20TH),))
    called = Rule(TODAY, Decimal(1), dates=(date_of(SNOW_DAY),), yearly=(yearly_date_of(BIRTHDAY),))
    assert plain.same_as(called) and called.same_as(plain) and plain != called
    assert plain.named_as(called) == called and called.named_as(plain) == plain
    assert plain.named_as(plain) is plain
    # a date the other has not keeps its own name
    more = Rule(TODAY, Decimal(1), dates=(date_of(SNOW_DAY), date_of(THE_EVE)), yearly=(yearly_date_of(BIRTHDAY),))
    assert more.named_as(plain).dates == (date_of(FRIDAY), date_of(THE_EVE))
    # what a check earns by is named, and a slow time nobody named never is
    assert called.named(date(2026, 11, 20), 12 * 60) == "Snow day"
    assert called.named(date(2027, 11, 20), None) == "Our birthday"
    assert called.named(date(2026, 11, 21), 12 * 60) == "" and plain.named(date(2026, 11, 20), 12 * 60) == ""
    assert Slow((0,), Decimal(2)).bare == Slow((0,), Decimal(2))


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
        today = {**TODAYS, "name": "Our birthday"}
        save(h, per_dollar="1", dates=[today, SNOW_DAY], yearly=[EVERY_EVE], names=True)
        save(h, on_bill=True, slow_on_bill=True)
        h.now = at(21)
        assert rules(h)["dates"] == [today, SNOW_DAY] and rules(h)["yearly"] == [EVERY_EVE]
        assert settings.get("points")["rules"][0]["dates"] == [today, SNOW_DAY]
        walk_in(h, "w-1")
        assert said(bill(h)) == [
            "Novak earns 34 points on this check",
            "Double points today: Our birthday",
            "Double points on Snow day, Fri, Nov 20",
        ]
        # a screen from before names takes none away here either
        assert save(h, dates=[TODAYS, FRIDAY])["dates"] == [today, SNOW_DAY]
    finally:
        settings.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
