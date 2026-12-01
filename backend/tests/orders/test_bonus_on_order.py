"""The bonus on the order (docs/points.md, "The bonus on the order").

Where the owner set a bonus for coming back, the order of a guest who was away says the bonus that is due
them: what whoever takes the order can tell them. It is what a check of today would earn them for coming
back, by the rules of today, until a check of today earned it. The hub says it with the guest an order
looks up by their number, and with each party that sits at a table: a count there and nothing else.
Nothing is kept for it, no figure moves by it, and nothing is sent to anybody. None until a bonus for
coming back is set."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.orders.points import Points, Rule, back_due, back_visits_of, back_waiting

from .test_check_guests import NOVAK, check, type_number
from .test_coming_back_points import BONUS, DAY_MS, backs, returning
from .test_day import BEER, DSN, EGGROLL, WINGS, Hub, at
from .test_first_visit_points import a_visit, came, sat_down
from .test_guest_tags import book_table, seat, wait
from .test_guests import GTC, LINDA, OMAR, PRIYA, SAM, TESS, a_year, ago, guests, order
from .test_points import EVERY, a_year_of_points, close, has, looked_up, save
from .test_points_on_bill import with_parties
from .test_walk_in_number import WALKER
from .test_who_pays import said, who_sits

MONDAY = date(2026, 11, 16)
NOBODYS = "7815550166"  # a number that was never on a check


def due(h: Hub, phone: str) -> tuple[int, int | None]:
    """What the hub says is due the guest at this number for coming back, and the days they were away, as
    the order that looks them up reads it."""
    card = looked_up(h, phone)
    return card["back_due"], card["back_away"]


def at_table(h: Hub, order_id: str = "t-1") -> dict[str, int]:
    """What the hub says is due each party that sits on this check, by the party's name."""
    return {party["name"]: party["back_due"] for party in who_sits(h, order_id)["parties"]}


# --- none until a bonus for coming back is set ---------------------------------------------------------------


def test_no_order_says_a_bonus_until_the_owner_sets_one_for_coming_back():
    h = a_year_of_points("1")
    # Omar was last here in April and Priya 61 days ago: nothing is set, so nothing is due
    assert due(h, OMAR) == due(h, PRIYA) == due(h, LINDA) == (0, None)
    assert looked_up(h, OMAR)["points"] is not None
    # the same on a hub where no rate was ever set, which says no points at all
    plain = a_year()
    assert due(plain, OMAR) == (0, None) and looked_up(plain, OMAR)["points"] is None
    # and at a table
    h = with_parties(h)
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Omar", OMAR)["booking"], "t-1", table="A7")
    assert at_table(h) == {"Omar": 0}


def test_a_bonus_for_a_first_visit_alone_makes_none_due():
    h = a_year_of_points("1", first_visit=30)
    assert due(h, OMAR) == due(h, NOBODYS) == (0, None)


# --- who it is due --------------------------------------------------------------------------------------------


def test_the_order_of_a_guest_who_was_away_says_the_bonus_until_a_check_of_today_earned_it():
    h = returning()
    came(h, "n1", ago(70))
    # they ring: the number is looked up before there is an order
    assert due(h, NOVAK) == (BONUS, 70)
    # the order is taken and still open: it is this check that will earn it
    order(h, "n2", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)
    assert due(h, NOVAK) == (BONUS, 70) and backs(h, NOVAK) == {"n2": 0, "n1": 0}
    # paid: the check earned it, and nothing more is due today
    close(h, "n2")
    assert backs(h, NOVAK) == {"n2": BONUS, "n1": 0} and due(h, NOVAK) == (0, None)
    assert has(h, NOVAK) == 17 + 17 + BONUS == looked_up(h, NOVAK)["points"]
    # nor tomorrow: they were here today
    h.now += DAY_MS
    assert due(h, NOVAK) == (0, None)


def test_the_days_away_draw_the_line_for_what_is_due():
    h = returning()
    came(h, "n1", ago(60))
    came(h, "w1", ago(59), WALKER, "Walker")
    # sixty days since the last check: back; fifty-nine: not away long enough
    assert due(h, NOVAK) == (BONUS, 60) and due(h, WALKER) == (0, None)
    # the owner's own days: a week
    h = returning(away=7)
    came(h, "n1", ago(7))
    came(h, "w1", ago(6), WALKER, "Walker")
    assert due(h, NOVAK) == (BONUS, 7) and due(h, WALKER) == (0, None)


def test_a_number_that_was_never_here_has_no_bonus_for_coming_back_due():
    h = returning(first_visit=30)
    # new is not back: what is due a number that never ordered is the bonus for a first visit, not said here
    assert due(h, NOBODYS) == (0, None) and looked_up(h, NOBODYS)["known"] is False
    # nor a number that is no number
    assert due(h, "12") == (0, None)


def test_a_guest_of_long_ago_has_it_due_though_their_last_check_is_older_than_the_year():
    h = returning(since=800)
    came(h, "n0", ago(400))
    assert due(h, NOVAK) == (BONUS, 400)


@pytest.mark.parametrize("phone", [OMAR, PRIYA, LINDA, SAM, TESS])
def test_what_is_due_is_what_a_check_of_today_then_earns(phone):
    h = a_year_of_points("1", back=BONUS)
    said_due = due(h, phone)[0]
    assert said_due == (BONUS if phone in (OMAR, PRIYA) else 0)
    came(h, "x1", h.now + 1, phone, "Guest")
    h.now += 5 * 60_000
    assert backs(h, phone)["x1"] == said_due
    assert due(h, phone) == (0, None)


# --- which check ----------------------------------------------------------------------------------------------


def test_of_two_open_checks_of_today_each_says_it_until_one_is_paid():
    h = returning()
    came(h, "n0", ago(70))
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    h.now += 60_000
    check(h, "w-2", "B5", WINGS)
    type_number(h, "w-2", NOVAK, "Novak")
    assert due(h, NOVAK) == (BONUS, 70)  # either would be the first one paid
    close(h, "w-1")
    assert due(h, NOVAK) == (0, None) and backs(h, NOVAK)["w-1"] == BONUS


def test_a_beer_at_the_bar_carries_none_so_it_is_still_due_with_dinner():
    h = returning()
    came(h, "w0", ago(70), WALKER, "Walker")
    came(h, "b1", ago(0, 12), WALKER, "Walker", BEER)  # drinks alone: no bonus goes with it
    assert backs(h, WALKER)["b1"] == 0
    # they were here today, and the bonus is still to be had today: the guest list calls them not away
    assert due(h, WALKER) == (BONUS, 70)
    came(h, "b2", ago(0, 19), WALKER, "Walker", GTC, EGGROLL)
    assert backs(h, WALKER) == {"b2": BONUS, "b1": 0, "w0": 0} and due(h, WALKER) == (0, None)
    # where the owner said drinks earn, the beer carries it and nothing is due after
    h = returning(alcohol=True)
    came(h, "w0", ago(70), WALKER, "Walker")
    came(h, "b1", ago(0, 12), WALKER, "Walker", BEER)
    assert backs(h, WALKER)["b1"] == BONUS and due(h, WALKER) == (0, None)


def test_an_order_voided_today_leaves_it_due():
    h = returning()
    came(h, "n0", ago(70))
    came(h, "n1", ago(0, 12))
    assert due(h, NOVAK) == (0, None)
    h.op("n1", "void_order", h.now + 1)
    assert due(h, NOVAK) == (BONUS, 70)


def test_an_order_taken_today_for_a_later_day_leaves_it_due_until_that_day():
    h = returning()
    came(h, "n0", ago(70))
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL, promised_at=at(18, day=20))
    close(h, "n1")  # paid ahead for Friday: no visit until then, so nothing is earned yet
    assert due(h, NOVAK) == (BONUS, 70) and backs(h, NOVAK) == {"n0": 0}
    # on its day it is the check they came back with, and nothing more is due
    h.now = at(21, day=20)
    assert backs(h, NOVAK) == {"n1": BONUS, "n0": 0} and due(h, NOVAK) == (0, None)


# --- at a table -----------------------------------------------------------------------------------------------


def test_a_party_the_host_seats_says_it_while_the_check_is_open():
    h = returning()
    came(h, "n0", ago(70))
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    # they sat down today, so the guest list calls them not away; the check they sit on has yet to earn it
    assert at_table(h) == {"Novak": BONUS} and due(h, NOVAK) == (BONUS, 70)
    close(h, "t-1")
    assert backs(h, NOVAK)["t-1"] == BONUS
    assert at_table(h) == {"Novak": 0} and due(h, NOVAK) == (0, None)


def test_a_party_says_a_count_and_nothing_else_of_the_guest():
    h = returning()
    came(h, "n0", ago(70))
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "No number", "")["party"], "t-1", table="A7", book="waitlist")
    novak, nameless = who_sits(h, "t-1")["parties"]
    assert (novak["back_due"], nameless["back_due"]) == (BONUS, 0)
    # no days away, and no number: a count, as the points beside it
    assert "back_away" not in novak and "phone" not in novak
    assert NOVAK not in str(who_sits(h, "t-1"))


def test_at_a_table_of_several_guests_each_who_was_away_says_it_and_the_one_who_pays_earns_it():
    h = returning()
    came(h, "n0", ago(70))
    came(h, "w0", ago(70), WALKER, "Walker")
    came(h, "l0", ago(3), LINDA, "Linda")
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Walker", WALKER)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
    h.now += 60_000
    seat(h, wait(h, "Linda", LINDA)["party"], "t-1", table="A7", book="waitlist")
    assert at_table(h) == {"Walker": BONUS, "Novak": BONUS, "Linda": 0}
    novak = next(party["key"] for party in who_sits(h, "t-1")["parties"] if party["name"] == "Novak")
    close(h, "t-1")
    said(h, "t-1", novak)
    # Novak paid and earned it. Walker paid no check today: one they pay yet today would still earn it
    assert at_table(h) == {"Walker": BONUS, "Novak": 0, "Linda": 0}
    assert backs(h, NOVAK)["t-1"] == BONUS and due(h, WALKER) == (BONUS, 70)
    # tomorrow nothing is due the guest who did not pay: they were here today
    h.now = at(21) + DAY_MS
    assert due(h, WALKER) == (0, None)


# --- by the rules of today ------------------------------------------------------------------------------------


def test_what_is_due_goes_by_the_bonus_and_the_days_as_they_are_set_today():
    h = a_year_of_points("1", back=BONUS)
    assert due(h, OMAR) == (BONUS, 215) and due(h, TESS) == (0, None)
    save(h, back=100, back_days=7)
    # Tess was here last week, 7 days ago: under a week away she has one due, and it is the new one
    assert due(h, OMAR) == (100, 215) and due(h, TESS) == (100, 7) and due(h, LINDA) == (0, None)
    save(h, back=0)
    assert due(h, OMAR) == due(h, TESS) == (0, None)


def test_nothing_is_due_while_nobody_earns():
    h = a_year_of_points("1", back=BONUS)
    save(h, per_dollar="0")
    assert due(h, OMAR) == (0, None)
    save(h, per_dollar="1")
    assert due(h, OMAR) == (BONUS, 215)


# --- nothing moves ----------------------------------------------------------------------------------------------


def test_saying_what_is_due_keeps_nothing_and_moves_no_figure():
    h = a_year_of_points("1", back=BONUS)
    before = guests(h)
    kept = dict(h.c.app.state.settings.get("points"))
    assert due(h, OMAR) == (BONUS, 215) and due(h, OMAR) == (BONUS, 215)
    assert guests(h) == before and dict(h.c.app.state.settings.get("points")) == kept
    # the guest list still says who is away, its own way
    assert before["totals"]["back_waiting"] == 2
    # the rest of the card is as it was
    card = looked_up(h, OMAR)
    assert card["known"] is True and card["points"] == has(h, OMAR)


def test_a_card_whose_bonus_cannot_be_read_is_still_told(monkeypatch):
    h = a_year_of_points("1", back=BONUS)

    def broken(phone):
        raise RuntimeError("no reading today")

    monkeypatch.setattr(h.c.app.state, "back_due_of", broken)
    card = looked_up(h, OMAR)
    assert (card["back_due"], card["back_away"]) == (0, None) and card["points"] == has(h, OMAR)


# --- the reading itself -----------------------------------------------------------------------------------------


def test_what_is_due_is_read_off_the_rules_of_today_and_the_checks_the_number_was_on():
    held = Points((Rule(date(2026, 1, 1), Decimal(1), back=BONUS),))
    seen = ((MONDAY - timedelta(days=70), "a"),)
    # nobody told what the number was seen on: nothing is found
    assert back_due((), held, MONDAY, None) is None
    # seen on nothing at all: new, not back
    assert back_due((), held, MONDAY, ()) is None
    assert back_due((), held, MONDAY, seen) == (BONUS, 70)
    # the line: sixty days
    assert back_due((), held, MONDAY, ((MONDAY - timedelta(days=60), "a"),)) == (BONUS, 60)
    assert back_due((), held, MONDAY, ((MONDAY - timedelta(days=59), "a"),)) is None
    # no bonus in the rules of today, or nobody earns, or no rules yet that day
    assert back_due((), Points((Rule(date(2026, 1, 1), Decimal(1)),)), MONDAY, seen) is None
    assert back_due((), Points((Rule(date(2026, 1, 1), Decimal(0), back=BONUS),)), MONDAY, seen) is None
    assert back_due((), Points((Rule(MONDAY + timedelta(days=1), Decimal(1), back=BONUS),)), MONDAY, seen) is None
    # a check of a day still to come is no check they were on yet
    ahead = (*seen, (MONDAY + timedelta(days=4), "f"))
    assert back_due((), held, MONDAY, ahead) == (BONUS, 70)


def test_being_here_today_leaves_it_due_until_a_check_of_today_earned_it():
    held = Points((Rule(date(2026, 1, 1), Decimal(1), back=BONUS),))
    old = (MONDAY - timedelta(days=70), "a")
    today = (*(old,), (MONDAY, "t"))
    # they sat down today, or their check of today is open: on a check today, and nothing earned yet
    still_open = a_visit("t", MONDAY, closed=False)
    assert back_due([still_open], held, MONDAY, today) == (BONUS, 70)
    # the guest list says otherwise, its own way: who is here needs no ringing up
    assert back_waiting(held, MONDAY, today) is None
    # paid: earned, and nothing more is due
    paid = a_visit("t", MONDAY, paid=True)
    assert back_visits_of([paid], held, MONDAY, today) == [(paid, BONUS)]
    assert back_due([paid], held, MONDAY, today) is None
    # a check of today that came to nothing carried none
    free = a_visit("t", MONDAY, paid=True, net=Decimal("0.00"))
    assert back_due([free], held, MONDAY, today) == (BONUS, 70)
    # what a check of an earlier day earned is nothing of today's
    earlier = a_visit("a", MONDAY - timedelta(days=70), paid=True)
    assert back_due([earlier], held, MONDAY, (old,)) == (BONUS, 70)


# --- PostgreSQL -------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_what_is_due_is_read_the_same_from_postgres():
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
        sat_down(h, "w1", ago(50))
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        # Novak sat down 50 days ago, Omar ordered 215 days ago, Linda two days ago
        assert due(h, NOVAK) == (BONUS, 50) and due(h, OMAR) == (BONUS, 215) and due(h, LINDA) == (0, None)
        check(h, "t-1", "A7", GTC, EGGROLL)
        seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
        assert at_table(h) == {"Novak": BONUS} and due(h, NOVAK) == (BONUS, 50)
        close(h, "t-1")
        assert backs(h, NOVAK)["t-1"] == BONUS and at_table(h) == {"Novak": 0} and due(h, NOVAK) == (0, None)
    finally:
        settings.close()
        kept.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
