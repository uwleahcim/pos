"""The first-visit bonus on the order (docs/points.md, "The first-visit bonus on the order").

Where the owner set a bonus for a first visit, the order of a number that is new says the bonus that is due
it: what whoever takes the order can tell the guest. It is what a check of today would earn the number for
its first visit, by the rules of today, until a check of today earned it. The hub says it with the guest
an order looks up by their number, and with each party that sits at a table: a count there and nothing
else. A number is never due this and the bonus for coming back: a number that is new was not away. Nothing
is kept for it, no figure moves by it, and nothing is sent to anybody. None until a bonus for a first visit
is set."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.orders.points import Points, Rule, first_due, first_visit_of

from .test_bonus_on_order import NOBODYS
from .test_bonus_on_order import due as back_due_said
from .test_check_guests import NOVAK, check, type_number
from .test_coming_back_points import returning
from .test_day import BEER, DSN, EGGROLL, WINGS, Hub, at
from .test_first_visit_points import BONUS, DAY_MS, a_visit, came, firsts, sat_down, welcoming
from .test_guest_tags import book_table, seat, wait
from .test_guests import GTC, LINDA, OMAR, a_year, ago, guests, order
from .test_points import EVERY, a_year_of_points, close, has, looked_up, save
from .test_points_on_bill import with_parties
from .test_walk_in_number import WALKER
from .test_who_pays import said, who_sits

MONDAY = date(2026, 11, 16)


def due(h: Hub, phone: str) -> int:
    """What the hub says is due the number for a first visit, as the order that looks it up reads it."""
    return looked_up(h, phone)["first_due"]


def at_table(h: Hub, order_id: str = "t-1") -> dict[str, int]:
    """What the hub says is due each party that sits on this check for a first visit, by the party's name."""
    return {party["name"]: party["first_due"] for party in who_sits(h, order_id)["parties"]}


# --- none until a bonus for a first visit is set ----------------------------------------------------------------


def test_no_order_says_a_bonus_until_the_owner_sets_one_for_a_first_visit():
    h = a_year_of_points("1")
    assert due(h, NOBODYS) == due(h, NOVAK) == due(h, LINDA) == 0
    # the same on a hub where no rate was ever set, which says no points at all
    plain = a_year()
    assert due(plain, NOBODYS) == 0 and looked_up(plain, NOBODYS)["points"] is None
    # and at a table
    h = with_parties(h)
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    assert at_table(h) == {"Novak": 0}


def test_a_bonus_for_coming_back_alone_makes_none_due_a_number_that_is_new():
    h = returning()
    assert due(h, NOBODYS) == due(h, NOVAK) == 0


# --- who it is due --------------------------------------------------------------------------------------------


def test_the_order_of_a_number_that_is_new_says_the_bonus_until_a_check_of_today_earned_it():
    h = welcoming()
    # they ring: the number is looked up before there is an order, and the hub never heard of it
    assert due(h, NOVAK) == BONUS and looked_up(h, NOVAK)["known"] is False
    # the order is taken and still open: it is this check that will earn it
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)
    assert due(h, NOVAK) == BONUS and firsts(h, NOVAK) == {"n1": 0}
    # paid: the check earned it, and nothing more is due today
    close(h, "n1")
    assert firsts(h, NOVAK) == {"n1": BONUS} and due(h, NOVAK) == 0
    assert has(h, NOVAK) == 17 + BONUS == looked_up(h, NOVAK)["points"]
    # nor tomorrow, nor ever: they were here
    h.now += DAY_MS
    assert due(h, NOVAK) == 0
    h.now += 400 * DAY_MS
    assert due(h, NOVAK) == 0


def test_a_number_that_was_on_a_check_of_an_earlier_day_has_none_due():
    h = welcoming()
    came(h, "n1", ago(20))
    assert due(h, NOVAK) == 0
    # yesterday is an earlier day
    came(h, "w1", ago(1), WALKER, "Walker")
    assert due(h, WALKER) == 0
    # and so is a day before the bonus was set: who was here before it gets none
    h = a_year_of_points("1")
    save(h, first_visit=BONUS)
    assert due(h, LINDA) == due(h, OMAR) == 0 and due(h, NOBODYS) == BONUS


def test_a_number_that_sat_down_before_is_not_new_though_it_never_ordered():
    h = welcoming(read=False)
    sat_down(h, "w1", ago(20))  # from the waitlist: the number was never typed on a check
    h.now = at(21)
    assert due(h, NOVAK) == 0


def test_what_is_no_number_has_none_due():
    h = welcoming()
    assert due(h, "12") == 0 and due(h, "no number") == 0
    # seven digits are a number, as everywhere a number is looked up
    assert due(h, "5550166") == BONUS


@pytest.mark.parametrize("phone", [NOBODYS, NOVAK, LINDA, OMAR])
def test_what_is_due_is_what_a_check_of_today_then_earns(phone):
    h = a_year_of_points("1", first_visit=BONUS)
    said_due = due(h, phone)
    assert said_due == (BONUS if phone in (NOBODYS, NOVAK) else 0)
    came(h, "x1", h.now + 1, phone, "Guest")
    h.now += 5 * 60_000
    assert firsts(h, phone)["x1"] == said_due
    assert due(h, phone) == 0


def test_a_number_is_never_due_both_bonuses():
    h = returning(first_visit=30)
    came(h, "n0", ago(70))
    # Novak is back after seventy days; the other number was never here
    assert (back_due_said(h, NOVAK), due(h, NOVAK)) == ((50, 70), 0)
    assert (back_due_said(h, NOBODYS), due(h, NOBODYS)) == ((0, None), 30)
    # at a table too
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "Walker", WALKER)["party"], "t-1", table="A7", book="waitlist")
    told = {party["name"]: (party["back_due"], party["first_due"]) for party in who_sits(h, "t-1")["parties"]}
    assert told == {"Novak": (50, 0), "Walker": (0, 30)}


# --- which check ----------------------------------------------------------------------------------------------


def test_of_two_open_checks_of_today_each_says_it_until_one_is_paid():
    h = welcoming()
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", NOVAK, "Novak")
    h.now += 60_000
    check(h, "w-2", "B5", WINGS)
    type_number(h, "w-2", NOVAK, "Novak")
    assert due(h, NOVAK) == BONUS  # either would be the first one paid
    close(h, "w-2")
    assert due(h, NOVAK) == 0 and firsts(h, NOVAK)["w-2"] == BONUS


def test_a_beer_at_the_bar_carries_none_so_it_is_still_due_with_dinner():
    h = welcoming()
    came(h, "b1", ago(0, 12), WALKER, "Walker", BEER)  # drinks alone: no bonus goes with it
    assert firsts(h, WALKER)["b1"] == 0 and due(h, WALKER) == BONUS
    came(h, "b2", ago(0, 19), WALKER, "Walker", GTC, EGGROLL)
    assert firsts(h, WALKER) == {"b2": BONUS, "b1": 0} and due(h, WALKER) == 0
    # where the owner said drinks earn, the beer carries it and nothing is due after
    h = welcoming(alcohol=True)
    came(h, "b1", ago(0, 12), WALKER, "Walker", BEER)
    assert firsts(h, WALKER)["b1"] == BONUS and due(h, WALKER) == 0


def test_an_order_voided_today_leaves_it_due():
    h = welcoming()
    came(h, "n1", ago(0, 12))
    assert due(h, NOVAK) == 0
    h.op("n1", "void_order", h.now + 1)
    assert due(h, NOVAK) == BONUS


def test_a_check_opened_again_today_has_it_due_until_it_is_closed_again():
    h = welcoming()
    came(h, "n1", ago(0, 12))
    assert due(h, NOVAK) == 0
    h.op("n1", "reopen", h.now + 1)
    assert due(h, NOVAK) == BONUS and has(h, NOVAK) == 0
    close(h, "n1")
    assert due(h, NOVAK) == 0 and has(h, NOVAK) == 17 + BONUS


def test_an_order_voided_whole_on_an_earlier_day_was_no_visit():
    h = welcoming()
    came(h, "n1", ago(5))
    h.op("n1", "void_order", ago(5, 19))
    assert due(h, NOVAK) == BONUS


def test_an_order_taken_today_for_a_later_day_leaves_it_due_until_that_day():
    h = welcoming()
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL, promised_at=at(18, day=20))
    close(h, "n1")  # paid ahead for Friday: no visit until then, so nothing is earned yet
    assert due(h, NOVAK) == BONUS and not looked_up(h, NOVAK).get("points")
    # on its day it is their first check, and nothing more is due
    h.now = at(21, day=20)
    assert firsts(h, NOVAK) == {"n1": BONUS} and due(h, NOVAK) == 0


# --- at a table -----------------------------------------------------------------------------------------------


def test_a_party_the_host_seats_says_it_while_the_check_is_open():
    h = welcoming()
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    # they sat down today, and the check they sit on has yet to earn it
    assert at_table(h) == {"Novak": BONUS} and due(h, NOVAK) == BONUS
    close(h, "t-1")
    assert firsts(h, NOVAK)["t-1"] == BONUS
    assert at_table(h) == {"Novak": 0} and due(h, NOVAK) == 0


def test_a_party_says_a_count_and_nothing_else_of_the_guest():
    h = welcoming()
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "No number", "")["party"], "t-1", table="A7", book="waitlist")
    novak, nameless = who_sits(h, "t-1")["parties"]
    # a party that left no number is nobody to the guest list: nothing is due it
    assert (novak["first_due"], nameless["first_due"]) == (BONUS, 0)
    assert "phone" not in novak and NOVAK not in str(who_sits(h, "t-1"))


def test_at_a_table_of_several_guests_each_who_is_new_says_it_and_the_one_who_pays_earns_it():
    h = welcoming()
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
    assert firsts(h, NOVAK)["t-1"] == BONUS and due(h, WALKER) == BONUS
    # tomorrow nothing is due the guest who did not pay: they sat on a check today, so they are not new
    h.now = at(21) + DAY_MS
    assert due(h, WALKER) == 0


# --- by the rules of today ------------------------------------------------------------------------------------


def test_what_is_due_goes_by_the_bonus_as_it_is_set_today():
    h = welcoming()
    assert due(h, NOVAK) == BONUS
    save(h, first_visit=100)
    assert due(h, NOVAK) == 100
    save(h, first_visit=0)
    assert due(h, NOVAK) == 0


def test_nothing_is_due_while_nobody_earns():
    h = welcoming()
    save(h, per_dollar="0")
    assert due(h, NOVAK) == 0
    save(h, per_dollar="1")
    assert due(h, NOVAK) == BONUS


# --- nothing moves ----------------------------------------------------------------------------------------------


def test_saying_what_is_due_keeps_nothing_and_moves_no_figure():
    h = a_year_of_points("1", first_visit=BONUS)
    before = guests(h)
    kept = dict(h.c.app.state.settings.get("points"))
    assert due(h, NOBODYS) == BONUS and due(h, NOBODYS) == BONUS
    assert guests(h) == before and dict(h.c.app.state.settings.get("points")) == kept
    # the number is still nobody the hub knows: asking made no guest of it
    card = looked_up(h, NOBODYS)
    assert card["known"] is False and card["orders"] == 0 and not card["points"]
    assert NOBODYS not in [row["phone"] for row in guests(h)["guests"]]


def test_a_card_whose_bonus_cannot_be_read_is_still_told(monkeypatch):
    h = welcoming()
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Novak", NOVAK)["booking"], "t-1", table="A7")
    assert due(h, NOVAK) == BONUS

    def broken(phone):
        raise RuntimeError("no reading today")

    monkeypatch.setattr(h.c.app.state, "first_due_of", broken)
    card = looked_up(h, NOVAK)
    assert card["first_due"] == 0 and card["back_due"] == 0 and card["points"] == 0


def test_a_guest_who_is_back_is_asked_nothing_more(monkeypatch):
    h = returning(first_visit=30)
    came(h, "n0", ago(70))

    def never(phone):
        raise AssertionError("a guest who is back is not new: nobody looks")

    monkeypatch.setattr(h.c.app.state, "first_due_of", never)
    card = looked_up(h, NOVAK)
    assert (card["back_due"], card["first_due"]) == (50, 0)


# --- the reading itself -----------------------------------------------------------------------------------------


def test_what_is_due_is_read_off_the_rules_of_today_and_the_checks_the_number_was_on():
    held = Points((Rule(date(2026, 1, 1), Decimal(1), first_visit=BONUS),))
    # nobody told what the number was seen on: nobody is taken for new
    assert first_due((), held, MONDAY, None) is None
    # seen on nothing at all: new
    assert first_due((), held, MONDAY, ()) == BONUS
    # seen on a check of an earlier day, however long ago: not new
    assert first_due((), held, MONDAY, ((MONDAY - timedelta(days=1), "a"),)) is None
    assert first_due((), held, MONDAY, ((MONDAY - timedelta(days=900), "a"),)) is None
    # a check of today, or of a day still to come, stands against nobody
    assert first_due((), held, MONDAY, ((MONDAY, "t"),)) == BONUS
    assert first_due((), held, MONDAY, ((MONDAY + timedelta(days=4), "f"),)) == BONUS
    # no bonus in the rules of today, or nobody earns, or no rules yet that day
    assert first_due((), Points((Rule(date(2026, 1, 1), Decimal(1)),)), MONDAY, ()) is None
    assert first_due((), Points((Rule(date(2026, 1, 1), Decimal(0), first_visit=BONUS),)), MONDAY, ()) is None
    assert first_due((), Points((Rule(MONDAY + timedelta(days=1), Decimal(1), first_visit=BONUS),)), MONDAY, ()) is None
    # the bonus is the one of the rules of today
    later = Points((*held.rules, Rule(MONDAY, Decimal(1), first_visit=75)))
    assert first_due((), later, MONDAY, ()) == 75 and first_due((), later, MONDAY - timedelta(days=1), ()) == BONUS


def test_being_here_today_leaves_it_due_until_a_check_of_today_earned_it():
    held = Points((Rule(date(2026, 1, 1), Decimal(1), first_visit=BONUS),))
    today = ((MONDAY, "t"),)
    # they sat down today, or their check of today is open: on a check today, and nothing earned yet
    still_open = a_visit("t", MONDAY, closed=False)
    assert first_due([still_open], held, MONDAY, today) == BONUS
    # paid: earned, and nothing more is due
    paid = a_visit("t", MONDAY, paid=True)
    assert first_visit_of([paid], held, MONDAY, today) == (paid, BONUS)
    assert first_due([paid], held, MONDAY, today) is None
    # a check of today that came to nothing carried none, nor did one another guest paid
    free = a_visit("t", MONDAY, paid=True, net=Decimal("0.00"))
    assert first_due([free], held, MONDAY, today) == BONUS
    assert first_due([a_visit("t", MONDAY, paid=False)], held, MONDAY, today) == BONUS
    # a check paid ahead for a later day earned nothing yet
    ahead = a_visit("f", MONDAY + timedelta(days=4), paid=True)
    assert first_due([ahead], held, MONDAY, ((MONDAY + timedelta(days=4), "f"),)) == BONUS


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
        save(h, per_dollar="1", first_visit=BONUS)
        sat_down(h, "w0", ago(700), WALKER, "Walker")
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        # Walker sat down 700 days ago and Linda ordered two days ago; Novak's number was never here
        assert due(h, WALKER) == due(h, LINDA) == 0 and due(h, NOVAK) == BONUS
        check(h, "t-1", "A7", GTC, EGGROLL)
        seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
        assert at_table(h) == {"Novak": BONUS} and due(h, NOVAK) == BONUS
        close(h, "t-1")
        assert firsts(h, NOVAK)["t-1"] == BONUS and at_table(h) == {"Novak": 0} and due(h, NOVAK) == 0
    finally:
        settings.close()
        kept.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
