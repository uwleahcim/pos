"""A year of history: the reports stay fast, and say to the cent what they always said.

Three reads grew with the history (shift test of 2026-12-25, endurance, findings 3, 4 and 5):

- **One old day read every check since that day.** The day's report and the drivers' runs of a day last
  spring asked the store for every order changed since then, and threw the later months away in Python.
  They ask for the orders opened before that day ended and changed since it began, and the store cuts.
- **"30 days" of voids and discounts replayed the whole span on every tap**, all of it in one statement,
  and remembered nothing. What each check says to that report is remembered now, as the sales remember
  theirs (`pos.orders.memo.OrderMemo`), read a few hundred checks at a time, with a limit.
- **A quarter's sales never got fast at 300 checks a day:** the memory for them held 40,000 checks, and
  one reading of a quarter beside the quarter before is 57,000. It holds 80,000, and a remembered check
  is about half the size it was, because the same dish sold the same way is kept once.

None of it may move a figure. So every test here holds what the hub answers against the same thing
reckoned the plain way, from every order, with nothing remembered; and the last one reads every report
three ways and compares them whole.
"""

from __future__ import annotations

import gc
import tracemalloc
from datetime import date, timedelta
from decimal import Decimal
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.adjustments import adjustments_of
from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.orders.adjustments import load_rules
from pos.orders.day import day_report
from pos.orders.sales import MAX_DAYS, SaleMemo, comparison, sale_of, sales_reports
from pos.orders.taken_off import taken_off_rows
from pos.orders.voids import void_rows
from pos.sync.hlc import HLC
from pos.sync.oplog import COST, Op, OpStore
from pos.tax import massachusetts

from .test_day import BEER, DINNER, DRAGON, DSN, EGGROLL, PUPU, SODA, SPRING, TEA, WINGS, Hub, at, evening, prepaid
from .test_runs import bag, delivered, leaves
from .test_sales import week_before

TOM = {"driver": "Tom", "driver_id": "d1"}
DAYS = [f"2026-11-{day:02d}" for day in range(1, 18)]
"""Every day the made-up history touches, and one on each side that it does not."""


@pytest.fixture(
    params=[
        "memory",
        pytest.param("postgres", marks=pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL")),
    ]
)
def h(request: pytest.FixtureRequest) -> Any:
    """A hub with a fortnight of history, on each of the two stores."""
    if request.param == "memory":
        yield fortnight(Hub(now=at(16, day=2)))
        return
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    hub = Hub(now=at(16, day=2), postgres=DSN)
    try:
        yield fortnight(hub)
    finally:
        hub.store.close()
        with psycopg.connect(DSN) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")


def fortnight(h: Hub) -> Hub:
    """Seven evenings, Monday the 2nd to Sunday the 8th of November, then `week_before`'s Monday the 9th,
    an order paid on the 14th for the 16th (`prepaid`) and `evening`'s Sunday and Monday. Each of the seven:

    - a table of two: wings, two egg rolls and a soda taken off before anything was sent; the wings voided
      after they were sent; ten per cent off as a loyalty reward; paid by card, closed;
    - a party of six with a platter (the automatic gratuity), rung by Ben, paid cash, closed;
    - to go: a roll, a dollar off that was taken off again; paid elsewhere, closed;
    - a delivery Tom took out and handed over, paid by card, closed;
    - a late table with a beer, paid and closed the evening after (on the 8th's, the 9th).
    """
    for day in range(2, 9):
        a, b, c, d, e = (f"n{day}{which}" for which in "abcde")
        if day > 2:  # last night's late table pays
            late = f"n{day - 1}e"
            h.pay(late, at(16, 30, day=day), h.check(late)["total"], "card")
            h.op(late, "close", at(16, 31, day=day))
        h.table(a, at(17, day=day), table="2", guests=2)
        h.ring(a, "L1", WINGS, at(17, 1, day=day))
        h.ring(a, "L2", EGGROLL, at(17, 2, day=day), qty=2)
        h.ring(a, "L3", SODA, at(17, 3, day=day))
        h.op(a, "void_line", at(17, 4, day=day), line_id="L3", by="Amy", by_id="s1")
        h.op(a, "fire", at(17, 5, day=day))
        h.op(a, "void_line", at(17, 20, day=day), line_id="L1", reason="kitchen-error", by="Amy", by_id="s1")
        off = {"discount_id": "D1", "reason": "loyalty", "kind": "percent", "value": "10", "applied_by": "Amy"}
        h.op(a, "discount", at(17, 30, day=day), **off)
        h.pay(a, at(17, 50, day=day), h.check(a)["total"], "card")
        h.op(a, "close", at(17, 51, day=day))
        h.table(b, at(18, day=day), table="7", guests=6)
        h.ring(b, "L1", PUPU, at(18, 1, day=day), by="Ben")
        h.op(b, "fire", at(18, 2, day=day))
        h.pay(b, at(19, day=day), h.check(b)["total"], "cash")
        h.op(b, "close", at(19, 1, day=day))
        h.to_go(c, at(19, 10, day=day), name="Lee")
        h.ring(c, "L1", DRAGON, at(19, 11, day=day))
        h.op(c, "fire", at(19, 12, day=day))
        dollar = {"discount_id": "D1", "reason": "loyalty", "kind": "amount", "value": "1.00", "applied_by": "Ben"}
        h.op(c, "discount", at(19, 13, day=day), **dollar)
        h.op(c, "remove_discount", at(19, 14, day=day), discount_id="D1")
        h.pay(c, at(19, 30, day=day), h.check(c)["total"], "elsewhere")
        h.op(c, "close", at(19, 31, day=day))
        bag(h, d, at(19, 40, day=day))
        h.ring(d, "L1", EGGROLL, at(19, 41, day=day), qty=3)
        h.op(d, "fire", at(19, 42, day=day))
        leaves(h, d, at(20, day=day), TOM)
        delivered(h, d, at(20, 20, day=day))
        h.pay(d, at(20, 21, day=day), h.check(d)["total"], "card")
        h.op(d, "close", at(20, 22, day=day))
        h.table(e, at(22, day=day), table="4")
        h.ring(e, "L1", BEER, at(22, 1, day=day))
        h.op(e, "fire", at(22, 2, day=day))
    h.pay("n8e", at(16, 30, day=9), h.check("n8e")["total"], "card")
    h.op("n8e", "close", at(16, 31, day=9))
    week_before(h)
    prepaid(h)
    evening(h)
    return h


def handed_out(h: Hub) -> list[tuple[dict[str, Any], list[Any]]]:
    """Every list of orders the store hands out from here on, each with how it was asked for."""
    handed: list[tuple[dict[str, Any], list[Any]]] = []
    index = h.store.index

    def counted(**how: Any) -> list[Any]:
        rows = index(**how)
        handed.append((how, rows))
        return rows

    h.store.index = counted
    return handed


def replayed(h: Hub) -> list[list[str]]:
    """The orders the store is asked to replay from here on, a list for each asking."""
    asked: list[list[str]] = []
    views = h.store.views

    def counted(entries: Any, **how: Any) -> Any:
        asked.append([entry.order_id for entry in entries])
        return views(entries, **how)

    h.store.views = counted
    return asked


def since_then(handed: list[tuple[dict[str, Any], list[Any]]]) -> list[Any]:
    """The orders handed out to whoever asked for what changed since some moment."""
    return [entry for how, rows in handed if how.get("active_since") is not None for entry in rows]


# One old day ----------------------------------------------------------------------------------------------------


def picked_the_old_way(h: Hub, since: int, until: int) -> list[Any]:
    """The orders of a day as they were picked before: every order changed since the day began, however
    many months of them, with the later ones thrown away here."""
    entries = {e.order_id: e for e in h.store.index(active_since=since)}
    for entry in (*h.store.index(promised=(since, until)), *h.store.index(status="open")):
        entries.setdefault(entry.order_id, entry)
    return [e for e in entries.values() if e.first_ms is not None and e.first_ms < until]


def day_the_plain_way(h: Hub, day: str) -> dict[str, Any]:
    state = h.c.app.state
    since, until = localtime.service_day(date.fromisoformat(day))
    picked = picked_the_old_way(h, since, until)
    report = day_report(
        h.store.views(picked),
        date.fromisoformat(day),
        taxes=state.taxes,
        rules=state.pricing,
        defs=state.menu.defs,
        now_ms=h.now,
    )
    return {**report, "clock": None}


def test_an_old_days_report_is_handed_no_check_opened_after_that_day(h: Hub):
    """The report of Tuesday the 3rd, read two weeks later: the store hands out the checks of that day and
    the late table of the evening before, not the two weeks of checks rung since."""
    plain = day_the_plain_way(h, "2026-11-03")
    handed = handed_out(h)
    assert h.report("2026-11-03") == plain
    until = localtime.service_day(date(2026, 11, 3))[1]
    assert sorted(e.order_id for e in since_then(handed)) == ["n2e", "n3a", "n3b", "n3c", "n3d", "n3e"]
    assert all(e.first_ms < until for e in since_then(handed))


def test_the_runs_and_the_sales_of_an_old_day_are_handed_no_check_opened_after_it(h: Hub):
    handed = handed_out(h)
    runs = h.c.get("/deliveries/runs", params={"day": "2026-11-03"}).json()
    assert (runs["runs"], runs["delivered"]) == (1, 1) and runs["drivers"][0]["list"][0]["bags"][0]["order_id"] == "n3d"
    assert sorted(e.order_id for e in since_then(handed)) == ["n2e", "n3a", "n3b", "n3c", "n3d", "n3e"]
    handed.clear()
    answer = h.c.get("/reports/sales", params={"from": "2026-11-03", "to": "2026-11-03"}, headers=h.manager())
    assert answer.json()["span"]["checks"] == 5
    # from the day it is held beside, a week before, to its own end: Monday's five checks and Tuesday's
    assert sorted(e.order_id for e in since_then(handed)) == [f"n{day}{which}" for day in "23" for which in "abcde"]


def test_every_days_report_reads_what_it_read_when_every_later_check_was_looked_at(h: Hub):
    """Also the ones a day is not alone with: the late table paid the evening after, the order rung on the
    14th for the 16th, the checks still open, and a day on which nothing was rung."""
    for day in DAYS:
        assert h.report(day) == day_the_plain_way(h, day), day
    assert h.report("2026-11-16")["checks"] == 5 and h.report("2026-11-01")["checks"] == 0


# Voids and discounts over thirty days ---------------------------------------------------------------------------


def adjustments(h: Hub, since: int = 0) -> dict[str, Any]:
    answer = h.c.get("/reports/adjustments", params={"since": since}, headers=h.manager())
    assert answer.status_code == 200, answer.text
    return {k: v for k, v in answer.json().items() if k != "cursor"}


def adjustments_the_plain_way(h: Hub, since: int = 0) -> dict[str, Any]:
    """The report as it was made before: every order of the span replayed at once, nothing remembered."""
    state = h.c.app.state
    return adjustments_of(h.store.views(h.store.index(active_since=since)), state.taxes, state.pricing, since)


def test_voids_and_discounts_are_replayed_once_and_remembered_until_a_check_changes(h: Hub):
    since = at(4, day=1)
    plain = adjustments_the_plain_way(h, since)
    assert (plain["void_count"], plain["taken_off_count"], plain["removed"]) == (8, 7, 7)
    assert len(plain["discounts"]) == 8 and len(plain["charges"]) == 7
    asked = replayed(h)
    assert adjustments(h, since) == plain
    assert sorted(o for some in asked for o in some) == sorted(h.store.order_ids())  # every check, the first time
    asked.clear()
    assert adjustments(h, since) == plain and asked == []  # and none the second
    h.op("o3", "void_line", at(21, 30), line_id="L1", by="Amy", by_id="s1")  # the spring roll nobody sent
    asked.clear()  # (the hub looked at the check to judge the void)
    again = adjustments(h, since)
    assert asked == [["o3"]]  # only the check that changed
    assert again["taken_off_count"] == 8 and again == adjustments_the_plain_way(h, since)


def test_the_span_is_replayed_a_few_checks_at_a_time_never_all_of_it_at_once(h: Hub):
    """Thirty days are nine thousand checks: replayed at once they were one statement naming every one of
    them and 400 MB held until the answer was written. A few hundred at a time (three, here)."""
    from pos.api.adjustments import AdjustedMemo

    h.c.app.state.adjusted_memo = AdjustedMemo(keep=100, at_once=3)
    plain = adjustments_the_plain_way(h)
    asked = replayed(h)
    assert adjustments(h) == plain
    assert max(len(some) for some in asked) == 3 and sum(len(some) for some in asked) == len(h.store.order_ids())


def test_what_is_remembered_of_voids_and_discounts_has_a_limit(h: Hub):
    """Past the limit the checks read longest ago are let go, and replayed when they are asked for again:
    slower, and the same answer."""
    from pos.api.adjustments import KEEP, AdjustedMemo

    assert AdjustedMemo()._keep == KEEP == 30_000  # thirty days at a thousand checks a day
    assert AdjustedMemo()._at_once == 500  # and never more than so many replayed at once
    memo = h.c.app.state.adjusted_memo = AdjustedMemo(keep=5, at_once=4)
    plain = adjustments_the_plain_way(h)
    asked = replayed(h)
    for _ in range(3):
        assert adjustments(h) == plain
        assert len(memo) == 5
    orders = len(h.store.order_ids())
    assert [sum(len(some) for some in asked)] == [orders + 2 * (orders - 5)]


def test_the_report_reads_the_same_whatever_happens_to_be_remembered(h: Hub):
    """The lists of discounts and charges come in the order of the checks, and the totals in the order
    each reason, each person first appeared: whichever checks were remembered and whichever were replayed,
    and wherever the span begins."""
    spans = (at(4, day=16), at(18, day=5), at(4, day=9), 0, at(19, 30, day=16), at(4, day=18), at(4, day=3))
    for since in spans:  # each asking finds some checks remembered by the ones before and some not
        assert adjustments(h, since) == adjustments_the_plain_way(h, since), since
    for since in spans:  # and all of them
        assert adjustments(h, since) == adjustments_the_plain_way(h, since), since
    discounted = {f"n{day}a" for day in range(2, 9)} | {"o1"}
    in_order = [entry.order_id for entry in h.store.index() if entry.order_id in discounted]
    assert [d["order_id"] for d in adjustments(h)["discounts"]] == in_order
    assert adjustments(h, at(4, day=18))["discounts"] == []  # nothing has changed since the day after tomorrow


def test_a_span_begins_at_the_very_moment_asked_for(h: Hub):
    """A void and a dish taken off are in the report from the moment each came off and not a millisecond
    before, as each order's own log says it (`void_rows`, `taken_off_rows`), with every check remembered."""
    states = h.store.views(h.store.index())
    whole = adjustments(h)
    for name, rows_of in (("voids", void_rows), ("taken_off", taken_off_rows)):
        moment = whole[name][3]["at_ms"]
        counts = []
        for since in (moment - 1, moment, moment + 1):
            rows = [row for state in states for row in rows_of(state, since)]
            by_log = sorted((row["at_ms"], row["order_id"], row["line_id"]) for row in rows)
            said = [(row["at_ms"], row["order_id"], row["line_id"]) for row in adjustments(h, since)[name]]
            assert said == by_log
            counts.append(len(said))
        assert counts[0] == counts[1] == counts[2] + 1


def test_each_list_is_cut_at_the_moment_asked_for_and_the_discounts_are_not_cut():
    """What is remembered of a check is everything it says, whenever: the report picks by the moment. The
    discounts and the charges of a check that changed since are listed whole, as they always were."""
    from pos.api.adjustments import Adjusted, added_up

    def row(at_ms: int) -> dict[str, Any]:
        check = {"order_id": "o1", "table": "5", "order_no": None, "customer_name": None, "status": "closed"}
        said = {"line_id": f"L{at_ms}", "at_ms": at_ms, "qty": 1, "amount": "5.00", "by": "Amy", "voided": False}
        return {**check, **said, "reason": "kitchen-error", "reason_name": "Kitchen error", "approved_by": None}

    of = {"order_id": "o1", "status": "closed"}
    off = {**of, "amount": "2.00", "reason": "loyalty", "applied_by": "Amy", "approved_by": None}
    rows = (row(100), row(200))
    said = Adjusted("o1", (off,), (off,), 1, rows, rows, rows)
    for since, left in ((0, 2), (100, 2), (101, 1), (200, 1), (201, 0)):
        report = added_up([said], since)
        assert [len(report[name]) for name in ("voids", "taken_off", "typed")] == [left] * 3, since
        assert (report["void_count"], report["taken_off_count"], report["typed_count"]) == (left, left, left)
        assert len(report["discounts"]) == len(report["charges"]) == report["removed"] == 1


def test_an_answer_is_the_readers_own():
    """What is remembered is handed out as copies: nothing a reader does to its answer is in the next one."""
    from pos.api.adjustments import Adjusted, AdjustedMemo, added_up, adjustments_remembered

    h = fortnight(Hub(now=at(16, day=2)))
    state = h.c.app.state
    memo = AdjustedMemo()

    def read() -> dict[str, Any]:
        return adjustments_remembered(memo, h.store, state.taxes, state.pricing, at(4, day=1))

    first, plain = read(), adjustments_the_plain_way(h, at(4, day=1))
    assert first == plain
    for rows in (first["discounts"], first["charges"], first["voids"], first["taken_off"]):
        for row in rows:
            if isinstance(row.get("approved_by"), dict):
                row["approved_by"]["name"] = "Somebody else"
            row.clear()
    assert read() == plain
    # and so is who approved a row: nobody did in that fortnight, so a comp Mike approved, said by hand
    mike = {"id": "s3", "name": "Mike"}
    of = {"order_id": "o1", "status": "closed"}
    comp = {**of, "amount": "8.95", "reason": "comp", "applied_by": "Amy", "approved_by": mike}
    said = Adjusted("o1", (comp,), (comp,), 0, (), (), ())
    once = added_up([said])
    once["discounts"][0]["approved_by"]["name"] = once["charges"][0]["approved_by"]["name"] = "Somebody else"
    assert added_up([said])["discounts"][0]["approved_by"] == {"id": "s3", "name": "Mike"} == mike


def remembered_bytes(store: OpStore, checks: int) -> tuple[float, dict[str, Any]]:
    """What an `AdjustedMemo` holds for each of the checks in `store` once all are read, and the report."""
    from pos.api.adjustments import AdjustedMemo, adjustments_remembered

    taxes, rules = massachusetts(), load_rules()
    memo = AdjustedMemo()
    gc.collect()
    tracemalloc.start()
    try:
        before = tracemalloc.get_traced_memory()[0]
        report = adjustments_remembered(memo, store, taxes, rules)
        assert len(memo) == checks
        counts = {name: len(report[name]) for name in ("discounts", "voids", "taken_off")}
        del report
        store._views = type(store._views)()  # the replayed checks themselves are not the memo's
        gc.collect()
        return (tracemalloc.get_traced_memory()[0] - before) / checks, counts
    finally:
        tracemalloc.stop()


def test_what_is_remembered_of_voids_and_discounts_is_small_and_the_whole_memory_has_a_size_that_is_said():
    """A check with nothing off it is remembered as that: its name and where its log stood, some 320 bytes.
    One with a discount, a void and a dish taken off, all three, takes some 2,100. Full of checks like the
    second, which no restaurant has, the memory is under 80 MB; at one check in four with something off it
    (the made-up year) it is some 18 MB."""
    from pos.api.adjustments import KEEP, adjusted_of

    few = made_up_checks(3)
    assert [adjusted_of(state, massachusetts(), load_rules()) for state in few.views(few.index())] == [None] * 3
    nothing, counts = remembered_bytes(made_up_checks(600), 600)
    assert counts == {"discounts": 0, "voids": 0, "taken_off": 0}
    assert nothing < 400, nothing
    all_three, counts = remembered_bytes(made_up_checks(600, off=True), 600)
    assert counts == {"discounts": 600, "voids": 600, "taken_off": 600}
    assert all_three < 2_600, all_three
    assert KEEP * 2_600 <= 80_000_000


# The memory for the sales ---------------------------------------------------------------------------------------

A_DAY = 300
"""The checks of a day at this restaurant, as the shift test of 2026-12-25 took it."""


def test_the_memory_for_sales_holds_the_longest_reading_at_this_restaurants_pace_and_a_third_more():
    """One reading of a quarter replays, or finds remembered, every check from the first day it is held
    beside to its own last day: 190 days. Held 40,000 checks, the memory lost 17,000 of them on every
    reading at 300 checks a day, and those were replayed every time."""
    last = date(2026, 12, 24)
    first = last - timedelta(days=MAX_DAYS - 1)
    days = (last - comparison(first, last)[0]).days + 1
    assert days == 190
    assert SaleMemo()._keep >= days * A_DAY * 4 // 3
    assert SaleMemo()._keep == 80_000  # the limit, as docs/sales-report.md says it


def as_the_menu_keeps(request: dict[str, str]) -> dict[str, Any]:
    """What a line keeps of a dish of the sample menu: the hub's own words for it."""
    priced: dict[str, Any] = MenuService(load_definitions("restaurant"), now=lambda: DINNER).priced(request)
    return priced


def made_up_checks(checks: int, off: bool = False, people: int = 4) -> OpStore:
    """Checks as a restaurant rings them: five dishes each out of eight, one, two or three of each, by one
    of four people, over six hours of an evening, paid and closed. About one line in five is the only one
    of its kind (this dish, so many, this hour, this person); the others are on several checks. With `off`,
    every one of them has a loyalty discount, a sent dish voided and a dish taken off before it was sent."""
    store = OpStore(physical=lambda: at(23, 59, day=16))
    dishes = [as_the_menu_keeps(dish) for dish in (WINGS, EGGROLL, SPRING, PUPU, DRAGON, BEER, SODA, TEA)]
    staff = [("s1", "Amy"), ("s2", "Ben"), ("s3", "Mike"), ("s4", "Holly")]
    staff += [(f"s{n}", f"Somebody {n}") for n in range(5, people + 1)]
    ops: list[Op] = []
    count = 0

    def op(order_id: str, op_kind: str, when: int, /, **data: Any) -> None:
        nonlocal count
        count += 1
        ops.append(Op(f"{order_id}-{count}", order_id, HLC(when, count % 9000, "t1"), "t1", op_kind, data))

    for n in range(checks):
        order_id = f"check-{n:05d}-of-the-evening-0123456789"  # as long as a screen's own ids are
        by_id, by = staff[n % people]
        opened = at(17 + n % 6, n % 60)
        op(order_id, "create", opened, table=str(n % 30), guests=2, order_type="dine_in", server=by, server_id=by_id)
        for line in range(5):
            priced = dishes[(n * 3 + line) % 8]
            said = {"line_id": f"L{line}", "item": priced["name"], "priced": priced, "by": by, "by_id": by_id}
            op(order_id, "add_line", opened + 1000 * line, qty=1 + (n // 7 + line) % 3, **said)
        op(order_id, "fire", opened + 60_000, course="*")
        if off:
            two_off = {"discount_id": "D1", "reason": "loyalty", "kind": "amount", "value": "2.00", "applied_by": by}
            op(order_id, "discount", opened + 120_000, **two_off)
            op(order_id, "void_line", opened + 180_000, line_id="L0", reason="kitchen-error", by=by, by_id=by_id)
            more = {"line_id": "L5", "item": dishes[n % 8]["name"], "priced": dishes[n % 8], "by": by, "by_id": by_id}
            op(order_id, "add_line", opened + 200_000, qty=1, **more)
            op(order_id, "void_line", opened + 210_000, line_id="L5", by=by, by_id=by_id)
        op(order_id, "pay", opened + 2_400_000, payment_id="P1", method="card", amount=f"{40 + n % 50}.{n % 100:02d}")
        op(order_id, "close", opened + 2_460_000)
    store.append(ops)
    return store


def sale_bytes(store: OpStore, checks: int) -> float:
    """What a `SaleMemo` holds for each of the checks in `store` once all are read."""
    taxes = massachusetts()
    memo = SaleMemo()
    gc.collect()
    tracemalloc.start()
    try:
        before = tracemalloc.get_traced_memory()[0]
        entries = store.index()
        assert sum(1 for _ in memo.sales(entries, store.views, taxes=taxes, rules=None)) == checks
        del entries
        store._views = type(store._views)()  # the replayed checks themselves are not the memo's
        gc.collect()
        return (tracemalloc.get_traced_memory()[0] - before) / checks
    finally:
        tracemalloc.stop()


def test_a_remembered_check_is_small_and_the_whole_memory_has_a_size_that_is_said():
    """The same dish sold the same way in the same hour by the same person is on hundreds of checks: it
    is kept once, where each check kept its own copy (3,200 bytes a check of five dishes here; under
    1,500 now). So the memory, full, is 120 MB of such checks at the most, about what 40,000 of them took
    before. Were every dish on every check like no other (here: each check rung in by somebody else), a
    check would take 2,400 bytes, and the memory 210 MB at the most."""
    usual = sale_bytes(made_up_checks(600), 600)
    assert usual < 1_500, usual
    assert SaleMemo()._keep * 1_500 <= 120_000_000
    like_no_other = sale_bytes(made_up_checks(600, people=600), 600)
    assert usual < like_no_other < 2_600, like_no_other
    assert SaleMemo()._keep * 2_600 <= 210_000_000


def test_a_dish_kept_once_reads_exactly_as_it_was_written_on_its_own_check():
    """One copy stands for another only when it is written the very same: 12.50 and 12.500 are the same
    amount and not the same words, and a report writes an amount as its checks do."""
    store = OpStore(physical=lambda: at(23, day=16))
    written = ["12.50", "12.500", "12.50", "12.5000", "12.500"]
    ops = []
    for n, cost in enumerate(written):
        priced = {**as_the_menu_keeps(WINGS), COST: cost}
        ops.append(Op(f"a{n}", f"o{n}", HLC(at(18) + n, 0, "t1"), "t1", "create", {"order_type": "dine_in"}))
        line = {"line_id": "L1", "item": "Wings", "qty": 1, "priced": priced, "by": "Amy", "by_id": "s1"}
        ops.append(Op(f"b{n}", f"o{n}", HLC(at(18) + n, 1, "t1"), "t1", "add_line", line))
    store.append(ops)
    entries = store.index()
    taxes = massachusetts()
    afresh = [sale_of(state, taxes, None) for state in store.views(entries)]
    memo = SaleMemo()
    for _ in range(2):  # replayed, then remembered
        remembered = list(memo.sales(entries, store.views, taxes=taxes, rules=None))
        assert [repr(sale) for sale in remembered] == [repr(sale) for sale in afresh]
    costs = [str(sale.lines[0].cost) for sale in remembered]
    assert costs == written
    # the ones written as the first was are one copy with it; one that is only equal to it stays its own
    assert remembered[0].lines[0] is remembered[2].lines[0]
    assert all(remembered[n].lines[0] is not remembered[0].lines[0] for n in (1, 3, 4))
    # and so is what came off a check: nothing, on most of them
    assert remembered[0].off is remembered[4].off and str(remembered[0].off) == "0.00"
    assert sum((sale.lines[0].cost for sale in remembered), Decimal(0)) == Decimal("62.5")


# Every report, three ways ---------------------------------------------------------------------------------------


def without_when(thing: Any) -> Any:
    if isinstance(thing, dict):
        return {k: without_when(v) for k, v in thing.items() if k not in ("now_ms", "cursor")}
    return [without_when(v) for v in thing] if isinstance(thing, list) else thing


def every_report(c: TestClient, manager: dict[str, str]) -> dict[str, Any]:
    """Every report that reads the orders of a span of days, for every day and several spans of the
    made-up history, without the moment each was asked."""

    def get(path: str, **params: Any) -> Any:
        answer = c.get(path, params=params, headers=manager)
        assert answer.status_code == 200, (path, params, answer.text)
        return without_when(answer.json())

    got: dict[str, Any] = {}
    for day in DAYS:
        got[f"day {day}"] = get("/reports/day", day=day)
        got[f"runs {day}"] = get("/deliveries/runs", day=day)
        got[f"sales {day}"] = get("/reports/sales", **{"from": day, "to": day})
    spans = (("2026-11-02", "2026-11-08"), ("2026-11-09", "2026-11-16"), DAYS[::16], ("2026-08-18", "2026-11-17"))
    for first, last in spans:
        for name in ("sales", "sales/sheet", "dishes", "suggestions", "kitchen"):
            got[f"{name} {first} {last}"] = get(f"/reports/{name}", **{"from": first, "to": last})
    got["weeks"] = get("/reports/dishes/weeks")
    got["today"] = get("/reports/today")
    for since in (0, at(4, day=3), at(18, day=5), at(4, day=10), at(4, day=16), at(4, day=18)):
        got[f"adjustments {since}"] = get("/reports/adjustments", since=since)
    return got


def test_every_report_reads_the_same_replayed_remembered_and_from_a_hub_that_has_just_started(h: Hub):
    first = every_report(h.c, h.manager())
    assert first["sales 2026-11-02 2026-11-08"]["span"]["checks"] == 35
    assert every_report(h.c, h.manager()) == first  # remembered
    state = h.c.app.state
    started = TestClient(
        create_app(
            h.store,
            menu=state.menu,
            taxes=state.taxes,
            pricing=state.pricing,
            printing=h.printing,
            settings=state.settings,
            clock=h.clock,
        )
    )
    token = started.post("/admin/session", json={"device": "office", "pin": "9999"}).json()["token"]
    assert every_report(started, {"authorization": f"Bearer {token}"}) == first  # nothing remembered yet
    # and each against the plain way, with nothing remembered and every order looked at
    for day in DAYS:
        assert first[f"day {day}"] == without_when(day_the_plain_way(h, day)), day
    for since in (0, at(4, day=3), at(18, day=5), at(4, day=10), at(4, day=16), at(4, day=18)):
        assert first[f"adjustments {since}"] == adjustments_the_plain_way(h, since), since
    sold = [sale_of(h.store.view(o), state.taxes, state.pricing) for o in h.store.order_ids()]
    for first_day, last_day in (("2026-11-02", "2026-11-08"), ("2026-11-09", "2026-11-16"), DAYS[::16]):
        span = (date.fromisoformat(first_day), date.fromisoformat(last_day))
        plain = sales_reports(sold, [span, comparison(*span)], defs=state.menu.defs, now_ms=h.now)
        answer = first[f"sales {first_day} {last_day}"]
        assert [{k: v for k, v in answer[which].items() if k != "clock"} for which in ("span", "before")] == plain
