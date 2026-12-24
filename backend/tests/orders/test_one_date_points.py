"""More points on one date (docs/points.md, "More points on one date").

Beside the slow times of the week the owner names single days of the calendar, a snow day or a quiet
holiday, on which a check earns so many times the points a dollar, all day or in some hours. None until
somebody adds one. A date counts with the slow times in every way: the day of service, the hour the check
was opened at, the most of what holds, no more for alcoholic drinks or a catering order, no bonus
multiplied. A date that is past is said no more and kept by no save, and the checks of its day keep what
they earned. Where the bills name the slow days they name the next dates too. Nothing is kept for it and no
figure moves by it."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.orders.points import (
    BILL_DATES,
    DATES_AHEAD,
    DATES_MOST,
    ONE,
    Points,
    Rule,
    Slow,
    date_of,
    date_words,
    dates_of,
)

from .test_ask_number_on_bill import asked, nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, Hub, at
from .test_first_visit_points import came
from .test_guests import GTC, LINDA, TODAY, ago, one
from .test_points import another, close, earned, has, put, rules, save
from .test_points_on_bill import bill, sample, with_parties
from .test_slow_days import LAST_MONDAY, LAST_TUESDAY, LAST_WEDNESDAY, MONDAYS, TUE, times_said
from .test_slow_days_on_bill import told
from .test_walk_in_number import WALKER

# the test's days: the 16th, when it reads, is a Monday; the 9th was one too, the 10th a Tuesday
THE_9TH = {"date": "2026-11-09", "times": "2"}
THE_10TH = {"date": "2026-11-10", "times": "2"}
TODAYS = {"date": "2026-11-16", "times": "2"}
FRIDAY = {"date": "2026-11-20", "times": "2"}  # four days from the test's today
CHRISTMAS_EVE = {"date": "2026-12-24", "times": "3"}  # a Thursday
NEW_YEAR = {"date": "2027-01-01", "times": "2"}  # a Friday
FAR = {"date": "2027-03-17", "times": "1.5"}  # a Wednesday


def dated(*dates: dict, since: int = 40, **more) -> Hub:
    """A hub where a point a dollar and these dates were set `since` days ago, when they were all still to
    come, read on Monday the 16th at nine in the evening."""
    h = with_parties(Hub(now=ago(since)))
    save(h, per_dollar="1", dates=list(dates), **more)
    h.now = at(21)
    return h


def versions(h: Hub) -> list[dict]:
    return h.c.app.state.settings.get("points")["rules"]


# --- none until somebody adds one ---------------------------------------------------------------------------------


def test_no_date_earns_more_until_the_owner_adds_one():
    assert TODAY == date(2026, 11, 16)
    h = with_parties(Hub(now=ago(40)))
    told = save(h, per_dollar="1")
    assert (told["dates"], told["dates_most"], told["dates_ahead"]) == ([], DATES_MOST, DATES_AHEAD)
    assert "dates" not in versions(h)[0]
    h.now = at(21)
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n1": (17, "")} and times_said(h, NOVAK) == {"n1": None}


THIRTEEN = [{"date": f"2026-12-{day:02d}", "times": "2"} for day in range(1, 14)]


@pytest.mark.parametrize(
    ("dates", "words"),
    [
        ("christmas", "dates that earn more are a list of 12 at most"),
        (THIRTEEN, "dates that earn more are a list of 12 at most"),
        (["2026-12-24"], "a date that earns more is its date, its hours and how many times the points"),
        ([{"times": "2"}], "a date that earns more is a day of the calendar, as 2026-12-24"),
        ([{"date": "Dec 24", "times": "2"}], "a date that earns more is a day of the calendar"),
        ([{"date": "2026-02-30", "times": "2"}], "a date that earns more is a day of the calendar"),
        ([{"date": 20261224, "times": "2"}], "a date that earns more is a day of the calendar"),
        ([{"date": "", "times": "2"}], "a date that earns more is a day of the calendar"),
        ([{"date": "2026-12-24"}], "a date earns more than 1 and at most 10 times the points, to two decimals"),
        ([{"date": "2026-12-24", "times": "1"}], "a date earns more than 1 and at most 10 times the points"),
        ([{"date": "2026-12-24", "times": "0.5"}], "a date earns more than 1 and at most 10 times the points"),
        ([{"date": "2026-12-24", "times": "11"}], "a date earns more than 1 and at most 10 times the points"),
        ([{"date": "2026-12-24", "times": "2.555"}], "a date earns more than 1 and at most 10 times the points"),
        ([{"date": "2026-12-24", "times": "double"}], "a date earns more than 1 and at most 10 times the points"),
        ([{**CHRISTMAS_EVE, "from": "14:00"}], "a date's hours are from and until by the clock"),
        ([{**CHRISTMAS_EVE, "until": "17:00"}], "a date's hours are from and until by the clock"),
        ([{**CHRISTMAS_EVE, "from": "17:00", "until": "14:00"}], "a date's hours are from and until by the clock"),
        ([{**CHRISTMAS_EVE, "from": "14:00", "until": "14:00"}], "a date's hours are from and until by the clock"),
        ([{**CHRISTMAS_EVE, "from": "25:00", "until": "26:00"}], "a date's hours are from and until by the clock"),
        ([{**CHRISTMAS_EVE, "from": "2 pm", "until": "5 pm"}], "a date's hours are from and until by the clock"),
        ([{**CHRISTMAS_EVE, "from": 14, "until": 17}], "a date's hours are from and until by the clock"),
        # a year from today is the last day that can be named: the 17th of next November is a day too far
        ([{"date": "2027-11-17", "times": "2"}], "a date that earns more is within a year from today"),
        # one that is no date is refused though it is past
        ([{"date": "2026-11-01", "times": "1"}], "a date earns more than 1 and at most 10 times the points"),
    ],
)
def test_a_date_that_is_none_is_refused_in_words(dates, words):
    h = Hub(now=at(12))
    save(h, per_dollar="1")
    refused = put(h, dates=dates)
    assert refused.status_code == 422, dates
    if isinstance(dates, list) and all(isinstance(one_, dict) for one_ in dates):
        detail = refused.json()["detail"]
        assert detail["error"] == "bad_value" and detail["message"].startswith(words), detail
    assert rules(h)["dates"] == []


def test_a_date_can_be_today_and_a_year_from_today_at_the_most():
    h = Hub(now=at(12))
    save(h, per_dollar="1")
    told = save(h, dates=[{"date": "2027-11-16", "times": "2"}, TODAYS])
    assert told["dates"] == [TODAYS, {"date": "2027-11-16", "times": "2"}]
    # twelve of them, and no thirteenth
    assert len(save(h, dates=THIRTEEN[:12])["dates"]) == 12


def test_dates_are_kept_with_what_earns_and_read_with_care():
    h = Hub(now=at(12))
    afternoon = {**CHRISTMAS_EVE, "from": "14:00", "until": "17:00"}
    told = save(h, per_dollar="1", dates=[NEW_YEAR, afternoon, {**FRIDAY, "times": 2.0}, FRIDAY, CHRISTMAS_EVE])
    # the soonest first, the whole day before its hours, and none twice
    assert told["dates"] == [FRIDAY, CHRISTMAS_EVE, afternoon, NEW_YEAR]
    assert versions(h)[-1]["dates"] == told["dates"]
    # until the end of the day is said as the clock never reads: 24:00
    assert save(h, dates=[{**FRIDAY, "from": "9:30", "until": "24:00"}])["dates"] == [
        {**FRIDAY, "from": "09:30", "until": "24:00"}
    ]
    # a save that says nothing of them keeps them, and an empty list takes them away
    assert save(h, per_dollar="2")["dates"] == [{**FRIDAY, "from": "09:30", "until": "24:00"}]
    assert save(h, dates=[])["dates"] == []
    assert "dates" not in versions(h)[-1]
    # the slow times of the week are a list of their own: neither touches the other
    assert save(h, slow=[MONDAYS], dates=[FRIDAY])["dates"] == [FRIDAY]
    assert save(h, slow=[])["dates"] == [FRIDAY] and save(h, dates=[])["slow"] == []
    # what was written by hand and is no date is left out, and the rest stands
    rule = {"from": "2026-01-01", "per_dollar": "1", "dates": [NEW_YEAR, {"date": "x", "times": "2"}, "x", FRIDAY]}
    read = Points.of({"rules": [rule]})
    assert [one_.stored() for one_ in read.rules[0].dates] == [FRIDAY, NEW_YEAR]
    assert Points.of({"rules": [{**rule, "dates": "friday"}]}).rules[0].dates == ()
    assert len(Points.of({"rules": [{**rule, "dates": THIRTEEN}]}).rules[0].dates) == DATES_MOST
    assert Points.of(read.stored()) == read


def test_dates_typed_before_a_rate_are_kept_for_when_one_is_set():
    h = Hub(now=at(12))
    assert save(h, dates=[FRIDAY])["dates"] == [FRIDAY]
    assert (rules(h)["on"], rules(h)["dates"]) == (False, [FRIDAY])
    assert save(h, per_dollar="1")["dates"] == [FRIDAY]


# --- the day ------------------------------------------------------------------------------------------------------


def test_a_check_of_the_date_earns_so_many_times_the_points():
    h = dated(THE_10TH)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", ago(LAST_TUESDAY, 12))
    came(h, "n3", ago(LAST_WEDNESDAY, 12))
    # $17.45 doubled is 34.90: rounded down once, after the doubling
    assert earned(h, NOVAK) == {"n3": (17, ""), "n2": (34, ""), "n1": (17, "")} and has(h, NOVAK) == 68
    assert times_said(h, NOVAK) == {"n3": None, "n2": "2", "n1": None}


def test_a_date_is_one_day_and_no_day_of_the_week():
    h = dated({"date": "2026-11-03", "times": "3"})  # a Tuesday
    came(h, "n1", ago(13, 12))
    came(h, "n2", ago(LAST_TUESDAY, 12))  # the Tuesday after
    assert earned(h, NOVAK) == {"n2": (17, ""), "n1": (52, "")}


def test_the_hours_of_a_date_are_the_ones_the_check_was_opened_in():
    h = dated({**THE_10TH, "from": "14:00", "until": "17:00"})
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


def test_two_parts_of_one_date_can_earn_at_two_rates():
    h = dated(
        {**THE_10TH, "from": "11:00", "until": "15:00"}, {**THE_10TH, "times": "3", "from": "17:00", "until": "22:00"}
    )
    came(h, "a", ago(LAST_TUESDAY, 12))
    came(h, "b", ago(LAST_TUESDAY, 16))
    came(h, "c", ago(LAST_TUESDAY, 19))
    assert {order_id: points for order_id, (points, _) in earned(h, NOVAK).items()} == {"a": 34, "b": 17, "c": 52}


def test_a_date_and_a_slow_time_never_add_up_the_most_of_them_holds():
    h = dated(
        {"date": "2026-11-09", "times": "3"},
        {"date": "2026-11-10", "times": "1.5"},
        slow=[MONDAYS, {"days": [TUE], "times": "2"}],
    )
    came(h, "n1", ago(LAST_MONDAY, 12))  # a double Monday that is a triple date
    came(h, "n2", ago(LAST_TUESDAY, 12))  # a double Tuesday that is a 1.5 date: double
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (52, "")}
    assert times_said(h, NOVAK) == {"n2": "2", "n1": "3"}


def test_the_date_is_the_day_of_service():
    h = dated(TODAYS)
    # half past midnight after the 16th's service: still the 16th's check, and the date's rate
    h.now = at(0, 31, day=17)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    close(h, "w-1")
    h.now = at(12, day=17)
    assert one(h, NOVAK)["latest"][0]["day"] == "2026-11-16" and earned(h, NOVAK) == {"w-1": (34, "")}
    # and half past midnight on the 16th itself was the 15th's service: no date
    early = dated(TODAYS)
    came(early, "n1", at(0, 31))
    assert one(early, NOVAK)["latest"][0]["day"] == "2026-11-15" and earned(early, NOVAK) == {"n1": (17, "")}


def test_an_order_for_the_date_earns_by_it_whenever_it_was_rung():
    h = dated({**THE_10TH, "from": "14:00", "until": "17:00"})
    another(
        h, "l1", ago(8, 19), GTC, EGGROLL, promised_at=ago(LAST_TUESDAY, 15)
    )  # rung on Sunday for the 10th at three
    h.now = ago(8, 19, 5)
    close(h, "l1")
    # and one rung on the 10th at three for the 11th is the 11th's
    another(h, "l2", ago(LAST_TUESDAY, 15), GTC, EGGROLL, promised_at=ago(LAST_WEDNESDAY, 15))
    h.now = ago(LAST_TUESDAY, 15, 5)
    close(h, "l2")
    h.now = at(21)
    assert earned(h, LINDA) == {"l2": (17, ""), "l1": (34, "")}


# --- what is multiplied, and what is not ---------------------------------------------------------------------------


def test_an_alcoholic_drink_earns_no_more_on_a_date():
    h = dated(THE_10TH, alcohol=True)
    # where drinks earn, a check of drinks alone earns the plain rate on the date, and says no rate
    came(h, "b1", ago(LAST_TUESDAY, 12), WALKER, "Walker", BEER, BEER)
    assert earned(h, WALKER) == {"b1": (13, "")} and times_said(h, WALKER) == {"b1": None}
    # dinner with a beer: the food doubled, the beer at the plain rate, rounded down once
    came(h, "b2", ago(LAST_TUESDAY, 19), NOVAK, "Novak", GTC, EGGROLL, BEER)
    assert earned(h, NOVAK) == {"b2": (41, "")} and times_said(h, NOVAK) == {"b2": "2"}  # 2 x 17.45 + 6.50
    # where drinks earn nothing, the food beside them is doubled and the beer nothing
    dry = dated(THE_10TH)
    came(dry, "b3", ago(LAST_TUESDAY, 19), NOVAK, "Novak", GTC, BEER)
    assert earned(dry, NOVAK) == {"b3": (27, "")}  # $13.95 doubled


def test_a_catering_order_earns_the_plain_rate_on_a_date():
    h = dated(THE_10TH)
    another(h, "c1", ago(LAST_TUESDAY, 12), (GTC, 10), channel="catering")  # $139.50
    close(h, "c1")
    assert earned(h, LINDA) == {"c1": (139, "")} and times_said(h, LINDA) == {"c1": None}


def test_no_bonus_is_multiplied_on_a_date():
    h = dated(THE_10TH, first_visit=50, back=40, back_days=7)
    came(h, "n0", ago(30, 12))
    assert has(h, NOVAK) == 17 + 50
    came(h, "n1", ago(LAST_TUESDAY, 12))  # back after 24 days, on the date
    assert earned(h, NOVAK)["n1"] == (34, "") and has(h, NOVAK) == 17 + 50 + 34 + 40
    came(h, "w1", ago(LAST_TUESDAY, 12), WALKER, "Walker")  # a first visit on the date
    assert has(h, WALKER) == 34 + 50


# --- the rules of its day ---------------------------------------------------------------------------------------------


def test_a_date_added_on_the_day_itself_counts_for_that_days_checks():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    h.now = at(20)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", at(12))
    assert has(h, NOVAK) == 34
    told = save(h, dates=[TODAYS])  # it snows: today earns double, from now
    assert (told["from"], told["dates"], len(told["earlier"])) == ("2026-11-16", [TODAYS], 1)
    # today's checks earn by today's rules, the ones rung before the save too; last Monday's keep theirs
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")}
    # taken off again the same day, nothing is left of it: two saves on one day are one change
    told = save(h, dates=[])
    assert (told["dates"], len(versions(h))) == ([], 1) and earned(h, NOVAK)["n2"] == (17, "")


def test_a_date_that_is_past_is_said_no_more_and_its_checks_keep_what_they_earned():
    h = dated(THE_10TH, FRIDAY)
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n1": (34, "")}
    # read on the 16th: the 10th is over and the 20th is still to come
    assert rules(h)["dates"] == [FRIDAY] and versions(h)[0]["dates"] == [THE_10TH, FRIDAY]
    # its passing alone makes no version: a save of something else, and one that says the same dates
    since = rules(h)["from"]
    save(h, on_bill=True)
    save(h, dates=[FRIDAY])
    save(h, dates=[THE_10TH, FRIDAY])  # a list read before the date passed: the date is left out, not refused
    assert len(versions(h)) == 1 and rules(h)["from"] == since and rules(h)["dates"] == [FRIDAY]
    # the next change to what earns leaves it behind, in the version that governed its day
    told = save(h, per_dollar="2")
    assert told["dates"] == [FRIDAY] and versions(h)[-1]["dates"] == [FRIDAY]
    assert told["earlier"][0]["dates"] == [THE_10TH, FRIDAY]
    assert earned(h, NOVAK) == {"n1": (34, "")}
    # and once every date is past, a rule saved then holds none
    h.now = at(12, day=21)
    assert rules(h)["dates"] == []
    assert "dates" not in [save(h, per_dollar="1"), versions(h)[-1]][1]


def test_a_date_taken_off_before_its_day_earns_nothing_more():
    h = dated(THE_10TH)
    h.now = ago(LAST_MONDAY, 12)
    assert save(h, dates=[])["dates"] == []
    h.now = at(21)
    came(h, "n1", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n1": (17, "")}


# --- on the bill ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words", "lines"),
    [
        (FRIDAY, "Double points on Fri, Nov 20", None),
        (CHRISTMAS_EVE, "Triple points on Thu, Dec 24", None),
        (NEW_YEAR, "Double points on Fri, Jan 1", None),
        # the longest a rate and a date can be is one line of any paper
        ({"date": "2027-09-29", "times": "2.25"}, "2.25 times the points on Wed, Sep 29", None),
        # hours make it two: no paper cuts an hour in two
        (
            {**FRIDAY, "from": "14:00", "until": "17:00"},
            "Double points on Fri, Nov 20, 2 PM to 5 PM",
            ("Double points on Fri, Nov 20", "from 2 PM to 5 PM"),
        ),
        (
            {**NEW_YEAR, "from": "17:00", "until": "24:00"},
            "Double points on Fri, Jan 1, 5 PM to midnight",
            ("Double points on Fri, Jan 1", "from 5 PM to midnight"),
        ),
    ],
)
def test_how_a_date_is_said(given, words, lines):
    read = date_of(given)
    assert read.words() == words and read.lines() == (lines or (words,))
    assert all(len(line) <= 40 for line in read.lines())
    assert read.stored() == given


def test_a_bill_that_names_the_slow_days_names_the_dates_to_come():
    h = dated(FRIDAY, CHRISTMAS_EVE, on_bill=True, slow_on_bill=True, worth="10")
    came(h, "n0", ago(LAST_TUESDAY, 12))
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert told(bill(h)) == [
        "Novak has 17 points",
        "worth $1.70 off a check",
        "This check earns 17 more points",
        "Double points on Fri, Nov 20",
        "Triple points on Thu, Dec 24",
    ]
    # with the switch off no bill names one, as before
    save(h, slow_on_bill=False)
    assert told(bill(h))[-1] == "This check earns 17 more points"


def test_the_dates_stand_after_the_slow_times_and_three_at_the_most():
    assert BILL_DATES == 3
    tuesdays = {"days": [TUE], "times": "3"}
    hours = {**FRIDAY, "from": "14:00", "until": "17:00"}
    h = dated(FAR, NEW_YEAR, CHRISTMAS_EVE, hours, slow=[tuesdays], on_bill=True, slow_on_bill=True)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert told(bill(h)) == [
        "Novak earns 17 points on this check",
        "Triple points on Tuesdays",
        "Double points on Fri, Nov 20",
        "from 2 PM to 5 PM",
        "Triple points on Thu, Dec 24",
        "Double points on Fri, Jan 1",
    ]
    # once Friday is over the next three are named
    h.now = at(12, day=21)
    check(h, "w-2", "B5", GTC, EGGROLL)
    type_number(h, "w-2", NOVAK, "Novak")
    assert told(bill(h, "w-2"))[-3:] == [
        "Triple points on Thu, Dec 24",
        "Double points on Fri, Jan 1",
        "1.5 times the points on Wed, Mar 17",
    ]


def test_on_the_date_itself_the_bill_says_today_and_does_not_name_it_again():
    h = dated(TODAYS, FRIDAY, on_bill=True, slow_on_bill=True)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert told(bill(h)) == [
        "Novak earns 34 points on this check",
        "Double points today",
        "Double points on Fri, Nov 20",
    ]
    # outside the hours of today's date the check earns the plain rate, and the bill says nothing of today
    late = dated({**TODAYS, "from": "14:00", "until": "17:00"}, FRIDAY, on_bill=True, slow_on_bill=True)
    check(late, "w-1", "B4", GTC, EGGROLL)  # opened at nine in the evening
    type_number(late, "w-1", NOVAK, "Novak")
    assert told(bill(late)) == ["Novak earns 17 points on this check", "Double points on Fri, Nov 20"]
    # with the bills not naming slow days, "today" is still said: that is what the check earns
    plain = dated(TODAYS, FRIDAY, on_bill=True)
    check(plain, "w-1", "B4", GTC, EGGROLL)
    type_number(plain, "w-1", NOVAK, "Novak")
    assert told(bill(plain)) == ["Novak earns 34 points on this check", "Double points today"]


def test_the_bill_of_an_order_for_the_date_says_that_day():
    h = dated(FRIDAY, CHRISTMAS_EVE, on_bill=True, slow_on_bill=True)
    another(h, "l1", h.now + 1, GTC, EGGROLL, promised_at=at(12, day=20))  # rung today for Friday at noon
    assert told(bill(h, "l1")) == [
        "Linda earns 34 points on this check",
        "Double points that day",
        "Triple points on Thu, Dec 24",
    ]


def test_a_bill_that_asks_for_a_number_names_the_dates_last():
    h = dated(FRIDAY, ask_number=True, slow_on_bill=True, worth="10")
    nobodys(h)
    assert asked(bill(h)) == [
        "This check would earn you 17 points",
        "worth $1.70 off a later check",
        "Give us your phone number to earn them",
        "Double points on Fri, Nov 20",
    ]


def test_a_bill_of_drinks_alone_or_of_a_catering_order_names_no_date():
    h = dated(FRIDAY, on_bill=True, slow_on_bill=True, alcohol=True)
    check(h, "w-1", "B4", BEER)
    type_number(h, "w-1", NOVAK, "Novak")
    assert told(bill(h)) == ["Novak earns 6 points on this check"]
    another(h, "c1", h.now + 1, (GTC, 10), channel="catering")
    assert told(bill(h, "c1")) == ["Linda earns 139 points on this check"]
    # dinner with a beer is a dinner
    h.ring("w-1", "L9", EGGROLL, h.now + 1)
    assert told(bill(h))[-1] == "Double points on Fri, Nov 20"


def test_the_sample_bill_names_the_dates_to_come():
    h = dated(TODAYS, FRIDAY, CHRISTMAS_EVE, on_bill=True, slow_on_bill=True, slow=[MONDAYS])
    said = [line.strip() for line in sample(h)]
    at_ = said.index("Double points on Mondays")
    assert said[at_ : at_ + 3] == [
        "Double points on Mondays",
        "Double points on Fri, Nov 20",
        "Triple points on Thu, Dec 24",
    ]
    # today's own is on no bill (among the lines of points: the paper's own date is the day it prints)
    assert not any("Nov 16" in line for line in told(said))


# --- nothing else moves -----------------------------------------------------------------------------------------------


def test_a_date_takes_nothing_off_any_check_and_moves_no_figure():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    h.now = at(20)
    came(h, "n1", at(12))
    before = (h.check("n1"), h.c.get("/reports/day", params={"day": "2026-11-16"}).json())
    save(h, dates=[TODAYS])
    assert has(h, NOVAK) == 34
    assert (h.check("n1"), h.c.get("/reports/day", params={"day": "2026-11-16"}).json()) == before


# --- the rules themselves --------------------------------------------------------------------------------------------


def test_a_date_holds_by_the_day_and_the_minute():
    the_24th, the_25th = date(2026, 12, 24), date(2026, 12, 25)
    all_day, hours = date_of(CHRISTMAS_EVE), date_of({**CHRISTMAS_EVE, "from": "14:00", "until": "17:00"})
    assert all_day == Slow((), Decimal(3), on_date=the_24th)
    assert hours == Slow((), Decimal(3), 14 * 60, 17 * 60, on_date=the_24th)
    assert all_day.holds(the_24th, 0) and all_day.holds(the_24th, None) and not all_day.holds(the_25th, 720)
    assert not all_day.holds(date(2027, 12, 24), 720)  # the year is part of the date
    assert not all_day.holds(date(2026, 12, 17), 720)  # and its day of the week is not
    assert hours.holds(the_24th, 14 * 60) and not hours.holds(the_24th, 17 * 60) and not hours.holds(the_24th, None)
    rule = Rule(date(2026, 1, 1), Decimal(1), slow=(Slow((3,), Decimal(2)),), dates=(hours,))
    assert (rule.times(the_24th, 600), rule.times(the_24th, 900), rule.times(the_25th, 900)) == (2, 3, 1)
    assert Rule(date(2026, 1, 1), Decimal(1), dates=(all_day,)).times(the_25th, 600) == ONE
    assert date_words(the_24th) == "Thu, Dec 24" and date_words(date(2027, 1, 1)) == "Fri, Jan 1"


def test_the_dates_a_save_keeps_are_today_and_after_within_a_year():
    today = date(2026, 11, 16)
    kept = dates_of([CHRISTMAS_EVE, THE_10TH, TODAYS, CHRISTMAS_EVE], today)
    assert [one_.stored() for one_ in kept] == [TODAYS, CHRISTMAS_EVE]
    assert dates_of([], today) == () and dates_of([THE_10TH], today) == ()
    last = (today + timedelta(days=DATES_AHEAD)).isoformat()
    assert [one_.stored()["date"] for one_ in dates_of([{"date": last, "times": "2"}], today)] == [last]
    # twelve to come beside any number that are past
    assert len(dates_of([THE_9TH, THE_10TH, *THIRTEEN[:12]], today)) == 12
    with pytest.raises(ValueError, match="a list of 12 at most"):
        dates_of(THIRTEEN, today)
    # the rules as they matter from a day on are without the dates before it
    rule = Rule(date(2026, 11, 1), Decimal(1), dates=(date_of(THE_10TH), date_of(FRIDAY)))
    assert rule.live(date(2026, 11, 10)) is rule
    assert [one_.stored() for one_ in rule.live(today).dates] == [FRIDAY]
    assert rule.live(today).same_as(Rule(today, Decimal(1), dates=(date_of(FRIDAY),)))


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_dates_are_read_the_same_from_postgres():
    import psycopg

    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
    h = with_parties(Hub(now=ago(40), postgres=DSN))
    settings = PgSettingStore(DSN)
    try:
        h.c.app.state.settings = settings
        save(h, per_dollar="1", dates=[FRIDAY, THE_10TH])
        h.now = at(21)
        came(h, "n1", ago(LAST_MONDAY, 12))
        came(h, "n2", ago(LAST_TUESDAY, 15))
        assert settings.get("points")["rules"][0]["dates"] == [THE_10TH, FRIDAY]
        assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")} and has(h, NOVAK) == 51
        assert rules(h)["dates"] == [FRIDAY]
    finally:
        settings.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
