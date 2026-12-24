"""A date that comes back every year (docs/points.md, "A date that comes back every year").

Beside the single dates that earn more, the owner names days that earn more in every year: the day the
restaurant opened, Christmas Eve. None until somebody ticks one. Such a date counts as a single date does on
its day, in every year: the day of service, the hour the check was opened at, the most of what holds, no
more for alcoholic drinks or a catering order, no bonus multiplied. It is never past, so nothing drops it.
Where the bills name the slow days they name it too, as the day it next falls on, in the thirty days before
it. A list of its own, so a screen from before it leaves it alone. Nothing is kept for it and no figure
moves by it."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.orders.points import (
    ONE,
    YEARLY_BILL_DAYS,
    YEARLY_MOST,
    Points,
    Rule,
    Slow,
    date_of,
    yearly_date_of,
    yearly_of,
)

from .test_ask_number_on_bill import asked, nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, Hub, at
from .test_first_visit_points import came
from .test_guests import GTC, LINDA, TODAY, ago, one
from .test_one_date_points import CHRISTMAS_EVE, FRIDAY, NEW_YEAR, TODAYS, versions
from .test_points import another, close, earned, has, put, rules, save
from .test_points_on_bill import bill, sample, with_parties
from .test_slow_days import LAST_MONDAY, LAST_TUESDAY, LAST_WEDNESDAY, MONDAYS, TUE, times_said
from .test_slow_days_on_bill import told
from .test_walk_in_number import WALKER

# the test's days: the 16th of November 2026, when it reads, is a Monday; the 10th was a Tuesday
EVERY_10TH = {"month": 11, "day": 10, "times": "2"}
EVERY_16TH = {"month": 11, "day": 16, "times": "2"}  # the test's today
EVERY_20TH = {"month": 11, "day": 20, "times": "2"}  # four days from the test's today, a Friday
EVERY_CHRISTMAS_EVE = {"month": 12, "day": 24, "times": "3"}  # 38 days from the test's today, a Thursday
OPENING_DAY = {"month": 3, "day": 17, "times": "1.5"}
A_YEAR = 365  # from the 16th of November 2026 to the 16th of November 2027


def yearly(*dates: dict, since: int = 40, **more) -> Hub:
    """A hub where a point a dollar and these dates that come back every year were set `since` days ago,
    read on Monday the 16th at nine in the evening."""
    h = with_parties(Hub(now=ago(since)))
    save(h, per_dollar="1", yearly=list(dates), **more)
    h.now = at(21)
    return h


def walk_in(h: Hub, order_id: str, table: str = "B4") -> None:
    """A table's check of $17.45 opened now, with Novak's number typed on it."""
    check(h, order_id, table, GTC, EGGROLL)
    type_number(h, order_id, NOVAK, "Novak")


# --- none until somebody ticks one --------------------------------------------------------------------------------


def test_no_date_comes_back_every_year_until_the_owner_ticks_one():
    assert TODAY == date(2026, 11, 16)
    h = with_parties(Hub(now=ago(40)))
    said = save(h, per_dollar="1")
    assert (said["yearly"], said["yearly_most"], said["yearly_bill_days"]) == ([], YEARLY_MOST, YEARLY_BILL_DAYS)
    assert (YEARLY_MOST, YEARLY_BILL_DAYS) == (12, 30)
    assert "yearly" not in versions(h)[0]
    h.now = at(21)
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n1": (17, "")} and times_said(h, NOVAK) == {"n1": None}
    # a manager's to set, and anybody's to read
    assert h.c.put("/settings/points", json={"yearly": [EVERY_10TH]}).status_code in (401, 403)
    assert rules(h)["yearly"] == []


THIRTEEN = [{"month": 1, "day": day, "times": "2"} for day in range(1, 14)]
NO_DAY = "a date that comes back every year is a month and a day of it, as month 12 and day 24"
NO_RATE = "a date earns more than 1 and at most 10 times the points, to two decimals"
NO_HOURS = "a date's hours are from and until by the clock"


@pytest.mark.parametrize(
    ("dates", "words"),
    [
        ("christmas", "dates that come back every year are a list of 12 at most"),
        (THIRTEEN, "dates that come back every year are a list of 12 at most"),
        (["12-24"], "a date that comes back every year is its month, its day and how many times the points"),
        ([{"times": "2"}], NO_DAY),
        ([{"month": 12, "times": "2"}], NO_DAY),
        ([{"day": 24, "times": "2"}], NO_DAY),
        ([{"month": 13, "day": 1, "times": "2"}], NO_DAY),
        ([{"month": 0, "day": 1, "times": "2"}], NO_DAY),
        ([{"month": 11, "day": 31, "times": "2"}], NO_DAY),  # November has thirty
        ([{"month": 2, "day": 30, "times": "2"}], NO_DAY),
        ([{"month": 12, "day": 0, "times": "2"}], NO_DAY),
        ([{"month": "12", "day": "24", "times": "2"}], NO_DAY),
        ([{"month": 12.0, "day": 24.0, "times": "2"}], NO_DAY),
        ([{"month": True, "day": True, "times": "2"}], NO_DAY),
        ([{"date": "2026-12-24", "times": "2"}], NO_DAY),  # a single date is no date of every year
        ([{"month": 12, "day": 24}], NO_RATE),
        ([{"month": 12, "day": 24, "times": "1"}], NO_RATE),
        ([{"month": 12, "day": 24, "times": "11"}], NO_RATE),
        ([{"month": 12, "day": 24, "times": "2.555"}], NO_RATE),
        ([{**EVERY_CHRISTMAS_EVE, "from": "14:00"}], NO_HOURS),
        ([{**EVERY_CHRISTMAS_EVE, "from": "17:00", "until": "14:00"}], NO_HOURS),
        ([{**EVERY_CHRISTMAS_EVE, "from": "2 pm", "until": "5 pm"}], NO_HOURS),
    ],
)
def test_a_date_of_every_year_that_is_none_is_refused_in_words(dates, words):
    h = Hub(now=at(12))
    save(h, per_dollar="1")
    refused = put(h, yearly=dates)
    assert refused.status_code == 422, dates
    if isinstance(dates, list) and all(isinstance(one_, dict) for one_ in dates):
        detail = refused.json()["detail"]
        assert detail["error"] == "bad_value" and detail["message"].startswith(words), detail
    assert rules(h)["yearly"] == []


def test_any_day_of_the_calendar_can_come_back_and_twelve_at_the_most():
    h = Hub(now=at(12))
    save(h, per_dollar="1")
    # a day that is long past this year, today's own, and the 29th of February
    leap = {"month": 2, "day": 29, "times": "2"}
    said = save(h, yearly=[EVERY_16TH, leap, {"month": 1, "day": 1, "times": "2"}])
    assert said["yearly"] == [{"month": 1, "day": 1, "times": "2"}, leap, EVERY_16TH]
    assert len(save(h, yearly=THIRTEEN[:12])["yearly"]) == 12


def test_they_are_kept_with_what_earns_and_read_with_care():
    h = Hub(now=at(12))
    afternoon = {**EVERY_CHRISTMAS_EVE, "from": "14:00", "until": "17:00"}
    said = save(
        h,
        per_dollar="1",
        yearly=[EVERY_CHRISTMAS_EVE, afternoon, {**OPENING_DAY, "times": 1.5}, OPENING_DAY, EVERY_20TH],
    )
    # by the calendar, the whole day before its hours, and none twice
    assert said["yearly"] == [OPENING_DAY, EVERY_20TH, EVERY_CHRISTMAS_EVE, afternoon]
    assert versions(h)[-1]["yearly"] == said["yearly"]
    assert save(h, yearly=[{**EVERY_20TH, "from": "9:30", "until": "24:00"}])["yearly"] == [
        {**EVERY_20TH, "from": "09:30", "until": "24:00"}
    ]
    # a save that says nothing of them keeps them, and an empty list takes them away
    assert save(h, per_dollar="2")["yearly"] == [{**EVERY_20TH, "from": "09:30", "until": "24:00"}]
    assert save(h, yearly=[])["yearly"] == []
    assert "yearly" not in versions(h)[-1]
    # what was written by hand and is none is left out, and the rest stands
    rule = {"from": "2026-01-01", "per_dollar": "1"}
    read = Points.of(
        {"rules": [{**rule, "yearly": [EVERY_20TH, {"month": 13, "day": 1, "times": "2"}, "x", OPENING_DAY]}]}
    )
    assert [one_.stored() for one_ in read.rules[0].yearly] == [OPENING_DAY, EVERY_20TH]
    assert Points.of({"rules": [{**rule, "yearly": "christmas"}]}).rules[0].yearly == ()
    assert len(Points.of({"rules": [{**rule, "yearly": [*THIRTEEN, EVERY_20TH]}]}).rules[0].yearly) == YEARLY_MOST
    assert Points.of(read.stored()) == read


def test_a_screen_from_before_them_that_saves_the_dates_whole_leaves_them_alone():
    h = Hub(now=at(12))
    save(h, per_dollar="1", yearly=[EVERY_CHRISTMAS_EVE], dates=[FRIDAY], slow=[MONDAYS])
    # three lists, each of its own: a save of one says nothing of the others
    assert save(h, dates=[NEW_YEAR])["yearly"] == [EVERY_CHRISTMAS_EVE]
    assert save(h, dates=[])["yearly"] == [EVERY_CHRISTMAS_EVE]
    assert save(h, slow=[])["yearly"] == [EVERY_CHRISTMAS_EVE]
    said = save(h, yearly=[], dates=[FRIDAY], slow=[MONDAYS])
    assert (said["yearly"], said["dates"], said["slow"]) == ([], [FRIDAY], [MONDAYS])
    # and the same day can be a single date and one of every year: they are told apart
    said = save(h, yearly=[EVERY_20TH], dates=[FRIDAY])
    assert (said["yearly"], said["dates"]) == ([EVERY_20TH], [FRIDAY])


def test_one_ticked_before_a_rate_is_kept_for_when_one_is_set():
    h = Hub(now=at(12))
    assert save(h, yearly=[EVERY_20TH])["yearly"] == [EVERY_20TH]
    assert (rules(h)["on"], rules(h)["yearly"]) == (False, [EVERY_20TH])
    assert save(h, per_dollar="1")["yearly"] == [EVERY_20TH]


# --- the day, in every year ------------------------------------------------------------------------------------------


def test_a_check_of_the_day_earns_so_many_times_the_points_in_every_year():
    h = yearly(EVERY_10TH)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", ago(LAST_TUESDAY, 12))
    came(h, "n3", ago(LAST_WEDNESDAY, 12))
    # $17.45 doubled is 34.90: rounded down once, after the doubling
    assert earned(h, NOVAK) == {"n3": (17, ""), "n2": (34, ""), "n1": (17, "")} and has(h, NOVAK) == 68
    assert times_said(h, NOVAK) == {"n3": None, "n2": "2", "n1": None}
    # and a year after, under the same rules, with nobody having touched them
    came(h, "n4", ago(LAST_MONDAY - A_YEAR, 12))
    came(h, "n5", ago(LAST_TUESDAY - A_YEAR, 12))
    h.now = ago(-A_YEAR, 21)
    said = {visit["order_id"]: (visit["points"], visit["points_times"]) for visit in one(h, NOVAK)["latest"]}
    assert (said["n5"], said["n4"]) == ((34, "2"), (17, None))
    assert len(versions(h)) == 1 and rules(h)["yearly"] == [EVERY_10TH]


def test_it_is_one_day_of_the_year_and_no_day_of_the_week_or_of_the_month():
    h = yearly({"month": 11, "day": 3, "times": "3"}, since=60)  # a Tuesday this year
    came(h, "n1", ago(13, 12))  # the 3rd
    came(h, "n2", ago(LAST_TUESDAY, 12))  # the Tuesday after
    came(h, "n3", ago(44, 12))  # the 3rd of October
    assert earned(h, NOVAK) == {"n2": (17, ""), "n1": (52, ""), "n3": (17, "")}


def test_its_hours_are_the_ones_the_check_was_opened_in():
    h = yearly({**EVERY_10TH, "from": "14:00", "until": "17:00"})
    came(h, "a", ago(LAST_TUESDAY, 13, 59))
    came(h, "b", ago(LAST_TUESDAY, 14, 0))
    came(h, "c", ago(LAST_TUESDAY, 16, 59))
    came(h, "d", ago(LAST_TUESDAY, 17, 0))
    assert {order_id: points for order_id, (points, _) in earned(h, NOVAK).items()} == {
        "a": 17,
        "b": 34,
        "c": 34,
        "d": 17,
    }


def test_it_never_adds_up_with_a_date_or_a_slow_time_the_most_of_them_holds():
    h = yearly(
        {"month": 11, "day": 9, "times": "3"},
        {"month": 11, "day": 10, "times": "1.5"},
        {"month": 11, "day": 11, "times": "2"},
        slow=[MONDAYS, {"days": [TUE], "times": "2"}],
        dates=[{"date": "2026-11-11", "times": "3"}],
    )
    came(h, "n1", ago(LAST_MONDAY, 12))  # a double Monday that is triple every year
    came(h, "n2", ago(LAST_TUESDAY, 12))  # a double Tuesday that is 1.5 every year: double
    came(h, "n3", ago(LAST_WEDNESDAY, 12))  # double every year and triple on this one date: triple
    assert earned(h, NOVAK) == {"n3": (52, ""), "n2": (34, ""), "n1": (52, "")}
    assert times_said(h, NOVAK) == {"n3": "3", "n2": "2", "n1": "3"}


def test_the_day_is_the_day_of_service():
    h = yearly(EVERY_16TH)
    # half past midnight after the 16th's service: still the 16th's check, and the date's rate
    h.now = at(0, 31, day=17)
    walk_in(h, "w-1")
    close(h, "w-1")
    h.now = at(12, day=17)
    assert one(h, NOVAK)["latest"][0]["day"] == "2026-11-16" and earned(h, NOVAK) == {"w-1": (34, "")}
    # and half past midnight on the 16th itself was the 15th's service: no date
    early = yearly(EVERY_16TH)
    came(early, "n1", at(0, 31))
    assert one(early, NOVAK)["latest"][0]["day"] == "2026-11-15" and earned(early, NOVAK) == {"n1": (17, "")}


def test_an_order_for_the_day_earns_by_it_whenever_it_was_rung():
    h = yearly({**EVERY_10TH, "from": "14:00", "until": "17:00"})
    another(h, "l1", ago(8, 19), GTC, EGGROLL, promised_at=ago(LAST_TUESDAY, 15))  # rung on Sunday for the 10th
    h.now = ago(8, 19, 5)
    close(h, "l1")
    another(h, "l2", ago(LAST_TUESDAY, 15), GTC, EGGROLL, promised_at=ago(LAST_WEDNESDAY, 15))  # rung on the 10th
    h.now = ago(LAST_TUESDAY, 15, 5)
    close(h, "l2")
    h.now = at(21)
    assert earned(h, LINDA) == {"l2": (17, ""), "l1": (34, "")}


# --- what is multiplied, and what is not ---------------------------------------------------------------------------


def test_an_alcoholic_drink_and_a_catering_order_earn_no_more_on_it():
    h = yearly(EVERY_10TH, alcohol=True)
    # where drinks earn, a check of drinks alone earns the plain rate on the day, and says no rate
    came(h, "b1", ago(LAST_TUESDAY, 12), WALKER, "Walker", BEER, BEER)
    assert earned(h, WALKER) == {"b1": (13, "")} and times_said(h, WALKER) == {"b1": None}
    # dinner with a beer: the food doubled, the beer at the plain rate, rounded down once
    came(h, "b2", ago(LAST_TUESDAY, 19), NOVAK, "Novak", GTC, EGGROLL, BEER)
    assert earned(h, NOVAK) == {"b2": (41, "")} and times_said(h, NOVAK) == {"b2": "2"}  # 2 x 17.45 + 6.50
    # a catering order is booked ahead: the plain rate whenever it is for
    another(h, "c1", ago(LAST_TUESDAY, 12), (GTC, 10), channel="catering")
    h.now = ago(LAST_TUESDAY, 12, 30)
    close(h, "c1")
    h.now = at(21)
    assert earned(h, LINDA) == {"c1": (139, "")} and times_said(h, LINDA) == {"c1": None}


def test_no_bonus_is_multiplied_on_it():
    h = yearly(EVERY_10TH, first_visit=50, back=40, back_days=7)
    came(h, "n0", ago(30, 12))
    assert has(h, NOVAK) == 17 + 50
    came(h, "n1", ago(LAST_TUESDAY, 12))  # back after 24 days, on the day
    assert earned(h, NOVAK)["n1"] == (34, "") and has(h, NOVAK) == 17 + 50 + 34 + 40
    came(h, "w1", ago(LAST_TUESDAY, 12), WALKER, "Walker")  # a first visit on the day
    assert has(h, WALKER) == 34 + 50


# --- from the day it is ticked, and never past ----------------------------------------------------------------------


def test_one_ticked_on_the_day_itself_counts_for_that_days_checks():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    h.now = at(20)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", at(12))
    assert has(h, NOVAK) == 34
    said = save(h, yearly=[EVERY_16TH])
    assert (said["from"], said["yearly"], len(said["earlier"])) == ("2026-11-16", [EVERY_16TH], 1)
    # today's checks earn by today's rules, the ones rung before the save too; last Monday's keep theirs
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")}
    # taken off again the same day, nothing is left of it: two saves on one day are one change
    said = save(h, yearly=[])
    assert (said["yearly"], len(versions(h))) == ([], 1) and earned(h, NOVAK)["n2"] == (17, "")


def test_one_ticked_for_a_day_that_was_earlier_this_year_gives_nothing_for_that_day():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    came(h, "n1", ago(LAST_TUESDAY, 12))
    h.now = at(20)
    save(h, yearly=[EVERY_10TH])  # ticked on the 16th: the 10th of this year went by the rules of its day
    assert earned(h, NOVAK) == {"n1": (17, "")}


def test_it_is_never_past_so_no_save_drops_it_and_its_day_alone_makes_no_version():
    h = yearly(EVERY_10TH, dates=[{"date": "2026-11-10", "times": "3"}, FRIDAY])
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n1": (52, "")}
    # read on the 16th: the single date of the 10th is over and said no more, the one of every year stands
    assert rules(h)["dates"] == [FRIDAY] and rules(h)["yearly"] == [EVERY_10TH]
    since = rules(h)["from"]
    save(h, on_bill=True)
    save(h, yearly=[EVERY_10TH])
    assert len(versions(h)) == 1 and rules(h)["from"] == since
    # the next change to what earns takes it along
    said = save(h, per_dollar="2")
    assert said["yearly"] == [EVERY_10TH] == versions(h)[-1]["yearly"] == said["earlier"][0]["yearly"]
    assert earned(h, NOVAK) == {"n1": (52, "")}


def test_one_taken_off_earns_nothing_more_and_the_days_before_keep_what_they_earned():
    h = yearly(EVERY_10TH)
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert save(h, yearly=[])["yearly"] == []
    # the 10th of this year went by the rules of its day, which had it
    assert earned(h, NOVAK) == {"n1": (34, "")}
    came(h, "n2", ago(LAST_TUESDAY - A_YEAR, 12))
    h.now = ago(-A_YEAR, 21)
    assert next(visit["points"] for visit in one(h, NOVAK)["latest"] if visit["order_id"] == "n2") == 17
    # and one taken off before its day gives nothing on it
    h = yearly(EVERY_10TH)
    h.now = ago(LAST_MONDAY, 12)
    save(h, yearly=[])
    h.now = at(21)
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n1": (17, "")}


# --- on the bill ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words", "lines"),
    [
        (EVERY_20TH, "Double points every Nov 20", None),
        (EVERY_CHRISTMAS_EVE, "Triple points every Dec 24", None),
        (OPENING_DAY, "1.5 times the points every Mar 17", None),
        ({"month": 9, "day": 29, "times": "2.25"}, "2.25 times the points every Sep 29", None),
        # forty characters are one line of any paper
        ({**EVERY_20TH, "from": "14:00", "until": "17:00"}, "Double points every Nov 20, 2 PM to 5 PM", None),
        # longer, the hours go on a line of their own: no paper cuts an hour in two
        (
            {**OPENING_DAY, "from": "14:00", "until": "17:00"},
            "1.5 times the points every Mar 17, 2 PM to 5 PM",
            ("1.5 times the points every Mar 17", "from 2 PM to 5 PM"),
        ),
    ],
)
def test_how_a_date_of_every_year_is_said(given, words, lines):
    read = yearly_date_of(given)
    assert read.words() == words and read.lines() == (lines or (words,))
    assert all(len(line) <= 40 for line in read.lines())
    assert read.stored() == given


def test_a_bill_names_it_as_the_day_it_next_falls_on_in_the_thirty_days_before():
    h = yearly(EVERY_20TH, EVERY_CHRISTMAS_EVE, on_bill=True, slow_on_bill=True, worth="10")
    came(h, "n0", ago(LAST_TUESDAY, 12))
    walk_in(h, "w-1")
    # the 20th is four days off; Christmas Eve is 38 days off, and a bill says nothing of it yet
    assert told(bill(h)) == [
        "Novak has 17 points",
        "worth $1.70 off a check",
        "This check earns 17 more points",
        "Double points on Fri, Nov 20",
    ]
    # the 23rd is 31 days before Christmas Eve, the 24th thirty: from then on the bill names it
    h.now = at(12, day=23)
    walk_in(h, "w-2", "B5")
    # (only what the bill says of points is read: its head carries the day it was printed, which is the
    # wall clock's, and on a real Dec 24 that line says "Dec 24" too)
    assert not any("Dec 24" in line for line in told(bill(h, "w-2")))
    h.now = at(12, day=24)
    walk_in(h, "w-3", "B6")
    assert told(bill(h, "w-3"))[-1] == "Triple points on Thu, Dec 24"
    # with the switch off no bill names one, as before
    save(h, slow_on_bill=False)
    assert not any("Dec 24" in line for line in told(bill(h, "w-3")))


def test_on_the_day_itself_the_bill_says_today_and_names_it_no_more_until_next_year():
    h = yearly(EVERY_16TH, EVERY_20TH, on_bill=True, slow_on_bill=True)
    walk_in(h, "w-1")
    assert told(bill(h)) == [
        "Novak earns 34 points on this check",
        "Double points today",
        "Double points on Fri, Nov 20",
    ]
    # outside the hours of today's the check earns the plain rate, and no bill names a day a year off
    late = yearly({**EVERY_16TH, "from": "14:00", "until": "17:00"}, EVERY_20TH, on_bill=True, slow_on_bill=True)
    walk_in(late, "w-1")  # opened at nine in the evening
    assert told(bill(late)) == ["Novak earns 17 points on this check", "Double points on Fri, Nov 20"]
    # the day after the 20th nothing is named: its next day is a year off
    h.now = at(12, day=21)
    walk_in(h, "w-2", "B5")
    assert told(bill(h, "w-2")) == ["Novak earns 17 points on this check"]
    # thirty days before the 20th of next November, a Saturday, the bill names it again
    h.now = ago(-(A_YEAR + 4 - YEARLY_BILL_DAYS), 12)
    walk_in(h, "w-3", "B6")
    assert told(bill(h, "w-3"))[-1] == "Double points on Sat, Nov 20"
    h.now -= 24 * 60 * 60 * 1000
    walk_in(h, "w-4", "B7")
    assert not any("Nov 20" in line for line in told(bill(h, "w-4")))


def test_it_stands_among_the_dates_the_soonest_first_and_three_at_the_most():
    tuesdays = {"days": [TUE], "times": "3"}
    h = yearly(
        EVERY_20TH,
        {"month": 12, "day": 1, "times": "1.5"},
        dates=[{"date": "2026-11-18", "times": "2"}, CHRISTMAS_EVE, {"date": "2026-11-25", "times": "3"}],
        slow=[tuesdays],
        on_bill=True,
        slow_on_bill=True,
    )
    walk_in(h, "w-1")
    assert told(bill(h)) == [
        "Novak earns 17 points on this check",
        "Triple points on Tuesdays",
        "Double points on Wed, Nov 18",
        "Double points on Fri, Nov 20",
        "Triple points on Wed, Nov 25",
    ]
    # once the 20th is over the next three are named: the first of December comes before Christmas Eve
    h.now = at(12, day=21)
    walk_in(h, "w-2", "B5")
    assert told(bill(h, "w-2"))[-3:] == [
        "Triple points on Wed, Nov 25",
        "1.5 times the points on Tue, Dec 1",
        "Triple points on Thu, Dec 24",
    ]


def test_the_bill_of_an_order_for_the_day_says_that_day():
    h = yearly(EVERY_20TH, on_bill=True, slow_on_bill=True, dates=[CHRISTMAS_EVE])
    another(h, "l1", h.now + 1, GTC, EGGROLL, promised_at=at(12, day=20))  # rung today for Friday at noon
    assert told(bill(h, "l1")) == [
        "Linda earns 34 points on this check",
        "Double points that day",
        "Triple points on Thu, Dec 24",
    ]


def test_a_bill_that_asks_for_a_number_names_it_and_one_of_drinks_alone_or_catering_does_not():
    h = yearly(EVERY_20TH, ask_number=True, on_bill=True, slow_on_bill=True, worth="10", alcohol=True)
    nobodys(h)
    assert asked(bill(h)) == [
        "This check would earn you 17 points",
        "worth $1.70 off a later check",
        "Give us your phone number to earn them",
        "Double points on Fri, Nov 20",
    ]
    check(h, "w-2", "B5", BEER)
    type_number(h, "w-2", NOVAK, "Novak")
    assert not any("Nov 20" in line for line in told(bill(h, "w-2")))
    another(h, "c1", h.now + 1, (GTC, 10), channel="catering")
    assert not any("Nov 20" in line for line in told(bill(h, "c1")))


def test_the_sample_bill_names_the_ones_that_are_near():
    h = yearly(EVERY_16TH, EVERY_20TH, EVERY_CHRISTMAS_EVE, on_bill=True, slow_on_bill=True, slow=[MONDAYS])
    said = [line.strip() for line in sample(h)]
    at_ = said.index("Double points on Mondays")
    assert said[at_ + 1] == "Double points on Fri, Nov 20"
    # today's own, and one too far off (of the lines about points: the bill's head has the wall clock's day)
    assert not any("Nov 16" in line or "Dec 24" in line for line in said if "points" in line)


# --- nothing else moves -----------------------------------------------------------------------------------------------


def test_it_takes_nothing_off_any_check_and_moves_no_figure():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    h.now = at(20)
    came(h, "n1", at(12))
    before = (h.check("n1"), h.c.get("/reports/day", params={"day": "2026-11-16"}).json())
    save(h, yearly=[EVERY_16TH])
    assert has(h, NOVAK) == 34
    assert (h.check("n1"), h.c.get("/reports/day", params={"day": "2026-11-16"}).json()) == before


# --- the rules themselves --------------------------------------------------------------------------------------------


def test_it_holds_by_the_month_the_day_and_the_minute_in_any_year():
    all_day = yearly_date_of(EVERY_CHRISTMAS_EVE)
    hours = yearly_date_of({**EVERY_CHRISTMAS_EVE, "from": "14:00", "until": "17:00"})
    assert all_day == Slow((), Decimal(3), every=(12, 24))
    assert hours == Slow((), Decimal(3), 14 * 60, 17 * 60, every=(12, 24))
    for year in (2026, 2027, 2031):
        the_24th = date(year, 12, 24)
        assert all_day.holds(the_24th, 0) and all_day.holds(the_24th, None)
        assert not all_day.holds(the_24th + timedelta(days=1), 720)
        assert not all_day.holds(date(year, 11, 24), 720)
        assert hours.holds(the_24th, 14 * 60) and not hours.holds(the_24th, 17 * 60)
        assert not hours.holds(the_24th, None)
    # a single date is its year's alone, as it was
    assert not date_of(CHRISTMAS_EVE).holds(date(2027, 12, 24), 720)
    rule = Rule(date(2026, 1, 1), Decimal(1), slow=(Slow((3,), Decimal(2)),), yearly=(hours,))
    assert (rule.times(date(2026, 12, 24), 600), rule.times(date(2026, 12, 24), 900)) == (2, 3)
    assert rule.times(date(2027, 12, 24), 900) == 3 and rule.times(date(2027, 12, 25), 900) == ONE
    assert rule.multiplies and Rule(date(2026, 1, 1), Decimal(1), yearly=(all_day,)).multiplies
    assert not Rule(date(2026, 1, 1), Decimal(1)).multiplies
    # it is never past: the rules as they matter from a day on keep it
    assert rule.live(date(2030, 1, 1)) is rule


def test_the_29th_of_february_falls_on_the_28th_in_a_year_that_has_none():
    leap = yearly_date_of({"month": 2, "day": 29, "times": "2"})
    assert leap.holds(date(2028, 2, 29), 720) and not leap.holds(date(2028, 2, 28), 720)
    assert leap.holds(date(2027, 2, 28), 720) and not leap.holds(date(2027, 3, 1), 720)
    assert leap.next_on(date(2026, 11, 16)) == date(2027, 2, 28)
    assert leap.next_on(date(2027, 3, 1)) == date(2028, 2, 29)
    assert leap.words() == "Double points every Feb 29"
    # the 28th of every year is the 28th in a leap year too, and no 29th
    plain = yearly_date_of({"month": 2, "day": 28, "times": "2"})
    assert plain.holds(date(2028, 2, 28), 720) and not plain.holds(date(2028, 2, 29), 720)


def test_the_day_it_next_falls_on_and_how_a_bill_names_it():
    eve = yearly_date_of(EVERY_CHRISTMAS_EVE)
    assert eve.next_on(date(2026, 11, 16)) == date(2026, 12, 24) == eve.next_on(date(2026, 12, 24))
    assert eve.next_on(date(2026, 12, 25)) == date(2027, 12, 24)
    named = eve.dated(date(2027, 12, 24))
    assert named == Slow((), Decimal(3), on_date=date(2027, 12, 24)) and named.words() == "Triple points on Fri, Dec 24"
    # a single date falls on its own day until it is past, and a slow time on none
    assert date_of(CHRISTMAS_EVE).next_on(date(2026, 12, 24)) == date(2026, 12, 24)
    assert date_of(CHRISTMAS_EVE).next_on(date(2026, 12, 25)) is None
    assert Slow((0,), Decimal(2)).next_on(date(2026, 11, 16)) is None
    # what a save keeps: by the calendar, none twice, twelve at the most
    kept = yearly_of([EVERY_CHRISTMAS_EVE, OPENING_DAY, EVERY_CHRISTMAS_EVE])
    assert [one_.stored() for one_ in kept] == [OPENING_DAY, EVERY_CHRISTMAS_EVE] and yearly_of([]) == ()
    with pytest.raises(ValueError, match="a list of 12 at most"):
        yearly_of(THIRTEEN)


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_dates_of_every_year_are_read_the_same_from_postgres():
    import psycopg

    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
    h = with_parties(Hub(now=ago(40), postgres=DSN))
    settings = PgSettingStore(DSN)
    try:
        h.c.app.state.settings = settings
        save(h, per_dollar="1", yearly=[EVERY_CHRISTMAS_EVE, EVERY_10TH], dates=[TODAYS])
        h.now = at(21)
        came(h, "n1", ago(LAST_MONDAY, 12))
        came(h, "n2", ago(LAST_TUESDAY, 15))
        stored = settings.get("points")["rules"][0]
        assert stored["yearly"] == [EVERY_10TH, EVERY_CHRISTMAS_EVE] and stored["dates"] == [TODAYS]
        assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")} and has(h, NOVAK) == 51
        assert rules(h)["yearly"] == [EVERY_10TH, EVERY_CHRISTMAS_EVE]
    finally:
        settings.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
