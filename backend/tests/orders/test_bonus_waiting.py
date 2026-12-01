"""The bonus beside who stopped coming (docs/points.md, "The bonus that waits").

Where the owner set a bonus for coming back, the guest list says, beside each guest who is on no check for
the days they set, the bonus that waits for them: what whoever rings them up can tell them. It is what a
check of today would earn them for coming back, by the rules as they stand today. Nothing is kept for it,
no figure moves by it, and nothing is sent to anybody. None until a bonus for coming back is set."""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal

import pytest

from pos.orders.guests import seen_on
from pos.orders.points import Points, Rule, back_reach, back_visits_of, back_waiting

from .test_check_guests import NOVAK, check, type_number
from .test_coming_back_points import BONUS, DAY_MS, backs, returning
from .test_day import DSN, EGGROLL, Hub, at
from .test_first_visit_points import a_visit, came, entry, sat_down
from .test_guest_tags import kept, seat, wait
from .test_guests import GTC, LINDA, OMAR, PRIYA, SAM, TESS, a_year, ago, guest, guests, one, order
from .test_points import EVERY, a_year_of_points, close, has, save
from .test_points_on_bill import with_parties
from .test_walk_in_number import WALKER

MONDAY = date(2026, 11, 16)
NOBODYS = "7815550166"  # a number that was never on a check


def waits(h: Hub, phone: str) -> tuple[int, int | None]:
    """What the list says waits for this guest, and how many days they have been away."""
    row = guest(guests(h), phone)
    return row["back_waits"], row["back_away"]


def tagged(h: Hub, phone: str) -> dict:
    """The row of a tagged guest who has no visit in the year."""
    return next(row for row in guests(h)["tagged"] if row["phone"] == phone)


def waiting(h: Hub) -> dict[str, int]:
    """Everybody the list says a bonus waits for, with the bonus."""
    report = guests(h)
    return {row["phone"]: row["back_waits"] for row in (*report["guests"], *report["tagged"]) if row["back_waits"]}


# --- none until a bonus for coming back is set ---------------------------------------------------------------


def test_no_bonus_waits_for_anybody_until_the_owner_sets_one_for_coming_back():
    h = a_year_of_points("1")
    report = guests(h)
    # Omar was last here in April and Priya 61 days ago: nothing is set, so nothing waits
    assert all((row["back_waits"], row["back_away"]) == (0, None) for row in report["guests"])
    assert report["totals"]["back_waiting"] == 0 and waiting(h) == {}
    assert (one(h, OMAR)["guest"]["back_waits"], one(h, OMAR)["guest"]["back_away"]) == (0, None)
    # the same on a hub where no rate was ever set
    plain = a_year()
    assert all(row["back_waits"] == 0 for row in guests(plain)["guests"])
    assert guests(plain)["totals"]["back_waiting"] == 0


def test_a_bonus_for_a_first_visit_alone_makes_none_wait():
    h = a_year_of_points("1", first_visit=30)
    assert waiting(h) == {} and guests(h)["totals"]["back_waiting"] == 0


# --- who it waits for ----------------------------------------------------------------------------------------


def test_the_list_says_the_bonus_beside_each_guest_who_is_away_the_days_set():
    h = a_year_of_points("1", back=BONUS)
    # Omar's last check is 215 days old and Priya's 61; Linda, Sam and Tess were here within the week
    assert waits(h, OMAR) == (BONUS, 215) and waits(h, PRIYA) == (BONUS, 61)
    assert waits(h, LINDA) == waits(h, SAM) == waits(h, TESS) == (0, None)
    assert waiting(h) == {OMAR: BONUS, PRIYA: BONUS}
    assert guests(h)["totals"]["back_waiting"] == 2
    # a guest read closely says the same
    for phone in (OMAR, PRIYA, LINDA):
        closely = one(h, phone)["guest"]
        assert (closely["back_waits"], closely["back_away"]) == waits(h, phone)


def test_the_days_away_draw_the_line_for_what_waits():
    h = returning()
    came(h, "n1", ago(60))
    came(h, "w1", ago(59), WALKER, "Walker")
    # sixty days on no check: it waits; fifty-nine: not yet
    assert waits(h, NOVAK) == (BONUS, 60) and waits(h, WALKER) == (0, None)
    h.now = at(21) + DAY_MS
    assert waits(h, NOVAK) == (BONUS, 61) and waits(h, WALKER) == (BONUS, 60)
    # the owner's own days: a week
    h = returning(away=7)
    came(h, "n1", ago(7))
    came(h, "w1", ago(6), WALKER, "Walker")
    assert waits(h, NOVAK) == (BONUS, 7) and waits(h, WALKER) == (0, None)


def test_it_waits_for_anybody_who_was_here_before_however_seldom():
    # the list calls nobody "stopped coming" who came fewer than three times: the bonus asks for one check
    h = returning()
    came(h, "n1", ago(90))
    row = guest(guests(h), NOVAK)
    assert (row["visits"], row["lapsed"]) == (1, False) and (row["back_waits"], row["back_away"]) == (BONUS, 90)


def test_a_number_that_was_never_on_a_check_is_new_and_no_bonus_for_coming_back_waits_for_it():
    h = returning(first_visit=30)
    kept(h, NOBODYS, tags=["VIP"])
    row = tagged(h, NOBODYS)
    assert (row["back_waits"], row["back_away"]) == (0, None)
    assert guests(h)["totals"]["back_waiting"] == 0


def test_a_tagged_guest_with_no_visit_in_the_year_has_one_too_where_they_were_here_before():
    h = returning(since=800)
    came(h, "n1", ago(700))
    came(h, "n2", ago(400))
    kept(h, NOVAK, tags=["Birthday in May"])
    kept(h, NOBODYS, tags=["VIP"])
    # no visit in the year the list reads: in the list for the tag, and away 400 days
    row = tagged(h, NOVAK)
    assert (row["visits"], row["back_waits"], row["back_away"]) == (0, BONUS, 400)
    assert tagged(h, NOBODYS)["back_waits"] == 0
    assert guests(h)["totals"]["back_waiting"] == 1 and waiting(h) == {NOVAK: BONUS}
    closely = one(h, NOVAK)["guest"]
    assert (closely["visits"], closely["back_waits"], closely["back_away"]) == (0, BONUS, 400)


def test_a_last_check_older_than_two_years_still_says_they_were_here():
    # the hub weighs two years of checks, and keeps the first ones of each number however old
    h = returning(since=1200)
    came(h, "n1", ago(1100))
    kept(h, NOVAK, tags=["Regular once"])
    assert back_reach(MONDAY) > MONDAY - timedelta(days=1100)
    assert (tagged(h, NOVAK)["back_waits"], tagged(h, NOVAK)["back_away"]) == (BONUS, 1100)


# --- away means on no check ----------------------------------------------------------------------------------


def test_who_sat_down_on_a_check_was_here_though_no_number_was_typed():
    h = returning(read=False)
    came(h, "n1", ago(150))
    came(h, "w1", ago(150), WALKER, "Walker")
    # the host sat Novak down 30 days ago, from the waitlist: their number is on no order of that day
    sat_down(h, "n2", ago(30))
    h.now = at(21)
    assert waits(h, NOVAK) == (0, None) and waits(h, WALKER) == (BONUS, 150)


def test_a_guest_who_is_here_today_is_not_away():
    h = returning()
    came(h, "n1", ago(70))
    came(h, "w1", ago(70), WALKER, "Walker")
    assert waiting(h) == {NOVAK: BONUS, WALKER: BONUS}
    # Novak's order of today is still open: it says nothing yet, and the bonus still waits for it
    order(h, "n2", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)
    assert waits(h, NOVAK) == (BONUS, 70) and backs(h, NOVAK) == {"n2": 0, "n1": 0}
    # closed, it carries the bonus, and nothing waits any more
    close(h, "n2")
    assert backs(h, NOVAK) == {"n2": BONUS, "n1": 0} and waits(h, NOVAK) == (0, None)
    assert waiting(h) == {WALKER: BONUS}
    # Walker is sat down from the waitlist: here, whatever becomes of the check
    h.now += 60_000
    check(h, "w2", "A7", GTC, EGGROLL)
    seat(h, wait(h, "Walker", WALKER)["party"], "w2", table="A7", book="waitlist")
    assert waits(h, WALKER) == (0, None) and waiting(h) == {}


def test_a_voided_order_was_no_check_and_leaves_them_away():
    h = returning()
    came(h, "n1", ago(70))
    order(h, "n2", ago(10), NOVAK, "Novak", GTC)
    h.op("n2", "void_order", ago(10) + 120_000)
    assert waits(h, NOVAK) == (BONUS, 70)


def test_an_order_for_a_later_day_does_not_bring_them_back_before_its_day():
    h = returning()
    came(h, "n1", ago(70))
    # ordered today for Friday, and paid ahead: the check counts on Friday
    order(h, "n2", h.now + 1, NOVAK, "Novak", GTC, EGGROLL, promised_at=at(18, day=20))
    close(h, "n2")
    assert waits(h, NOVAK) == (BONUS, 70)
    h.now = at(21, day=20)
    assert waits(h, NOVAK) == (0, None) and backs(h, NOVAK)["n2"] == BONUS


# --- the rules as they stand today ---------------------------------------------------------------------------


def test_it_is_the_bonus_and_the_days_of_today():
    h = a_year_of_points("1", back=BONUS)
    assert waiting(h) == {OMAR: BONUS, PRIYA: BONUS}
    save(h, back=100, back_days=90)
    # from today 90 days away earn 100: Priya's 61 are not enough any more
    assert waiting(h) == {OMAR: 100} and waits(h, OMAR) == (100, 215)
    save(h, back_days=7)
    assert waiting(h) == {OMAR: 100, PRIYA: 100, TESS: 100}  # Tess was last here a week ago
    assert waits(h, TESS) == (100, 7) and waits(h, SAM) == (0, None) and waits(h, LINDA) == (0, None)
    # taken off again: nothing waits
    save(h, back=0)
    assert waiting(h) == {} and guests(h)["totals"]["back_waiting"] == 0


def test_what_waits_is_what_their_check_of_today_earns_for_coming_back():
    h = a_year_of_points("1", back=BONUS)
    before = has(h, OMAR)
    assert waits(h, OMAR) == (BONUS, 215)
    came(h, "m9", h.now + 1, OMAR, "Omar")
    assert backs(h, OMAR)["m9"] == BONUS and has(h, OMAR) == before + 17 + BONUS
    assert waits(h, OMAR) == (0, None)


def test_nothing_waits_while_nobody_earns():
    h = a_year_of_points("1", back=BONUS)
    save(h, per_dollar="0")
    assert waiting(h) == {}
    h.now = at(21) + DAY_MS
    save(h, per_dollar="1")
    assert waiting(h) == {OMAR: BONUS, PRIYA: BONUS}


def test_no_points_and_no_figure_move_by_what_waits():
    plain, h = a_year_of_points("1"), a_year_of_points("1", back=BONUS)
    # Linda and Tess earned bonuses for coming back in the year; what waits for Omar and Priya is in no count
    assert (has(h, OMAR), has(h, PRIYA)) == (has(plain, OMAR), has(plain, PRIYA)) == (128, 24)
    told, was = guests(h), guests(plain)
    for figure in ("guests", "visits", "spent", "per_visit", "paid", "regulars", "lapsed", "new"):
        assert told["totals"][figure] == was["totals"][figure]
    assert told["totals"]["points"] == was["totals"]["points"] + 3 * BONUS  # Linda's two and Tess's one
    assert h.report() == plain.report()


def test_the_list_that_says_it_is_for_managers():
    h = a_year_of_points("1", back=BONUS)
    assert h.c.get("/reports/guests").status_code == 401
    assert h.c.get(f"/reports/guests/{OMAR}").status_code == 401


# --- how it is read ------------------------------------------------------------------------------------------


def test_what_waits_is_read_off_the_checks_a_number_was_on():
    held = Points((Rule(MONDAY - timedelta(days=300), Decimal(1), back=BONUS),))
    seen = [(MONDAY - timedelta(days=200), "a"), (MONDAY - timedelta(days=61), "b")]
    assert back_waiting(held, MONDAY, seen) == (BONUS, 61)
    assert back_waiting(held, MONDAY - timedelta(days=2), seen) is None  # 59 days: not yet
    assert back_waiting(held, MONDAY - timedelta(days=1), seen) == (BONUS, 60)
    # nobody told what the number was on: nobody is taken for away; and a number on no check is new
    assert back_waiting(held, MONDAY, None) is None and back_waiting(held, MONDAY, ()) is None
    # a check of a day still to come is none yet
    ahead = [*seen, (MONDAY + timedelta(days=3), "c")]
    assert back_waiting(held, MONDAY, ahead) == (BONUS, 61)
    assert back_waiting(held, MONDAY + timedelta(days=3), ahead) is None
    # before the first rules, with no bonus, and while nobody earns: none
    assert back_waiting(held, MONDAY - timedelta(days=301), [(MONDAY - timedelta(days=500), "z")]) is None
    assert back_waiting(Points((Rule(MONDAY, Decimal(1)),)), MONDAY, seen) is None
    assert back_waiting(Points((Rule(MONDAY, Decimal(0), back=BONUS),)), MONDAY, seen) is None
    assert back_waiting(Points(), MONDAY, seen) is None
    # the rules of today, not the ones of the day they left
    later = Points((*held.rules, Rule(MONDAY - timedelta(days=5), Decimal(1), back=80, back_days=30)))
    assert back_waiting(later, MONDAY, seen) == (80, 61)
    assert back_waiting(later, MONDAY - timedelta(days=6), seen) is None  # 55 days under the 60 of that day


def test_what_waits_agrees_with_what_a_check_of_today_is_found_to_earn():
    held = Points((Rule(MONDAY - timedelta(days=300), Decimal(1), back=BONUS, back_days=45),))
    for days in (0, 1, 44, 45, 46, 200):
        last = MONDAY - timedelta(days=days)
        seen = seen_on([entry("a", LINDA, ago(days))]).get(LINDA, ())
        assert seen == ((last, "a"),)
        today = a_visit("b", MONDAY, paid=True)
        found = back_visits_of([today], held, MONDAY, [*seen, (MONDAY, "b")])
        waits_ = back_waiting(held, MONDAY, seen)
        assert (waits_ is not None) == bool(found) == (days >= 45), days
        if found:
            assert waits_ == (found[0][1], days)


# --- PostgreSQL ----------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_what_waits_is_read_the_same_from_postgres():
    import psycopg

    from pos.check_guests import PgCheckGuests
    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
    h = with_parties(Hub(now=ago(800), postgres=DSN))
    settings, seated = PgSettingStore(DSN), PgCheckGuests(DSN)
    try:
        h.c.app.state.settings = settings
        h.c.app.state.check_guests = seated
        save(h, per_dollar="1", back=BONUS, back_days=45)
        sat_down(h, "w0", ago(700))
        sat_down(h, "w1", ago(100))  # Novak, seated and never typed: away 100 days
        sat_down(h, "o1", ago(30), WALKER, "Walker", table="A8")  # Walker: 30 days, not the 45 it takes
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        assert waiting(h) == {NOVAK: BONUS, OMAR: BONUS, PRIYA: BONUS}
        assert waits(h, NOVAK) == (BONUS, 100) and waits(h, WALKER) == (0, None)
        assert guests(h)["totals"]["back_waiting"] == 3
        type_number(h, "w1", NOVAK, "Novak")  # typed on the old check afterwards: the same day, nothing new
        assert waits(h, NOVAK) == (BONUS, 100)
    finally:
        settings.close()
        seated.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
