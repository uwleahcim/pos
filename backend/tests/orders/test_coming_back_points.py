"""Points for coming back (docs/points.md, "Points for coming back").

Where the owner set a bonus, a guest who was on no check for the days they set (60 until somebody says
another) earns it beside what their check earns, the day they come back: on the first check of that day the
guest pays, once it is closed. Off until somebody sets a number. Away means what new means for a first
visit: typed on no closed order and seated on no check. A number that is new was not away, so no check
carries both bonuses. Nothing is kept for it and no figure moves by it; and no bonus comes or goes by itself
as the year the guest list reads moves on, since the hub weighs each visit against two years of checks."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.check_guests import KEEP_DAYS, guest_of
from pos.orders.guests import seen_on
from pos.orders.points import (
    BACK_DAYS_LEAST,
    BACK_DAYS_MOST,
    BACK_DAYS_USUAL,
    BACK_MOST,
    KIND,
    NOTHING,
    OPEN,
    Points,
    Rule,
    back_reach,
    back_visits_of,
    bill_words,
    first_visit_of,
    tally,
)

from .test_ask_number_on_bill import asked, nobodys
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, WINGS, Hub, at
from .test_first_visit_points import a_visit, came, entry, firsts, sat_down
from .test_guest_tags import book_table, seat, wait
from .test_guests import GTC, LINDA, OMAR, PRIYA, SAM, TESS, TODAY, a_year, ago, guest, guests, one, order
from .test_points import EVERY, a_year_of_points, another, close, earned, has, looked_up, put, rules, save
from .test_points_on_bill import bill, bills, said_of_points, sample, with_parties
from .test_spend_points import can, spending
from .test_walk_in_number import WALKER
from .test_who_pays import said, who_sits

DAY_MS = 24 * 60 * 60 * 1000
BONUS = 50
FOR_COMING_BACK = "and 50 more points for coming back"


def returning(bonus: int = BONUS, *, away: int | None = None, since: int = 200, read: bool = True, **more) -> Hub:
    """A hub where a point a dollar and a bonus for coming back were set `since` days ago (after `away` days
    on no check; left out, the 60 it is until somebody says another), with the book and the waitlist on the
    test's clock, read on Monday the 16th at nine in the evening (`read` false: the hub's clock is left
    where the rules were set, for what the test seats day by day)."""
    h = with_parties(Hub(now=ago(since)))
    save(h, per_dollar="1", back=bonus, **({} if away is None else {"back_days": away}), **more)
    if read:
        h.now = at(21)
    return h


def backs(h: Hub, phone: str) -> dict[str, int]:
    """What each of their latest visits earned them for coming back."""
    return {visit["order_id"]: visit["points_back"] for visit in one(h, phone)["latest"]}


# --- off until somebody sets a number ----------------------------------------------------------------------------


def test_nobody_gets_a_bonus_for_coming_back_until_the_owner_sets_one():
    h = a_year_of_points("1")
    told = rules(h)
    assert (told["back"], told["back_days"]) == (0, BACK_DAYS_USUAL) == (0, 60)
    assert (told["back_most"], told["back_days_least"], told["back_days_most"]) == (10_000, 7, 365)
    assert (BACK_MOST, BACK_DAYS_LEAST, BACK_DAYS_MOST) == (10_000, 7, 365)
    # Linda stayed away 80 and 90 days, Tess more than a year: nobody was given anything for it
    assert (has(h, LINDA), has(h, TESS), has(h, SAM)) == (99, 3, 33)
    assert set(backs(h, LINDA).values()) == {0}
    # a setting that never held one holds none, as it always was
    kept = h.c.app.state.settings.get("points")["rules"]
    assert all("back" not in rule and "back_days" not in rule for rule in kept)
    # a manager's to set, and anybody's to read
    assert h.c.put("/settings/points", json={"back": 50}).status_code in (401, 403)
    assert save(h, back=50)["back"] == 50 and rules(h)["back"] == 50
    assert h.c.app.state.settings.get("points")["rules"][-1]["back"] == 50
    assert "back_days" not in h.c.app.state.settings.get("points")["rules"][-1]  # the 60 it always is
    # and none again
    assert save(h, back=0)["back"] == 0


@pytest.mark.parametrize("bad", [-1, BACK_MOST + 1, 1.5, "fifty", "50", True])
def test_a_bonus_for_coming_back_that_is_no_whole_number_of_points_is_refused(bad):
    h = a_year_of_points("1")
    answer = put(h, back=bad)
    assert answer.status_code == 422, answer.text
    if isinstance(bad, int) and not isinstance(bad, bool):  # a whole number out of reach: in the hub's words
        detail = answer.json()["detail"]
        assert detail["error"] == "bad_value"
        assert detail["message"] == "points for coming back is a whole number from 0 to 10,000; 0 is none"
    assert rules(h)["back"] == 0 and len(h.c.app.state.settings.get("points")["rules"]) == 1
    with pytest.raises(ValueError, match="points for coming back is a whole number from 0 to 10,000; 0 is none"):
        Points().saved({"per_dollar": "1", "back": bad}, today=date(2026, 11, 16))


@pytest.mark.parametrize("bad", [0, 6, 366, -60, 60.5, "sixty", "60", True])
def test_days_away_that_are_no_whole_number_of_days_from_a_week_to_a_year_are_refused(bad):
    h = a_year_of_points("1")
    answer = put(h, back=50, back_days=bad)
    assert answer.status_code == 422, answer.text
    if isinstance(bad, int) and not isinstance(bad, bool):
        detail = answer.json()["detail"]
        assert detail["error"] == "bad_value"
        assert detail["message"] == "days away is a whole number of days, from 7 to 365"
    # nothing of the save was kept, the bonus beside it neither
    assert (rules(h)["back"], rules(h)["back_days"]) == (0, 60)
    with pytest.raises(ValueError, match="days away is a whole number of days, from 7 to 365"):
        Points().saved({"per_dollar": "1", "back_days": bad}, today=date(2026, 11, 16))


@pytest.mark.parametrize("days", [7, 60, 365])
def test_the_days_away_are_a_week_at_least_and_a_year_at_most(days):
    h = a_year_of_points("1")
    assert save(h, back=50, back_days=days)["back_days"] == days


def test_the_bonus_and_its_days_are_kept_with_what_earns_and_read_with_care():
    monday = date(2026, 11, 16)
    held = Points().saved({"per_dollar": "1", "back": 50}, today=monday, by="Mike")
    assert held.rules == (Rule(monday, Decimal(1), by="Mike", back=50, back_days=60),) and held.returns
    assert held.stored()["rules"] == [
        {
            "from": "2026-11-16",
            "per_dollar": "1",
            "alcohol": False,
            "dine_in": True,
            "takeout": True,
            "delivery": True,
            "catering": True,
            "back": 50,
            "by": "Mike",
        }
    ]
    assert Points.of(held.stored()) == held
    # days of the owner's own are kept beside it
    ninety = held.saved({"back_days": 90}, today=monday)
    assert ninety.stored()["rules"][0]["back_days"] == 90 and Points.of(ninety.stored()) == ninety
    assert ninety.about(monday)["back_days"] == 90 and ninety.setting(monday)["back_days_most"] == 365
    # a save that leaves them out keeps them, and one that says the same makes no version
    assert ninety.saved({"days": 90}, today=monday + timedelta(days=3)).rules == ninety.rules
    assert ninety.saved({"back": 50, "back_days": 90}, today=monday + timedelta(days=3)).rules == ninety.rules
    # other days are another version, from that day on
    later = ninety.saved({"back_days": 30}, today=monday + timedelta(days=3))
    assert [rule.back_days for rule in later.rules] == [90, 30]
    # what cannot be read is no bonus, and the days it always was
    for odd in ("50", 50.0, True, -5, BACK_MOST + 1, None, [50]):
        read = Points.of({"rules": [{"from": "2026-11-16", "per_dollar": "1", "back": odd}]})
        assert read.rules[0].back == 0 and not read.returns
    for odd in ("90", 90.0, True, 3, 400, None, [90]):
        read = Points.of({"rules": [{"from": "2026-11-16", "per_dollar": "1", "back": 50, "back_days": odd}]})
        assert read.rules[0].back_days == 60 and read.returns
    # typed before any rate: kept for the day one is set, and nobody's until then
    early = Points().saved({"back": 50, "back_days": 45}, today=monday)
    assert (early.rules[0].back, early.rules[0].back_days) == (50, 45) and not early.ever and not early.returns
    set_ = early.saved({"per_dollar": "2"}, today=monday + timedelta(days=1))
    assert set_.on(monday + timedelta(days=1)).returns and set_.about(monday + timedelta(days=1))["back"] == 50
    # the days alone, typed before a bonus, are kept too
    alone = Points().saved({"back_days": 45}, today=monday)
    assert alone.rules[0].back_days == 45 and not alone.returns
    # a hub that never heard of either reads as it always did
    assert Points().saved({"per_dollar": "1"}, today=monday).stored()["rules"][0].keys() == {
        "from",
        "per_dollar",
        "alcohol",
        "dine_in",
        "takeout",
        "delivery",
        "catering",
        "by",
    }


# --- a guest who comes back -----------------------------------------------------------------------------------------


def test_a_guest_who_was_away_earns_the_bonus_on_the_check_of_the_day_they_come_back():
    h = returning()
    came(h, "n1", ago(70))
    order(h, "n2", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)  # 17.45
    assert earned(h, NOVAK) == {"n2": (0, OPEN), "n1": (17, "")} and backs(h, NOVAK) == {"n2": 0, "n1": 0}
    assert has(h, NOVAK) == 17
    close(h, "n2")
    assert earned(h, NOVAK)["n2"] == (17, "") and backs(h, NOVAK) == {"n2": BONUS, "n1": 0}
    assert has(h, NOVAK) == 84 == one(h, NOVAK)["guest"]["points"] == looked_up(h, NOVAK)["points"]
    # the bonus is earned on the check's day and lasts as long as its own points
    assert one(h, NOVAK)["points_next"] == {"points": 17, "until": "2027-09-06"}
    assert guests(h)["totals"]["points"] == 84


def test_the_days_away_draw_the_line():
    h = returning()
    came(h, "n1", ago(60))
    came(h, "w1", ago(59), WALKER, "Walker")
    came(h, "n2", ago(0, 12))
    came(h, "w2", ago(0, 12), WALKER, "Walker")
    # sixty days since the last check: back; fifty-nine: not away long enough
    assert backs(h, NOVAK) == {"n2": BONUS, "n1": 0} and backs(h, WALKER) == {"w2": 0, "w1": 0}
    assert (has(h, NOVAK), has(h, WALKER)) == (34 + BONUS, 34)
    # the owner's own days: a week
    h = returning(away=7)
    came(h, "n1", ago(7))
    came(h, "w1", ago(6), WALKER, "Walker")
    came(h, "n2", ago(0, 12))
    came(h, "w2", ago(0, 12), WALKER, "Walker")
    assert backs(h, NOVAK) == {"n2": BONUS, "n1": 0} and backs(h, WALKER) == {"w2": 0, "w1": 0}


def test_a_number_that_is_new_did_not_come_back_and_no_check_carries_both_bonuses():
    h = returning(first_visit=30)
    came(h, "n1", ago(70))
    assert firsts(h, NOVAK) == {"n1": 30} and backs(h, NOVAK) == {"n1": 0} and has(h, NOVAK) == 17 + 30
    came(h, "n2", ago(0, 12))
    assert firsts(h, NOVAK) == {"n2": 0, "n1": 30} and backs(h, NOVAK) == {"n2": BONUS, "n1": 0}
    assert has(h, NOVAK) == 34 + 30 + BONUS
    # and where no bonus for a first visit is set, a number nobody saw gets nothing for coming back
    h = returning()
    came(h, "n1", ago(0, 12))
    assert backs(h, NOVAK) == {"n1": 0} and has(h, NOVAK) == 17


def test_a_guest_earns_it_as_often_as_they_stay_away_that_long():
    # Linda ordered 200, 120, 30, 12 and 2 days ago: she came back after 80 days, and again after 90
    h = a_year_of_points("1", back=BONUS)
    assert backs(h, LINDA) == {"l5": 0, "l4": 0, "l3": BONUS, "l2": BONUS, "l1": 0}
    assert has(h, LINDA) == 99 + 2 * BONUS
    # nobody else was away that long between two checks of the year
    assert (has(h, OMAR), has(h, PRIYA), has(h, SAM)) == (128, 24, 33)
    assert set(backs(h, OMAR).values()) == set(backs(h, PRIYA).values()) == set(backs(h, SAM).values()) == {0}


def test_a_guest_of_long_ago_comes_back_though_their_last_check_is_older_than_the_year():
    # Tess ordered fourteen months ago and again last week: the list reads a year, and she came back
    h = a_year_of_points("1", back=BONUS)
    assert backs(h, TESS) == {"t2": BONUS} and has(h, TESS) == 3 + BONUS


def test_no_bonus_comes_or_goes_by_itself_as_the_year_moves_on():
    h = returning(since=800)
    for order_id, days in (("x", 700), ("y", 690), ("a", 390), ("b", 350), ("c", 280)):
        came(h, order_id, ago(days))
    # the year reads b and c. b came 40 days after a, which the year no longer reads and which is none of
    # the number's first checks: the hub weighs it against two years, and finds nobody who was away
    assert backs(h, NOVAK) == {"c": BONUS, "b": 0} and has(h, NOVAK) == 34 + BONUS
    # 80 days on b is older than the year: c still came back 70 days after it
    h.now = at(21) + 80 * DAY_MS
    assert backs(h, NOVAK) == {"c": BONUS} and has(h, NOVAK) == 17 + BONUS
    # and their next check, 360 days after c, is a coming back on its own
    came(h, "d", h.now + 1)
    assert backs(h, NOVAK) == {"d": BONUS, "c": BONUS} and has(h, NOVAK) == 34 + 2 * BONUS


# --- the rules of its day -------------------------------------------------------------------------------------------


def test_the_bonus_counts_from_the_day_it_is_set():
    h = a_year_of_points("1")
    before = {phone: has(h, phone) for phone in (LINDA, OMAR, PRIYA, SAM, TESS)}
    told = save(h, back=BONUS)
    # it counts from today, like the rate: a version of its own, and the one before stays in the list
    assert (told["from"], told["back"], told["back_days"]) == ("2026-11-16", BONUS, 60)
    assert len(told["earlier"]) == 1
    # Linda and Tess came back on days that had no bonus to give
    assert {phone: has(h, phone) for phone in before} == before
    came(h, "p9", h.now + 1, PRIYA, "Priya")  # 61 days since her last order
    came(h, "l9", h.now + 1, LINDA, "Linda")  # two days since hers
    assert has(h, PRIYA) == before[PRIYA] + 17 + BONUS and backs(h, PRIYA)["p9"] == BONUS
    assert has(h, LINDA) == before[LINDA] + 17 and backs(h, LINDA)["l9"] == 0


def test_days_or_a_bonus_changed_today_move_none_already_earned():
    h = a_year_of_points("1", back=BONUS)
    assert has(h, LINDA) == 99 + 2 * BONUS
    save(h, back_days=90, back=100)
    # Linda came back after 80 days under the 60 of that day, for the 50 of that day
    assert has(h, LINDA) == 99 + 2 * BONUS
    came(h, "p9", h.now + 1, PRIYA, "Priya")  # 61 days away: not the 90 it takes from today
    came(h, "m9", h.now + 1, OMAR, "Omar")  # 215 days away
    assert backs(h, PRIYA)["p9"] == 0 and has(h, PRIYA) == 24 + 17
    assert backs(h, OMAR)["m9"] == 100 and has(h, OMAR) == 128 + 17 + 100
    # none from tomorrow on: what was earned stays
    h.now = at(21) + DAY_MS
    assert save(h, back=0)["back"] == 0
    came(h, "t9", h.now + 1, TESS, "Tess")  # eight days since t2: no coming back in any case
    assert has(h, OMAR) == 128 + 17 + 100 and has(h, LINDA) == 99 + 2 * BONUS and backs(h, TESS)["t9"] == 0


def test_no_bonus_for_coming_back_is_given_while_nobody_earns():
    h = returning()
    came(h, "n1", ago(70))
    told = save(h, per_dollar="0")
    assert (told["on"], told["back"]) == (False, BONUS)  # kept for when a rate is set again
    came(h, "n2", h.now + 1)
    assert has(h, NOVAK) == 17 and backs(h, NOVAK) == {"n2": 0, "n1": 0}
    h.now = at(21) + DAY_MS
    assert save(h, per_dollar="1")["back"] == BONUS
    came(h, "n3", h.now + 1)
    assert has(h, NOVAK) == 34 and backs(h, NOVAK)["n3"] == 0  # they came back on a day with no bonus to give


def test_the_bonus_for_coming_back_lasts_as_long_as_any_points():
    h = returning(days=30)
    came(h, "n1", ago(100))
    came(h, "n2", ago(29))
    assert has(h, NOVAK) == 17 + BONUS and backs(h, NOVAK) == {"n2": BONUS, "n1": 0}
    assert one(h, NOVAK)["points_next"] == {"points": 17 + BONUS, "until": "2026-11-16"}
    h.now = at(21) + DAY_MS
    assert has(h, NOVAK) == 0 and backs(h, NOVAK) == {"n2": 0, "n1": 0} and one(h, NOVAK)["points_next"] is None


def test_the_bonus_for_coming_back_spends_like_any_points():
    h = spending()
    save(h, back=BONUS)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", PRIYA, "Priya")
    assert can(h, "w-1")["points"] == 24
    close(h, "w-1")
    h.now += DAY_MS
    check(h, "w-2", "B4", GTC, EGGROLL)
    type_number(h, "w-2", PRIYA, "Priya")
    told = can(h, "w-2")
    assert (told["points"], told["most"]["points"]) == (91, 91)  # 24, 17 earned and 50 for coming back


def test_the_bonus_is_not_multiplied_on_a_slow_day():
    h = returning(slow=[{"days": [0], "times": "2"}])
    came(h, "n1", ago(71))  # a Sunday
    came(h, "n2", ago(0, 12))  # this Monday: double points on the check, and the bonus as it is
    assert earned(h, NOVAK) == {"n2": (34, ""), "n1": (17, "")} and backs(h, NOVAK)["n2"] == BONUS
    assert has(h, NOVAK) == 17 + 34 + BONUS


# --- a party the host seated --------------------------------------------------------------------------------------


def test_a_party_the_host_seated_was_here_and_comes_back_too():
    h = returning(read=False)
    sat_down(h, "w1", ago(70))
    sat_down(h, "w2", ago(5))
    assert backs(h, NOVAK) == {"w2": BONUS, "w1": 0} and has(h, NOVAK) == 34 + BONUS
    # a to-go order from the number they left: the hub saw it at a table five days ago
    came(h, "n3", ago(0, 12))
    h.now = at(21)
    assert backs(h, NOVAK)["n3"] == 0 and has(h, NOVAK) == 3 * 17 + BONUS
    # and the other way: a number that ordered to go, and sits down 70 days after
    h = returning(read=False)
    came(h, "n1", ago(70), WALKER, "Walker")
    sat_down(h, "w2", ago(0, 12), WALKER, "Walker")
    h.now = at(21)
    assert backs(h, WALKER) == {"w2": BONUS, "n1": 0} and has(h, WALKER) == 34 + BONUS


def test_who_sat_down_is_kept_long_enough_to_say_how_long_a_guest_was_away():
    h = returning(since=800, read=False)
    sat_down(h, "w0", ago(700))
    sat_down(h, "w1", ago(410))
    sat_down(h, "w2", ago(360))  # 50 days after: no coming back
    # somebody sits down today, and what the hub noted is weeded: w1 is no first time, and is kept all the
    # same, since the visit of 360 days ago is weighed against it for as long as the list reads that visit
    sat_down(h, "o1", ago(0, 12), OMAR, "Omar", table="A8")
    kept = h.c.app.state.check_guests
    assert KEEP_DAYS == 765 and [g.order_id for g in kept.of_phone(NOVAK)] == ["w0", "w1", "w2"]
    h.now = at(21)
    assert backs(h, NOVAK) == {"w2": 0} and has(h, NOVAK) == 17
    assert guest(guests(h), NOVAK)["points"] == looked_up(h, NOVAK)["points"] == 17


def test_at_a_table_of_several_guests_the_bonus_for_coming_back_is_the_one_who_pays():
    h = returning()
    came(h, "n0", ago(70))
    came(h, "w0", ago(70), WALKER, "Walker")
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Walker", WALKER)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
    walker, novak = (party["key"] for party in who_sits(h, "t-1")["parties"])
    close(h, "t-1")
    # nobody said who paid: its money, its points and its bonus are nobody's yet
    assert (has(h, WALKER), has(h, NOVAK)) == (17, 17)
    said(h, "t-1", novak)
    assert (has(h, WALKER), has(h, NOVAK)) == (17, 34 + BONUS) and backs(h, WALKER)["t-1"] == 0
    said(h, "t-1", walker)  # said the other way: the bonus goes with the money
    assert (has(h, WALKER), has(h, NOVAK)) == (34 + BONUS, 17)
    # the guest who did not pay was here today: tomorrow is no coming back
    h.now = at(21) + DAY_MS
    came(h, "n2", h.now + 1)
    assert backs(h, NOVAK) == {"n2": 0, "t-1": 0, "n0": 0} and has(h, NOVAK) == 34


# --- which check ---------------------------------------------------------------------------------------------------


def test_of_two_checks_on_the_day_back_the_first_one_paid_carries_it():
    h = returning()
    came(h, "n0", ago(70))
    order(h, "n1", ago(3, 12), NOVAK, "Novak", GTC, EGGROLL)
    order(h, "n2", ago(3, 19), NOVAK, "Novak", WINGS)
    h.op("n2", "close", ago(3, 20))
    assert backs(h, NOVAK) == {"n2": BONUS, "n1": 0, "n0": 0}  # lunch is still open: dinner is the first paid
    h.op("n1", "close", ago(3, 21))
    assert backs(h, NOVAK) == {"n2": 0, "n1": BONUS, "n0": 0} and has(h, NOVAK) == 17 + 17 + 8 + BONUS  # one bonus


def test_an_order_still_open_says_nothing_yet_and_one_voided_nothing_at_all():
    h = returning()
    came(h, "n0", ago(80))
    order(h, "n1", ago(10), NOVAK, "Novak", GTC, EGGROLL)  # never closed
    came(h, "n2", ago(0, 12), NOVAK, "Novak", WINGS)
    # as far as anybody closed a check, today is 80 days after the last one
    assert backs(h, NOVAK) == {"n2": BONUS, "n1": 0, "n0": 0} and has(h, NOVAK) == 17 + 8 + BONUS
    # closed at last: that was the day they came back, 70 days after; today is ten days after that. One bonus
    close(h, "n1")
    assert backs(h, NOVAK) == {"n2": 0, "n1": BONUS, "n0": 0} and has(h, NOVAK) == 17 + 17 + 8 + BONUS
    # voided whole: no visit, and today is the day they came back again
    h.op("n1", "void_order", h.now + 1)
    assert backs(h, NOVAK) == {"n2": BONUS, "n0": 0} and has(h, NOVAK) == 17 + 8 + BONUS


def test_a_check_reopened_takes_its_bonus_with_it_until_it_is_closed_again():
    h = returning()
    came(h, "n0", ago(70))
    came(h, "n1", ago(0, 12))
    assert has(h, NOVAK) == 34 + BONUS
    h.op("n1", "reopen", h.now + 1)
    assert has(h, NOVAK) == 17 and backs(h, NOVAK) == {"n1": 0, "n0": 0}
    h.ring("n1", "L9", WINGS, h.now + 1)
    close(h, "n1")
    assert has(h, NOVAK) == 17 + 26 + BONUS and backs(h, NOVAK) == {"n1": BONUS, "n0": 0}


def test_an_order_for_a_day_still_to_come_is_no_coming_back_until_its_day():
    h = returning()
    came(h, "n0", ago(58))
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL, promised_at=at(18, day=20))
    close(h, "n1")
    # paid ahead for Friday, 62 days after their last check: no visit until then, and no bonus
    assert has(h, NOVAK) == 17 and backs(h, NOVAK) == {"n0": 0}
    h.now = at(21, day=20)
    assert has(h, NOVAK) == 34 + BONUS and backs(h, NOVAK) == {"n1": BONUS, "n0": 0}
    # counted from the day it was for: an order three days after that is no coming back
    came(h, "n2", at(12, day=23))
    h.now = at(21, day=23)
    assert backs(h, NOVAK)["n2"] == 0


def test_a_check_that_came_to_nothing_carries_no_bonus_and_they_were_here_all_the_same():
    h = returning()
    came(h, "n0", ago(70))
    h.now = at(21) - 4 * DAY_MS
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC)
    approval = h.c.post("/approvals", json={"device": "t1", "pin": "9999", "order_id": "n1"}).json()["approval"]
    h.op("n1", "discount", h.now + 1, discount_id="D1", reason="comp", kind="comp", approval=approval, applied_by="Amy")
    close(h, "n1")
    h.now = at(21)
    assert earned(h, NOVAK)["n1"] == (0, NOTHING) and backs(h, NOVAK) == {"n1": 0, "n0": 0} and has(h, NOVAK) == 17
    # comped or not, that was the day they came back: four days later is none
    came(h, "n2", h.now + 1)
    assert backs(h, NOVAK) == {"n2": 0, "n1": 0, "n0": 0} and has(h, NOVAK) == 34


def test_the_bonus_is_for_coming_back_whatever_kind_of_order_it_is():
    h = returning(delivery=False)
    came(h, "n0", ago(70))
    another(h, "d1", ago(6), GTC, order_type="delivery", address="12 Elm St", phone=NOVAK, customer_name="Novak")
    h.op("d1", "close", ago(6) + 60_000)
    assert earned(h, NOVAK)["d1"] == (0, KIND) and backs(h, NOVAK)["d1"] == BONUS and has(h, NOVAK) == 17 + BONUS


def test_a_check_of_alcoholic_drinks_alone_carries_no_bonus_until_drinks_earn():
    h = returning()
    came(h, "w0", ago(70), WALKER, "Walker")
    came(h, "n0", ago(70))
    came(h, "b1", ago(5, 12), WALKER, "Walker", BEER)
    assert earned(h, WALKER)["b1"] == (0, NOTHING) and backs(h, WALKER)["b1"] == 0 and has(h, WALKER) == 17
    # dinner the same evening is the first check that can carry it: the drinks and the food of one visit
    came(h, "b2", ago(5, 19), WALKER, "Walker", GTC, EGGROLL)
    assert backs(h, WALKER) == {"b2": BONUS, "b1": 0, "w0": 0} and has(h, WALKER) == 34 + BONUS
    # drinks alone and nothing else that day: they were here, and two days later is no coming back
    came(h, "n1", ago(4, 12), NOVAK, "Novak", BEER)
    came(h, "n2", ago(2, 12), NOVAK, "Novak", GTC, EGGROLL)
    assert backs(h, NOVAK) == {"n2": 0, "n1": 0, "n0": 0} and has(h, NOVAK) == 34
    # a beer beside the food is no check of drinks alone
    came(h, "l0", ago(70), LINDA, "Linda")
    came(h, "l1", ago(1, 12), LINDA, "Linda", GTC, BEER)
    assert backs(h, LINDA) == {"l1": BONUS, "l0": 0}


def test_where_the_owner_said_drinks_earn_a_check_of_drinks_alone_carries_the_bonus():
    h = returning(alcohol=True)
    came(h, "w0", ago(70), WALKER, "Walker")
    came(h, "b1", ago(5, 12), WALKER, "Walker", BEER)
    assert backs(h, WALKER) == {"b1": BONUS, "w0": 0} and has(h, WALKER) == 17 + 6 + BONUS


# --- the words ------------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words"),
    [
        # a guest who was away, with the points of before
        (
            {"name": "Novak", "has": 17, "worth": Decimal(10), "earns": 17, "back": 50},
            ("Novak has 17 points", "worth $1.70 off a check", "This check earns 17 more points", FOR_COMING_BACK),
        ),
        (
            {"has": 17, "earns": 17, "back": 1},
            ("You have 17 points", "This check earns 17 more points", "and 1 more point for coming back"),
        ),
        # the copy of the paid check: the count holds both
        (
            {"name": "Novak", "has": 84, "earns": 17, "back": 50, "closed": True},
            ("Novak has 84 points", "This check earned 17 points", FOR_COMING_BACK),
        ),
        # their points of before ran out, or were spent
        ({"name": "Novak", "earns": 17, "back": 50}, ("Novak earns 17 points on this check", FOR_COMING_BACK)),
        ({"earns": 17, "back": 50}, ("You earn 17 points on this check", FOR_COMING_BACK)),
        # a check that earns nothing itself
        ({"name": "Novak", "back": 50}, ("Novak earns 50 points for coming back",)),
        ({"back": 50, "closed": True}, ("You earned 50 points for coming back",)),
        ({"has": 20, "back": 50}, ("You have 20 points", "This check earns 50 more points for coming back")),
        (
            {"has": 70, "back": 50, "closed": True},
            ("You have 70 points", "This check earned 50 points for coming back"),
        ),
        # a table on several checks: what they earn and for whom, and no count
        (
            {"name": "Novak", "earns": 17, "back": 50, "several": "at this table"},
            ("The checks at this table earn Novak 17 points", FOR_COMING_BACK),
        ),
        ({"back": 50, "several": "on this tab"}, ("The checks on this tab earn a guest 50 points for coming back",)),
        # on a slow day: the bonus under what the check earns, and the day after it
        (
            {"has": 17, "earns": 34, "back": 50, "times": Decimal(2), "slow": ("Triple points on Tuesdays",)},
            (
                "You have 17 points",
                "This check earns 34 more points",
                FOR_COMING_BACK,
                "Double points today",
                "Triple points on Tuesdays",
            ),
        ),
        # a check is one or the other: where somebody says both, it is a first visit
        (
            {"earns": 17, "first": 30, "back": 50},
            ("You earn 17 points on this check", "and 30 more points for a first visit"),
        ),
        # no bonus, no word of one
        ({"name": "Novak", "earns": 17}, ("Novak earns 17 points on this check",)),
        ({"name": "Novak", "earns": 17, "back": -5}, ("Novak earns 17 points on this check",)),
        ({}, ()),
    ],
)
def test_what_the_bill_says_of_coming_back(given, words):
    assert bill_words(**given) == words


def test_the_bill_of_a_guest_who_comes_back_says_the_bonus_under_what_the_check_earns():
    h = returning(on_bill=True, worth="10")
    came(h, "n0", ago(70))
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == [
        "Novak has 17 points",
        "worth $1.70 off a check",
        "This check earns 17 more points",
        FOR_COMING_BACK,
    ]
    close(h, "w-1")
    assert said_of_points(bill(h)) == [
        "Novak has 84 points",
        "worth $8.40 off a check",
        "This check earned 17 points",
        FOR_COMING_BACK,
    ]
    # their next check is no coming back
    h.now = at(21) + DAY_MS
    check(h, "w-2", "B4", GTC, EGGROLL)
    type_number(h, "w-2", NOVAK, "Novak")
    assert said_of_points(bill(h, "w-2")) == [
        "Novak has 84 points",
        "worth $8.40 off a check",
        "This check earns 17 more points",
    ]


def test_a_second_check_on_the_day_back_says_no_bonus_once_the_first_is_paid():
    h = returning(on_bill=True)
    came(h, "n0", ago(70))
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    h.now += 60_000
    check(h, "w-2", "B5", WINGS)
    type_number(h, "w-2", NOVAK, "Novak")
    # both open: either would be the first one paid, and each says so
    assert FOR_COMING_BACK in said_of_points(bill(h, "w-2"))
    close(h, "w-1")
    assert said_of_points(bill(h, "w-2")) == ["Novak has 84 points", "This check earns 8 more points"]


def test_a_guest_who_was_not_away_reads_no_bonus_on_the_bill():
    h = a_year_of_points("1")
    save(h, on_bill=True, back=BONUS)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", LINDA, "Linda")  # here two days ago
    assert said_of_points(bill(h)) == ["Linda has 99 points", "This check earns 17 more points"]
    check(h, "w-2", "B5", GTC, EGGROLL)
    type_number(h, "w-2", PRIYA, "Priya")  # 61 days ago
    assert said_of_points(bill(h, "w-2")) == ["Priya has 24 points", "This check earns 17 more points", FOR_COMING_BACK]


def test_a_party_seated_from_the_book_reads_the_bonus_on_its_bill():
    h = returning(on_bill=True)
    came(h, "n0", ago(70))
    check(h, "w-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "w-1", table="A7")
    assert said_of_points(bill(h)) == ["Novak has 17 points", "This check earns 17 more points", FOR_COMING_BACK]


def test_with_points_on_the_bill_off_no_bill_says_the_bonus():
    h = returning()
    came(h, "n0", ago(70))
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == []


def test_the_bill_of_drinks_alone_says_no_bonus_where_drinks_earn_nothing():
    h = returning(on_bill=True)
    came(h, "n0", ago(70))
    check(h, "w-1", "B4", BEER)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == ["Novak has 17 points"]
    # food rung beside it: the check can carry the bonus
    h.ring("w-1", "L9", EGGROLL, h.now + 1)
    assert said_of_points(bill(h)) == ["Novak has 17 points", "This check earns 3 more points", FOR_COMING_BACK]


def test_the_bills_of_a_table_on_several_checks_say_the_bonus_and_no_count():
    h = returning(on_bill=True)
    came(h, "n0", ago(70))
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**EGGROLL, "qty": 1})
    type_number(h, "w-1", NOVAK, "Novak")
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    assert len(bills(h)) == 2
    for lines in bills(h):
        assert said_of_points(lines) == ["The checks at this table earn Novak 17 points", FOR_COMING_BACK]


def test_a_bill_that_asks_for_a_number_says_nothing_of_coming_back():
    h = returning(ask_number=True, on_bill=True, worth="10")
    nobodys(h)
    # no number on the check: nobody the hub knows was away, and the bill promises nobody a bonus
    assert asked(bill(h)) == [
        "This check would earn you 17 points",
        "worth $1.70 off a later check",
        "Give us your phone number to earn them",
    ]
    # the sample bill, of no guest and no day, says none either
    assert not any("coming back" in line for line in sample(h))
    save(h, on_bill=False)
    assert not any("coming back" in line for line in sample(h))


# --- nothing else moves -----------------------------------------------------------------------------------------------


def test_a_bonus_for_coming_back_takes_nothing_off_any_check_and_moves_no_figure():
    h = Hub(now=ago(500))
    save(h, per_dollar="1")
    a_year(h)
    h.now = at(20) - DAY_MS
    close(h, *EVERY)
    came(h, "p8", ago(1), PRIYA, "Priya")  # 60 days after her last order, the day before the bonus is set
    came(h, "m8", ago(0, 12), OMAR, "Omar")  # 215 days after his, today
    h.now = at(21)

    def figures() -> tuple:
        listed = {key: value for key, value in guests(h).items() if key not in ("points", "totals", "guests")}
        rows = [{key: value for key, value in row.items() if key != "points"} for row in guests(h)["guests"]]
        return h.check("p8"), h.check("m8"), h.check("l3"), h.report(), h.report("2026-11-15"), listed, rows

    before = figures()
    kept = dict(h.c.app.state.settings._data)
    assert (has(h, PRIYA), has(h, OMAR)) == (24 + 17, 128 + 17)
    save(h, back=BONUS)
    # the setting, and nothing else, was written
    now = dict(h.c.app.state.settings._data)
    assert set(now) == set(kept) and all(now[key] == kept[key] for key in kept if key != "points")
    # it counts from today, like the rate: today's coming back has it, yesterday's was of a day with none
    assert (has(h, PRIYA), has(h, OMAR)) == (24 + 17, 128 + 17 + BONUS)
    assert figures() == before  # no check, no day's report and nothing else of the list moved by it


def test_the_list_reads_the_same_as_each_guest_read_alone_and_as_the_staffs_screens():
    h = a_year_of_points("1", back=BONUS, first_visit=30)
    sat_down(with_parties(h), "w1", h.now + 1)
    came(h, "p9", h.now + 1, PRIYA, "Priya")
    report = guests(h)
    for phone in (LINDA, OMAR, PRIYA, SAM, TESS, NOVAK):
        assert guest(report, phone)["points"] == one(h, phone)["guest"]["points"] == looked_up(h, phone)["points"]
    assert (has(h, LINDA), has(h, PRIYA), has(h, TESS), has(h, NOVAK)) == (99 + 30 + 100, 24 + 30 + 17 + 50, 53, 47)
    assert guests(h) == {**report, "now_ms": guests(h)["now_ms"]}  # read again from what the hub remembers


# --- what says a number was away ------------------------------------------------------------------------------------


def test_every_check_of_two_years_is_read_beside_the_first_ones_where_somebody_asks_since_when():
    given = (
        [
            entry("e", LINDA, ago(10)),
            entry("a", LINDA, ago(900)),
            entry("b", LINDA, ago(890)),
            entry("c", LINDA, ago(880)),  # neither one of the two first nor since the day asked for
            entry("d", LINDA, ago(300)),
            entry("o", LINDA, ago(90), "open"),  # still open: it says nothing yet
            entry("v", LINDA, ago(80), "void"),  # voided: nothing at all
            entry("f", OMAR, ago(40), promised=ago(-4)),  # for a later day: it counts on that one
        ],
        [
            guest_of("waitlist", "p1", "w1", LINDA, "Linda", ago(860)),
            guest_of("waitlist", "p2", "w2", LINDA, "Linda", ago(850)),
            guest_of("waitlist", "p3", "w3", LINDA, "Linda", ago(5)),
            guest_of("reservation", "b1", "w9", SAM, "Sam", ago(3)),
        ],
    )
    day = lambda days: TODAY - timedelta(days=days)  # noqa: E731
    assert back_reach(TODAY) == day(730)
    assert seen_on(*given, back_reach(TODAY)) == {
        # the two earliest closed, the first table, and every check of the two years
        LINDA: ((day(900), "a"), (day(890), "b"), (day(860), "w1"), (day(10), "e"), (day(300), "d"), (day(5), "w3")),
        OMAR: ((day(-4), "f"),),
        SAM: ((day(3), "w9"),),
    }
    # nobody asked since when: the first ones alone, as for a first visit
    assert seen_on(*given)[LINDA] == ((day(900), "a"), (day(890), "b"), (day(860), "w1"))


def test_which_visits_are_a_coming_back_is_weighed_against_the_checks_the_number_was_on():
    monday = date(2026, 11, 16)
    held = Points((Rule(date(2026, 1, 1), Decimal(1), back=50),))
    read = monday + timedelta(days=9)
    day = lambda days: monday - timedelta(days=days)  # noqa: E731
    one_, two = a_visit("a", monday), a_visit("b", monday + timedelta(days=2))
    # nobody told what the number was on: nobody is taken for somebody who was away
    assert back_visits_of([one_, two], held, read, None) == []
    assert tally([one_, two], held, read).points == 40
    # on nothing but its own checks: new, not back
    seen = ((monday, "a"), (monday + timedelta(days=2), "b"))
    assert back_visits_of([two, one_], held, read, seen) == []
    # on a check 60 days before: the first of the two is the day they came back, and the other is not
    assert back_visits_of([two, one_], held, read, ((day(60), "z"), *seen)) == [(one_, 50)]
    assert tally([two, one_], held, read, (), ((day(60), "z"), *seen)).points == 90
    # 59 days before: not away long enough; and a check in between ends the count
    assert back_visits_of([one_, two], held, read, ((day(59), "z"), *seen)) == []
    assert back_visits_of([one_, two], held, read, ((day(400), "y"), (day(20), "z"), *seen)) == []
    # a check of the same day stands against nobody, and a day carries one bonus: its first check's
    noon = a_visit("c", monday, opened_ms=5)
    same = ((day(90), "z"), (monday, "a"), (monday, "c"))
    assert back_visits_of([noon, one_], held, read, same) == [(one_, 50)]
    # each time they stay away
    third = a_visit("d", monday + timedelta(days=200))
    far = ((day(90), "z"), (monday, "a"), (monday + timedelta(days=200), "d"))
    assert back_visits_of([third, one_], held, monday + timedelta(days=300), far) == [(one_, 50), (third, 50)]
    assert tally([third, one_], held, monday + timedelta(days=300), (), far).points == 140
    # another guest paid it, it is still open, it came to nothing, its day is still to come: not that one
    for odd in ({"paid": False}, {"closed": False}, {"net": Decimal(0)}):
        assert back_visits_of([a_visit("a", monday, **odd)], held, monday, ((day(90), "z"),)) == []
    assert back_visits_of([two], held, monday, ((day(90), "z"),)) == []
    # the bonus and the days are the ones of the rules of the visit's day
    later = Points((*held.rules, Rule(monday + timedelta(days=1), Decimal(1), back=75, back_days=30)))
    assert back_visits_of([two], later, read, ((day(28), "z"),)) == [(two, 75)]  # 30 days before the 18th
    assert back_visits_of([one_], later, read, ((day(30), "z"),)) == []  # and 30 before the 16th, under 60
    assert back_visits_of([one_], Points((Rule(date(2026, 1, 1), Decimal(1)),)), monday, ((day(90), "z"),)) == []
    nobody = Points((Rule(date(2026, 1, 1), Decimal(0), back=50),))
    assert back_visits_of([one_], nobody, monday, ((day(90), "z"),)) == []
    # and never beside a first visit's: a number is new or was away
    both = Points((Rule(date(2026, 1, 1), Decimal(1), first_visit=30, back=50),))
    assert first_visit_of([one_], both, read, ((monday, "a"),)) == (one_, 30)
    assert back_visits_of([one_], both, read, ((monday, "a"),)) == []
    assert first_visit_of([one_], both, read, ((day(90), "z"), (monday, "a"))) is None
    assert back_visits_of([one_], both, read, ((day(90), "z"), (monday, "a"))) == [(one_, 50)]


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_bonus_for_coming_back_is_read_the_same_from_postgres():
    import psycopg

    from pos.check_guests import PgCheckGuests
    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
    h = with_parties(Hub(now=ago(800), postgres=DSN))
    settings, kept = PgSettingStore(DSN), PgCheckGuests(DSN)
    try:
        h.c.app.state.settings = settings
        h.c.app.state.check_guests = kept
        save(h, per_dollar="1", back=BONUS, back_days=45)
        sat_down(h, "w0", ago(700))
        sat_down(h, "w1", ago(410))
        sat_down(h, "w2", ago(360))  # 50 days after: a coming back under the 45 of the rules
        sat_down(h, "w3", ago(330))  # 30 days after: none
        sat_down(h, "o1", ago(0, 12), WALKER, "Walker", table="A8")
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        stored = settings.get("points")["rules"][0]
        assert (stored["back"], stored["back_days"]) == (BONUS, 45)
        assert [g.order_id for g in kept.of_phone(NOVAK)] == ["w0", "w1", "w2", "w3"]
        assert backs(h, NOVAK) == {"w3": 0, "w2": BONUS} and has(h, NOVAK) == 34 + BONUS
        # Linda came back after 80, 90 and... 18 days are none; Priya's three orders were ten days apart
        assert (has(h, LINDA), has(h, PRIYA), has(h, TESS)) == (99 + 2 * BONUS, 24, 3 + BONUS)
        assert looked_up(h, NOVAK)["points"] == 34 + BONUS and has(h, WALKER) == 17
    finally:
        settings.close()
        kept.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
