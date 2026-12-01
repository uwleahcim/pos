"""Points for a first visit (docs/points.md, "Points for a first visit").

Where the owner set a bonus, a number that is new earns it beside what its first check earns, once: on the
first check the guest pays, once it is closed. Off until somebody sets a number. A number is new when it was
on no check of an earlier day, however long ago: typed on no closed order, seated on no check. So the bonus
is never given a second time as the year the guest list reads moves on, and a number that was here before a
bonus was set gets none. Nothing is kept for it and no figure moves by it."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.check_guests import KEEP_DAYS, guest_of
from pos.orders.guests import Visit, seen_on
from pos.orders.points import (
    FIRST_VISIT_MOST,
    KIND,
    NOTHING,
    OPEN,
    Points,
    Rule,
    ask_words,
    bill_words,
    first_visit_of,
    tally,
)
from pos.sync.oplog import OrderEntry

from .test_ask_number_on_bill import asked, nobodys
from .test_check_guests import NOVAK, check, put_together, type_number
from .test_day import BEER, DSN, EGGROLL, WINGS, Hub, at
from .test_guest_tags import book_table, seat, wait
from .test_guests import GTC, LINDA, OMAR, PRIYA, SAM, TESS, TODAY, a_year, ago, guest, guests, one, order
from .test_points import EVERY, a_year_of_points, another, close, earned, has, looked_up, put, rules, save
from .test_points_on_bill import bill, bills, said_of_points, sample, with_parties
from .test_spend_points import can, spending
from .test_walk_in_number import WALKER
from .test_who_pays import said, who_sits

DAY_MS = 24 * 60 * 60 * 1000
BONUS = 50


def welcoming(bonus: int = BONUS, *, since: int = 40, read: bool = True, **more) -> Hub:
    """A hub where a point a dollar and a bonus for a first visit were set `since` days ago, with the book
    and the waitlist on the test's clock, read on Monday the 16th at nine in the evening (`read` false: the
    hub's clock is left where the rules were set, for what the test seats day by day)."""
    h = with_parties(Hub(now=ago(since)))
    save(h, per_dollar="1", first_visit=bonus, **more)
    if read:
        h.now = at(21)
    return h


def came(h: Hub, order_id: str, when: int, phone: str = NOVAK, name: str = "Novak", *dishes) -> None:
    """A to-go order from this number ($17.45 unless said), closed the minute after."""
    order(h, order_id, when, phone, name, *(dishes or (GTC, EGGROLL)))
    h.op(order_id, "close", when + 60_000)


def sat_down(h: Hub, order_id: str, when: int, phone: str = NOVAK, name: str = "Novak", table: str = "A7") -> None:
    """A party the host sat down from the waitlist at that time, on a check of $17.45, closed after. Its
    number is on the waitlist and never typed on the check. The hub's clock moves on to then."""
    assert when > h.now, "a party sits down now: seat them in the order they came"
    h.now = when
    check(h, order_id, table, GTC, EGGROLL)
    seat(h, wait(h, name, phone)["party"], order_id, table=table, book="waitlist")
    h.op(order_id, "close", h.now + 60_000)


def firsts(h: Hub, phone: str) -> dict[str, int]:
    """What each of their latest visits earned them for being their first."""
    return {visit["order_id"]: visit["points_first"] for visit in one(h, phone)["latest"]}


# --- off until somebody sets a number ----------------------------------------------------------------------------


def test_nobody_gets_a_bonus_until_the_owner_sets_one():
    h = a_year_of_points("1")
    told = rules(h)
    assert told["first_visit"] == 0 and told["first_visit_most"] == FIRST_VISIT_MOST == 10_000
    assert (has(h, LINDA), has(h, SAM)) == (99, 33)
    assert set(firsts(h, SAM).values()) == {0}
    # a setting that never held one holds none, as it always was
    assert all("first_visit" not in rule for rule in h.c.app.state.settings.get("points")["rules"])
    # a manager's to set, and anybody's to read
    assert h.c.put("/settings/points", json={"first_visit": 50}).status_code in (401, 403)
    assert save(h, first_visit=50)["first_visit"] == 50 and rules(h)["first_visit"] == 50
    assert h.c.app.state.settings.get("points")["rules"][-1]["first_visit"] == 50
    # and none again
    assert save(h, first_visit=0)["first_visit"] == 0


@pytest.mark.parametrize("bad", [-1, FIRST_VISIT_MOST + 1, 1.5, "fifty", "50", True])
def test_a_bonus_that_is_no_whole_number_of_points_is_refused(bad):
    h = a_year_of_points("1")
    answer = put(h, first_visit=bad)
    assert answer.status_code == 422, answer.text
    if isinstance(bad, int) and not isinstance(bad, bool):  # a whole number out of reach: in the hub's words
        detail = answer.json()["detail"]
        assert detail["error"] == "bad_value"
        assert detail["message"] == "points for a first visit is a whole number from 0 to 10,000; 0 is none"
    assert rules(h)["first_visit"] == 0 and len(h.c.app.state.settings.get("points")["rules"]) == 1
    with pytest.raises(ValueError, match="points for a first visit is a whole number from 0 to 10,000; 0 is none"):
        Points().saved({"per_dollar": "1", "first_visit": bad}, today=date(2026, 11, 16))


def test_the_bonus_is_kept_with_what_earns_and_read_with_care():
    monday = date(2026, 11, 16)
    held = Points().saved({"per_dollar": "1", "first_visit": 50}, today=monday, by="Mike")
    assert held.rules == (Rule(monday, Decimal(1), by="Mike", first_visit=50),) and held.welcomes
    assert held.stored()["rules"] == [
        {
            "from": "2026-11-16",
            "per_dollar": "1",
            "alcohol": False,
            "dine_in": True,
            "takeout": True,
            "delivery": True,
            "catering": True,
            "first_visit": 50,
            "by": "Mike",
        }
    ]
    assert Points.of(held.stored()) == held
    # a save that leaves it out keeps it, and one that says the same makes no version
    assert held.saved({"days": 90}, today=monday + timedelta(days=3)).rules == held.rules
    assert held.saved({"first_visit": 50}, today=monday + timedelta(days=3)).rules == held.rules
    # what cannot be read is no bonus
    for odd in ("50", 50.0, True, -5, FIRST_VISIT_MOST + 1, None, [50]):
        read = Points.of({"rules": [{"from": "2026-11-16", "per_dollar": "1", "first_visit": odd}]})
        assert read.rules[0].first_visit == 0 and not read.welcomes
    # typed before any rate: kept for the day one is set, and nobody's until then
    early = Points().saved({"first_visit": 50}, today=monday)
    assert early.rules[0].first_visit == 50 and not early.ever and not early.welcomes
    later = early.saved({"per_dollar": "2"}, today=monday + timedelta(days=1))
    assert (
        later.on(monday + timedelta(days=1)).welcomes and later.about(monday + timedelta(days=1))["first_visit"] == 50
    )


# --- a number that is new -----------------------------------------------------------------------------------------


def test_a_new_number_earns_the_bonus_on_its_first_check_once_it_is_closed():
    h = welcoming()
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)  # 17.45
    assert earned(h, NOVAK) == {"n1": (0, OPEN)} and firsts(h, NOVAK) == {"n1": 0} and has(h, NOVAK) == 0
    close(h, "n1")
    assert earned(h, NOVAK) == {"n1": (17, "")} and firsts(h, NOVAK) == {"n1": BONUS}
    assert has(h, NOVAK) == 67 == one(h, NOVAK)["guest"]["points"] == looked_up(h, NOVAK)["points"]
    # the bonus is earned on the check's day and lasts as long as its own points
    assert one(h, NOVAK)["points_next"] == {"points": 67, "until": "2027-11-15"}
    assert guests(h)["totals"]["points"] == 67


def test_the_bonus_is_given_once_whatever_comes_after():
    h = welcoming()
    came(h, "n1", ago(20))
    came(h, "n2", ago(10))
    came(h, "n3", ago(0, 12))
    assert firsts(h, NOVAK) == {"n3": 0, "n2": 0, "n1": BONUS} and has(h, NOVAK) == 3 * 17 + BONUS


def test_a_number_that_was_here_before_the_bonus_was_set_gets_none():
    h = a_year_of_points("1")
    before = {phone: has(h, phone) for phone in (LINDA, OMAR, PRIYA, SAM, TESS)}
    told = save(h, first_visit=BONUS)
    # it counts from today, like the rate: a version of its own, and the one before stays in the list
    assert (told["from"], told["first_visit"]) == ("2026-11-16", BONUS) and len(told["earlier"]) == 1
    assert {phone: has(h, phone) for phone in before} == before
    came(h, "l9", h.now + 1, LINDA, "Linda")
    came(h, "n1", h.now + 1)
    assert has(h, LINDA) == before[LINDA] + 17 and firsts(h, LINDA)["l9"] == 0
    assert has(h, NOVAK) == 17 + BONUS  # the number nobody saw before


def test_a_guest_of_long_ago_is_not_new_when_their_first_check_is_older_than_the_year():
    # Tess ordered fourteen months ago and again last week: the list reads a year, and she is no new guest
    h = a_year_of_points("1", first_visit=BONUS)
    assert has(h, TESS) == 3 and firsts(h, TESS) == {"t2": 0}
    # everybody else's first check is in the year, and carried the bonus of its day
    assert (has(h, LINDA), has(h, OMAR), has(h, PRIYA), has(h, SAM)) == (149, 178, 74, 83)
    assert firsts(h, SAM) == {"s2": 0, "s1": BONUS}


def test_the_bonus_is_not_given_again_as_the_year_moves_on():
    h = a_year_of_points("1", first_visit=BONUS)
    assert has(h, SAM) == 15 + 18 + BONUS
    # 360 days on: his first check of ten days ago is older than the year, the one after is not
    h.now = at(21) + 360 * DAY_MS
    assert firsts(h, SAM) == {"s2": 0} and has(h, SAM) == 18
    came(h, "s3", h.now + 1, SAM, "Sam")
    assert firsts(h, SAM) == {"s3": 0, "s2": 0} and has(h, SAM) == 18 + 17


# --- a party the host seated --------------------------------------------------------------------------------------


def test_a_party_seated_with_a_number_is_new_once_too():
    h = welcoming(read=False)
    sat_down(h, "w1", ago(20))
    assert has(h, NOVAK) == 17 + BONUS and firsts(h, NOVAK) == {"w1": BONUS}
    sat_down(h, "w2", ago(5))
    assert firsts(h, NOVAK) == {"w2": 0, "w1": BONUS} and has(h, NOVAK) == 2 * 17 + BONUS
    # and a to-go order from the number they left: the hub saw it at a table before
    came(h, "n3", ago(0, 12))
    h.now = at(21)
    assert firsts(h, NOVAK)["n3"] == 0 and has(h, NOVAK) == 3 * 17 + BONUS


def test_the_first_time_a_number_sat_down_is_kept_so_it_is_never_new_again():
    h = welcoming(since=900, read=False)
    sat_down(h, "w1", ago(850))  # their first visit, long ago: the bonus went with it
    assert has(h, NOVAK) == 17 + BONUS
    sat_down(h, "w0", ago(840))  # and one more that autumn
    sat_down(h, "w2", ago(100))  # and one of this year
    # somebody sits down today: what the hub noted more than two years and a month ago is let go, but for
    # first times (it was 400 days until a bonus for coming back needed the year before the list's)
    sat_down(h, "o1", ago(0, 12), OMAR, "Omar", table="A8")
    kept = h.c.app.state.check_guests
    assert [(g.order_id, g.phone) for g in kept.firsts()] == [("w1", NOVAK), ("o1", OMAR)]
    assert KEEP_DAYS == 765 and [g.order_id for g in kept.of_phone(NOVAK)] == ["w1", "w2"]
    h.now = at(21)
    assert firsts(h, NOVAK) == {"w2": 0} and has(h, NOVAK) == 17
    assert has(h, OMAR) == 17 + BONUS


def test_at_a_table_of_several_guests_the_bonus_is_the_one_who_pays():
    h = welcoming()
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Walker", WALKER)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
    walker, novak = (party["key"] for party in who_sits(h, "t-1")["parties"])
    close(h, "t-1")
    # nobody said who paid: its money, its points and its bonus are nobody's yet
    assert (has(h, WALKER), has(h, NOVAK)) == (0, 0)
    said(h, "t-1", novak)
    assert (has(h, WALKER), has(h, NOVAK)) == (0, 17 + BONUS) and firsts(h, WALKER) == {"t-1": 0}
    said(h, "t-1", walker)  # said the other way: the bonus goes with the money
    assert (has(h, WALKER), has(h, NOVAK)) == (17 + BONUS, 0)
    # the guest who did not pay was here: on a later day they are no new number
    h.now = at(21) + DAY_MS
    came(h, "n2", h.now + 1)
    assert firsts(h, NOVAK) == {"n2": 0, "t-1": 0} and has(h, NOVAK) == 17


def test_two_tables_put_together_on_a_first_day_lose_nobody_their_bonus():
    h = welcoming()
    check(h, "t-1", "A7", GTC, EGGROLL)
    type_number(h, "t-1", NOVAK, "Novak")
    h.now += 60_000
    check(h, "t-2", "A8", WINGS)
    put_together(h, "t-1", "t-2", 2)  # Novak's check is emptied onto the other, which has no number
    close(h, "t-2")
    # the only guest of the joined check pays it: 17.45 + 8.95, and a first visit
    assert has(h, NOVAK) == 26 + BONUS and firsts(h, NOVAK) == {"t-2": BONUS}


# --- which check ---------------------------------------------------------------------------------------------------


def test_of_two_checks_on_the_first_day_the_first_one_paid_carries_it():
    h = welcoming()
    order(h, "n1", ago(3, 12), NOVAK, "Novak", GTC, EGGROLL)
    order(h, "n2", ago(3, 19), NOVAK, "Novak", WINGS)
    h.op("n2", "close", ago(3, 20))
    assert firsts(h, NOVAK) == {"n2": BONUS, "n1": 0}  # lunch is still open: dinner is the first one paid
    h.op("n1", "close", ago(3, 21))
    assert firsts(h, NOVAK) == {"n2": 0, "n1": BONUS} and has(h, NOVAK) == 17 + 8 + BONUS  # one bonus, not two


def test_an_order_still_open_says_nothing_yet_and_one_voided_nothing_at_all():
    h = welcoming()
    order(h, "n1", ago(9), NOVAK, "Novak", GTC, EGGROLL)  # never closed
    came(h, "n2", ago(5), NOVAK, "Novak", WINGS)
    assert firsts(h, NOVAK) == {"n2": BONUS, "n1": 0} and has(h, NOVAK) == 8 + BONUS
    # closed at last: it is the first, and the bonus is its day's; still one
    close(h, "n1")
    assert firsts(h, NOVAK) == {"n2": 0, "n1": BONUS} and has(h, NOVAK) == 8 + 17 + BONUS
    # voided whole: no visit, and the next one is the first again
    h.op("n1", "void_order", h.now + 1)
    assert firsts(h, NOVAK) == {"n2": BONUS} and has(h, NOVAK) == 8 + BONUS


def test_a_first_check_reopened_takes_its_bonus_with_it_until_it_is_closed_again():
    h = welcoming()
    came(h, "n1", ago(0, 12))
    assert has(h, NOVAK) == 17 + BONUS
    h.op("n1", "reopen", h.now + 1)
    assert has(h, NOVAK) == 0 and firsts(h, NOVAK) == {"n1": 0}
    h.ring("n1", "L9", WINGS, h.now + 1)
    close(h, "n1")
    assert has(h, NOVAK) == 26 + BONUS and firsts(h, NOVAK) == {"n1": BONUS}


def test_an_order_for_a_day_still_to_come_is_no_first_visit_until_its_day():
    h = welcoming()
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL, promised_at=at(18, day=20))
    close(h, "n1")
    # paid ahead: it is no visit until Friday, and no first visit either
    assert NOVAK not in [row["phone"] for row in guests(h)["guests"]] and not looked_up(h, NOVAK).get("points")
    h.now = at(21, day=20)
    assert has(h, NOVAK) == 17 + BONUS and one(h, NOVAK)["points_next"]["until"] == "2027-11-19"


def test_a_check_that_came_to_nothing_is_no_paid_check():
    h = welcoming()
    h.now = at(21) - 4 * DAY_MS
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC)
    approval = h.c.post("/approvals", json={"device": "t1", "pin": "9999", "order_id": "n1"}).json()["approval"]
    h.op("n1", "discount", h.now + 1, discount_id="D1", reason="comp", kind="comp", approval=approval, applied_by="Amy")
    close(h, "n1")
    h.now = at(21)
    assert earned(h, NOVAK) == {"n1": (0, NOTHING)} and firsts(h, NOVAK) == {"n1": 0} and has(h, NOVAK) == 0
    # they were here, comped or not: their next check is no first visit
    came(h, "n2", h.now + 1)
    assert firsts(h, NOVAK) == {"n2": 0, "n1": 0} and has(h, NOVAK) == 17


def test_the_bonus_is_for_the_number_whatever_kind_of_order_the_first_check_is():
    h = welcoming(delivery=False)
    another(h, "d1", ago(6), GTC, order_type="delivery", address="12 Elm St", phone=NOVAK, customer_name="Novak")
    h.op("d1", "close", ago(6) + 60_000)
    assert earned(h, NOVAK) == {"d1": (0, KIND)} and firsts(h, NOVAK) == {"d1": BONUS} and has(h, NOVAK) == BONUS


def test_a_check_of_alcoholic_drinks_alone_carries_no_bonus_until_drinks_earn():
    h = welcoming()
    came(h, "b1", ago(5, 12), WALKER, "Walker", BEER)
    assert earned(h, WALKER) == {"b1": (0, NOTHING)} and firsts(h, WALKER) == {"b1": 0} and has(h, WALKER) == 0
    # dinner the same evening is the first check that can carry it: the drinks and the food of one visit
    came(h, "b2", ago(5, 19), WALKER, "Walker", GTC, EGGROLL)
    assert firsts(h, WALKER) == {"b2": BONUS, "b1": 0} and has(h, WALKER) == 17 + BONUS
    # drinks alone and nothing else that day: they were here, and a later day is no first visit
    came(h, "n1", ago(4, 12), NOVAK, "Novak", BEER)
    came(h, "n2", ago(2, 12), NOVAK, "Novak", GTC, EGGROLL)
    assert firsts(h, NOVAK) == {"n2": 0, "n1": 0} and has(h, NOVAK) == 17
    # a beer beside the food is no check of drinks alone
    came(h, "l1", ago(1, 12), LINDA, "Linda", GTC, BEER)
    assert firsts(h, LINDA) == {"l1": BONUS}


def test_where_the_owner_said_drinks_earn_a_check_of_drinks_alone_carries_the_bonus():
    h = welcoming(alcohol=True)
    came(h, "b1", ago(5, 12), WALKER, "Walker", BEER)
    assert firsts(h, WALKER) == {"b1": BONUS} and has(h, WALKER) == 6 + BONUS


# --- the rules of its day -------------------------------------------------------------------------------------------


def test_a_bonus_changed_today_moves_none_already_earned():
    h = welcoming()
    came(h, "n1", ago(1))
    assert has(h, NOVAK) == 17 + 50
    save(h, first_visit=100)
    came(h, "w1", h.now + 1, WALKER, "Walker")
    assert (has(h, NOVAK), has(h, WALKER)) == (17 + 50, 17 + 100)
    h.now = at(21) + DAY_MS
    save(h, first_visit=0)
    came(h, "o1", h.now + 1, OMAR, "Omar")
    assert (has(h, NOVAK), has(h, WALKER), has(h, OMAR)) == (17 + 50, 17 + 100, 17)
    # set again later: Omar came while there was none, and is no new number now
    h.now += DAY_MS
    save(h, first_visit=50)
    came(h, "o2", h.now + 1, OMAR, "Omar")
    assert has(h, OMAR) == 2 * 17 and firsts(h, OMAR) == {"o2": 0, "o1": 0}


def test_no_bonus_is_given_while_nobody_earns():
    h = welcoming()
    told = save(h, per_dollar="0")
    assert (told["on"], told["first_visit"]) == (False, BONUS)  # kept for when a rate is set again
    came(h, "n1", h.now + 1)
    assert has(h, NOVAK) == 0 and firsts(h, NOVAK) == {"n1": 0}
    h.now = at(21) + DAY_MS
    assert save(h, per_dollar="1")["first_visit"] == BONUS
    came(h, "n2", h.now + 1)
    assert has(h, NOVAK) == 17  # their first check was of a day with no bonus to give


def test_the_bonus_lasts_as_long_as_any_points():
    h = welcoming(days=30)
    came(h, "n1", ago(29))
    assert has(h, NOVAK) == 17 + BONUS
    assert one(h, NOVAK)["points_next"] == {"points": 17 + BONUS, "until": "2026-11-16"}
    h.now = at(21) + DAY_MS
    assert has(h, NOVAK) == 0 and firsts(h, NOVAK) == {"n1": 0} and one(h, NOVAK)["points_next"] is None


def test_the_bonus_spends_like_any_points():
    h = spending()
    save(h, first_visit=BONUS)
    came(h, "n1", h.now + 1)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    told = can(h, "w-1")
    assert (told["points"], told["most"]["points"]) == (67, 67)  # 17 earned and 50 for a first visit


# --- the words ------------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words"),
    [
        # a guest with no points yet, whose first check this is
        (
            {"name": "Novak", "earns": 17, "first": 50},
            ("Novak earns 17 points on this check", "and 50 more points for a first visit"),
        ),
        ({"earns": 17, "first": 50}, ("You earn 17 points on this check", "and 50 more points for a first visit")),
        ({"earns": 17, "first": 1}, ("You earn 17 points on this check", "and 1 more point for a first visit")),
        # the copy of the paid check: the count holds both
        (
            {"name": "Novak", "has": 67, "worth": Decimal(10), "earns": 17, "first": 50, "closed": True},
            (
                "Novak has 67 points",
                "worth $6.70 off a check",
                "This check earned 17 points",
                "and 50 more points for a first visit",
            ),
        ),
        # points a manager gave before a first check
        (
            {"has": 20, "earns": 17, "first": 50},
            ("You have 20 points", "This check earns 17 more points", "and 50 more points for a first visit"),
        ),
        # a check that earns nothing itself
        ({"name": "Novak", "first": 50}, ("Novak earns 50 points for a first visit",)),
        ({"first": 50, "closed": True}, ("You earned 50 points for a first visit",)),
        ({"has": 20, "first": 50}, ("You have 20 points", "This check earns 50 more points for a first visit")),
        (
            {"has": 70, "first": 50, "closed": True},
            ("You have 70 points", "This check earned 50 points for a first visit"),
        ),
        # a table on several checks: what they earn and for whom, and no count
        (
            {"name": "Novak", "earns": 17, "first": 50, "several": "at this table"},
            ("The checks at this table earn Novak 17 points", "and 50 more points for a first visit"),
        ),
        ({"first": 50, "several": "on this tab"}, ("The checks on this tab earn a guest 50 points for a first visit",)),
        # no bonus, no word of one
        ({"name": "Novak", "earns": 17}, ("Novak earns 17 points on this check",)),
        ({"name": "Novak", "earns": 17, "first": -5}, ("Novak earns 17 points on this check",)),
        ({}, ()),
    ],
)
def test_what_the_bill_says_of_a_first_visit(given, words):
    assert bill_words(**given) == words


@pytest.mark.parametrize(
    ("given", "words"),
    [
        (
            {"earns": 17, "worth": Decimal(10), "first": 50},
            (
                "This check would earn you 17 points",
                "and 50 more points for a first visit",
                "worth $6.70 off a later check",  # of both
                "Give us your phone number to earn them",
            ),
        ),
        (
            {"earns": 17, "first": 50},
            (
                "This check would earn you 17 points",
                "and 50 more points for a first visit",
                "Give us your phone number to earn them",
            ),
        ),
        (
            {"earns": 17, "first": 50, "closed": True},
            (
                "This check would have earned you 17 points",
                "and 50 more points for a first visit",
                "Give us your phone number next time",
            ),
        ),
        (
            {"earns": 17, "first": 50, "several": "table"},
            (
                "This table would earn 17 points",
                "and 50 more points for a first visit",
                "Give us a phone number to earn them",
            ),
        ),
        # a check that would earn nothing itself still has the bonus to offer
        (
            {"first": 50, "worth": Decimal(10)},
            (
                "A first visit would earn you 50 points",
                "worth $5.00 off a later check",
                "Give us your phone number to earn them",
            ),
        ),
        ({"first": 1}, ("A first visit would earn you 1 point", "Give us your phone number to earn it")),
        ({"earns": 17}, ("This check would earn you 17 points", "Give us your phone number to earn them")),
        ({}, ()),
    ],
)
def test_what_a_bill_that_asks_for_a_number_says_of_a_first_visit(given, words):
    assert ask_words(**given) == words


# --- on the bill ----------------------------------------------------------------------------------------------------


def test_the_bill_of_a_first_check_says_the_bonus_under_what_the_check_earns():
    h = welcoming(on_bill=True, worth="10")
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == ["Novak earns 17 points on this check", "and 50 more points for a first visit"]
    close(h, "w-1")
    assert said_of_points(bill(h)) == [
        "Novak has 67 points",
        "worth $6.70 off a check",
        "This check earned 17 points",
        "and 50 more points for a first visit",
    ]
    # their next check is no first visit
    h.now = at(21) + DAY_MS
    check(h, "w-2", "B4", GTC, EGGROLL)
    type_number(h, "w-2", NOVAK, "Novak")
    assert said_of_points(bill(h, "w-2")) == [
        "Novak has 67 points",
        "worth $6.70 off a check",
        "This check earns 17 more points",
    ]


def test_a_second_check_on_the_first_day_says_no_bonus_once_the_first_is_paid():
    h = welcoming(on_bill=True)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    h.now += 60_000
    check(h, "w-2", "B5", WINGS)
    type_number(h, "w-2", NOVAK, "Novak")
    # both open: either would be the first one paid, and each says so
    assert "and 50 more points for a first visit" in said_of_points(bill(h, "w-2"))
    close(h, "w-1")
    assert said_of_points(bill(h, "w-2")) == ["Novak has 67 points", "This check earns 8 more points"]


def test_a_guest_who_was_here_before_reads_no_bonus_on_the_bill():
    h = a_year_of_points("1")
    save(h, on_bill=True, first_visit=BONUS)
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", LINDA, "Linda")
    assert said_of_points(bill(h)) == ["Linda has 99 points", "This check earns 17 more points"]


def test_a_party_seated_from_the_book_reads_the_bonus_on_its_bill():
    h = welcoming(on_bill=True)
    check(h, "w-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "w-1", table="A7")
    assert said_of_points(bill(h)) == ["Novak earns 17 points on this check", "and 50 more points for a first visit"]


def test_with_points_on_the_bill_off_no_bill_says_the_bonus():
    h = welcoming()
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == []


def test_the_bill_of_drinks_alone_says_no_bonus_where_drinks_earn_nothing():
    h = welcoming(on_bill=True, ask_number=True)
    check(h, "w-1", "B4", BEER)
    assert asked(bill(h)) == [] and said_of_points(bill(h)) == []  # no guest: nothing to offer
    type_number(h, "w-1", NOVAK, "Novak")
    assert said_of_points(bill(h)) == []
    # food rung beside it: the check can carry the bonus
    h.ring("w-1", "L9", EGGROLL, h.now + 1)
    assert said_of_points(bill(h)) == ["Novak earns 3 points on this check", "and 50 more points for a first visit"]
    # and where the owner said drinks earn, the drinks alone can
    save(h, alcohol=True)
    check(h, "w-2", "B5", BEER)
    type_number(h, "w-2", WALKER, "Walker")
    assert said_of_points(bill(h, "w-2")) == [
        "Walker earns 6 points on this check",
        "and 50 more points for a first visit",
    ]


def test_the_bills_of_a_table_on_several_checks_say_the_bonus_and_no_count():
    h = welcoming(on_bill=True)
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**EGGROLL, "qty": 1})
    type_number(h, "w-1", NOVAK, "Novak")
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    assert len(bills(h)) == 2
    for lines in bills(h):
        assert said_of_points(lines) == [
            "The checks at this table earn Novak 17 points",
            "and 50 more points for a first visit",
        ]


def test_a_bill_that_asks_for_a_number_says_what_a_first_visit_earns():
    h = welcoming(ask_number=True, worth="10")
    nobodys(h)
    assert asked(bill(h)) == [
        "This check would earn you 17 points",
        "and 50 more points for a first visit",
        "worth $6.70 off a later check",
        "Give us your phone number to earn them",
    ]
    # the number typed: the bill is the guest's, and says nothing where the bills say no count
    type_number(h, "w-1", NOVAK, "Novak")
    assert asked(bill(h)) == []
    # the sample bill asks as a bill with no guest does
    assert asked(sample(h)) == [
        "This check would earn you 33 points",
        "and 50 more points for a first visit",
        "worth $8.30 off a later check",
        "Give us your phone number to earn them",
    ]
    save(h, first_visit=0)
    assert asked(sample(h)) == [
        "This check would earn you 33 points",
        "worth $3.30 off a later check",
        "Give us your phone number to earn them",
    ]


# --- nothing else moves -----------------------------------------------------------------------------------------------


def test_a_bonus_takes_nothing_off_any_check_and_moves_no_figure():
    h = Hub(now=ago(500))
    save(h, per_dollar="1")
    a_year(h)
    h.now = at(20) - DAY_MS
    close(h, *EVERY)
    came(h, "n1", ago(1))
    came(h, "w1", ago(0, 12), WALKER, "Walker")
    h.now = at(21)

    def figures() -> tuple:
        listed = {key: value for key, value in guests(h).items() if key not in ("points", "totals", "guests")}
        rows = [{key: value for key, value in row.items() if key != "points"} for row in guests(h)["guests"]]
        return h.check("n1"), h.check("w1"), h.check("l3"), h.report(), h.report("2026-11-15"), listed, rows

    before = figures()
    kept = dict(h.c.app.state.settings._data)
    assert (has(h, NOVAK), has(h, WALKER)) == (17, 17)
    save(h, first_visit=BONUS)
    # the setting, and nothing else, was written
    now = dict(h.c.app.state.settings._data)
    assert set(now) == set(kept) and all(now[key] == kept[key] for key in kept if key != "points")
    # it counts from today, like the rate: today's first visit has it, yesterday's was of a day with none
    assert (has(h, NOVAK), has(h, WALKER)) == (17, 17 + BONUS)
    assert figures() == before  # no check, no day's report and nothing else of the list moved by it


def test_the_list_reads_the_same_as_each_guest_read_alone_and_as_the_staffs_screens():
    h = a_year_of_points("1", first_visit=BONUS)
    sat_down(with_parties(h), "w1", h.now + 1)
    report = guests(h)
    for phone in (LINDA, OMAR, PRIYA, SAM, TESS, NOVAK):
        assert guest(report, phone)["points"] == one(h, phone)["guest"]["points"] == looked_up(h, phone)["points"]
    assert guests(h) == {**report, "now_ms": guests(h)["now_ms"]}  # read again from what the hub remembers


# --- what says a number is new ---------------------------------------------------------------------------------------


def entry(order_id: str, phone: str, when: int, status: str = "closed", promised: int | None = None) -> OrderEntry:
    return OrderEntry(order_id, status, when, when, 1, "tip", phone, promised)


def test_the_first_checks_a_number_was_on_are_read_off_the_closed_orders_and_who_sat_down():
    seen = seen_on(
        [
            entry("c", LINDA, ago(10)),
            entry("a", LINDA, ago(30)),
            entry("b", LINDA, ago(20)),
            entry("o", LINDA, ago(90), "open"),  # still open: it says nothing yet
            entry("v", LINDA, ago(80), "void"),  # voided: nothing at all
            entry("f", OMAR, ago(40), promised=ago(-4)),  # for a later day: it counts on that one
            entry("x", "123", ago(50)),  # no number at all
        ],
        [
            guest_of("waitlist", "p2", "w2", LINDA, "Linda", ago(5)),
            guest_of("waitlist", "p1", "w1", LINDA, "Linda", ago(60)),
            guest_of("reservation", "b1", "w9", SAM, "Sam", ago(3)),
        ],
    )
    day = lambda days: TODAY - timedelta(days=days)  # noqa: E731
    assert seen == {
        LINDA: ((day(30), "a"), (day(20), "b"), (day(60), "w1")),  # the two earliest closed, and the first table
        OMAR: ((day(-4), "f"),),
        SAM: ((day(3), "w9"),),
    }
    assert seen_on([]) == {}


def a_visit(order_id: str, day: date, **more) -> Visit:
    made = {"phone": LINDA, "order_no": 1, "opened_ms": 0, "net": Decimal("20.00"), "name": "", "kind": "takeout"}
    return Visit(order_id=order_id, day=day, dishes=(), **{**made, "closed": True, **more})


def test_which_visit_is_the_first_is_weighed_against_what_the_number_was_seen_on():
    monday = date(2026, 11, 16)
    held = Points((Rule(date(2026, 1, 1), Decimal(1), first_visit=50),))
    one_, two = a_visit("a", monday), a_visit("b", monday + timedelta(days=2))
    # nobody told what the number was seen on: nobody is taken for new
    assert first_visit_of([one_, two], held, monday + timedelta(days=9), None) is None
    assert tally([one_, two], held, monday + timedelta(days=9)).points == 40
    # seen on nothing but its own checks: the earliest carries it
    seen = ((monday, "a"), (monday + timedelta(days=2), "b"))
    assert first_visit_of([two, one_], held, monday + timedelta(days=9), seen) == (one_, 50)
    assert tally([two, one_], held, monday + timedelta(days=9), (), seen).points == 90
    # seen on a check of an earlier day: no visit is the first
    before = ((monday - timedelta(days=400), "z"), *seen)
    assert first_visit_of([one_, two], held, monday + timedelta(days=9), before) is None
    # a check of the same day stands against nobody
    same = ((monday, "z"), (monday, "a"))
    assert first_visit_of([one_, two], held, monday + timedelta(days=9), same) == (one_, 50)
    # another guest paid it, it is still open, it came to nothing, its day is still to come: not that one
    for odd in ({"paid": False}, {"closed": False}, {"net": Decimal(0)}):
        assert first_visit_of([a_visit("a", monday, **odd)], held, monday, ()) is None
    assert first_visit_of([two], held, monday, ()) is None
    # the bonus is the one of the rules of the visit's day
    later = Points((*held.rules, Rule(monday + timedelta(days=1), Decimal(1), first_visit=75)))
    assert first_visit_of([two], later, monday + timedelta(days=9), ())[1] == 75
    assert first_visit_of([one_], later, monday + timedelta(days=9), ())[1] == 50
    assert first_visit_of([one_], Points((Rule(date(2026, 1, 1), Decimal(1)),)), monday, ()) is None
    assert first_visit_of([one_], Points((Rule(date(2026, 1, 1), Decimal(0), first_visit=50),)), monday, ()) is None


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_bonus_is_read_the_same_from_postgres():
    import psycopg

    from pos.check_guests import PgCheckGuests
    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
    h = with_parties(Hub(now=ago(500), postgres=DSN))
    settings, kept = PgSettingStore(DSN), PgCheckGuests(DSN)
    try:
        h.c.app.state.settings = settings
        h.c.app.state.check_guests = kept
        save(h, per_dollar="1", first_visit=BONUS)
        sat_down(h, "w1", ago(450))
        sat_down(h, "w2", ago(100))
        sat_down(h, "o1", ago(0, 12), WALKER, "Walker", table="A8")
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        assert settings.get("points")["rules"][0]["first_visit"] == BONUS
        assert (has(h, LINDA), has(h, SAM), has(h, TESS)) == (149, 83, 3)
        assert [(g.order_id, g.phone) for g in kept.firsts()] == [("w1", NOVAK), ("o1", WALKER)]
        assert has(h, NOVAK) == 17 and has(h, WALKER) == 17 + BONUS
        assert looked_up(h, WALKER)["points"] == 17 + BONUS
    finally:
        settings.close()
        kept.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
