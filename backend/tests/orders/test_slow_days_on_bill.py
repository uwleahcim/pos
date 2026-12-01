"""Slow days on the bill (docs/points.md, "Slow days on the bill").

Where the owner turned it on, a bill that says what its check earns also names the slow times of today's
rules, a line each: "Double points on Mondays". Off until somebody turns it on. Under what the check earns on
the guest's bill, last on a bill that asks for a number. A check that itself earns at a slow rate says "Double
points today" and names only the other slow times. Never on the bill of a check a slow time gives nothing
more: alcoholic drinks alone, or a catering order. Words only: nothing is earned, counted or moved by them."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

from pos.orders.points import (
    BILL_LINE,
    Points,
    Rule,
    Slow,
    ask_words,
    bill_words,
    clock_words,
    days_words,
    slow_of,
)

from .test_ask_number_on_bill import asked, nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, Hub, at
from .test_first_visit_points import came
from .test_free_dishes_on_bill import ROLLS, naming
from .test_guests import GTC, LINDA, ago
from .test_points import another, close, has, put, rules, save
from .test_points_on_bill import bill, bills, said_of_points, sample, with_parties
from .test_slow_days import AFTERNOONS, LAST_MONDAY, MON, MONDAYS, SUN, THU, TUE, WED, slowed
from .test_walk_in_number import WALKER

FRI, SAT = 4, 5
ON_MONDAYS = "Double points on Mondays"
TUESDAY_EVENING = at(19, day=17)


def told(lines: list[str]) -> list[str]:
    """The lines of a bill that speak of points, with the hours of a slow time that stand on a line of their
    own."""
    starts = ("worth", "Give us", "from ")
    return [line.strip() for line in lines if "point" in line.lower() or line.strip().startswith(starts)]


def naming_them(*slow: dict, **more) -> Hub:
    """A hub where a point a dollar and these slow times (Mondays, unless said) were set 40 days ago, whose
    bills say a guest's points and name the slow times, read on Monday the 16th at nine in the evening."""
    return slowed(*(slow or (MONDAYS,)), **{"on_bill": True, "slow_on_bill": True, **more})


def novaks(h: Hub, order_id: str = "w-1", *dishes: dict) -> list[str]:
    """What the bill of Novak's table ($17.45 unless said), opened now, says about points."""
    check(h, order_id, "B4", *(dishes or (GTC, EGGROLL)))
    type_number(h, order_id, NOVAK, "Novak")
    return said_of_points(bill(h, order_id))


# --- off until somebody turns it on ------------------------------------------------------------------------------


def test_a_bill_names_no_slow_day_until_the_owner_turns_it_on():
    h = slowed(MONDAYS, on_bill=True)
    assert rules(h)["slow_on_bill"] is False
    assert "slow_on_bill" not in h.c.app.state.settings.get("points")
    h.now = TUESDAY_EVENING
    assert novaks(h) == ["Novak earns 17 points on this check"]
    told = save(h, slow_on_bill=True)
    assert told["slow_on_bill"] is True and h.c.app.state.settings.get("points")["slow_on_bill"] is True
    assert said_of_points(bill(h)) == ["Novak earns 17 points on this check", ON_MONDAYS]
    # and off again: the bill is what it was, and the setting holds no trace of it
    assert save(h, slow_on_bill=False)["slow_on_bill"] is False
    assert "slow_on_bill" not in h.c.app.state.settings.get("points")
    assert said_of_points(bill(h)) == ["Novak earns 17 points on this check"]


def test_the_switch_is_one_of_its_own_and_moves_nothing_else():
    h = slowed(MONDAYS, on_bill=True, ask_number=True)
    before = rules(h)
    after = save(h, slow_on_bill=True)
    assert {**after, "slow_on_bill": False} == before  # no new version of what earns, and no other switch
    # a save that says nothing of it keeps it, so an app from before it cannot turn it off
    assert save(h, on_bill=False)["slow_on_bill"] is True
    assert save(h, slow=[AFTERNOONS])["slow_on_bill"] is True
    assert put(h, slow_on_bill="sometimes").status_code == 422
    with pytest.raises(ValueError, match="slow_on_bill is true or false"):
        Points().saved({"slow_on_bill": "yes"}, today=date(2026, 11, 16))
    # read with care: only a plain true is on
    assert Points.of({"slow_on_bill": "yes"}).slow_on_bill is False
    assert Points.of({"slow_on_bill": True}).slow_on_bill is True


def test_turned_on_before_a_slow_time_is_set_it_says_nothing_until_one_is():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1", on_bill=True, slow_on_bill=True)
    h.now = TUESDAY_EVENING
    assert novaks(h) == ["Novak earns 17 points on this check"]
    save(h, slow=[MONDAYS])
    assert said_of_points(bill(h)) == ["Novak earns 17 points on this check", ON_MONDAYS]


# --- the words ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("slow", "words"),
    [
        (MONDAYS, "Double points on Mondays"),
        ({"days": [TUE, MON], "times": "2"}, "Double points on Mondays and Tuesdays"),
        ({"days": [MON, WED, FRI], "times": "3"}, "Triple points on Mondays, Wednesdays and Fridays"),
        ({"days": [MON, TUE, WED, THU], "times": "1.5"}, "1.5 times the points on Mondays to Thursdays"),
        ({"days": [SAT, SUN], "times": "2"}, "Double points on Saturdays and Sundays"),
        ({"days": [MON, TUE, THU], "times": "2"}, "Double points on Mondays, Tuesdays and Thursdays"),
        (AFTERNOONS, "Double points on Mondays and Tuesdays, 2 PM to 5 PM"),
        (
            {"days": [SUN], "times": "2.5", "from": "11:30", "until": "14:15"},
            "2.5 times the points on Sundays, 11:30 AM to 2:15 PM",
        ),
        (
            {"days": [FRI], "times": "2", "from": "21:00", "until": "24:00"},
            "Double points on Fridays, 9 PM to midnight",
        ),
        ({"days": [FRI], "times": "2", "from": "00:00", "until": "12:00"}, "Double points on Fridays, 12 AM to 12 PM"),
        # every day has no "on", as nobody says it
        (
            {"days": list(range(7)), "times": "2", "from": "14:00", "until": "17:00"},
            "Double points every day, 2 PM to 5 PM",
        ),
        ({"days": list(range(7)), "times": "3"}, "Triple points every day"),
    ],
)
def test_how_a_slow_time_is_named(slow, words):
    assert slow_of(slow).words() == words


def test_a_slow_time_too_long_for_one_line_of_the_bill_says_its_hours_on_the_next():
    assert BILL_LINE == 40  # the narrowest paper holds 42 characters
    assert slow_of(MONDAYS).lines() == (ON_MONDAYS,)
    short = {"days": [MON], "times": "2", "from": "14:00", "until": "17:00"}
    assert slow_of(short).lines() == ("Double points on Mondays, 2 PM to 5 PM",)
    assert slow_of(AFTERNOONS).lines() == ("Double points on Mondays and Tuesdays", "from 2 PM to 5 PM")
    halves = {"days": [WED], "times": "2", "from": "14:30", "until": "17:30"}
    assert slow_of(halves).lines() == ("Double points on Wednesdays", "from 2:30 PM to 5:30 PM")
    late = {"days": list(range(7)), "times": "1.5", "from": "21:00", "until": "24:00"}
    assert slow_of(late).lines() == ("1.5 times the points every day", "from 9 PM to midnight")
    # days alone that are too many for a line are the printer's to wrap, as any line is
    many = {"days": [MON, WED, FRI], "times": "1.5"}
    assert slow_of(many).lines() == ("1.5 times the points on Mondays, Wednesdays and Fridays",)
    for one in (MONDAYS, short, AFTERNOONS, halves, late):
        assert all(len(line) <= BILL_LINE for line in slow_of(one).lines())


def test_days_and_hours_in_words():
    assert days_words([MON]) == "Mondays" and days_words([SUN, MON]) == "Mondays and Sundays"
    assert days_words([WED, THU, FRI]) == "Wednesdays to Fridays" and days_words(range(7)) == "every day"
    assert days_words([MON, MON]) == "Mondays" and days_words([]) == ""
    said = [clock_words(minutes) for minutes in (0, 30, 9 * 60, 12 * 60, 12 * 60 + 5, 17 * 60, 23 * 60 + 59, 1440)]
    assert said == ["12 AM", "12:30 AM", "9 AM", "12 PM", "12:05 PM", "5 PM", "11:59 PM", "midnight"]


@pytest.mark.parametrize(
    ("given", "words"),
    [
        ({"name": "Novak", "earns": 17}, ("Novak earns 17 points on this check", ON_MONDAYS)),
        (
            {"has": 20, "worth": Decimal(10), "earns": 17},
            ("You have 20 points", "worth $2.00 off a check", "This check earns 17 more points", ON_MONDAYS),
        ),
        (
            {"has": 54, "earns": 17, "closed": True},
            ("You have 54 points", "This check earned 17 points", ON_MONDAYS),
        ),
        # under the bonus, and under what today is where today is a slow time itself
        (
            {"earns": 17, "first": 50},
            ("You earn 17 points on this check", "and 50 more points for a first visit", ON_MONDAYS),
        ),
        (
            {"name": "Novak", "earns": 52, "times": Decimal(3)},
            ("Novak earns 52 points on this check", "Triple points today", ON_MONDAYS),
        ),
        (
            {"name": "Novak", "earns": 17, "several": "at this table"},
            ("The checks at this table earn Novak 17 points", ON_MONDAYS),
        ),
        # a bill that says nothing of what its check earns names no day either
        ({"has": 20}, ("You have 20 points",)),
        ({"first": 50}, ("You earn 50 points for a first visit",)),
        (
            {"name": "Novak", "first": 50, "several": "at this table"},
            ("The checks at this table earn Novak 50 points for a first visit",),
        ),
        ({}, ()),
    ],
)
def test_where_the_guests_bill_names_the_slow_days(given, words):
    assert bill_words(**given, slow=(ON_MONDAYS,)) == words


def test_where_a_bill_that_asks_for_a_number_names_the_slow_days():
    two = (ON_MONDAYS, "Triple points on Tuesdays, 2 PM to 5 PM")
    assert ask_words(earns=17, slow=two) == (
        "This check would earn you 17 points",
        "Give us your phone number to earn them",
        *two,
    )
    assert ask_words(earns=34, worth=Decimal(10), first=50, times=Decimal(2), closed=True, slow=two[1:]) == (
        "This check would have earned you 34 points",
        "and 50 more points for a first visit",
        "Double points that day",
        "worth $8.40 off a later check",
        "Give us your phone number next time",
        "Triple points on Tuesdays, 2 PM to 5 PM",
    )
    assert ask_words(earns=17, several="table", slow=two[:1])[-2:] == (
        "Give us a phone number to earn them",
        ON_MONDAYS,
    )
    # a check that would earn nothing is promised no day, a bonus or none
    assert ask_words(first=50, slow=two)[-1] == "Give us your phone number to earn them"
    assert ask_words(slow=two) == ()


# --- which slow times a bill names --------------------------------------------------------------------------------


def test_the_slow_times_a_bill_names():
    monday, tuesday = date(2026, 11, 16), date(2026, 11, 17)
    weekdays, late = slow_of({"days": [MON, TUE, WED, THU], "times": "1.5"}), Slow((MON,), Decimal(2), 20 * 60, 22 * 60)
    held = Points((Rule(date(2026, 1, 1), Decimal(1), slow=(weekdays, late)),), slow_on_bill=True)

    class Visit:
        catering = False
        net, alcohol = Decimal("17.45"), Decimal(0)

        def __init__(self, day: date, minute: int | None, **more) -> None:
            self.day, self.minute = day, minute
            self.__dict__.update(more)

    both = ("1.5 times the points on Mondays to Thursdays", "Double points on Mondays, 8 PM to 10 PM")
    # the sample bill is of no check: every slow time, in the owner's order
    assert held.slow_said(None, monday) == both
    # a check of a plain day names them all; one in a slow time, the ones that do not hold for it
    assert held.slow_said(Visit(date(2026, 11, 15), 19 * 60), monday) == both
    assert held.slow_said(Visit(tuesday, 19 * 60), tuesday) == both[1:]
    assert held.slow_said(Visit(monday, 21 * 60), monday) == ()
    # nothing for a check a slow time gives nothing more
    assert held.slow_said(Visit(tuesday, 720, catering=True), tuesday) == ()
    assert held.slow_said(Visit(tuesday, 720, alcohol=Decimal("17.45")), tuesday) == ()
    assert held.slow_said(Visit(tuesday, 720, alcohol=Decimal("6.50")), tuesday) == both[1:]
    # none where the switch is off, nobody earns today, or there are no rules yet
    assert Points(held.rules).slow_said(None, monday) == ()
    assert Points((Rule(date(2026, 1, 1), slow=(weekdays,)),), slow_on_bill=True).slow_said(None, monday) == ()
    assert held.slow_said(None, date(2025, 12, 31)) == () and Points(slow_on_bill=True).slow_said(None, monday) == ()
    # two that read the same are said once
    twice = Points((Rule(date(2026, 1, 1), Decimal(1), slow=(late, late)),), slow_on_bill=True)
    assert twice.slow_said(None, monday) == both[1:]


# --- on the bills ---------------------------------------------------------------------------------------------------


def test_another_days_bill_names_the_slow_day_under_what_the_check_earns():
    h = naming_them(worth="10")
    came(h, "n0", ago(LAST_MONDAY, 12))  # last Monday's lunch earned double
    h.now = TUESDAY_EVENING
    assert novaks(h) == [
        "Novak has 34 points",
        "worth $3.40 off a check",
        "This check earns 17 more points",
        ON_MONDAYS,
    ]
    close(h, "w-1")
    assert said_of_points(bill(h)) == [
        "Novak has 51 points",
        "worth $5.10 off a check",
        "This check earned 17 points",
        ON_MONDAYS,
    ]


def test_the_bill_of_a_slow_day_says_today_and_names_only_the_other_slow_times():
    tuesdays = {"days": [TUE], "times": "3", "from": "14:00", "until": "17:00"}
    h = naming_them(MONDAYS, tuesdays)
    assert novaks(h) == [
        "Novak earns 34 points on this check",
        "Double points today",
        "Triple points on Tuesdays, 2 PM to 5 PM",
    ]
    # on Tuesday evening, outside its hours, both are named in the owner's order
    h.now = TUESDAY_EVENING
    assert novaks(h, "w-2") == [
        "Novak earns 17 points on this check",
        ON_MONDAYS,
        "Triple points on Tuesdays, 2 PM to 5 PM",
    ]
    # with Mondays alone a Monday's bill says today and nothing more
    alone = naming_them()
    assert novaks(alone) == ["Novak earns 34 points on this check", "Double points today"]


def test_outside_its_hours_a_slow_day_is_named_with_them():
    h = naming_them({"days": [MON], "times": "2", "from": "14:00", "until": "17:00"})
    # Monday at nine in the evening: the afternoon is over, and the bill says when it is
    assert novaks(h) == ["Novak earns 17 points on this check", "Double points on Mondays, 2 PM to 5 PM"]


def test_a_slow_time_that_holds_and_is_beaten_is_not_named_again():
    weekdays = {"days": [MON, TUE, WED, THU], "times": "1.5"}
    late = {"days": [MON], "times": "2", "from": "20:00", "until": "22:00"}
    h = naming_them(weekdays, late)
    assert novaks(h) == ["Novak earns 34 points on this check", "Double points today"]
    h.now = TUESDAY_EVENING
    assert novaks(h, "w-2") == [
        "Novak earns 26 points on this check",
        "1.5 times the points today",
        "Double points on Mondays, 8 PM to 10 PM",
    ]


def test_a_bill_that_asks_for_a_number_names_the_slow_day_last():
    h = slowed(MONDAYS, ask_number=True, slow_on_bill=True, worth="10")
    h.now = TUESDAY_EVENING
    nobodys(h)
    assert asked(bill(h)) == [
        "This check would earn you 17 points",
        "worth $1.70 off a later check",
        "Give us your phone number to earn them",
        ON_MONDAYS,
    ]
    close(h, "w-1")
    assert asked(bill(h)) == [
        "This check would have earned you 17 points",
        "worth $1.70 off a later check",
        "Give us your phone number next time",
        ON_MONDAYS,
    ]


def test_the_bills_of_a_table_on_several_checks_name_it_too():
    h = naming_them()
    h.now = TUESDAY_EVENING
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**EGGROLL, "qty": 1})
    type_number(h, "w-1", NOVAK, "Novak")
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    printed = bills(h)
    assert len(printed) == 2
    for lines in printed:
        assert said_of_points(lines) == ["The checks at this table earn Novak 17 points", ON_MONDAYS]


def test_an_order_for_a_later_day_goes_by_the_day_it_is_for():
    h = naming_them({"days": [TUE], "times": "2"})
    # rung on Monday evening for Tuesday at noon: it earns Tuesday's rate, and Tuesdays are not named again
    another(h, "l1", h.now + 1, GTC, EGGROLL, promised_at=at(12, day=17))
    assert said_of_points(bill(h, "l1")) == ["Linda earns 34 points on this check", "Double points that day"]
    # one for tonight earns the plain rate and is told of Tuesdays
    another(h, "l2", h.now + 5000, GTC, EGGROLL, promised_at=at(23, day=16))
    assert said_of_points(bill(h, "l2")) == ["Linda earns 17 points on this check", "Double points on Tuesdays"]


# --- where it stays off the bill -------------------------------------------------------------------------------------


def test_a_bill_of_alcoholic_drinks_alone_names_no_slow_day():
    h = naming_them(alcohol=True)
    h.now = TUESDAY_EVENING
    check(h, "t-1", "B4", BEER, BEER)
    type_number(h, "t-1", WALKER, "Walker")
    # where drinks earn, a tab of drinks says what it earns and no day: a slow time gives drinks nothing more
    assert said_of_points(bill(h, "t-1")) == ["Walker earns 13 points on this check"]
    # dinner with a beer is a dinner
    assert novaks(h, "w-1", GTC, EGGROLL, BEER) == ["Novak earns 23 points on this check", ON_MONDAYS]
    # and a bill that asks for a number, of drinks alone, asks and names no day
    asks = slowed(MONDAYS, alcohol=True, ask_number=True, slow_on_bill=True)
    asks.now = TUESDAY_EVENING
    check(asks, "t-2", "B4", BEER, BEER)
    assert asked(bill(asks, "t-2")) == ["This check would earn you 13 points", "Give us your phone number to earn them"]
    # where drinks earn nothing, such a bill says nothing of points at all
    dry = naming_them()
    dry.now = TUESDAY_EVENING
    check(dry, "t-3", "B4", BEER, BEER)
    type_number(dry, "t-3", WALKER, "Walker")
    assert said_of_points(bill(dry, "t-3")) == []


def test_a_catering_orders_bill_names_no_slow_day():
    h = naming_them()
    h.now = TUESDAY_EVENING
    another(h, "c1", h.now + 1, (GTC, 10), channel="catering")  # $139.50, and catering earns
    assert said_of_points(bill(h, "c1")) == ["Linda earns 139 points on this check"]
    # the same guest's pickup the same evening is told
    another(h, "p1", h.now + 5000, GTC, EGGROLL)
    assert said_of_points(bill(h, "p1")) == ["Linda earns 17 points on this check", ON_MONDAYS]


def test_a_bill_that_says_nothing_of_what_its_check_earns_names_no_slow_day():
    h = naming_them(delivery=False)
    came(h, "l0", ago(LAST_MONDAY, 12), LINDA, "Linda")
    h.now = TUESDAY_EVENING
    # a delivery earns nothing here: the bill says her count and no more
    another(h, "d1", h.now + 1, GTC, order_type="delivery", address="12 Elm St")
    assert said_of_points(bill(h, "d1")) == ["Linda has 34 points"]
    # with points off the bill and nobody asked for a number, no bill says anything of points
    save(h, on_bill=False)
    assert novaks(h) == []
    # and where the bills name free dishes and no count, they name the dishes and no day
    dishes = naming(ROLLS, slow=[MONDAYS], slow_on_bill=True)
    assert rules(dishes)["on_bill"] is False
    assert not any(ON_MONDAYS in line for line in sample(dishes))


def test_the_slow_times_named_are_todays():
    h = naming_them()
    came(h, "n0", ago(LAST_MONDAY, 12))  # 34 points of last Monday
    h.now = at(12, day=17)
    came(h, "n1", at(11, day=17))
    assert said_of_points(bill(h, "n1"))[-2:] == ["This check earned 17 points", ON_MONDAYS]
    # Wednesdays in place of Mondays from today: the copy of this morning's check names what holds now
    save(h, slow=[{"days": [WED], "times": "3"}])
    assert said_of_points(bill(h, "n1"))[-2:] == ["This check earned 17 points", "Triple points on Wednesdays"]
    # none set any more: nothing to name, though the switch stays on
    save(h, slow=[])
    assert rules(h)["slow_on_bill"] is True
    assert said_of_points(bill(h, "n1"))[-1] == "This check earned 17 points"
    # nobody earns from today: a check of today earns nothing, and its bill names no day
    save(h, slow=[MONDAYS], per_dollar="0")
    assert has(h, NOVAK) == 34 and novaks(h, "w-9") == ["Novak has 34 points"]


def test_last_mondays_check_copied_today_says_that_day_and_no_more():
    h = naming_them()
    came(h, "n0", ago(LAST_MONDAY, 12))
    h.now = TUESDAY_EVENING
    assert said_of_points(bill(h, "n0")) == [
        "Novak has 34 points",
        "This check earned 34 points",
        "Double points that day",
    ]


# --- the sample bill ------------------------------------------------------------------------------------------------


def test_the_sample_bill_names_the_slow_days_where_the_bills_do():
    h = slowed(MONDAYS, AFTERNOONS, on_bill=True)
    assert said_of_points(sample(h)) == ["You have 240 points", "This check earns 33 more points"]
    save(h, slow_on_bill=True)
    # the sample is of no day: it earns the plain rate and names every slow time, though today is a Monday
    assert told(sample(h)) == [
        "You have 240 points",
        "This check earns 33 more points",
        ON_MONDAYS,
        "Double points on Mondays and Tuesdays",
        "from 2 PM to 5 PM",
    ]
    save(h, on_bill=False, ask_number=True)
    assert told(sample(h)) == [
        "This check would earn you 33 points",
        "Give us your phone number to earn them",
        ON_MONDAYS,
        "Double points on Mondays and Tuesdays",
        "from 2 PM to 5 PM",
    ]


def test_the_slow_days_stand_above_the_free_dishes():
    h = naming(ROLLS, worth="10", on_bill=True, slow=[MONDAYS], slow_on_bill=True)
    assert said_of_points(sample(h)) == [
        "You have 240 points",
        "worth $24.00 off a check",
        "This check earns 33 more points",
        ON_MONDAYS,
        "Free with your points:",
        "Spring roll, 60 points",
    ]


# --- nothing else moves -----------------------------------------------------------------------------------------------


def test_naming_the_slow_days_moves_no_point_and_no_figure():
    h = slowed(MONDAYS, on_bill=True)
    came(h, "n0", ago(LAST_MONDAY, 12))
    h.now = TUESDAY_EVENING
    came(h, "n1", at(18, day=17))
    day = {"day": "2026-11-17"}
    before = (has(h, NOVAK), h.check("n1"), h.c.get("/reports/day", params=day).json())
    save(h, slow_on_bill=True)
    bill(h, "n1")
    assert (has(h, NOVAK), h.check("n1"), h.c.get("/reports/day", params=day).json()) == before


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_bill_names_the_slow_days_from_postgres_too():
    import psycopg

    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
    h = with_parties(Hub(now=ago(40), postgres=DSN))
    settings = PgSettingStore(DSN)
    try:
        h.c.app.state.settings = settings
        save(h, per_dollar="1", slow=[MONDAYS], on_bill=True, slow_on_bill=True)
        assert settings.get("points")["slow_on_bill"] is True
        h.now = TUESDAY_EVENING
        assert novaks(h) == ["Novak earns 17 points on this check", ON_MONDAYS]
    finally:
        settings.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
