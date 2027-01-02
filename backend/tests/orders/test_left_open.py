"""Orders nobody ever closed (docs/left-open.md).

A hub held hundreds of online orders of the weeks before, all of them open: they come in by themselves, and nobody
had closed one. Every list on every screen held all of them. Rung up on a practice hub (2,013 orders of 33 days) the
chip over the list said "Cooking 2001", Orders ahead began a month back, and each change of one order made every
screen read four megabytes again.

So an open check nobody touched for three days of service, and that is for none of them, is **left open**: a list
that asks for the recent checks holds none of those and says how many they are; `GET /orders/left-open` lists them;
and a manager closes them in one go. The evenings here are those of November 2026, as tests/orders/test_day.py has
them: it is nine in the evening on Monday the 16th, so the three days are Saturday, Sunday and Monday.
"""

from __future__ import annotations

from typing import Any

import pytest

from pos.api.shipday import deliveries_on_pos
from pos.sync.hlc import HLC
from pos.sync.oplog import Op
from pos.sync.pgstore import ReadOnlyError

from .test_day import BEER, DSN, PUPU, WINGS, Hub, at, money
from .test_drivers import WEI
from .test_points import LINDA, earned
from .test_points import save as save_points
from .test_runs import bag, leaves, runs

NOW = at(21)
FRIDAY = at(20, day=13)


@pytest.fixture(params=["memory", "postgres"])
def h(request) -> Hub:
    if request.param == "memory":
        return Hub(now=at(12, day=1))
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    return Hub(now=at(12, day=1), postgres=DSN)


def web(h: Hub, order_id: str, when: int, name: str = "Lee", *, paid: bool = False, dish: dict = WINGS, **more) -> None:
    """An order of the website's, as it comes in by itself: sent to the kitchen, and paid there or not."""
    h.op(order_id, "create", when, order_type="takeout", channel="online", stage="new", customer_name=name, **more)
    h.ring(order_id, "L1", dish, when + 1)
    h.op(order_id, "fire", when + 2)
    if paid:
        h.op(
            order_id,
            "pay",
            when + 3,
            payment_id=f"{order_id}:paid",
            method="elsewhere",
            amount=h.check(order_id)["total"],
            note="Paid online",
        )


def listed(h: Hub, ask: str = "status=open&brief=true&recent=true") -> dict[str, Any]:
    answer = h.c.get(f"/orders?{ask}")
    assert answer.status_code == 200, answer.text
    return answer.json()


def ids(answer: dict[str, Any]) -> set[str]:
    return {order["order_id"] for order in answer["orders"]}


# --- which checks those are -------------------------------------------------------------------------------


def test_a_list_of_the_recent_checks_leaves_out_what_was_left_open_and_says_how_many(h: Hub):
    web(h, "friday", FRIDAY)
    web(h, "friday-night", at(3, 59, day=14))  # before four in the morning: still Friday's service
    web(h, "saturday", at(4, 0, day=14))
    h.table("sunday", at(19, day=15))
    web(h, "today", at(18))
    h.now = NOW
    answer = listed(h)
    assert ids(answer) == {"saturday", "sunday", "today"}
    assert answer["left_open"] == 2


def test_a_list_that_does_not_ask_holds_them_all_as_it_did(h: Hub):
    web(h, "friday", FRIDAY)
    web(h, "today", at(18))
    h.now = NOW
    answer = listed(h, "status=open&brief=true")
    assert ids(answer) == {"friday", "today"}
    assert "left_open" not in answer


def test_a_tab_somebody_rang_on_yesterday_is_no_check_that_was_left_open(h: Hub):
    h.op("tab", "create", at(20, day=2), order_type="dine_in", tab=True, customer_name="Linda")
    h.ring("tab", "L1", BEER, at(20, 1, day=2))
    h.now = at(21, day=6)
    assert listed(h)["left_open"] == 1
    h.ring("tab", "L2", BEER, at(20, day=15))
    h.now = NOW
    assert ids(listed(h)) == {"tab"}
    assert listed(h)["left_open"] == 0


def test_an_order_for_a_day_to_come_is_none_however_long_ago_it_was_rung(h: Hub):
    for order_id, day in (("saturday-week", 21), ("tonight", 16), ("two-days-ago", 14), ("last-friday", 13)):
        web(h, order_id, at(12, day=2), promised_at=at(18, day=day), for_later=True)
    h.now = NOW
    answer = listed(h)
    assert ids(answer) == {"saturday-week", "tonight", "two-days-ago"}
    assert answer["left_open"] == 1


def test_the_days_go_by_and_with_them_what_was_left_open(h: Hub):
    """Nothing is written for it: the same order is on the list one morning and left open the next."""
    web(h, "saturday", at(20, day=14))
    h.now = at(3, 59, day=17)
    assert listed(h)["left_open"] == 0
    h.now = at(4, 0, day=17)
    assert (ids(listed(h)), listed(h)["left_open"]) == (set(), 1)


def test_with_the_closed_checks_shown_the_recent_ones_are_closed_or_open(h: Hub):
    web(h, "friday", FRIDAY)
    web(h, "open", at(18))
    web(h, "closed", at(19), paid=True)
    h.op("closed", "close", at(19, 30), nothing_due=True)
    h.now = NOW
    answer = listed(h, "hours=24&brief=true&recent=true")
    assert (ids(answer), answer["left_open"]) == ({"open", "closed"}, 1)


def test_a_day_that_is_picked_holds_that_days_checks_whatever_was_left_open(h: Hub):
    web(h, "friday", FRIDAY)
    h.now = NOW
    answer = listed(h, "day=2026-11-13&brief=true&recent=true")
    assert ids(answer) == {"friday"}
    assert "left_open" not in answer


def test_orders_ahead_begins_with_these_days_and_says_how_many_were_left_open(h: Hub):
    web(h, "last-friday", at(12, day=2), promised_at=at(18, day=13), for_later=True)
    web(h, "sunday", at(12, day=2), promised_at=at(18, day=15), for_later=True)
    web(h, "saturday", at(12, day=2), promised_at=at(12, day=21), for_later=True)
    web(h, "friday", FRIDAY)
    h.now = NOW
    answer = h.c.get("/orders/ahead?recent=true").json()
    assert [(day["day"], [row["order_id"] for row in day["orders"]]) for day in answer["days"]] == [
        ("2026-11-15", ["sunday"]),
        ("2026-11-21", ["saturday"]),
    ]
    assert answer["left_open"] == 2  # as many as the list of checks says: both lead to the same screen
    everything = h.c.get("/orders/ahead").json()
    assert [day["day"] for day in everything["days"]] == ["2026-11-13", "2026-11-15", "2026-11-21"]
    assert "left_open" not in everything


def test_the_list_of_a_screen_that_asks_and_of_one_that_does_not_are_two_lists(h: Hub):
    """The hub keeps the last answer to each list (docs/finding-checks.md, "Late on a busy day"): the one is never
    handed out for the other, and each says when it changed."""
    web(h, "friday", FRIDAY)
    web(h, "today", at(18))
    h.now = NOW
    for _ in range(2):
        assert ids(listed(h)) == {"today"}
        assert ids(listed(h, "status=open&brief=true")) == {"friday", "today"}
    tag = h.c.get("/orders?status=open&brief=true&recent=true").headers["etag"]
    same = h.c.get("/orders?status=open&brief=true&recent=true", headers={"if-none-match": tag})
    assert same.status_code == 304
    h.now = at(4, day=19)  # nobody touched a thing: a day went by, and today's order is left open too
    later = h.c.get("/orders?status=open&brief=true&recent=true", headers={"if-none-match": tag})
    assert (later.status_code, later.json()["left_open"], later.json()["orders"]) == (200, 2, [])


def test_what_is_kept_out_of_the_list_is_not_even_read(h: Hub, monkeypatch):
    """The point of it: with 2,000 orders left open, a list of tonight's 40 costs what 40 cost."""
    for n in range(5):
        web(h, f"old{n}", FRIDAY + n * 1000)
    web(h, "today", at(18))
    h.now = NOW
    read: list[str] = []
    views = h.store.views
    monkeypatch.setattr(h.store, "views", lambda entries: read.extend(e.order_id for e in entries) or views(entries))
    listed(h)
    assert read == ["today"]
    read.clear()
    h.c.get("/orders/ahead?recent=true")
    assert "old0" not in read


# --- the floor map ----------------------------------------------------------------------------------------


def test_the_floor_map_adds_up_the_checks_of_its_tables_and_no_others(h: Hub, monkeypatch):
    """It reckoned every open check for the totals on the tables, the 2,000 online orders too: 0.2 s of the hub's
    one processor at each change, for a map with nobody on it."""
    import pos.api.floor as floor

    h.table("t1", at(18), table="12")
    h.ring("t1", "L1", PUPU, at(18, 1))
    web(h, "today", at(18, 5))
    web(h, "friday", FRIDAY)
    h.op("tab", "create", at(18, 10), order_type="dine_in", tab=True, customer_name="Linda")
    h.now = NOW
    reckoned: list[str] = []
    check_for = floor.check_for
    monkeypatch.setattr(floor, "check_for", lambda s, *rest: reckoned.append(s.order_id) or check_for(s, *rest))
    status = h.c.get("/floor").json()["status"]
    assert [(check["order_id"], check["total"]) for check in status["12"]] == [("t1", h.check("t1")["total"])]
    assert reckoned == ["t1"]


# --- the kitchen ------------------------------------------------------------------------------------------


def test_the_kitchen_does_not_read_what_was_left_open(h: Hub, monkeypatch):
    """A ticket leaves a kitchen screen by itself after four hours, so an order of last week has none there; its
    log was read all the same, at every change, for every screen in the kitchen."""
    web(h, "friday", FRIDAY)
    web(h, "today", at(20, 55))
    h.now = NOW
    everything = h.c.get("/kitchen/pass").json()["tickets"]
    read: list[str] = []
    views = h.store.views
    monkeypatch.setattr(h.store, "views", lambda entries: read.extend(e.order_id for e in entries) or views(entries))
    h.now += 1
    assert [ticket["order_id"] for ticket in h.c.get("/kitchen/pass").json()["tickets"]] == ["today"]
    assert [ticket["order_id"] for ticket in everything] == ["today"]
    assert read == ["today"]


# --- the screen that lists them ---------------------------------------------------------------------------


def older(h: Hub) -> dict[str, Any]:
    answer = h.c.get("/orders/left-open")
    assert answer.status_code == 200, answer.text
    return answer.json()


def two_weeks(h: Hub) -> Hub:
    """Two orders of Tuesday the 10th, one of them paid on the website; on Friday a table, a tab and an order whose
    dish nobody sent; and tonight's."""
    web(h, "tue-paid", at(18, day=10), "Ann", paid=True)
    web(h, "tue-owes", at(19, day=10), "Bo", dish=PUPU)
    h.op("fri-table", "create", at(19, day=13), table="12", order_type="dine_in", server="Ben", server_id="s2")
    h.ring("fri-table", "L1", BEER, at(19, 1, day=13))
    h.op("fri-tab", "create", at(20, day=13), order_type="dine_in", tab=True, customer_name="Linda")
    h.ring("fri-tab", "L1", BEER, at(20, 1, day=13))
    h.to_go("fri-later", at(12, day=1), "Cy", promised_at=at(18, day=13), for_later=True)
    h.ring("fri-later", "L1", WINGS, at(12, 1, day=1))
    web(h, "tonight", at(20))
    h.now = NOW
    return h


def test_the_older_ones_are_listed_by_day_with_what_is_owed_on_them(h: Hub):
    answer = older(two_weeks(h))
    assert answer["since"] == "2026-11-14"  # the first of the three days the lists hold
    assert [(day["day"], day["count"], day["unpaid"]) for day in answer["days"]] == [
        ("2026-11-13", 3, 3),  # the order for Friday the 13th stands there, not on the 1st when it was rung
        ("2026-11-10", 2, 1),
    ]
    friday, tuesday = answer["days"]
    assert [row["order_id"] for row in friday["orders"]] == ["fri-later", "fri-table", "fri-tab"]
    assert [row["order_id"] for row in tuesday["orders"]] == ["tue-paid", "tue-owes"]
    assert tuesday["due"] == h.check("tue-owes")["due"]
    assert (answer["count"], answer["unpaid"]) == (5, 4)
    owed = [money(h.check(name)["due"]) for name in ("tue-owes", "fri-table", "fri-tab", "fri-later")]
    assert money(answer["due"]) == sum(owed)


def test_each_is_named_as_the_days_report_names_an_open_check(h: Hub):
    days = older(two_weeks(h))["days"]
    rows = {row["order_id"]: row for day in days for row in day["orders"]}
    assert (rows["fri-table"]["table"], rows["fri-table"]["server"]) == ("12", "Ben")
    assert (rows["fri-tab"]["tab"], rows["fri-tab"]["customer_name"]) == (True, "Linda")
    assert (rows["fri-later"]["unsent"], rows["fri-later"]["customer_name"]) == (1, "Cy")
    assert (rows["tue-paid"]["due"], rows["tue-owes"]["unsent"]) == ("0.00", 0)
    report = {row["order_id"]: row for row in h.report()["earlier"]}
    for order_id, row in rows.items():
        assert row == {key: value for key, value in report[order_id].items() if key != "day"}


def test_with_none_left_open_the_answer_is_an_empty_list(h: Hub):
    web(h, "tonight", at(20))
    h.now = NOW
    assert older(h) == {"since": "2026-11-14", "count": 0, "unpaid": 0, "due": "0.00", "days": []}


# --- the day's report, and Today --------------------------------------------------------------------------


def said(h: Hub, path: str) -> dict[str, Any]:
    answer = h.c.get(path, headers=h.manager())
    assert answer.status_code == 200, answer.text
    return answer.json()


def with_sundays_table(h: Hub) -> Hub:
    two_weeks(h)
    h.table("sunday", at(19, day=15))
    h.ring("sunday", "L1", WINGS, at(19, 1, day=15))
    h.now = NOW
    return h


def test_the_days_report_names_the_checks_of_these_days_and_counts_the_older_ones(h: Hub, monkeypatch):
    """With nobody closing the website's orders, "Open from earlier days" was all of them: 2,662 rows on a practice
    hub, the oldest of a month ago at the top, and none of the ones to see to that night in sight."""
    with_sundays_table(h)
    everything = said(h, "/reports/day")
    assert (len(everything["earlier"]), "left_open" in everything) == (6, False)  # a screen from before: as it was
    read: list[str] = []
    views = h.store.views
    monkeypatch.setattr(h.store, "views", lambda entries: read.extend(e.order_id for e in entries) or views(entries))
    report = said(h, "/reports/day?recent=true")
    assert [row["order_id"] for row in report["earlier"]] == ["sunday"]
    assert report["left_open"] == 5
    assert set(read) == {"sunday", "tonight"}  # and what it leaves out is not even read
    assert (report["unsent"], everything["unsent"]) == (1, 4)  # the dishes to send are those of the checks it names
    for name in set(everything) - {"earlier", "unsent"}:
        assert report[name] == everything[name], name  # no figure of the day hangs on them


def test_the_report_of_a_day_gone_by_names_its_own_open_checks_however_old(h: Hub):
    with_sundays_table(h)
    report = said(h, "/reports/day?day=2026-11-13&recent=true")
    assert {row["order_id"] for row in report["open"]} == {"fri-table", "fri-tab", "fri-later"}
    assert report == said(h, "/reports/day?day=2026-11-13")  # which older ones are open now is no part of it


def test_today_adds_up_the_checks_of_these_days_and_counts_the_older_ones(h: Hub):
    with_sundays_table(h)
    today = said(h, "/reports/today?recent=true")
    owed = [money(h.check(name)["due"]) for name in ("sunday", "tonight")]
    assert (today["open"]["count"], money(today["open"]["due"])) == (2, sum(owed))
    assert ([row["order_id"] for row in today["day"]["earlier"]], today["day"]["left_open"]) == (["sunday"], 5)
    everything = said(h, "/reports/today")
    assert (everything["open"]["count"], "left_open" in everything["day"]) == (7, False)


# --- a manager closes them in one go ----------------------------------------------------------------------


def pin(h: Hub, code: str = "9999", order_id: str = "left-open") -> str:
    asked = {"device": "t1", "pin": code, "purpose": "void", "order_id": order_id}
    answer = h.c.post("/approvals", json=asked)
    assert answer.status_code == 200, answer.text
    return answer.json()["approval"]


def close_them(h: Hub, *, status: int = 200, **asked: Any) -> dict[str, Any]:
    answer = h.c.post("/orders/left-open/close", json=asked)
    assert answer.status_code == status, answer.text
    return answer.json()


def closes(h: Hub, order_id: str) -> list[dict[str, Any]]:
    return [op.data for op in h.store.for_order(order_id) if op.kind == "close"]


def test_a_manager_closes_all_of_them_with_one_pin(h: Hub):
    two_weeks(h)
    owed = h.check("tue-owes")["due"]
    assert close_them(h, approval=pin(h)) == {"closed": 5, "left": 0}
    assert older(h)["count"] == 0
    assert ids(listed(h, "status=open&brief=true")) == {"tonight"}
    assert h.c.get("/floor").json()["status"] == {}
    # one that owed money says how much, that it was left open, and who approved it, as any other closed unpaid
    (said,) = closes(h, "tue-owes")
    assert (said["owed"], said["reason"], said["reason_name"]) == (owed, "left_open", "Left open")
    assert said["approved_by"] == {"staff_id": "s3", "name": "Mike"} and said["by"] == "Mike"
    # and one that was paid is closed and says nothing of money
    (paid,) = closes(h, "tue-paid")
    assert paid["by"] == "Mike" and paid.keys().isdisjoint({"owed", "reason", "approved_by"})


def test_no_sale_and_no_payment_moves_by_it(h: Hub):
    """They are closed, never voided: each stays in the report of its own day, sold for what it was sold for, and
    what nobody paid stands there as owed."""
    two_weeks(h)
    before = {day: h.report(day) for day in ("2026-11-10", "2026-11-13", "2026-11-16")}
    close_them(h, approval=pin(h))
    for day, was in before.items():
        now = h.report(day)
        for part in ("sales", "money", "kinds", "staff", "menus", "voids", "voided_checks", "checks", "guests"):
            assert now[part] == was[part], (day, part)
    tuesday = h.report("2026-11-10")
    assert tuesday["open"] == [] and [row["order_id"] for row in tuesday["unpaid"]] == ["tue-owes"]
    with_it = {"owed": h.check("tue-owes")["due"], "reason": "Left open", "by": "Mike", "approved_by": "Mike"}
    assert tuesday["unpaid"][0]["closed_with"] == with_it
    assert h.report()["earlier"] == []


def test_one_day_can_be_closed_and_the_others_stay(h: Hub):
    two_weeks(h)
    assert close_them(h, approval=pin(h), day="2026-11-10") == {"closed": 2, "left": 0}
    assert [day["day"] for day in older(h)["days"]] == ["2026-11-13"]
    assert closes(h, "fri-table") == []


def test_a_call_closes_a_good_many_and_says_how_many_are_left(h: Hub, monkeypatch):
    """The hub holds every other close and payment while it closes them, so it does so a hundred at a time: the
    screen asks again until none is left."""
    import pos.api.left_open as calls

    monkeypatch.setattr(calls, "AT_ONCE", 2)
    two_weeks(h)
    approval = pin(h)
    told = [close_them(h, approval=approval) for _ in range(4)]
    assert told == [
        {"closed": 2, "left": 3},
        {"closed": 2, "left": 1},
        {"closed": 1, "left": 0},
        {"closed": 0, "left": 0},
    ]


def test_it_takes_a_pin_that_may_approve_it(h: Hub):
    two_weeks(h)
    for approval in ("", "nonsense", pin(h, order_id="tue-owes")):
        answer = close_them(h, approval=approval, status=403)
        assert answer["detail"]["error"] == "needs_approval"
    refused = h.c.post("/approvals", json={"device": "t1", "pin": "1111", "purpose": "void", "order_id": "left-open"})
    assert refused.status_code == 403  # Amy is a server
    assert older(h)["count"] == 5
    # and a PIN given for these closes no other check
    word = {"reason": "left", "approval": pin(h)}
    body = {
        "op_id": "x1",
        "order_id": "tonight",
        "hlc": str(HLC(NOW, 1, "t1")),
        "device": "t1",
        "kind": "close",
        "data": word,
    }
    assert [each["op_id"] for each in h.c.post("/orders/tonight/ops", json=[body]).json()["refused"]] == ["x1"]


def test_one_that_is_touched_while_the_manager_reads_the_list_stays_open(h: Hub):
    two_weeks(h)
    approval = pin(h)
    h.ring("fri-tab", "L2", BEER, at(21, 1))  # Linda is back, and somebody rang her a beer
    assert close_them(h, approval=approval) == {"closed": 4, "left": 0}
    assert closes(h, "fri-tab") == []
    assert "fri-tab" in ids(listed(h))


def test_nothing_prints_and_nobody_is_texted(h: Hub):
    two_weeks(h)
    jobs = len(h.printing.store.all())
    assert jobs > 0
    close_them(h, approval=pin(h))
    assert len(h.printing.store.all()) == jobs
    assert h.store.owed() == []


def test_what_was_closed_this_way_is_not_in_the_list_of_what_was_just_closed(h: Hub):
    """The list with the closed checks shown is what happened in the last hours. 1,800 orders of three weeks would
    bury the evening in it, and the kitchen's screens would read every one of them for four hours."""
    two_weeks(h)
    close_them(h, approval=pin(h))
    h.now += 60_000
    answer = listed(h, "hours=24&brief=true&recent=true")
    assert (ids(answer), answer["left_open"]) == ({"tonight"}, 0)
    assert "tue-owes" in ids(listed(h, "hours=24&brief=true"))  # an app from before gets them, as it did
    assert ids(listed(h, "day=2026-11-10&brief=true&recent=true")) == {"tue-owes", "tue-paid"}
    # one that is opened again and closed by hand is news like any other
    h.op("tue-owes", "reopen", at(21, 10))
    h.op("tue-owes", "close", at(21, 11))
    assert ids(listed(h, "hours=24&brief=true&recent=true")) == {"tonight", "tue-owes"}


def test_the_kitchen_does_not_read_what_was_closed_this_way(h: Hub, monkeypatch):
    two_weeks(h)
    close_them(h, approval=pin(h))
    h.now += 60_000
    read: list[str] = []
    views = h.store.views
    monkeypatch.setattr(h.store, "views", lambda entries: read.extend(e.order_id for e in entries) or views(entries))
    h.c.get("/kitchen/pass")
    assert read == ["tonight"]


def reads(h: Hub, monkeypatch) -> list[str]:
    """The checks the hub reads from here on, as it reads them."""
    read: list[str] = []
    views = h.store.views

    def noted(entries, **how):
        read.extend(entry.order_id for entry in entries)
        return views(entries, **how)

    monkeypatch.setattr(h.store, "views", noted)
    return read


THE_WEEK = {"tonight", "fri-table", "fri-tab", "fri-later", "tue-paid", "tue-owes"}
READ = {
    "the day": ("/reports/day?recent=true", {"tonight"}),
    "the runs": ("/deliveries/runs", {"tonight"}),
    "what came off": (f"/reports/adjustments?since={at(4)}", {"tonight"}),
    # these two hold the day beside the same day of the week before, so they read the days in between
    "the sales": ("/reports/sales?from=2026-11-16&to=2026-11-16", THE_WEEK),
    "Today": ("/reports/today?recent=true", THE_WEEK),
}


@pytest.mark.parametrize("name", READ)
def test_a_report_of_the_day_they_are_closed_on_reads_none_from_before_its_days(h: Hub, monkeypatch, name: str):
    """A report asks for the checks that changed since its days began, and closing one changes it. On a practice
    hub the day's report took half a second in place of 35 ms, at every look, once 2,497 of them had been closed."""
    web(h, "long-ago", at(18, day=2), paid=True)
    two_weeks(h)
    assert close_them(h, approval=pin(h))["closed"] == 6
    h.now += 60_000
    read = reads(h, monkeypatch)
    path, its_own = READ[name]
    said(h, path)
    assert set(read) == its_own


def test_the_report_of_an_old_day_reads_none_of_those_from_before_it(h: Hub, monkeypatch):
    """Nor do they stand in the way later: the report of Friday the 13th asks for what changed since that Friday,
    and every check of the weeks before it changed on the day they were closed."""
    two_weeks(h)
    close_them(h, approval=pin(h))
    read = reads(h, monkeypatch)
    said(h, "/reports/day?day=2026-11-13")
    assert set(read) == {"fri-table", "fri-tab", "fri-later"}


def test_one_that_was_paid_days_before_is_read_for_the_day_it_was_paid_on(h: Hub):
    """Tuesday's order, paid on Friday and closed on Monday with the others: Friday's report has the money, as it
    had it while the order was open."""
    two_weeks(h)
    h.now = at(20, 5, day=13)
    h.op("tue-owes", "pay", at(20, 6, day=13), payment_id="late", method="cash", amount=h.check("tue-owes")["due"])
    h.op("mon-tab", "create", at(20, day=16), order_type="dine_in", tab=True, customer_name="Ed")
    h.now = NOW
    friday = h.report("2026-11-13")
    assert friday["money"]["for_other_days"] != "0.00"
    close_them(h, approval=pin(h))
    assert h.report("2026-11-13")["money"] == friday["money"]


def test_no_delivery_of_theirs_is_delivered_by_it(h: Hub):
    """Somebody who closes a check at the counter has seen the bag go, so Runs counts it as delivered then. A
    manager who closes the ones of three weeks ago says nothing of the kind: Runs said that evening that 700
    deliveries had been made with no driver named."""
    two_weeks(h)
    bag(h, "tue-out", at(18, day=10))
    leaves(h, "tue-out", at(18, 30, day=10), WEI)
    bag(h, "tue-made", at(18, 5, day=10))
    h.now = NOW
    days = ("2026-11-10", "2026-11-16")
    before = {day: runs(h, day) for day in days}
    assert (before["2026-11-10"]["out"], before["2026-11-16"]["no_driver"]) == (1, 0)
    assert close_them(h, approval=pin(h)) == {"closed": 7, "left": 0}
    assert {day: runs(h, day) for day in days} == before


def test_nor_does_shipday_take_them_for_the_deliveries_of_the_day(h: Hub, monkeypatch):
    two_weeks(h)
    bag(h, "tue-made", at(18, 5, day=10))
    h.now = NOW
    close_them(h, approval=pin(h))
    read = reads(h, monkeypatch)
    assert deliveries_on_pos(h.c.app) == []
    assert read == ["tonight"]


def test_their_guests_get_the_points_of_the_orders_own_day(h: Hub):
    """A check earns once it is closed: an order nobody closed gave its guest nothing for it."""
    save_points(h, per_dollar="1")
    web(h, "linda", at(18, day=10), "Linda", paid=True, phone=LINDA)
    h.now = NOW
    assert earned(h, LINDA) == {"linda": (0, "open")}
    close_them(h, approval=pin(h))
    assert earned(h, LINDA) == {"linda": (8, "")}  # the wings, $8.95


def test_a_dish_that_moves_tonight_is_not_looked_for_on_them(h: Hub, monkeypatch):
    """Whether another check took the dish already is asked of the checks that changed since it was rung in, while
    every other close and payment waits."""
    two_weeks(h)
    h.table("t1", at(20, 30))
    h.ring("t1", "L1", BEER, at(20, 31))
    h.op("t1", "fire", at(20, 32))
    h.table("t2", at(20, 33), table="14")
    h.now = NOW
    close_them(h, approval=pin(h))
    read = reads(h, monkeypatch)
    h.op("t2", "add_line", at(21, 5), line_id="M1", item="?", **{"from": {"order_id": "t1", "line_id": "L1"}})
    assert set(read) <= {"t1", "t2", "tonight"}


def test_the_layout_editor_offers_the_tickets_of_these_days(h: Hub, monkeypatch):
    """It lists the forty newest to try a layout on. The ones left open came with them, and were the first forty
    once they were closed."""
    two_weeks(h)
    offered = [each["order_id"] for each in said(h, "/settings/print_layouts")["existing_tickets"]]
    assert offered == ["tonight"]
    close_them(h, approval=pin(h))
    h.now += 60_000
    read = reads(h, monkeypatch)
    offered = [each["order_id"] for each in said(h, "/settings/print_layouts")["existing_tickets"]]
    assert (offered, read) == (["tonight"], ["tonight"])


def test_a_table_left_standing_for_days_is_no_table_that_took_days(h: Hub):
    """The sales report says how long a table's check stood, from opened to closed. Closed weeks late by the hub, it
    says nothing of how long anybody sat there."""
    two_weeks(h)
    close_them(h, approval=pin(h))
    answer = h.c.get("/reports/sales?from=2026-11-10&to=2026-11-16", headers=h.manager()).json()
    assert answer["span"]["turn"] == {"tables": 0, "minutes": None}


def test_the_history_of_a_check_says_who_closed_it_and_why(h: Hub):
    two_weeks(h)
    close_them(h, approval=pin(h))
    told = h.c.get("/orders/tue-owes/history", headers=h.manager()).json()["steps"][-1]
    assert (told["what"], told["by"], told["approved_by"], told["reason"]) == ("closed", "Mike", "Mike", "Left open")


def test_one_from_the_old_pos_is_closed_too(h: Hub):
    """A screen changes no check of the old POS's (`pos.oldpos.gate`). But the old POS begins a new file every day
    and never speaks again of what it left open in an earlier one: nobody else is left to close it."""
    when = h.now = at(19, day=12)
    data = {"order_type": "takeout", "old_pos": {"number": "417", "day": "2026-11-12"}, "customer_name": "Lee"}
    h.store.append([Op("old-1", "op-417", HLC(when, 1, "oldpos"), "oldpos", "create", data)], owes=())
    h.now = NOW
    assert older(h)["count"] == 1
    assert close_them(h, approval=pin(h)) == {"closed": 1, "left": 0}
    assert older(h)["count"] == 0


def test_a_standby_closes_none_and_says_so(h: Hub, monkeypatch):
    two_weeks(h)

    def refuse(*_: Any, **__: Any) -> None:
        raise ReadOnlyError("a standby")

    monkeypatch.setattr(h.store, "append", refuse)
    assert close_them(h, approval=pin(h), status=503)["detail"]["error"] == "read_only"
    assert not h.c.app.state.closing.locked()
    monkeypatch.undo()
    assert older(h)["count"] == 5
