"""Points given or taken by hand (docs/points.md, "By hand").

A manager gives a guest points, or takes some away, with a reason and their PIN: for a complaint, for a visit
rung on the wrong number, for a mistake. Every change is kept, under the manager's name, and is never changed
or taken out. Points given count like a check's of that day; points taken come off the oldest first, and no
more than the guest has. A count of points moves and nothing else."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta

import pytest
from fastapi.testclient import TestClient

from pos.identity.lockout import ADDRESS
from pos.orders.points import HAND_MOST, HAND_REASON_MAX, Points, Rule, tally
from pos.point_changes import (
    PgPointChanges,
    PointChange,
    PointChanges,
    ReadOnlyError,
    Refused,
    clean_points,
    clean_reason,
)

from .. import both
from .test_check_guests import NOVAK
from .test_day import DSN, EGGROLL, Hub, at
from .test_guests import GTC, LINDA, OMAR, SAM, TODAY, a_year, ago, guest, guests, one
from .test_points import EVERY, a_year_of_points, another, close, has, looked_up, rules, save
from .test_points_on_bill import bill, on_the_bill, said_of_points
from .test_spend_points import can, lindas, spend, spending

MIKE, AMY = "9999", "1111"
"""A manager's PIN and a server's (`pos.identity.staff`, the demo staff)."""
DAY_MS = 24 * 60 * 60 * 1000

kept_in = both.versions("point_change", hubs={"default_point_changes": (PointChanges, PgPointChanges)})
"""Every test here is run on both versions of the store, and every hub it builds keeps the changes in the
one the test is about (tests/both.py)."""


def ask(h: Hub, phone: str, points: int, reason: str = "Sorry about the cold soup", pin: str = MIKE, **more):
    """A change by hand as the screen sends it: the hub's answer as it came."""
    body = {"points": points, "reason": reason, "pin": pin, "device": "t1", **more}
    return h.c.post(f"/reports/guests/{phone}/points", json=body)


def change(h: Hub, phone: str, points: int, reason: str = "Sorry about the cold soup", **more) -> dict:
    """A manager gives (or takes) so many points: the guest read closely, as the hub answers."""
    answer = ask(h, phone, points, reason, **more)
    assert answer.status_code == 200, answer.text
    return answer.json()


def words(answer) -> str:
    """Why the hub refused, in its sentence."""
    assert answer.status_code == 422, answer.text
    assert answer.json()["detail"]["error"] == "bad_value"
    return answer.json()["detail"]["message"]


def every_change(h: Hub) -> dict:
    answer = h.c.get("/reports/guests/points", headers=h.manager())
    assert answer.status_code == 200, answer.text
    return answer.json()


# --- giving ------------------------------------------------------------------------------------------------------


def test_a_manager_gives_a_guest_points_with_a_reason_and_their_pin():
    h = a_year_of_points()
    assert has(h, LINDA) == 99
    before = guests(h)["totals"]["points"]
    answer = change(h, LINDA, 50, "  Sorry about   the cold soup ")
    # the answer is the guest read closely, as the list has them now
    assert answer["guest"]["points"] == 149 and answer["guest"]["phone"] == LINDA
    assert answer["points_changes"] == [
        {
            "id": answer["points_changes"][0]["id"],
            "phone": LINDA,
            "points": 50,
            "reason": "Sorry about the cold soup",
            "by": "Mike",
            "at_ms": h.now,
            "day": TODAY.isoformat(),
            "until": (TODAY + timedelta(days=364)).isoformat(),  # like a check's of today
            "gone": False,
        }
    ]
    # the list, the guest read closely and the screen that looks a number up all say it
    assert has(h, LINDA) == 149 and one(h, LINDA)["guest"]["points"] == 149
    assert looked_up(h, LINDA)["points"] == 149
    report = guests(h)
    assert report["totals"]["points"] == before + 50
    assert report["points_by_hand"] == {"changes": 1, "given": 50, "taken": 0}
    # nobody else's points moved
    assert has(h, OMAR) == guest(guests(a_year_of_points()), OMAR)["points"]


def test_the_rules_say_what_one_change_is_held_to():
    h = a_year_of_points()
    held = {"most": HAND_MOST, "reason_max": HAND_REASON_MAX}
    assert rules(h)["by_hand"] == held and guests(h)["points"]["by_hand"] == held
    assert (HAND_MOST, HAND_REASON_MAX) == (10_000, 120)
    listed = every_change(h)
    assert (listed["most"], listed["reason_max"], listed["changes"]) == (10_000, 120, [])


def test_nobody_is_given_a_point_where_no_rate_was_ever_set():
    h = a_year()
    h.now = at(21)
    answer = ask(h, LINDA, 50)
    assert answer.status_code == 409, answer.text
    assert answer.json()["detail"]["error"] == "points_off"
    assert "Location, Points" in answer.json()["detail"]["message"]
    assert h.c.app.state.point_changes.of_phone(LINDA) == []
    # where earning was turned off after it was on, the points earned before still count, and so do these
    was = a_year_of_points()
    save(was, per_dollar="0")
    assert change(was, LINDA, 5)["guest"]["points"] == 104


# --- whose it is to do -------------------------------------------------------------------------------------------


def test_it_takes_a_managers_pin_and_no_token_stands_in_for_it():
    h = a_year_of_points()
    # a server's PIN is a PIN, and not a manager's
    refused = ask(h, LINDA, 50, pin=AMY)
    assert refused.status_code == 403, refused.text
    assert refused.json()["detail"] == {"error": "not_allowed", "role": "server", "power": "points"}
    # a PIN nobody has
    assert ask(h, LINDA, 50, pin="0000").status_code == 401
    # a manager's session without their PIN: the call asks for the PIN
    body = {"points": 50, "reason": "Sorry", "device": "t1"}
    assert h.c.post(f"/reports/guests/{LINDA}/points", json=body, headers=h.manager()).status_code == 422
    assert has(h, LINDA) == 99 and every_change(h)["changes"] == []
    # and a manager's PIN with no session at all
    assert change(h, LINDA, 50)["guest"]["points"] == 149


def test_too_many_wrong_pins_lock_the_terminal_for_a_minute():
    h = a_year_of_points()
    for _ in range(5):
        assert ask(h, LINDA, 50, pin="0000").status_code == 401
    locked = ask(h, LINDA, 50)
    assert locked.status_code == 423, locked.text
    assert locked.json()["detail"]["error"] == "locked"
    assert has(h, LINDA) == 99


def test_a_new_device_name_does_not_get_round_the_lock_here_either():
    # the address the tries came from is counted too (tests/identity/test_pin_lockout.py)
    h = a_year_of_points()
    here = TestClient(h.c.app, client=("10.0.0.5", 50_000))
    body = {"points": 50, "reason": "Sorry", "pin": "0000"}
    for i in range(ADDRESS.tries):
        wrong = here.post(f"/reports/guests/{LINDA}/points", json={**body, "device": f"dev-{i // 4}"})
        assert wrong.status_code == 401, wrong.text
    locked = here.post(f"/reports/guests/{LINDA}/points", json={**body, "pin": MIKE, "device": "never-seen"})
    assert locked.status_code == 423, locked.text
    assert locked.json()["detail"] == {"error": "locked", "seconds": 60}
    assert has(h, LINDA) == 99
    # the office's own screen, at another address, makes the change
    there = TestClient(h.c.app, client=("10.0.0.6", 50_000))
    made = there.post(f"/reports/guests/{LINDA}/points", json={**body, "pin": MIKE, "device": "office"})
    assert made.status_code == 200 and has(h, LINDA) == 149


def test_who_holds_the_guest_list_reads_the_changes_and_does_not_make_them():
    h = a_year_of_points()
    powers = {"roles": {"guests": ["host"]}}
    assert h.c.put("/settings/powers", json=powers, headers=h.manager()).status_code == 200
    holly = h.c.post("/admin/session", json={"device": "host", "pin": "3333", "power": "guests"}).json()["token"]
    change(h, LINDA, 50)
    read = h.c.get("/reports/guests/points", headers={"authorization": f"Bearer {holly}"})
    assert read.status_code == 200 and len(read.json()["changes"]) == 1
    assert ask(h, LINDA, 5, pin="3333").status_code == 403  # the host's own PIN makes none
    # and the list of changes is no more open than the guest list
    assert h.c.get("/reports/guests/points").status_code == 401
    amy = h.c.post("/admin/session", json={"device": "t1", "pin": AMY})
    assert amy.status_code == 403


# --- what is refused, in a sentence ------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("body", "said"),
    [
        ({"reason": ""}, "Say why: every change to a guest's points is kept with its reason."),
        ({"reason": "   "}, "Say why: every change to a guest's points is kept with its reason."),
        ({"reason": "x" * 121}, "The reason is 120 letters at most."),
        ({"points": 0}, "Say how many points: a whole number, and not 0."),
        ({"points": 10_001}, "One change gives or takes 10,000 points at most."),
        ({"points": -10_001}, "One change gives or takes 10,000 points at most."),
        ({"id": "x"}, "id is 8 to 80 letters, digits, - or _"),
        ({"id": "has a space in it"}, "id is 8 to 80 letters, digits, - or _"),
    ],
)
def test_a_change_that_is_none_is_refused_in_words_before_any_pin_is_weighed(body, said):
    h = a_year_of_points()
    # with a PIN nobody has: what is asked is weighed first, so a slip of the finger costs no try
    for _ in range(6):
        assert words(ask(h, LINDA, **{"points": 50, "pin": "0000", **body})) == said
    assert has(h, LINDA) == 99
    assert change(h, LINDA, 1)["guest"]["points"] == 100  # and the terminal is not locked


def test_a_number_that_is_none_and_a_number_the_list_does_not_have():
    h = a_year_of_points()
    assert words(ask(h, "12", 50)) == "That is not a phone number."
    nobody = ask(h, "7815559999", 50)
    assert nobody.status_code == 404 and nobody.json()["detail"]["error"] == "no_guest"
    assert h.c.app.state.point_changes.since(0) == []
    # points that are no whole number never reach the hub's own words
    body = {"points": "many", "reason": "x", "pin": MIKE, "device": "t1"}
    assert h.c.post(f"/reports/guests/{LINDA}/points", json=body).status_code == 422


def test_the_reason_is_kept_on_one_line_and_may_be_as_long_as_the_list_shows():
    assert clean_reason("  Rung on \n the wrong   number ") == "Rung on the wrong number"
    assert clean_reason("x" * 120) == "x" * 120
    with pytest.raises(Refused):
        clean_reason(None)
    for bad in (True, 1.5, "5", None, 0):
        with pytest.raises(Refused):
            clean_points(bad)
    assert (clean_points(-1), clean_points(HAND_MOST)) == (-1, HAND_MOST)


# --- taking ------------------------------------------------------------------------------------------------------


def test_points_are_taken_and_no_more_than_the_guest_has():
    h = a_year_of_points()
    taken = change(h, LINDA, -40, "Rung on the wrong number")
    assert taken["guest"]["points"] == 59 and has(h, LINDA) == 59
    made = taken["points_changes"][0]
    assert (made["points"], made["reason"], made["until"], made["gone"]) == (
        -40,
        "Rung on the wrong number",
        None,
        False,
    )
    assert words(ask(h, LINDA, -60)) == "Linda P. has 59 points: no more than that can be taken."
    assert has(h, LINDA) == 59
    assert change(h, LINDA, -58)["guest"]["points"] == 1
    assert words(ask(h, LINDA, -2)) == "Linda P. has 1 point: no more than that can be taken."
    assert change(h, LINDA, -1)["guest"]["points"] == 0
    assert words(ask(h, LINDA, -1)) == "Linda P. has no points to take."
    assert guests(h)["points_by_hand"] == {"changes": 3, "given": 0, "taken": 99}


def test_points_taken_come_off_the_ones_that_run_out_first():
    h = a_year_of_points()
    first = one(h, LINDA)["points_next"]
    assert first["points"] < 99
    change(h, LINDA, -(first["points"] - 1), "Rung on the wrong number")
    after = one(h, LINDA)["points_next"]
    assert after == {"points": 1, "until": first["until"]}  # one of the oldest is left
    change(h, LINDA, -1, "Rung on the wrong number")
    later = one(h, LINDA)["points_next"]
    assert later["until"] > first["until"]  # the next oldest are the ones that run out first now


def test_points_taken_are_not_points_the_guest_spent():
    h = a_year_of_points()
    change(h, LINDA, -40, "Rung on the wrong number")
    row = guest(guests(h), LINDA)
    assert (row["points"], row["points_spent"]) == (59, 0)
    assert guests(h)["totals"]["points_spent"] == 0
    assert all(visit["points_spent"] == 0 for visit in one(h, LINDA)["latest"])


def test_a_mistake_is_put_right_by_the_opposite_change_and_both_are_kept():
    h = a_year_of_points()
    change(h, LINDA, 500, "Sorry about the cold soup")
    h.now += 60_000
    change(h, LINDA, -450, "Meant 50, not 500")
    assert has(h, LINDA) == 149
    made = one(h, LINDA)["points_changes"]
    assert [(row["points"], row["reason"]) for row in made] == [
        (-450, "Meant 50, not 500"),
        (500, "Sorry about the cold soup"),
    ]
    # nothing changes or takes out a change
    for call in (h.c.put, h.c.delete, h.c.patch):
        assert call(f"/reports/guests/points/{made[0]['id']}", headers=h.manager()).status_code in (404, 405)
        assert call(f"/reports/guests/{LINDA}/points", headers=h.manager()).status_code == 405
    assert len(every_change(h)["changes"]) == 2


# --- points given are points -------------------------------------------------------------------------------------


def test_points_given_are_spent_like_any_others():
    h = spending()
    lindas(h)
    assert can(h, "w-1")["points"] == 99
    change(h, LINDA, 50)
    assert can(h, "w-1")["points"] == 149
    spend(h, "w-1", 120)  # more than her checks earned her
    assert has(h, LINDA) == 29
    assert guest(guests(h), LINDA)["points_spent"] == 120
    # and what is being spent on an open check cannot be taken from under it
    assert words(ask(h, LINDA, -30)) == "Linda has 29 points: no more than that can be taken."


def test_points_given_last_as_long_as_a_checks_and_then_count_no_more():
    h = a_year_of_points(days=30)
    was = has(h, LINDA)
    given = change(h, LINDA, 50)["points_changes"][0]
    assert given["until"] == (TODAY + timedelta(days=29)).isoformat() and has(h, LINDA) == was + 50
    h.now += 29 * DAY_MS
    assert has(h, LINDA) == 50  # the last day they count: her checks' points are gone by now
    assert one(h, LINDA)["points_next"] == {"points": 50, "until": given["until"]}
    h.now += DAY_MS
    assert has(h, LINDA) == 0
    kept = one(h, LINDA)["points_changes"][0]
    assert (kept["points"], kept["gone"]) == (50, True)  # the change is still said, and that it counts no more
    assert looked_up(h, LINDA)["points"] == 0


def test_the_bill_says_the_points_a_manager_gave():
    h = spending()
    lindas(h)
    on_the_bill(h)
    change(h, LINDA, 50)
    assert said_of_points(bill(h))[:2] == ["Linda has 149 points", "worth $14.90 off a check"]


def test_a_guest_who_only_carries_a_tag_can_be_given_points_too():
    h = a_year_of_points()
    tagged = h.c.put(f"/reports/guests/{NOVAK}", json={"tags": ["VIP"], "name": "Novak"}, headers=h.manager())
    assert tagged.status_code == 200, tagged.text
    before = guests(h)["totals"]["points"]
    answer = change(h, NOVAK, 30, "Welcome")
    assert (answer["guest"]["visits"], answer["guest"]["points"]) == (0, 30)
    assert answer["points_next"] == {"points": 30, "until": (TODAY + timedelta(days=364)).isoformat()}
    report = guests(h)
    row = next(row for row in report["tagged"] if row["phone"] == NOVAK)
    assert row["points"] == 30 and report["totals"]["points"] == before + 30
    assert looked_up(h, NOVAK)["points"] == 30
    assert change(h, NOVAK, -30, "Asked to be left out")["guest"]["points"] == 0


# --- the list of every change ------------------------------------------------------------------------------------


def test_every_change_is_in_one_list_the_newest_first():
    h = a_year_of_points()
    change(h, LINDA, 50, "Sorry about the cold soup")
    h.now += 60_000
    change(h, SAM, 10, "Birthday")
    h.now += 60_000
    change(h, LINDA, -20, "Rung on the wrong number")
    listed = every_change(h)
    assert [(row["phone"], row["points"], row["reason"], row["by"]) for row in listed["changes"]] == [
        (LINDA, -20, "Rung on the wrong number", "Mike"),
        (SAM, 10, "Birthday", "Mike"),
        (LINDA, 50, "Sorry about the cold soup", "Mike"),
    ]
    assert (listed["given"], listed["taken"], listed["more"]) == (60, 20, False)
    assert (listed["first"], listed["last"]) == ((TODAY - timedelta(days=364)).isoformat(), TODAY.isoformat())
    assert all(row["day"] == TODAY.isoformat() and row["at_ms"] <= h.now for row in listed["changes"])
    # a year on, the list reads its own year: the changes are kept and no longer read
    h.now += 366 * DAY_MS
    assert every_change(h)["changes"] == [] and len(h.c.app.state.point_changes.since(0)) == 3
    assert guests(h)["points_by_hand"] == {"changes": 0, "given": 0, "taken": 0}


def test_a_change_sent_twice_is_made_once():
    h = a_year_of_points()
    first = change(h, LINDA, 50, id="hand-0001-abcdef")
    again = change(h, LINDA, 50, id="hand-0001-abcdef")  # the screen heard no answer and sent it again
    assert first["guest"]["points"] == again["guest"]["points"] == 149
    assert [row["id"] for row in every_change(h)["changes"]] == ["hand-0001-abcdef"]
    # one with a name of its own is another change
    assert change(h, LINDA, 50, id="hand-0002-abcdef")["guest"]["points"] == 199
    # a change the screen did not name is named by the hub
    named = change(h, LINDA, 1)["points_changes"][0]["id"]
    assert len(named) == 32 and named != "hand-0002-abcdef"


def test_a_change_is_read_and_written_under_the_lock_a_spend_holds():
    """A change by hand and a spend at a table cannot both count on the same points: the guest is read and
    the change written while the hub holds the lock it spends points under."""
    h = a_year_of_points()
    state = h.c.app.state
    held: list[bool] = []
    put = state.point_changes.put

    def watched(made: PointChange) -> bool:
        held.append(state.spending.locked())
        return put(made)

    state.point_changes.put = watched
    change(h, LINDA, -40, "Rung on the wrong number")
    assert held == [True]
    # and it is let go: after a change, and after one that was refused
    assert not state.spending.locked()
    assert ask(h, LINDA, -500).status_code == 422
    assert not state.spending.locked()
    assert has(h, LINDA) == 59


def test_the_screens_that_show_a_seated_guests_points_are_told_to_read_again():
    h = a_year_of_points()
    told: list[str] = []
    h.c.app.state.feed.changed = told.append
    change(h, LINDA, 50)
    assert told == ["reservations", "waitlist"]
    told.clear()
    ask(h, LINDA, -500)
    assert told == []  # a change that was refused changed nothing


def test_a_standby_hub_sends_the_screen_to_the_next_address():
    h = a_year_of_points()

    class Standby(PointChanges):
        def put(self, change: PointChange) -> bool:
            raise ReadOnlyError("this database is a standby")

    h.c.app.state.point_changes = Standby()
    answer = ask(h, LINDA, 50)
    assert answer.status_code == 503 and answer.json()["detail"] == {"error": "read_only"}


# --- no figure moves ---------------------------------------------------------------------------------------------


def test_a_count_of_points_moves_and_nothing_else():
    h = spending()
    lindas(h)

    def figures() -> tuple:
        row = {**guest(guests(h), LINDA), "points": None}
        return (h.check("w-1"), row, h.report(), h.c.get("/orders/w-1").json())

    before = figures()
    change(h, LINDA, 50)
    change(h, LINDA, -20, "Rung on the wrong number")
    assert figures() == before
    assert has(h, LINDA) == 129


# --- the count, reckoned -----------------------------------------------------------------------------------------


@dataclass
class Made:
    """A change by hand as `tally` reads it."""

    day: date
    points: int


@dataclass
class Earned:
    """A closed check of one guest, as `tally` reads a visit."""

    day: date
    net: object
    phone: str = LINDA
    paid: bool = True
    closed: bool = True
    waits: bool = False
    catering: bool = False
    kind: str = "takeout"
    alcohol: object = 0
    spent: int = 0
    spender: str = ""


def test_the_count_reckons_changes_beside_the_checks():
    from decimal import Decimal

    today = date(2026, 11, 16)
    held = Points((Rule(date(2026, 1, 1), Decimal(1)),), 30)
    old = Earned(today - timedelta(days=20), Decimal("40.00"))
    new = Earned(today - timedelta(days=2), Decimal("10.00"))

    def count(*changes: Made, visits=(old, new)) -> tuple[int, int, dict | None]:
        got = tally(visits, held, today, changes)
        return got.points, got.spent, got.next()

    assert count() == (50, 0, {"points": 40, "until": (today + timedelta(days=9)).isoformat()})
    # given: like a check's of that day
    assert count(Made(today, 25))[0] == 75
    assert count(Made(today - timedelta(days=29), 25))[2] == {"points": 25, "until": today.isoformat()}
    assert count(Made(today - timedelta(days=30), 25))[0] == 50  # older than they last
    # taken: the oldest first, and never spent
    assert count(Made(today, -45)) == (5, 0, {"points": 5, "until": (today + timedelta(days=27)).isoformat()})
    # taken on a day before the check that earned: those points were not there to take, and are let go
    assert count(Made(today - timedelta(days=10), -45))[0] == 10
    # more than there was is let go: a count is never below nothing
    assert count(Made(today, -500))[0] == 0
    # given and taken the same day, in either order
    assert count(Made(today, 25), Made(today, -70))[0] == count(Made(today, -70), Made(today, 25))[0] == 5
    # spent on a check and taken by hand, apart
    spender = Earned(today, Decimal("0.00"), spent=20, spender=LINDA)
    assert count(Made(today, -10), visits=(old, new, spender))[:2] == (20, 20)
    # with no check at all
    assert count(Made(today, 30), visits=())[0] == 30


def test_what_is_kept_is_kept_in_the_order_it_was_made_and_once():
    kept = both.store(PointChanges, PgPointChanges)
    one_ = PointChange("c-0000001", LINDA, 50, "Sorry", "Mike", "s3", 1_000)
    assert kept.put(one_) is True and kept.put(one_) is False
    assert kept.put(PointChange("c-0000002", OMAR, -5, "Mistake", "Mike", "s3", 2_000)) is True
    assert kept.put(PointChange("c-0000003", LINDA, -5, "Mistake", "Mike", "s3", 3_000)) is True
    assert [change.change_id for change in kept.of_phone(LINDA)] == ["c-0000001", "c-0000003"]
    assert [change.change_id for change in kept.since(2_000)] == ["c-0000002", "c-0000003"]
    assert kept.get("c-0000002").points == -5 and kept.get("c-9999999") is None
    assert one_.as_json()["id"] == "c-0000001" and "by_id" not in one_.as_json()


# --- PostgreSQL --------------------------------------------------------------------------------------------------


@both.only("postgres")
def test_changes_are_kept_in_postgres_and_are_there_when_the_hub_starts_again():
    import psycopg

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, point_change, schema_migrations")
    h = Hub(now=ago(500), postgres=DSN)
    kept = PgPointChanges(DSN)
    try:
        h.c.app.state.point_changes = kept
        save(h, per_dollar="1")
        a_year(h)
        h.now = at(20)
        close(h, *EVERY)
        h.now = at(21)
        assert change(h, LINDA, 50, id="hand-0001-abcdef")["guest"]["points"] == 149
        assert change(h, LINDA, 50, id="hand-0001-abcdef")["guest"]["points"] == 149  # sent twice: made once
        h.now += 60_000
        assert change(h, LINDA, -20, "Rung on the wrong number")["guest"]["points"] == 129
        assert words(ask(h, LINDA, -130)) == "Linda P. has 129 points: no more than that can be taken."
        again = PgPointChanges(DSN)  # the hub starts again: the changes are there
        try:
            assert [(made.points, made.reason, made.by) for made in again.of_phone(LINDA)] == [
                (50, "Sorry about the cold soup", "Mike"),
                (-20, "Rung on the wrong number", "Mike"),
            ]
            assert again.get("hand-0001-abcdef").at_ms == at(21) and again.since(at(21) + 1)[0].points == -20
            assert again.put(again.get("hand-0001-abcdef")) is False
        finally:
            again.close()
        # a hub that took over from one that ran before changes were kept makes the table when it first writes
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE point_change, schema_migrations")
        assert kept.of_phone(LINDA) == [] and has(h, LINDA) == 99
        assert change(h, LINDA, 5)["guest"]["points"] == 104
        assert [row["points"] for row in every_change(h)["changes"]] == [5]
    finally:
        kept.close()
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, point_change, schema_migrations")


def test_another_order_of_hers_earns_on_top_of_what_she_was_given():
    h = a_year_of_points()
    change(h, LINDA, 50)
    another(h, "l9", at(21) + 1_000, GTC, (EGGROLL, 2))  # 20.95: 20 points once it is closed
    assert has(h, LINDA) == 149
    close(h, "l9")
    assert has(h, LINDA) == 169
