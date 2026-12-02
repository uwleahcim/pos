"""The customers from before this POS are guests of the guest list: one list (docs/guest-list.md).

The restaurant had customers before its first order here, and their list can be loaded into the hub
(docs/customer-list.md). A number of theirs that ordered here has its row as ever, and the row counts the
orders from before. A number of theirs with no visit in the year is listed too, with how often it ordered
before and when last. The year's guests of `test_guests` and a list of made-up people beside them."""

from __future__ import annotations

from datetime import date, datetime, timedelta

import pytest

from pos import localtime
from pos.customers_before import Before
from pos.orders.guests import _lean, _only_before, _tagged_row, with_before

from .test_day import EGGROLL, Hub
from .test_guests import LINDA, OMAR, PRIYA, SAM, TESS, TODAY, a_year, ago, guest, guests, one, order
from .test_points import a_year_of_points
from .test_points_by_hand import change

NORA, OTTO, PIA, QUINN, RAY, UMA, VIC = (f"78155501{n}" for n in range(11, 18))
BY = "Customer list"

LIST = [
    # two of the year's guests: Linda since 2005, Sam with nobody knowing since when
    Before(LINDA, "Linda Park", "linda@example.com", "12 Elm St", 118, date(2005, 10, 2), date(2026, 11, 3)),
    Before(SAM, "Samuel Reyes", orders=12, last_day=date(2026, 8, 30)),
    # and five who never ordered here in the year
    Before(NORA, "Nora Quist", orders=38, first_day=date(2012, 3, 9), last_day=date(2026, 10, 12)),
    Before(OTTO, "", orders=4, last_day=date(2026, 10, 30)),
    Before(PIA, "Pia Lund", orders=1, last_day=date(2019, 5, 4)),
    Before(QUINN, "Quinn Abbot"),
    Before(RAY, "Ray Ortiz", orders=7, first_day=date(2020, 1, 5), last_day=date(2025, 9, 1)),
]


def noon(day: date) -> int:
    return int(datetime(day.year, day.month, day.day, 12, tzinfo=localtime.zone()).timestamp() * 1000)


def load(h: Hub, rows: list[Before] = LIST) -> Hub:
    """The list loaded into this hub, as `hubctl customers import` leaves it."""
    h.c.app.state.customers_before.replace(rows, at_ms=5)
    return h


def both() -> Hub:
    """The year's guests, the list, a note that came with it, and Ray's one order here of 400 days ago."""
    h = a_year()
    order(h, "r1", ago(400), RAY, "", EGGROLL)
    h.c.app.state.customers.put(NORA, "NO MSG", by=BY, at_ms=5)
    return load(h)


def from_before(report: dict, phone: str) -> dict:
    return next(row for row in report["before"] if row["phone"] == phone)


# ------------------------------------------------------------------------------- with no order here


def test_a_customer_from_before_with_no_order_here_is_a_guest_of_the_list():
    report = guests(both())
    assert from_before(report, NORA) == {
        "phone": NORA,
        "name": "Nora Quist",
        "note": "NO MSG",
        "since_ms": noon(date(2012, 3, 9)),
        "orders_ever": 38,
        "orders_before": 38,
        "last_before": "2026-10-12",
    }


def test_a_row_says_only_what_it_has_to_say():
    report = guests(both())
    # a name and a number, and nothing ordered that the list knows of
    assert from_before(report, QUINN) == {"phone": QUINN, "name": "Quinn Abbot"}
    # no name; and the website says when they ordered last and not when first: nobody knows since when
    assert from_before(report, OTTO) == {
        "phone": OTTO,
        "since_ms": noon(date(2026, 10, 30)),
        "since_known": False,
        "orders_ever": 4,
        "orders_before": 4,
        "last_before": "2026-10-30",
    }
    # one order: its day is the first too
    pia = from_before(report, PIA)
    assert (pia["since_ms"], pia["last_before"], "since_known" in pia) == (noon(date(2019, 5, 4)), "2019-05-04", False)


def test_they_are_listed_the_one_who_ordered_last_first():
    report = guests(both())
    assert [row["phone"] for row in report["before"]] == [OTTO, NORA, RAY, PIA, QUINN]
    more = [Before("7815550131", "Zoe", orders=2, last_day=date(2026, 10, 12)), Before("7815550130", "abe", orders=1)]
    report = guests(load(both(), LIST + more))
    # the same day: by name, however it is written; no day at all: last
    assert [row.get("name", "") for row in report["before"]] == [
        "",
        "Nora Quist",
        "Zoe",
        "Ray Ortiz",
        "Pia Lund",
        "abe",
        "Quinn Abbot",
    ]


def test_an_order_here_from_before_the_year_is_counted_with_the_ones_from_before():
    ray = from_before(guests(both()), RAY)
    assert (ray["orders_ever"], ray["orders_before"]) == (8, 7)
    assert (ray["since_ms"], ray["last_before"]) == (noon(date(2020, 1, 5)), "2025-09-01")


def test_they_are_in_no_total_and_the_other_guests_are_as_they_were():
    plain, report = guests(a_year()), guests(load(a_year(), LIST[2:]))  # the five with no order here
    assert len(report["before"]) == 5
    assert report["totals"] == plain["totals"] and report["totals"]["guests"] == 5
    assert report["tags"] == plain["tags"] and report["tagged"] == plain["tagged"] == []
    assert plain["before"] == []
    for phone in (OMAR, PRIYA, TESS):
        assert guest(report, phone) == guest(plain, phone)
    assert [row["phone"] for row in report["guests"]] == [row["phone"] for row in plain["guests"]]


# ---------------------------------------------------------------------------------- with orders here


def test_a_guest_of_the_year_who_ordered_before_is_listed_once_with_both_counted():
    plain, report = guests(a_year()), guests(both())
    linda, was = guest(report, LINDA), guest(plain, LINDA)
    assert LINDA not in [row["phone"] for row in report["before"]]
    assert (linda["orders_ever"], linda["orders_before"], linda["last_before"]) == (5 + 118, 118, "2026-11-03")
    assert (linda["since_ms"], linda["since_known"]) == (noon(date(2005, 10, 2)), True)
    # the name of their latest order here, and everything the visits here say, stay
    said = {"orders_ever", "orders_before", "last_before", "since_ms", "since_known"}
    assert {key: value for key, value in linda.items() if key not in said} == {
        key: value for key, value in was.items() if key not in said
    }
    assert (linda["name"], linda["visits"], linda["spent"], linda["regular"]) == ("Linda P.", 5, "109.65", True)


def test_the_lists_name_is_theirs_where_no_order_here_says_one():
    h = load(a_year(), [Before(VIC, "Victor Hale", orders=3, last_day=date(2024, 2, 2))])
    order(h, "v1", ago(3), VIC, "", EGGROLL)
    assert guest(guests(h), VIC)["name"] == "Victor Hale"
    assert one(h, VIC)["guest"]["name"] == "Victor Hale"


def test_nobody_is_new_who_ordered_before_this_pos():
    plain, report = guests(a_year()), guests(both())
    assert guest(plain, SAM)["new"] is True
    sam = guest(report, SAM)
    # 12 orders before, and nobody knows when the first was: not new, and no screen says "since"
    assert (sam["new"], sam["since_known"], sam["orders_ever"]) == (False, False, 14)
    assert sam["since_ms"] == noon(date(2026, 8, 30))
    assert report["totals"]["new"] == plain["totals"]["new"] - 1


@pytest.mark.parametrize(("days", "new"), [(20, True), (29, True), (30, False), (400, False)])
def test_a_first_order_of_the_last_month_is_new_whichever_pos_took_it(days, new):
    first = TODAY - timedelta(days=days)
    h = load(a_year(), [Before(VIC, "Victor Hale", orders=1, last_day=first)])
    order(h, "v1", ago(3), VIC, "Vic", EGGROLL)
    vic = guest(guests(h), VIC)
    assert (vic["new"], vic["since_ms"], vic["since_known"], vic["orders_ever"]) == (new, noon(first), True, 2)


def test_a_first_order_here_older_than_the_lists_stands():
    # the list has them once, last month; they ordered here two months ago: a guest since then
    h = load(a_year(), [Before(VIC, "Victor Hale", orders=1, last_day=TODAY - timedelta(days=20))])
    order(h, "v0", ago(60), VIC, "Vic", EGGROLL)
    order(h, "v1", ago(3), VIC, "Vic", EGGROLL)
    vic = guest(guests(h), VIC)
    assert (vic["since_ms"], vic["new"], vic["orders_ever"], vic["orders_before"]) == (ago(60), False, 3, 1)


# ------------------------------------------------------------------------------ tags, notes, points


def tag(h: Hub, phone: str, *tags: str, name: str = "") -> None:
    answer = h.c.put(f"/reports/guests/{phone}", json={"tags": list(tags), "name": name}, headers=h.manager())
    assert answer.status_code == 200, answer.text


def test_a_tagged_customer_from_before_is_listed_with_the_tagged_and_only_there():
    h = both()
    tag(h, NORA, "VIP")
    report = guests(h)
    assert NORA not in [row["phone"] for row in report["before"]]
    (nora,) = report["tagged"]
    assert (nora["phone"], nora["name"], nora["tags"], nora["note"]) == (NORA, "Nora Quist", ["VIP"], "NO MSG")
    assert (nora["orders_ever"], nora["orders_before"], nora["last_before"]) == (38, 38, "2026-10-12")
    assert (nora["visits"], nora["since_ms"], nora["since_known"]) == (0, noon(date(2012, 3, 9)), True)
    # the name they were tagged by is theirs before the list's
    tag(h, OTTO, "VIP", name="Otto B.")
    assert [row["name"] for row in guests(h)["tagged"]] == ["Nora Quist", "Otto B."]
    # the tag taken off again: a guest of the list still, among the customers from before
    tag(h, NORA)
    report = guests(h)
    assert [row["phone"] for row in report["tagged"]] == [OTTO]
    assert from_before(report, NORA)["name"] == "Nora Quist"


def test_a_note_written_in_the_pos_is_on_their_row():
    h = both()
    answer = h.c.put(f"/reports/guests/{OTTO}", json={"note": "Calls ahead"}, headers=h.manager())
    assert answer.status_code == 200, answer.text
    assert from_before(guests(h), OTTO)["note"] == "Calls ahead"
    assert one(h, OTTO)["note_by"] == "Mike"


def test_a_customer_from_before_is_read_closely_with_no_visit_here():
    h = both()
    nora = one(h, NORA)
    assert nora["guest"] == {
        **_tagged_row(NORA, "Nora Quist", None, "NO MSG", ()),
        "since_ms": noon(date(2012, 3, 9)),
        "since_known": True,
        "orders_ever": 38,
        "orders_before": 38,
        "last_before": "2026-10-12",
    }
    assert (nora["latest"], nora["note_by"]) == ([], BY)
    # a number nobody knows is no guest, as ever
    answer = h.c.get("/reports/guests/7815550199", headers=h.manager())
    assert answer.status_code == 404 and answer.json()["detail"]["error"] == "no_guest"


def test_points_given_by_hand_to_a_customer_from_before_are_theirs_and_counted():
    h = load(a_year_of_points())
    held = guests(h)["totals"]["points"]
    assert change(h, NORA, 50)["guest"]["points"] == 50
    report = guests(h)
    assert from_before(report, NORA)["points"] == 50 and "points" not in from_before(report, OTTO)
    assert report["totals"]["points"] == held + 50


def test_the_list_taken_off_takes_them_out_of_the_guest_list():
    h = both()
    assert len(guests(h)["before"]) == 5
    h.c.app.state.customers_before.replace([], at_ms=9)  # `hubctl customers forget`
    report = guests(h)
    assert report["before"] == [] and "orders_before" not in guest(report, LINDA)
    assert guest(report, SAM)["new"] is True
    assert h.c.get(f"/reports/guests/{NORA}", headers=h.manager()).status_code == 404


# --------------------------------------------------------------------------------------- the row itself


def test_a_number_the_list_does_not_have_keeps_its_row():
    row = _tagged_row(LINDA, "Linda", (3, 77), "", ("VIP",))
    assert with_before(row, None, TODAY) is row


@pytest.mark.parametrize(
    "listed",
    [
        Before(NORA, "Nora Quist", orders=38, first_day=date(2012, 3, 9), last_day=date(2026, 10, 12)),
        Before(NORA, "", orders=4, last_day=date(2026, 10, 30)),
        Before(NORA, "Pia Lund", orders=1, last_day=date(2019, 5, 4)),
        Before(NORA, "Pia Lund", orders=1),
        Before(NORA, "Quinn Abbot"),
        Before(NORA),
        Before(NORA, "A day and no order", last_day=date(2019, 5, 4)),
        Before(NORA, "A first day and no order", first_day=date(2019, 5, 4)),
        Before(NORA, "Fewer than none", orders=-2, last_day=date(2019, 5, 4)),
        Before(NORA, "Many and no day", orders=9),
    ],
)
def test_the_short_way_to_a_row_comes_to_what_the_long_way_does(listed):
    """Nearly every customer from before is known by the list alone, and their row is made the short way."""
    long = _lean(with_before(_tagged_row(listed.phone, "", None, "", ()), listed, TODAY))
    assert _only_before(listed, localtime.noon_ms) == long
