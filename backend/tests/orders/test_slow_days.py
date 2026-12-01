"""Double points on slow days (docs/points.md, "Double points on slow days").

Where the owner set a slow time, a check of its days and hours earns so many times the points a dollar. Off
until somebody sets one. The day is the day of service and the hour the one the check was opened at (an order
for a later day: the hour it is for). Slow times never add up: the most of those that hold. Only the check's
own points are multiplied: no bonus for a first visit, and no catering order. Nothing is kept for it and no
figure moves by it."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

from pos.orders.points import (
    KIND,
    NOTHING,
    ONE,
    SLOW_MOST,
    Points,
    Rule,
    Slow,
    ask_words,
    bill_words,
    slow_of,
    times_words,
)

from .test_ask_number_on_bill import asked, nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, Hub, at
from .test_first_visit_points import came
from .test_guests import GTC, LINDA, TODAY, ago, guests, one
from .test_points import another, close, earned, has, put, rules, save
from .test_points_on_bill import bill, bills, said_of_points, sample, with_parties
from .test_walk_in_number import WALKER

MON, TUE, WED, THU, FRI, SAT, SUN = range(7)
MONDAYS = {"days": [MON], "times": "2"}
AFTERNOONS = {"days": [MON, TUE], "times": "2", "from": "14:00", "until": "17:00"}
# the test's days: the 16th, when it reads, is a Monday; so was the 9th, and the 10th a Tuesday
LAST_MONDAY, LAST_TUESDAY, LAST_WEDNESDAY = 7, 6, 5


def slowed(*slow: dict, since: int = 40, **more) -> Hub:
    """A hub where a point a dollar and these slow times were set `since` days ago, read on Monday the 16th
    at nine in the evening."""
    h = with_parties(Hub(now=ago(since)))
    save(h, per_dollar="1", slow=list(slow), **more)
    h.now = at(21)
    return h


def times_said(h: Hub, phone: str) -> dict[str, str | None]:
    """At how many times the points each of their latest visits earned, as the guest list says it."""
    return {visit["order_id"]: visit["points_times"] for visit in one(h, phone)["latest"]}


# --- off until somebody sets one --------------------------------------------------------------------------------


def test_every_day_earns_alike_until_the_owner_sets_a_slow_time():
    assert TODAY.weekday() == MON
    h = with_parties(Hub(now=ago(40)))
    told = save(h, per_dollar="1")
    assert (told["slow"], told["slow_most"], told["times_most"]) == ([], SLOW_MOST, "10")
    assert "slow" not in h.c.app.state.settings.get("points")["rules"][0]
    h.now = at(21)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n2": (17, ""), "n1": (17, "")}
    assert times_said(h, NOVAK) == {"n2": None, "n1": None}


@pytest.mark.parametrize(
    ("slow", "words"),
    [
        ("mondays", "slow times are a list of 4 at most"),
        ([MONDAYS] * 5, "slow times are a list of 4 at most"),
        (["mondays"], "a slow time is its days, its hours and how many times the points"),
        ([{"times": "2"}], "a slow time names at least one day of the week, Monday 0 to Sunday 6"),
        ([{"days": [], "times": "2"}], "a slow time names at least one day of the week, Monday 0 to Sunday 6"),
        ([{"days": [7], "times": "2"}], "a slow time names at least one day of the week, Monday 0 to Sunday 6"),
        ([{"days": ["mon"], "times": "2"}], "a slow time names at least one day of the week, Monday 0 to Sunday 6"),
        ([{"days": [True], "times": "2"}], "a slow time names at least one day of the week, Monday 0 to Sunday 6"),
        ([{"days": [MON]}], "a slow time earns more than 1 and at most 10 times the points, to two decimals"),
        ([{"days": [MON], "times": "1"}], "a slow time earns more than 1 and at most 10 times the points"),
        ([{"days": [MON], "times": "0.5"}], "a slow time earns more than 1 and at most 10 times the points"),
        ([{"days": [MON], "times": "11"}], "a slow time earns more than 1 and at most 10 times the points"),
        ([{"days": [MON], "times": "2.555"}], "a slow time earns more than 1 and at most 10 times the points"),
        ([{"days": [MON], "times": "double"}], "a slow time earns more than 1 and at most 10 times the points"),
        ([{**MONDAYS, "from": "14:00"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "until": "17:00"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "from": "17:00", "until": "14:00"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "from": "14:00", "until": "14:00"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "from": "25:00", "until": "26:00"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "from": "14:60", "until": "17:00"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "from": "2 pm", "until": "5 pm"}], "a slow time's hours are from and until by the clock"),
        ([{**MONDAYS, "from": 14, "until": 17}], "a slow time's hours are from and until by the clock"),
    ],
)
def test_a_slow_time_that_is_none_is_refused_in_words(slow, words):
    h = Hub()
    save(h, per_dollar="1")
    refused = put(h, slow=slow)
    assert refused.status_code == 422, slow
    if isinstance(slow, list) and all(isinstance(one_, dict) for one_ in slow):
        detail = refused.json()["detail"]
        assert detail["error"] == "bad_value" and detail["message"].startswith(words), detail
    assert rules(h)["slow"] == []


def test_slow_times_are_kept_with_what_earns_and_read_with_care():
    h = Hub()
    told = save(h, per_dollar="1", slow=[{"days": [TUE, MON, MON], "times": 2.0}, {**AFTERNOONS, "times": "1.5"}])
    assert told["slow"] == [
        {"days": [MON, TUE], "times": "2"},
        {"days": [MON, TUE], "times": "1.5", "from": "14:00", "until": "17:00"},
    ]
    stored = h.c.app.state.settings.get("points")
    assert stored["rules"][-1]["slow"] == told["slow"]
    # until the end of the day is said as the clock never reads: 24:00
    assert save(h, slow=[{**MONDAYS, "from": "9:30", "until": "24:00"}])["slow"] == [
        {"days": [MON], "times": "2", "from": "09:30", "until": "24:00"}
    ]
    # a save that says nothing of them keeps them, and an empty list takes them away
    assert save(h, per_dollar="2")["slow"] == [{"days": [MON], "times": "2", "from": "09:30", "until": "24:00"}]
    assert save(h, slow=[])["slow"] == []
    assert "slow" not in h.c.app.state.settings.get("points")["rules"][-1]
    # what was written by hand and is no slow time is left out, and the rest stands
    rule = {"from": "2026-01-01", "per_dollar": "1", "slow": [MONDAYS, {"days": [9], "times": "2"}, "x", AFTERNOONS]}
    read = Points.of({"rules": [rule]})
    assert [slow.stored() for slow in read.rules[0].slow] == [MONDAYS, AFTERNOONS]
    assert Points.of({"rules": [{**rule, "slow": "mondays"}]}).rules[0].slow == ()
    assert len(Points.of({"rules": [{**rule, "slow": [MONDAYS] * 9}]}).rules[0].slow) == SLOW_MOST


def test_slow_times_typed_before_a_rate_are_kept_for_when_one_is_set():
    h = Hub()
    assert save(h, slow=[MONDAYS])["slow"] == [MONDAYS]
    assert (rules(h)["on"], rules(h)["slow"]) == (False, [MONDAYS])
    assert save(h, per_dollar="1")["slow"] == [MONDAYS]


# --- the days ---------------------------------------------------------------------------------------------------


def test_a_check_of_a_slow_day_earns_so_many_times_the_points():
    h = slowed(MONDAYS)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", ago(LAST_TUESDAY, 12))
    # $17.45 doubled is 34.90: rounded down once, after the doubling
    assert earned(h, NOVAK) == {"n2": (17, ""), "n1": (34, "")} and has(h, NOVAK) == 51
    assert times_said(h, NOVAK) == {"n2": None, "n1": "2"}
    assert next(row for row in guests(h)["guests"] if row["phone"] == NOVAK)["points"] == 51


def test_a_rate_can_be_any_number_of_times_and_is_rounded_down_once():
    h = slowed({"days": [MON], "times": "1.5"}, {"days": [TUE], "times": "3"})
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", ago(LAST_TUESDAY, 12))
    assert earned(h, NOVAK) == {"n2": (52, ""), "n1": (26, "")}  # 17.45 x 3 = 52.35, x 1.5 = 26.175
    assert times_said(h, NOVAK) == {"n2": "3", "n1": "1.5"}


def test_slow_times_never_add_up_the_most_of_them_holds():
    h = slowed(MONDAYS, {"days": [MON, TUE], "times": "3", "from": "14:00", "until": "17:00"})
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", ago(LAST_MONDAY, 15))
    assert earned(h, NOVAK) == {"n2": (52, ""), "n1": (34, "")}
    assert times_said(h, NOVAK) == {"n2": "3", "n1": "2"}


# --- the hours --------------------------------------------------------------------------------------------------


def test_the_hours_are_the_ones_the_check_was_opened_in():
    h = slowed(AFTERNOONS)
    came(h, "a", ago(LAST_MONDAY, 13, 59))
    came(h, "b", ago(LAST_MONDAY, 14, 0))
    came(h, "c", ago(LAST_MONDAY, 16, 59))
    came(h, "d", ago(LAST_MONDAY, 17, 0))
    came(h, "e", ago(LAST_TUESDAY, 15))
    came(h, "f", ago(LAST_WEDNESDAY, 15))
    assert {order_id: points for order_id, (points, _) in earned(h, NOVAK).items()} == {
        "a": 17,
        "b": 34,
        "c": 34,
        "d": 17,
        "e": 34,
        "f": 17,
    }


def test_a_table_seated_in_the_slow_hours_earns_by_them_whenever_it_pays():
    h = slowed(AFTERNOONS, on_bill=True)
    h.now = at(16, 50)
    check(h, "w-1", "B4", GTC, EGGROLL)  # opened a minute before: ten to five
    type_number(h, "w-1", NOVAK, "Novak")
    h.now = at(18, 30)
    close(h, "w-1")
    h.now = at(21)
    assert earned(h, NOVAK) == {"w-1": (34, "")}


def test_the_day_is_the_day_of_service_and_the_hour_the_one_on_the_wall():
    h = slowed(MONDAYS, since=40)
    # half past midnight after Monday's service: still Monday's check, and Monday's rate
    h.now = at(0, 31, day=17)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    close(h, "w-1")
    h.now = at(12, day=17)
    assert one(h, NOVAK)["latest"][0]["day"] == "2026-11-16"
    assert earned(h, NOVAK) == {"w-1": (34, "")}
    # but an evening slow time ends when the clock says so: half past midnight is not between nine and midnight
    late = slowed({**MONDAYS, "from": "21:00", "until": "24:00"})
    late.now = at(23, 30)
    check(late, "w-1", "B4", GTC, EGGROLL)
    type_number(late, "w-1", NOVAK, "Novak")
    close(late, "w-1")
    late.now = at(0, 31, day=17)
    check(late, "w-2", "B5", GTC, EGGROLL)
    type_number(late, "w-2", WALKER, "Walker")
    close(late, "w-2")
    late.now = at(12, day=17)
    assert earned(late, NOVAK) == {"w-1": (34, "")} and earned(late, WALKER) == {"w-2": (17, "")}


def test_an_order_for_a_later_day_earns_by_the_day_and_hour_it_is_for():
    h = slowed(AFTERNOONS)
    h.now = ago(8, 19)  # Sunday evening, for Monday at three: Monday's sale, and three o'clock's rate
    came(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)
    another(h, "l1", h.now + 5, GTC, EGGROLL, promised_at=ago(LAST_MONDAY, 15))
    close(h, "l1")
    # and one rung on Monday at three for Tuesday at seven is Tuesday's, outside the hours
    another(h, "l2", ago(LAST_MONDAY, 15), GTC, EGGROLL, promised_at=ago(LAST_TUESDAY, 19))
    h.now = max(h.now, ago(LAST_MONDAY, 15, 5))
    close(h, "l2")
    h.now = at(21)
    assert earned(h, LINDA) == {"l2": (17, ""), "l1": (34, "")}
    assert earned(h, NOVAK) == {"n1": (17, "")}  # Sunday is no slow day


# --- what is multiplied, and what is not ---------------------------------------------------------------------------


def test_what_earns_nothing_earns_nothing_on_a_slow_day_too():
    h = slowed(MONDAYS, delivery=False)
    came(h, "b1", ago(LAST_MONDAY, 12), WALKER, "Walker", BEER)
    another(h, "d1", ago(LAST_MONDAY, 13), GTC, order_type="delivery", address="12 Elm St")
    close(h, "d1")
    assert earned(h, WALKER) == {"b1": (0, NOTHING)} and earned(h, LINDA) == {"d1": (0, KIND)}
    assert times_said(h, WALKER) == {"b1": None} and times_said(h, LINDA) == {"d1": None}
    # the food beside drinks that do not earn is doubled, the beer nothing
    came(h, "b2", ago(LAST_MONDAY, 19), NOVAK, "Novak", GTC, BEER)
    assert earned(h, NOVAK) == {"b2": (27, "")} and times_said(h, NOVAK) == {"b2": "2"}  # $13.95 doubled


def test_an_alcoholic_drink_never_earns_more_for_the_hour_it_was_poured_in():
    h = slowed(MONDAYS, alcohol=True, on_bill=True)
    # where drinks earn, a check of drinks alone earns the plain rate on a slow day, and says no rate
    came(h, "b1", ago(LAST_MONDAY, 12), WALKER, "Walker", BEER, BEER)
    assert earned(h, WALKER) == {"b1": (13, "")} and times_said(h, WALKER) == {"b1": None}
    # dinner with a beer: the food doubled, the beer at the plain rate, rounded down once
    came(h, "b2", ago(LAST_MONDAY, 19), NOVAK, "Novak", GTC, EGGROLL, BEER)
    assert earned(h, NOVAK) == {"b2": (41, "")} and times_said(h, NOVAK) == {"b2": "2"}  # 2 x 17.45 + 6.50
    # at 1.5 times: 1.5 x 17.45 + 6.50 = 32.675
    half = slowed({"days": [MON], "times": "1.5"}, alcohol=True)
    came(half, "b2", ago(LAST_MONDAY, 19), NOVAK, "Novak", GTC, EGGROLL, BEER)
    assert earned(half, NOVAK) == {"b2": (32, "")}
    # the same dinner on a Tuesday, as it always was
    came(h, "b3", ago(LAST_TUESDAY, 19), LINDA, "Linda", GTC, EGGROLL, BEER)
    assert earned(h, LINDA) == {"b3": (23, "")} and times_said(h, LINDA) == {"b3": None}
    # and the bill of a tab of drinks alone on a slow day says what it earns and no rate
    check(h, "w-1", "B4", BEER)
    type_number(h, "w-1", WALKER, "Walker")
    assert said_of_points(bill(h)) == ["Walker has 13 points", "This check earns 6 more points"]


def test_a_catering_order_earns_the_plain_rate_whenever_it_is_for():
    h = slowed(MONDAYS)
    another(h, "c1", ago(LAST_MONDAY, 12), (GTC, 10), channel="catering")  # $139.50
    close(h, "c1")
    assert earned(h, LINDA) == {"c1": (139, "")} and times_said(h, LINDA) == {"c1": None}


def test_a_bonus_for_a_first_visit_is_not_multiplied():
    h = slowed(MONDAYS, first_visit=50)
    came(h, "n1", ago(LAST_MONDAY, 12))
    assert earned(h, NOVAK) == {"n1": (34, "")} and has(h, NOVAK) == 34 + 50


# --- the rules of its day ---------------------------------------------------------------------------------------------


def test_a_slow_time_set_today_moves_no_point_already_earned():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    h.now = at(20)
    came(h, "n1", ago(LAST_MONDAY, 12))
    came(h, "n2", at(12))
    assert has(h, NOVAK) == 34
    save(h, slow=[MONDAYS])
    # today's checks earn by today's rules, the ones rung before the save too; last Monday's keep theirs
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")}
    # taken away tomorrow, what Monday earned stays earned
    h.now = at(12, day=17)
    save(h, slow=[])
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")}
    told = rules(h)
    assert told["slow"] == [] and told["earlier"][0]["slow"] == [MONDAYS]


# --- on the bill ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("times", "words"),
    [("2", "double"), ("3", "triple"), ("1.5", "1.5 times the"), ("2.5", "2.5 times the"), ("10", "10 times the")],
)
def test_how_a_rate_is_called(times, words):
    assert times_words(Decimal(times)) == words


@pytest.mark.parametrize(
    ("given", "words"),
    [
        (
            {"name": "Novak", "earns": 34, "times": Decimal(2)},
            ("Novak earns 34 points on this check", "Double points today"),
        ),
        (
            {"has": 20, "earns": 52, "times": Decimal(3)},
            ("You have 20 points", "This check earns 52 more points", "Triple points today"),
        ),
        (
            {"has": 54, "earns": 34, "times": Decimal(2), "closed": True},
            ("You have 54 points", "This check earned 34 points", "Double points that day"),
        ),
        (
            {"earns": 26, "times": Decimal("1.5"), "first": 50},
            ("You earn 26 points on this check", "and 50 more points for a first visit", "1.5 times the points today"),
        ),
        (
            {"name": "Novak", "earns": 44, "times": Decimal(2), "several": "at this table"},
            ("The checks at this table earn Novak 44 points", "Double points today"),
        ),
        # a check that earns nothing says nothing of a rate, and the plain rate is not said
        ({"has": 20, "times": Decimal(2)}, ("You have 20 points",)),
        ({"first": 50, "times": Decimal(2)}, ("You earn 50 points for a first visit",)),
        ({"earns": 17}, ("You earn 17 points on this check",)),
        ({"earns": 17, "times": ONE}, ("You earn 17 points on this check",)),
    ],
)
def test_what_the_bill_says_of_a_slow_time(given, words):
    assert bill_words(**given) == words


def test_what_a_bill_that_asks_for_a_number_says_of_a_slow_time():
    assert ask_words(earns=34, times=Decimal(2)) == (
        "This check would earn you 34 points",
        "Double points today",
        "Give us your phone number to earn them",
    )
    assert ask_words(earns=34, worth=Decimal(10), first=50, times=Decimal(2), closed=True) == (
        "This check would have earned you 34 points",
        "and 50 more points for a first visit",
        "Double points that day",
        "worth $8.40 off a later check",
        "Give us your phone number next time",
    )
    assert ask_words(first=50, times=Decimal(2))[0] == "A first visit would earn you 50 points"
    assert "Double points today" not in ask_words(first=50, times=Decimal(2))


def test_the_bill_of_a_slow_day_says_so_under_what_the_check_earns():
    h = slowed(MONDAYS, on_bill=True, worth="10")
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == ["Novak earns 34 points on this check", "Double points today"]
    close(h, "w-1")
    assert said_of_points(bill(h)) == [
        "Novak has 34 points",
        "worth $3.40 off a check",
        "This check earned 34 points",
        "Double points that day",
    ]
    # Tuesday is no slow day: the bill says what it always said
    h.now = at(19, day=17)
    check(h, "w-2", "B4", GTC, EGGROLL)
    type_number(h, "w-2", NOVAK, "Novak")
    assert said_of_points(bill(h, "w-2")) == [
        "Novak has 34 points",
        "worth $3.40 off a check",
        "This check earns 17 more points",
    ]


def test_the_bill_of_an_order_for_a_later_day_says_that_day():
    h = slowed({"days": [TUE], "times": "2"}, on_bill=True)
    # rung on Monday evening for Tuesday at noon: Tuesday's sale and Tuesday's rate, which is not today's
    another(h, "l1", h.now + 1, GTC, EGGROLL, promised_at=at(12, day=17))
    assert said_of_points(bill(h, "l1")) == ["Linda earns 34 points on this check", "Double points that day"]
    # one rung on Monday for Monday night earns Monday's plain rate, and says nothing of Tuesday
    another(h, "l2", h.now + 5000, GTC, EGGROLL, promised_at=at(23, day=16))
    assert said_of_points(bill(h, "l2")) == ["Linda earns 17 points on this check"]
    assert bill_words(name="Novak", earns=34, times=Decimal(2), today=False)[-1] == "Double points that day"
    assert ask_words(earns=34, times=Decimal(2), today=False)[1] == "Double points that day"


def test_a_bill_that_asks_for_a_number_says_the_slow_days_rate():
    h = slowed(MONDAYS, ask_number=True)
    nobodys(h)
    assert asked(bill(h)) == [
        "This check would earn you 34 points",
        "Double points today",
        "Give us your phone number to earn them",
    ]
    # the sample bill is of no day: it earns the plain rate
    assert asked(sample(h)) == ["This check would earn you 33 points", "Give us your phone number to earn them"]


def test_the_bills_of_a_table_on_several_checks_say_the_rate_and_no_count():
    h = slowed(MONDAYS, on_bill=True)
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**EGGROLL, "qty": 1})
    type_number(h, "w-1", NOVAK, "Novak")
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    for lines in bills(h):
        assert said_of_points(lines) == ["The checks at this table earn Novak 34 points", "Double points today"]


# --- nothing else moves -----------------------------------------------------------------------------------------------


def test_a_slow_time_takes_nothing_off_any_check_and_moves_no_figure():
    h = with_parties(Hub(now=ago(40)))
    save(h, per_dollar="1")
    h.now = at(20)
    came(h, "n1", at(12))
    before = (h.check("n1"), h.c.get("/reports/day", params={"day": "2026-11-16"}).json())
    save(h, slow=[MONDAYS])
    assert has(h, NOVAK) == 34
    assert (h.check("n1"), h.c.get("/reports/day", params={"day": "2026-11-16"}).json()) == before


# --- the rules themselves --------------------------------------------------------------------------------------------


def test_a_slow_time_holds_by_the_day_and_the_minute():
    monday, tuesday = date(2026, 11, 16), date(2026, 11, 17)
    all_day, hours = slow_of(MONDAYS), slow_of(AFTERNOONS)
    assert all_day == Slow((MON,), Decimal(2)) and hours == Slow((MON, TUE), Decimal(2), 14 * 60, 17 * 60)
    assert all_day.holds(monday, 0) and all_day.holds(monday, None) and not all_day.holds(tuesday, 720)
    assert hours.holds(tuesday, 14 * 60) and hours.holds(monday, 17 * 60 - 1)
    assert not hours.holds(monday, 17 * 60) and not hours.holds(monday, 14 * 60 - 1)
    assert not hours.holds(monday, None)  # no minute known: an hour cannot be said to hold
    rule = Rule(date(2026, 1, 1), Decimal(1), slow=(all_day, Slow((MON,), Decimal(3), 14 * 60, 17 * 60)))
    assert (rule.times(monday, 600), rule.times(monday, 900), rule.times(tuesday, 900)) == (2, 3, 1)
    assert Rule(date(2026, 1, 1), Decimal(1)).times(monday, 600) == ONE
    # the same rules, whatever order the days were ticked in
    assert Rule(date(2026, 1, 1), Decimal(1), slow=(slow_of({"days": [TUE, MON], "times": "2"}),)).same_as(
        Rule(date(2026, 2, 1), Decimal(1), slow=(slow_of({"days": [MON, TUE], "times": 2}),))
    )


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_slow_times_are_read_the_same_from_postgres():
    import psycopg

    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
    h = with_parties(Hub(now=ago(40), postgres=DSN))
    settings = PgSettingStore(DSN)
    try:
        h.c.app.state.settings = settings
        save(h, per_dollar="1", slow=[MONDAYS, AFTERNOONS])
        h.now = at(21)
        came(h, "n1", ago(LAST_MONDAY, 12))
        came(h, "n2", ago(LAST_TUESDAY, 15))
        came(h, "n3", ago(LAST_WEDNESDAY, 15))
        assert settings.get("points")["rules"][0]["slow"] == [MONDAYS, AFTERNOONS]
        assert earned(h, NOVAK) == {"n3": (17, ""), "n2": (34, ""), "n1": (34, "")} and has(h, NOVAK) == 85
    finally:
        settings.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, schema_migrations")
