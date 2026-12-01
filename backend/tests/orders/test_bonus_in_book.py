"""The bonus in the host's book (docs/points.md, "The bonus in the host's book").

Where the owner set a bonus for coming back or for a first visit, the host's book and the waitlist say the
bonus that is due a party before it sits, so the host can say it at the door: each standing reservation of
today and each party still waiting that left a number, where the screen asks (`bonus=true`). It is what a
check of today would earn that number, the very count the table says once the party sits: for coming back
or for a first visit, never both, and nothing of how long they were away. A screen that does not ask is
answered as before. Nothing is kept for it, no figure moves by it, and nothing is sent to anybody. None
until a bonus is set."""

from __future__ import annotations

import logging

import pytest

from pos.api.guests import with_dues

from .test_bonus_on_order import NOBODYS
from .test_check_guests import NOVAK, check
from .test_coming_back_points import BONUS, DAY_MS, returning
from .test_day import DSN, EGGROLL, Hub, at
from .test_first_visit_points import came, sat_down, welcoming
from .test_guest_tags import HOLLY, MONDAY, SATURDAY, book_table, kept, seat, the_book, the_list, wait
from .test_guests import GTC, LINDA, OMAR, PRIYA, SAM, TESS, a_year, ago, guests, order
from .test_points import EVERY, a_year_of_points, close, has, save
from .test_points_on_bill import with_parties
from .test_walk_in_number import WALKER
from .test_who_pays import who_sits

FIRST = 30
ASK = {"bonus": "true"}
DUES = ("back_due", "first_due")


def asked_book(h: Hub, day: str | None = None) -> dict:
    """A day's book as the host's screen reads it: it asks for the bonus."""
    answer = h.c.get("/reservations", params={**ASK, **({"day": day} if day else {})})
    assert answer.status_code == 200, answer.text
    return answer.json()


def asked_list(h: Hub) -> dict:
    """Tonight's list as the host's screen reads it: it asks for the bonus."""
    answer = h.c.get("/waitlist", params=ASK)
    assert answer.status_code == 200, answer.text
    return answer.json()


def dues(rows: list[dict]) -> dict[str, tuple[int, int]]:
    """What is due each of these parties, by its name: for coming back, and for a first visit."""
    return {row["name"]: (row["back_due"], row["first_due"]) for row in rows}


def booked(h: Hub) -> dict[str, tuple[int, int]]:
    return dues(asked_book(h)["booked"])


def waiting(h: Hub) -> dict[str, tuple[int, int]]:
    return dues(asked_list(h)["waiting"])


def without(row: dict) -> dict:
    return {key: value for key, value in row.items() if key not in DUES}


def both(first_visit: int = FIRST, **more) -> Hub:
    """A hub where both bonuses were set long ago, read on Monday the 16th at nine in the evening."""
    return returning(first_visit=first_visit, **more)


# --- none until a bonus is set --------------------------------------------------------------------------------


def test_the_book_and_the_list_say_no_bonus_until_the_owner_sets_one():
    h = with_parties(a_year_of_points("1"))
    # Omar was last here in April and the other number never: nothing is set, so nothing is due
    book_table(h, "Omar", OMAR)
    wait(h, "New", NOBODYS)
    assert booked(h) == {"Omar": (0, 0)} and waiting(h) == {"New": (0, 0)}
    # the same on a hub where no rate was ever set, which says no points at all
    plain = with_parties(a_year())
    book_table(plain, "Omar", OMAR)
    wait(plain, "New", NOBODYS)
    assert booked(plain) == {"Omar": (0, 0)} and waiting(plain) == {"New": (0, 0)}


def test_nothing_is_read_where_no_bonus_is_set(monkeypatch):
    h = with_parties(a_year_of_points("1"))
    book_table(h, "Omar", OMAR)
    wait(h, "New", NOBODYS)

    def never(phone):
        raise AssertionError("no bonus is set: nobody looks a number up")

    monkeypatch.setattr(h.c.app.state.check_guests, "of_phone", never)
    assert booked(h) == {"Omar": (0, 0)} and waiting(h) == {"New": (0, 0)}


# --- a screen that does not ask ---------------------------------------------------------------------------------


def test_a_screen_that_does_not_ask_is_answered_as_before():
    h = both()
    came(h, "n0", ago(70))
    made = book_table(h, "Novak", NOVAK)
    put = wait(h, "New", NOBODYS)
    # the change that booked the table and the one that put the party down did not ask
    for told in (made, put, the_book(h), the_list(h)):
        assert not any(key in str(told) for key in DUES)
    # and the screen that asks is told the same book and the same list, with the two counts beside
    asked, plain = asked_book(h), the_book(h)
    assert [without(row) for row in asked["booked"]] == plain["booked"]
    assert {**asked, "booked": plain["booked"]} == plain
    asked, plain = asked_list(h), the_list(h)
    assert [without(row) for row in asked["waiting"]] == plain["waiting"]
    assert {**asked, "waiting": plain["waiting"]} == plain


def test_asking_with_no_is_not_asking():
    h = both()
    came(h, "n0", ago(70))
    book_table(h, "Novak", NOVAK)
    wait(h, "Novak", NOVAK)
    assert h.c.get("/reservations", params={"bonus": "false"}).json() == the_book(h)
    assert h.c.get("/waitlist", params={"bonus": "false"}).json() == the_list(h)


# --- who it is due --------------------------------------------------------------------------------------------


def test_a_reservation_of_today_says_the_bonus_for_coming_back():
    h = returning()
    came(h, "n0", ago(70))
    came(h, "l0", ago(3), LINDA, "Linda")
    book_table(h, "Novak", NOVAK, time="21:30")
    book_table(h, "Linda", LINDA, time="21:45")
    book_table(h, "No number", time="22:00")
    # Novak was away seventy days; Linda was here on Friday; and no number, nobody to have been away
    assert booked(h) == {"Novak": (BONUS, 0), "Linda": (0, 0), "No number": (0, 0)}


def test_a_reservation_of_today_says_the_bonus_for_a_first_visit():
    h = welcoming()
    came(h, "l0", ago(3), LINDA, "Linda")
    book_table(h, "New", NOBODYS, time="21:30")
    book_table(h, "Linda", LINDA, time="21:45")
    book_table(h, "No number", time="22:00")
    # nobody is taken for new on no number
    assert booked(h) == {"New": (0, BONUS), "Linda": (0, 0), "No number": (0, 0)}


def test_a_party_on_the_waitlist_says_what_is_due_it():
    h = both()
    came(h, "n0", ago(70))
    came(h, "l0", ago(3), LINDA, "Linda")
    wait(h, "Novak", NOVAK)
    h.now += 60_000
    wait(h, "New", NOBODYS)
    h.now += 60_000
    wait(h, "Linda", LINDA)
    h.now += 60_000
    wait(h, "No number")
    assert waiting(h) == {"Novak": (BONUS, 0), "New": (0, FIRST), "Linda": (0, 0), "No number": (0, 0)}


def test_a_party_is_never_due_both():
    h = both()
    came(h, "n0", ago(70))
    book_table(h, "Novak", NOVAK, time="21:30")
    book_table(h, "Walker", WALKER, time="21:45")
    told = booked(h)
    assert told == {"Novak": (BONUS, 0), "Walker": (0, FIRST)}
    assert all(0 in due for due in told.values())


def test_a_number_that_sat_down_before_is_not_new_though_it_never_ordered():
    h = welcoming(read=False)
    sat_down(h, "w0", ago(20))
    h.now = at(21)
    wait(h, "Novak", NOVAK)
    assert waiting(h) == {"Novak": (0, 0)}


def test_what_is_no_number_is_due_nothing_and_nobody_looks(monkeypatch):
    h = both()

    def never(phone):
        raise AssertionError("no number: nobody looks one up")

    monkeypatch.setattr(h.c.app.state, "dues_of", never)
    rows = [{"name": "Short", "phone": "12"}, {"name": "Empty", "phone": ""}, {"name": "None", "phone": None}, {}]
    told = with_dues(h.c.app.state, rows)
    assert [without(row) for row in told] == rows
    assert all((row["back_due"], row["first_due"]) == (0, 0) for row in told)
    # and a hub that keeps no guest list says none of anybody
    assert with_dues(object(), [{"name": "Novak", "phone": NOVAK}]) == [
        {"name": "Novak", "phone": NOVAK, "back_due": 0, "first_due": 0}
    ]


def test_a_number_is_compared_by_its_digits():
    h = returning()
    came(h, "n0", ago(70))
    spelled = f"({NOVAK[:3]}) {NOVAK[3:6]}-{NOVAK[6:]}"
    book_table(h, "Novak", spelled)
    wait(h, "Novak", f"+1 {spelled}")
    # however the host wrote it down, it is the number of the guest who was away
    assert booked(h) == waiting(h) == {"Novak": (BONUS, 0)}


# --- until a check of today earned it ---------------------------------------------------------------------------


def test_it_is_due_until_a_check_of_today_earned_it():
    h = returning()
    came(h, "n0", ago(70))
    wait(h, "Novak", NOVAK)
    book_table(h, "Novak", NOVAK)
    assert waiting(h) == booked(h) == {"Novak": (BONUS, 0)}
    # they order something to go while they wait: the order is open, so it is this check that will earn it
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)
    assert waiting(h) == booked(h) == {"Novak": (BONUS, 0)}
    # paid: the check earned it, and nothing more is due today
    close(h, "n1")
    assert waiting(h) == booked(h) == {"Novak": (0, 0)}


def test_the_first_visit_bonus_is_due_until_a_check_of_today_earned_it():
    h = welcoming()
    wait(h, "New", NOBODYS)
    assert waiting(h) == {"New": (0, BONUS)}
    order(h, "x1", h.now + 1, NOBODYS, "New", GTC, EGGROLL)
    assert waiting(h) == {"New": (0, BONUS)}
    close(h, "x1")
    assert waiting(h) == {"New": (0, 0)}


def test_the_table_then_says_the_count_the_book_said():
    h = both()
    came(h, "n0", ago(70))
    made = book_table(h, "Novak", NOVAK)["booking"]
    put = wait(h, "Walker", WALKER)["party"]
    said_at_the_door = {**booked(h), **waiting(h)}
    assert said_at_the_door == {"Novak": (BONUS, 0), "Walker": (0, FIRST)}
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, made, "t-1", table="A7")
    h.now += 60_000
    seat(h, put, "t-1", table="A7", book="waitlist")
    at_the_table = {party["name"]: (party["back_due"], party["first_due"]) for party in who_sits(h, "t-1")["parties"]}
    assert at_the_table == said_at_the_door


# --- which rows -----------------------------------------------------------------------------------------------


def test_another_days_book_says_none():
    h = returning()
    came(h, "n0", ago(70))
    book_table(h, "Novak", NOVAK, day=SATURDAY, time="18:30")
    told = asked_book(h, SATURDAY)
    # what a check of today would earn says nothing of Saturday: the rules and the days away are not today's
    assert [row["name"] for row in told["booked"]] == ["Novak"]
    assert not any(key in told["booked"][0] for key in DUES) and told == the_book(h, SATURDAY)
    # on the day itself it is said, asked for by its day or as today's
    h.now += 5 * DAY_MS
    assert dues(asked_book(h, SATURDAY)["booked"]) == booked(h) == {"Novak": (BONUS, 0)}


def test_a_party_that_is_here_still_says_it():
    h = returning()
    came(h, "n0", ago(70))
    made = book_table(h, "Novak", NOVAK)["booking"]
    answer = h.c.post(f"/reservations/{made['id']}/arrived", json={**HOLLY, "on": True}, params=ASK)
    assert answer.status_code == 200, answer.text
    assert answer.json()["booking"]["arrived_ms"] is not None
    assert dues([answer.json()["booking"]]) == booked(h) == {"Novak": (BONUS, 0)}


def test_a_reservation_that_ended_and_a_party_that_went_off_the_list_say_none():
    h = returning()
    came(h, "n0", ago(70))
    came(h, "w0", ago(70), WALKER, "Walker")
    made = book_table(h, "Novak", NOVAK)["booking"]
    put = wait(h, "Walker", WALKER)["party"]
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, made, "t-1", table="A7")
    h.now += 60_000
    seat(h, put, "t-1", table="A7", book="waitlist")
    book, tonight = asked_book(h), asked_list(h)
    # they sat down: the check says it from here on
    assert book["booked"] == [] and tonight["waiting"] == []
    assert [row["name"] for row in book["earlier"]] == ["Novak"]
    assert [row["name"] for row in tonight["earlier"]] == ["Walker"]
    assert not any(key in str(book) + str(tonight) for key in DUES)


def test_a_count_and_nothing_else_of_the_guest():
    h = returning()
    came(h, "n0", ago(70))
    book_table(h, "Novak", NOVAK)
    wait(h, "Novak", NOVAK)
    for row in (asked_book(h)["booked"][0], asked_list(h)["waiting"][0]):
        # how long they were away is for whoever looks them up: the book says the count alone
        assert "back_away" not in row and "points" not in row
        assert set(row) - set(the_book(h)["booked"][0]) - set(the_list(h)["waiting"][0]) == set(DUES)


# --- each number once -------------------------------------------------------------------------------------------


def test_a_number_on_several_rows_is_read_once(monkeypatch):
    h = both()
    came(h, "n0", ago(70))
    for time in ("21:30", "21:45", "22:00"):
        book_table(h, "Novak", NOVAK, time=time)
    book_table(h, "Walker", WALKER, time="22:15")
    book_table(h, "No number", time="22:30")
    read = h.c.app.state.dues_of
    asked: list[str] = []

    def counting(phone):
        asked.append(phone)
        return read(phone)

    monkeypatch.setattr(h.c.app.state, "dues_of", counting)
    told = asked_book(h)["booked"]
    assert [(row["back_due"], row["first_due"]) for row in told] == [(BONUS, 0)] * 3 + [(0, FIRST), (0, 0)]
    assert sorted(asked) == sorted([NOVAK, WALKER])


def test_a_book_whose_bonus_cannot_be_read_is_still_told(monkeypatch, caplog):
    h = returning()
    came(h, "n0", ago(70))
    book_table(h, "Novak", NOVAK)
    wait(h, "Novak", NOVAK)
    plain_book, plain_list = the_book(h), the_list(h)

    def broken(phone):
        raise RuntimeError("no reading today")

    monkeypatch.setattr(h.c.app.state, "dues_of", broken)
    with caplog.at_level(logging.ERROR):
        assert booked(h) == waiting(h) == {"Novak": (0, 0)}
    assert [without(row) for row in asked_book(h)["booked"]] == plain_book["booked"]
    assert [without(row) for row in asked_list(h)["waiting"]] == plain_list["waiting"]
    # it is written down for whoever looks after the hub, without the number
    assert "could not be read" in caplog.text and NOVAK not in caplog.text


# --- the changes the host makes ---------------------------------------------------------------------------------


def changed(h: Hub, how: str, address: str, body: dict) -> dict:
    answer = h.c.request(how, address, json={**HOLLY, **body}, params=ASK)
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_a_change_to_the_book_says_it_where_the_screen_asks():
    h = both()
    came(h, "n0", ago(70))
    new = {"name": "Walker", "size": 2, "day": MONDAY, "time": "21:45", "phone": WALKER}
    told = changed(h, "POST", "/reservations", new)
    walker = told["booking"]
    assert dues([walker]) == dues(told["booked"]) == {"Walker": (0, FIRST)}
    made = changed(h, "POST", "/reservations", {**new, "name": "Novak", "time": "21:30", "phone": NOVAK})["booking"]
    assert dues([made]) == {"Novak": (BONUS, 0)}
    # the number is put right: Novak's reservation was Linda's all along, and she was never here either
    told = changed(h, "PUT", f"/reservations/{made['id']}", {**new, "name": "Linda", "time": "21:30", "phone": LINDA})
    assert dues([told["booking"]]) == {"Linda": (0, FIRST)}
    assert dues(told["booked"]) == {"Linda": (0, FIRST), "Walker": (0, FIRST)}
    # called off: the one that ended says none, the one still standing says its own
    told = changed(h, "POST", f"/reservations/{walker['id']}/cancel", {"why": "cancelled"})
    assert not any(key in told["booking"] for key in DUES) and dues(told["booked"]) == {"Linda": (0, FIRST)}
    # and put back
    told = changed(h, "POST", f"/reservations/{walker['id']}/back", {})
    assert dues([told["booking"]]) == {"Walker": (0, FIRST)}
    # seated: it stands no more
    check(h, "t-1", "A7", GTC, EGGROLL)
    told = changed(h, "POST", f"/reservations/{walker['id']}/seat", {"table": "A7", "order_id": "t-1"})
    assert told["booking"]["status"] == "seated" and not any(key in told["booking"] for key in DUES)
    assert dues(told["booked"]) == {"Linda": (0, FIRST)}


def test_a_change_to_another_days_book_says_none():
    h = returning()
    came(h, "n0", ago(70))
    new = {"name": "Novak", "size": 2, "day": SATURDAY, "time": "18:30", "phone": NOVAK}
    told = changed(h, "POST", "/reservations", new)
    assert not any(key in str(told) for key in DUES)


def test_a_change_to_the_list_says_it_where_the_screen_asks():
    h = both()
    came(h, "n0", ago(70))
    told = changed(h, "POST", "/waitlist", {"name": "Novak", "size": 2, "phone": NOVAK})
    novak = told["party"]
    assert dues([novak]) == dues(told["waiting"]) == {"Novak": (BONUS, 0)}
    h.now += 60_000
    walker = changed(h, "POST", "/waitlist", {"name": "Walker", "size": 2, "phone": WALKER})["party"]
    assert dues([walker]) == {"Walker": (0, FIRST)}
    told = changed(h, "PUT", f"/waitlist/{walker['id']}", {"name": "Walker", "size": 4, "phone": ""})
    assert dues([told["party"]]) == {"Walker": (0, 0)}
    told = changed(h, "POST", f"/waitlist/{novak['id']}/called", {"on": True})
    assert dues(told["waiting"]) == {"Novak": (BONUS, 0), "Walker": (0, 0)}
    told = changed(h, "POST", f"/waitlist/{novak['id']}/left", {"why": "left"})
    assert not any(key in told["party"] for key in DUES) and dues(told["waiting"]) == {"Walker": (0, 0)}
    told = changed(h, "POST", f"/waitlist/{novak['id']}/back", {})
    assert dues([told["party"]]) == {"Novak": (BONUS, 0)}
    check(h, "t-1", "A7", GTC, EGGROLL)
    told = changed(h, "POST", f"/waitlist/{novak['id']}/seat", {"table": "A7", "order_id": "t-1"})
    assert told["party"]["status"] == "seated" and not any(key in told["party"] for key in DUES)


# --- by the rules of today ------------------------------------------------------------------------------------


def test_what_is_due_goes_by_the_rules_as_they_are_set_today():
    h = with_parties(a_year_of_points("1", back=BONUS))
    book_table(h, "Omar", OMAR, time="21:30")
    book_table(h, "Tess", TESS, time="21:45")
    wait(h, "New", NOBODYS)
    assert booked(h) == {"Omar": (BONUS, 0), "Tess": (0, 0)} and waiting(h) == {"New": (0, 0)}
    save(h, back=100, back_days=7, first_visit=FIRST)
    # Tess was here last week, 7 days ago: under a week away she has one due, and it is the new one
    assert booked(h) == {"Omar": (100, 0), "Tess": (100, 0)} and waiting(h) == {"New": (0, FIRST)}
    save(h, back=0, first_visit=0)
    assert booked(h) == {"Omar": (0, 0), "Tess": (0, 0)} and waiting(h) == {"New": (0, 0)}


def test_nothing_is_due_while_nobody_earns():
    h = with_parties(a_year_of_points("1", back=BONUS, first_visit=FIRST))
    book_table(h, "Omar", OMAR)
    wait(h, "New", NOBODYS)
    save(h, per_dollar="0")
    assert booked(h) == {"Omar": (0, 0)} and waiting(h) == {"New": (0, 0)}
    save(h, per_dollar="1")
    assert booked(h) == {"Omar": (BONUS, 0)} and waiting(h) == {"New": (0, FIRST)}


@pytest.mark.parametrize("phone", [OMAR, PRIYA, LINDA, SAM, TESS, NOBODYS, "12", ""])
def test_both_read_in_one_go_are_what_each_reads_alone(phone):
    h = a_year_of_points("1", back=BONUS, first_visit=FIRST)
    state = h.c.app.state
    back = state.back_due_of(phone)
    alone = (back[0], 0) if back is not None else (0, state.first_due_of(phone) or 0)
    assert state.dues_of(phone) == alone
    assert alone == {OMAR: (BONUS, 0), PRIYA: (BONUS, 0), NOBODYS: (0, FIRST)}.get(phone, (0, 0))


# --- nothing moves ----------------------------------------------------------------------------------------------


def test_saying_what_is_due_keeps_nothing_and_moves_no_figure():
    h = with_parties(a_year_of_points("1", back=BONUS, first_visit=FIRST))
    book_table(h, "Omar", OMAR)
    wait(h, "New", NOBODYS)
    before = guests(h)
    settings = dict(h.c.app.state.settings.get("points"))
    plain_book, plain_list = the_book(h), the_list(h)
    assert booked(h) == booked(h) == {"Omar": (BONUS, 0)} and waiting(h) == waiting(h) == {"New": (0, FIRST)}
    assert guests(h) == before and dict(h.c.app.state.settings.get("points")) == settings
    assert the_book(h) == plain_book and the_list(h) == plain_list
    # a number that never ordered is in no guest list for having been looked at
    assert NOBODYS not in str(before) and has(h, OMAR) == h.c.app.state.points_of(OMAR)


def test_the_tags_stand_beside_it():
    h = returning()
    came(h, "n0", ago(70))
    kept(h, NOVAK, tags=["VIP"])
    book_table(h, "Novak", NOVAK)
    wait(h, "Novak", NOVAK)
    for row in (asked_book(h)["booked"][0], asked_list(h)["waiting"][0]):
        assert (row["tags"], row["back_due"], row["first_due"]) == (["VIP"], BONUS, 0)


def test_a_book_nobody_changed_reads_as_unchanged_until_what_is_due_changes():
    h = returning()
    came(h, "n0", ago(70))
    book_table(h, "Novak", NOVAK)
    first = h.c.get("/reservations", params=ASK)
    again = h.c.get("/reservations", params=ASK, headers={"if-none-match": first.headers["etag"]})
    assert again.status_code == 304
    # a check of today earned it: the book says so, though nobody touched the book
    order(h, "n1", h.now + 1, NOVAK, "Novak", GTC, EGGROLL)
    close(h, "n1")
    again = h.c.get("/reservations", params=ASK, headers={"if-none-match": first.headers["etag"]})
    assert again.status_code == 200 and dues(again.json()["booked"]) == {"Novak": (0, 0)}
    # the screen that does not ask was told nothing of it: its book is the same
    plain = h.c.get("/reservations")
    assert h.c.get("/reservations", headers={"if-none-match": plain.headers["etag"]}).status_code == 304


# --- PostgreSQL -------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_book_and_the_list_say_it_the_same_from_postgres():
    import psycopg

    from pos.check_guests import PgCheckGuests
    from pos.settings import PgSettingStore

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
    h = with_parties(Hub(now=ago(800), postgres=DSN))
    settings, guests_kept = PgSettingStore(DSN), PgCheckGuests(DSN)
    try:
        h.c.app.state.settings = settings
        h.c.app.state.check_guests = guests_kept
        save(h, per_dollar="1", back=BONUS, back_days=45, first_visit=FIRST)
        sat_down(h, "w0", ago(700))
        sat_down(h, "w1", ago(50))
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        # Novak sat down 50 days ago, Omar ordered 215 days ago, Linda two days ago, and one number never
        book_table(h, "Novak", NOVAK, time="21:30")
        book_table(h, "Linda", LINDA, time="21:45")
        wait(h, "Omar", OMAR)
        h.now += 60_000
        wait(h, "New", NOBODYS)
        assert booked(h) == {"Novak": (BONUS, 0), "Linda": (0, 0)}
        assert waiting(h) == {"Omar": (BONUS, 0), "New": (0, FIRST)}
        order(h, "x1", h.now + 1, NOBODYS, "New", GTC, EGGROLL)
        close(h, "x1")
        assert waiting(h) == {"Omar": (BONUS, 0), "New": (0, 0)}
    finally:
        settings.close()
        guests_kept.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, setting, check_guest, schema_migrations")
