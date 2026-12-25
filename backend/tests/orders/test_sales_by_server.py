"""Sales by server over any days (docs/sales-report.md, "By server").

The sales of a span of days say, for each person a check names as its server, what their checks came to:
the checks and their guests, the dishes on them, what came off, the average check and guest, the sent dishes
voided on their checks and their checks voided whole; and beside it what they rang in themselves, as the
day's report counts its staff. The rows add up to the span's own figures, a check that names nobody is a row
with no name, and the days before say the same people. These tests ring two Mondays through the hub the way
the screens do and read what a manager gets."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

from pos.orders.sales import comparison

from .test_day import BEER, DRAGON, DSN, EGGROLL, PUPU, SODA, SPRING, WINGS, Hub, at
from .test_sales import afresh, sales

AMY, BEN, MIKE = ("Amy", "s1"), ("Ben", "s2"), ("Mike", "s3")


def seat(h: Hub, order_id: str, when: int, whose: tuple[str, str], table: str, guests: int = 2) -> None:
    """A table's check that is this person's: the screen stamps it with whoever opened it or was given it."""
    h.op(
        order_id,
        "create",
        when,
        table=table,
        guests=guests,
        order_type="dine_in",
        server=whose[0],
        server_id=whose[1],
    )


def two_mondays(h: Hub | None = None) -> Hub:
    """Monday the 9th and Monday the 16th of November 2026, read on the 16th at nine in the evening.

    The 9th:
    - b1, Amy's table 2, three guests: two wings and a beer, $24.40, closed.

    The 16th:
    - a1, Amy's table 12, two guests: Amy rings wings and two egg rolls, Ben a beer, $22.45; $2 comes off.
    - a2, Amy's table 7, four guests: an egg roll sent and voided, a dragon roll, $15.95.
    - n1, Ben's table 5, two guests: Ben rings a platter and Mike a spring roll, $20.20.
    - t1, to go, taken by Amy: a platter, $16.95. No guests.
    - w1, to go, from nobody of the staff (the website's): an egg roll, $3.50.
    - v1, Ben's table 9: a soda, and the whole check voided.
    """
    h = h or Hub(now=at(18, day=9))
    seat(h, "b1", at(18, day=9), AMY, "2", guests=3)
    h.ring("b1", "L1", WINGS, at(18, 1, day=9), qty=2)
    h.ring("b1", "L2", BEER, at(18, 2, day=9))
    h.op("b1", "fire", at(18, 3, day=9))
    h.op("b1", "close", at(18, 50, day=9))

    seat(h, "a1", at(17), AMY, "12")
    h.ring("a1", "L1", WINGS, at(17, 5))
    h.ring("a1", "L2", EGGROLL, at(17, 6), qty=2)
    h.ring("a1", "L3", BEER, at(17, 7), by="Ben")
    h.op("a1", "fire", at(17, 8))
    h.op(
        "a1", "discount", at(17, 20), discount_id="D1", reason="loyalty", kind="amount", value="2.00", applied_by="Amy"
    )
    h.op("a1", "close", at(17, 50))
    seat(h, "a2", at(18), AMY, "7", guests=4)
    h.ring("a2", "L1", EGGROLL, at(18, 1))
    h.ring("a2", "L2", DRAGON, at(18, 1))
    h.op("a2", "fire", at(18, 2))
    h.op("a2", "void_line", at(18, 10), line_id="L1", reason="kitchen-error", by="Amy")
    h.op("a2", "close", at(18, 40))
    seat(h, "n1", at(18, 30), BEN, "5")
    h.ring("n1", "L1", PUPU, at(18, 31), by="Ben")
    h.ring("n1", "L2", SPRING, at(18, 32), by="Mike")
    h.op("n1", "fire", at(18, 33))
    h.op("n1", "close", at(19, 20))
    h.to_go("t1", at(19), name="Lee", server=AMY[0], server_id=AMY[1])
    h.ring("t1", "L1", PUPU, at(19, 1))
    h.to_go("w1", at(19, 30), name="Kim")
    h.op("w1", "add_line", at(19, 31), line_id="L1", item="?", qty=1, request={**EGGROLL, "qty": 1})
    seat(h, "v1", at(20), BEN, "9")
    h.ring("v1", "L1", SODA, at(20, 1), by="Ben")
    h.op("v1", "void_order", at(20, 5), reason="rung-in-wrong")
    h.now = at(21)
    return h


def servers(h: Hub, first: str | None = None, last: str | None = None, which: str = "span") -> dict[str, dict]:
    """Each person's row of the sales of these days, by their name ("" for the checks that name nobody)."""
    rows = sales(h, first, last)[which]["servers"]
    assert len({row["name"] for row in rows}) == len(rows), rows
    return {row["name"]: row for row in rows}


def said(row: dict) -> tuple:
    """A row's own figures: checks, guests, the dishes on them, what came off (and how many), net, and the
    average check and guest."""
    return (
        row["checks"],
        row["guests"],
        row["gross"],
        row["discounts"],
        row["discount_count"],
        row["net"],
        row["per_check"],
        row["per_guest"],
    )


def summed(rows: list[dict], *path: str) -> Decimal:
    def figure(row: dict) -> Decimal:
        for name in path:
            row = row[name]
        return Decimal(row)

    return sum((figure(row) for row in rows), Decimal(0))


# --- what a row says ---------------------------------------------------------------------------------------------


def test_each_server_says_what_their_checks_came_to():
    rows = servers(two_mondays())
    # Amy: a1 (22.45 less 2.00), a2 (15.95) and the to-go order she took (16.95); six guests at her tables
    assert said(rows["Amy"]) == (3, 6, "55.35", "2.00", 1, "53.35", "17.78", "6.07")
    assert rows["Amy"]["staff_id"] == "s1"
    # Ben: n1, with the spring roll Mike rang on it; his own check, so his sale
    assert said(rows["Ben"]) == (1, 2, "20.20", "0.00", 0, "20.20", "20.20", "10.10")
    assert rows["Ben"]["staff_id"] == "s2"


def test_the_average_guest_is_of_the_checks_that_say_their_guests():
    amy = servers(two_mondays())["Amy"]
    # a1 and a2 came to 36.40 after what came off, for six guests; the to-go order has no guests and is in
    # the average check, not in the average guest
    assert amy["per_guest"] == "6.07" and amy["per_check"] == "17.78"
    h = two_mondays()
    h.to_go("t2", at(20, 30), name="Cho", server="Ben", server_id="s2")
    h.ring("t2", "L1", PUPU, at(20, 31), by="Ben")
    ben = servers(h)["Ben"]
    assert (ben["checks"], ben["guests"], ben["net"]) == (2, 2, "37.15")
    assert (ben["per_check"], ben["per_guest"]) == ("18.58", "10.10")  # the to-go order moved no guest's average


def test_a_sent_dish_voided_counts_for_whose_check_it_was_and_a_check_voided_whole_for_its_server():
    rows = servers(two_mondays())
    assert rows["Amy"]["voids"] == {"count": 1, "amount": "3.50"}
    assert rows["Amy"]["voided_checks"] == {"count": 0, "amount": "0.00"}
    assert rows["Ben"]["voids"] == {"count": 0, "amount": "0.00"}
    assert rows["Ben"]["voided_checks"] == {"count": 1, "amount": "2.95"}
    # a check voided whole is no sale: it is in nobody's checks, dishes or guests
    assert (rows["Ben"]["checks"], rows["Ben"]["guests"], rows["Ben"]["gross"]) == (1, 2, "20.20")


def test_what_somebody_rang_in_themselves_is_said_beside_it():
    rows = servers(two_mondays())
    # Amy rang wings, two egg rolls, a dragon roll and a platter; the beer on her table was Ben's ring
    assert rows["Amy"]["rang"] == {"count": 5, "amount": "48.85"}
    assert rows["Ben"]["rang"] == {"count": 2, "amount": "23.45"}  # the beer on Amy's table and his platter
    # Mike rang a spring roll on Ben's table and had no check: a row of his own, with no checks
    assert said(rows["Mike"]) == (0, 0, "0.00", "0.00", 0, "0.00", None, None)
    assert rows["Mike"]["rang"] == {"count": 1, "amount": "3.25"} and rows["Mike"]["staff_id"] == "s3"


def test_a_check_that_names_nobody_is_a_row_with_no_name_and_comes_last():
    h = two_mondays()
    listed = sales(h)["span"]["servers"]
    assert [row["name"] for row in listed] == ["Amy", "Ben", "Mike", ""]  # most first; nobody's last
    nobody = listed[-1]
    assert nobody["staff_id"] is None
    assert said(nobody) == (1, 0, "3.50", "0.00", 0, "3.50", "3.50", None)
    assert nobody["rang"] == {"count": 1, "amount": "3.50"}  # and nobody of the staff rang it in


def test_a_check_given_to_somebody_else_is_theirs_whole():
    h = two_mondays()
    h.op("a2", "set_field", at(20, 30), server="Ben", server_id="s2")
    rows = servers(h)
    assert said(rows["Amy"]) == (2, 2, "39.40", "2.00", 1, "37.40", "18.70", "10.23")
    assert said(rows["Ben"]) == (2, 6, "36.15", "0.00", 0, "36.15", "18.08", "6.03")
    # the dish voided on it is on Ben's check now; what each rang in is whoever rang it, as before
    assert rows["Ben"]["voids"] == {"count": 1, "amount": "3.50"} and rows["Amy"]["voids"]["count"] == 0
    assert rows["Amy"]["rang"] == {"count": 5, "amount": "48.85"}


def test_a_server_with_no_id_is_known_by_their_name_and_a_name_is_read_without_its_spaces():
    h = Hub(now=at(17))
    h.op("x1", "create", at(17), table="3", guests=2, order_type="dine_in", server="  Cho   Lee ")
    h.ring("x1", "L1", WINGS, at(17, 1))
    h.op("x2", "create", at(18), table="4", guests=1, order_type="dine_in", server="Cho Lee")
    h.ring("x2", "L1", BEER, at(18, 1))
    h.now = at(21)
    rows = servers(h)
    assert said(rows["Cho Lee"])[:3] == (2, 3, "15.45") and rows["Cho Lee"]["staff_id"] is None


# --- they add up -------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    "days",
    [
        ("2026-11-16", "2026-11-16"),
        ("2026-11-09", "2026-11-09"),
        ("2026-11-09", "2026-11-16"),
        ("2026-11-10", "2026-11-15"),
    ],
)
def test_the_rows_add_up_to_the_sales_of_the_days(days):
    for which in ("span", "before"):
        report = sales(two_mondays(), *days)[which]
        rows = report["servers"]
        assert sum(row["checks"] for row in rows) == report["checks"]
        assert sum(row["guests"] for row in rows) == report["guests"]
        for figure in ("gross", "discounts", "net"):
            assert summed(rows, figure) == Decimal(report["sales"][figure]), (days, which, figure)
        # what everybody rang in is the same dishes, counted the other way
        assert summed(rows, "rang", "amount") == Decimal(report["sales"]["gross"])
        assert sum(row["discount_count"] for row in rows) == sum(row["count"] for row in report["discounts"])


def test_the_voids_add_up_to_the_days_own():
    h = two_mondays()
    report = sales(h, "2026-11-09", "2026-11-16")["span"]
    assert sum(row["voids"]["count"] for row in report["servers"]) == 1
    assert summed(report["servers"], "voids", "amount") == Decimal("3.50")
    assert sum(row["voided_checks"]["count"] for row in report["servers"]) == 1
    assert summed(report["servers"], "voided_checks", "amount") == Decimal("2.95")
    # one day's are the day's report's own
    day, rows = h.report("2026-11-16"), sales(h, "2026-11-16", "2026-11-16")["span"]["servers"]
    for figure in ("voids", "voided_checks"):
        assert sum(row[figure]["count"] for row in rows) == day[figure]["count"] == 1
        assert summed(rows, figure, "amount") == Decimal(day[figure]["amount"])


def test_one_day_says_what_each_rang_in_as_the_days_report_does():
    h = two_mondays()
    for day in ("2026-11-09", "2026-11-16"):
        rang = {
            (row["staff_id"], row["name"]): (row["rang"]["amount"], row["rang"]["count"])
            for row in sales(h, day, day)["span"]["servers"]
            if row["rang"]["count"]
        }
        told = {
            (row["staff_id"] or None, row["name"] or ""): (row["amount"], row["count"])
            for row in h.report(day)["staff"]
        }
        assert rang == told, day


def test_several_days_add_each_person_up_and_the_days_before_say_the_same_people():
    h = two_mondays()
    both = servers(h, "2026-11-09", "2026-11-16")
    assert said(both["Amy"]) == (4, 9, "79.75", "2.00", 1, "77.75", "19.44", "6.76")
    assert both["Amy"]["rang"] == {"count": 8, "amount": "73.25"}
    # the 16th beside the Monday before: Amy had one table of three then, and nobody else had any
    before = servers(h, "2026-11-16", "2026-11-16", "before")
    assert list(before) == ["Amy"]
    assert said(before["Amy"]) == (1, 3, "24.40", "0.00", 0, "24.40", "24.40", "8.13")
    assert before["Amy"]["rang"] == {"count": 3, "amount": "24.40"}


def test_a_void_made_today_on_yesterdays_check_is_in_todays_row_of_its_server():
    h = Hub(now=at(22, day=15))
    seat(h, "y1", at(22, day=15), BEN, "4")
    h.ring("y1", "L1", EGGROLL, at(22, 1, day=15), by="Ben")
    h.ring("y1", "L2", BEER, at(22, 1, day=15), by="Ben")
    h.op("y1", "fire", at(22, 2, day=15))
    h.op("y1", "void_line", at(17), line_id="L1", reason="kitchen-error", by="Ben")  # the next evening
    h.now = at(21)
    today, yesterday = servers(h, "2026-11-16", "2026-11-16"), servers(h, "2026-11-15", "2026-11-15")
    # the 16th: no check of his, and the void that was made that day
    assert said(today["Ben"])[:3] == (0, 0, "0.00") and today["Ben"]["voids"] == {"count": 1, "amount": "3.50"}
    # the 15th: the check, as it stands now, and no void made that day
    assert said(yesterday["Ben"])[:3] == (1, 2, "6.50") and yesterday["Ben"]["voids"]["count"] == 0


# --- who reads it, and what does not move ------------------------------------------------------------------------


def test_only_whoever_may_see_the_reports_reads_it_and_no_screen_is_told():
    h = two_mondays()
    # Amy, a server, signs in at a screen: what she holds does not read the sales, hers or anybody's
    amy = h.c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    for headers in ({}, {"authorization": "Bearer nobody"}, {"authorization": f"Bearer {amy.get('token', 'x')}"}):
        assert h.c.get("/reports/sales", headers=headers).status_code in (401, 403)
    assert h.c.get("/reports/sales", headers=h.manager()).status_code == 200
    # an ordering screen's own reads say nothing of anybody's sales
    for path in ("/orders?hours=24", "/orders/a1", "/orders/a1/check", "/floor"):
        answer = h.c.get(path)
        assert answer.status_code == 200, path
        assert "per_guest" not in answer.text and '"servers"' not in answer.text and '"rang"' not in answer.text, path


def test_reading_it_changes_nothing_and_the_other_figures_are_what_they_were():
    h = two_mondays()
    before = h.store.cursor
    answer = sales(h, "2026-11-09", "2026-11-16")
    assert h.store.cursor == before
    span = answer["span"]
    # the sales themselves, reckoned as ever: five checks of the 16th and one of the 9th
    assert (span["checks"], span["guests"]) == (6, 11)
    assert (span["sales"]["gross"], span["sales"]["discounts"], span["sales"]["net"]) == ("103.45", "2.00", "101.45")
    # the accountant's table and the day's report say nothing of it
    sheet = h.c.get("/reports/sales/sheet", params={"from": "2026-11-09", "to": "2026-11-16"}, headers=h.manager())
    assert sheet.status_code == 200 and "server" not in sheet.text.lower()
    assert "servers" not in h.report("2026-11-16")


def test_it_reads_the_same_reckoned_straight_from_the_orders():
    h = two_mondays()
    week = (date(2026, 11, 10), date(2026, 11, 16))
    answer = sales(h, "2026-11-10", "2026-11-16")
    assert afresh(h, *week)["servers"] == answer["span"]["servers"]
    assert afresh(h, *comparison(*week))["servers"] == answer["before"]["servers"]
    assert [row["name"] for row in answer["before"]["servers"]] == ["Amy"]
    assert sales(h, "2026-11-10", "2026-11-16") == answer  # and a second time, from what the hub remembers


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_servers_are_the_same_from_postgres():
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = two_mondays(Hub(now=at(18, day=9), postgres=DSN))
    try:
        memory = two_mondays()
        for first, last in ((None, None), ("2026-11-09", "2026-11-16"), ("2026-11-09", "2026-11-09")):
            assert sales(h, first, last) == sales(memory, first, last)
        assert said(servers(h)["Amy"]) == (3, 6, "55.35", "2.00", 1, "53.35", "17.78", "6.07")
    finally:
        h.store.close()
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
