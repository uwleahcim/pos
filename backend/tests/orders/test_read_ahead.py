"""The hub reads the last months through by itself after it starts, so that the first long report somebody
asks for is as quick as the second (`pos.api.read_ahead`; docs/sales-report.md, "After a start").

What each check comes to is remembered in the hub's memory, and a hub that starts remembers nothing: the
first asking for four weeks of sales read every check of eight weeks again, twenty seconds of work at 300
checks a day, and Today took longer than the app waits for it. Now the hub reads them by itself, a few at a
time with a rest after each, the newest first.

It may not move a figure, and it may not take from what the hub is there for. So the tests here hold every
report against a hub that never read ahead, and hold the reading to its manners: a check is read once for
all the reports, nothing the screens have ready is pushed out for it, no memory is filled past what it
holds, and it rests four times as long as it works.
"""

from __future__ import annotations

import asyncio
import gc
import logging
from typing import Any

import psycopg
import pytest
from fastapi.testclient import TestClient

from pos.api import read_ahead as ahead
from pos.api.app import create_app
from pos.check_guests import CheckGuest
from pos.orders.sales import SaleMemo
from pos.sync.oplog import OpStore, Views

from .test_a_year_of_history import fortnight, h, replayed
from .test_day import EGGROLL, Hub, at

__all__ = ["h"]  # the hub with a fortnight of history, on each of the two stores

DAY_MS = 24 * 60 * 60 * 1000
THE_DAYS = "from=2026-11-02&to=2026-11-16"


def readings(h: Hub) -> dict[str, str]:
    """Every long report there is, each with how it is asked."""
    return {
        "sales": f"/reports/sales?{THE_DAYS}",
        "sheet": f"/reports/sales/sheet?{THE_DAYS}",
        "dishes": f"/reports/dishes?{THE_DAYS}",
        "voids": f"/reports/adjustments?since={h.now - 30 * DAY_MS}",
        "kitchen": f"/reports/kitchen?{THE_DAYS}",
        "guests": "/reports/guests",
        "today": "/reports/today",  # last: it alone reads checks each time
    }


def said(h: Hub) -> dict[str, Any]:
    answers = {name: h.c.get(path, headers=h.manager()) for name, path in readings(h).items()}
    assert {name: answer.status_code for name, answer in answers.items()} == dict.fromkeys(answers, 200)
    return {name: answer.json() for name, answer in answers.items()}


def read_through(h: Hub) -> list[int]:
    """The whole of the reading, without its rests: how many checks each part replayed."""
    return list(ahead.parts(h.c.app))


# What it is for -------------------------------------------------------------------------------------------------


def test_after_it_no_long_report_reads_a_check_again_and_each_says_what_it_said(h: Hub):
    read_through(h)
    assert len(h.c.app.state.rung_memo) > 12  # what was rung when, a week back: Today's
    asked = replayed(h)
    warm = {}
    for name, path in readings(h).items():
        warm[name] = h.c.get(path, headers=h.manager()).json()
        if name != "today":  # which reads the running day's own checks off the log each time, as it did
            assert asked == [], f"{name} read checks again that were read ahead"
    never = fortnight(Hub(now=at(16, day=2)))
    assert warm == said(never)


def test_a_check_that_changed_after_it_was_read_ahead_is_read_again(h: Hub):
    read_through(h)
    before = said(h)["sales"]["span"]["sales"]["gross"]
    late = at(23, day=16)
    h.to_go("new", late)
    h.ring("new", "L1", EGGROLL, late + 1000)
    h.ring("n3c", "L9", EGGROLL, late + 2000)  # an old check, read ahead with one roll on it, gets another
    after = said(h)["sales"]["span"]["sales"]["gross"]
    assert float(after) == pytest.approx(float(before) + 2 * float(h.check("new")["subtotal"]))


def test_the_kitchens_times_remember_as_many_checks_as_the_sales():
    """A quarter beside the quarter before it is 57,000 checks at 300 a day. Of the kitchen's times 40,000
    were remembered, so 17,000 were read again at every asking: half a minute, each time."""
    hub = create_app(OpStore()).state
    assert hub.kitchen_memo.room == hub.sale_memo.room == 80_000


def test_the_checks_somebody_was_seated_on_are_read_ahead_too():
    h = fortnight(Hub(now=at(16, day=2)))
    hub = h.c.app.state
    hub.check_guests.put(CheckGuest("waitlist", "p1", "n3a", "6175550142", "Lee", at(17, day=3)))
    read_through(h)
    assert list(hub.check_memo._kept) == ["n3a"]


# Its manners ----------------------------------------------------------------------------------------------------


def test_a_check_is_replayed_once_for_all_the_reports_and_the_newest_first(h: Hub):
    asked = replayed(h)
    replays = read_through(h)
    order = [order for some in asked for order in some]
    assert len(order) == len(set(order)) == sum(replays) > 40
    opened = {entry.order_id: entry.first_ms for entry in h.store.index()}
    days = [ahead.localtime.service_day_of(opened[one]) for one in order]
    # a check still open (or paid later) comes with the newest day it was changed on
    assert days[0] == max(days) and days[-1] == min(days)
    del asked[:]
    assert sum(read_through(h)) == 0 and asked == [], "a second time through there is nothing to do"


def test_it_is_a_few_checks_at_a_time(monkeypatch):
    h = fortnight(Hub(now=at(16, day=2)))
    monkeypatch.setattr(ahead, "PART", 3)
    asked = replayed(h)
    replays = read_through(h)
    assert max(replays) == 3 == max(len(some) for some in asked)


def test_what_the_screens_have_ready_is_not_pushed_out(h: Hub):
    """The day's list and the kitchen's screens are answered from the last two thousand checks that were
    replayed. Months of checks read through would push all of those out."""
    h.store.index()  # the log in memory replays an order the first time it is listed, and keeps it
    h.store._views = Views(keep=5)
    ready = ["n8a", "n8b", "n8c", "o1", "w1"]
    h.store.views(h.store.entries(ready))
    assert sum(read_through(h)) > 40
    assert sorted(h.store._views._kept) == ready


def test_a_memory_is_not_filled_past_what_it_holds(monkeypatch):
    """At more checks a day than the memory was made for, reading on would push out the newest days for the
    sake of the oldest."""
    h = fortnight(Hub(now=at(16, day=2)))
    monkeypatch.setattr(ahead, "PART", 4)
    memo = h.c.app.state.sale_memo = SaleMemo(keep=10)
    read_through(h)
    opened = {entry.order_id: entry.first_ms for entry in h.store.index()}
    kept = sorted(opened[one] for one in memo._kept)
    assert 6 < len(kept) <= 10
    # the newest day's own are all there: none was let go for an older one
    newest = {one for one, first in opened.items() if first >= at(4, day=16)}
    assert newest <= set(memo._kept)


# The hub does it by itself --------------------------------------------------------------------------------------


class Clock:
    """A clock that only moves where the test says: every look at it is a tenth of a second later, and a
    rest is written down."""

    def __init__(self) -> None:
        self.now = 0.0
        self.rests: list[float] = []

    def __call__(self) -> float:
        self.now += 0.1
        return self.now

    async def sleep(self, seconds: float) -> None:
        self.rests.append(round(seconds, 3))
        self.now += seconds


def test_it_waits_for_the_start_and_rests_four_times_as_long_as_it_worked(monkeypatch, caplog):
    clock = Clock()
    monkeypatch.setattr(ahead, "parts", lambda app: iter([40, 40, 7]))
    with caplog.at_level(logging.INFO, logger="pos.api.read_ahead"):
        asyncio.run(ahead.read_ahead(object(), clock=clock, sleep=clock.sleep))
    assert clock.rests == [ahead.START_SECONDS, 0.4, 0.4, 0.4]
    assert "87 checks" in caplog.text


def test_what_it_remembered_is_not_walked_again_at_every_clean_up():
    """Python's full clean-up walks everything that is remembered, with the hub standing still meanwhile: half
    a second once a year of checks is remembered. What was read ahead is set aside from it."""
    h = fortnight(Hub(now=at(16, day=2)))
    clock = Clock()
    try:
        asyncio.run(ahead.read_ahead(h.c.app, clock=clock, sleep=clock.sleep))
        walked = {id(thing) for thing in gc.get_objects()}
        kept = [kept[-1] for kept in h.c.app.state.sale_memo._kept.values()]
        assert len(kept) > 40 and not [sale for sale in kept if id(sale) in walked]
    finally:
        gc.unfreeze()


def test_it_is_set_aside_as_it_goes_and_what_is_over_is_cleaned_up_first(monkeypatch):
    clock = Clock()
    did: list[str] = []
    monkeypatch.setattr(ahead, "parts", lambda app: iter([20] * 7))
    monkeypatch.setattr(ahead, "SET_ASIDE", 3)
    monkeypatch.setattr(ahead.gc, "collect", lambda generation=2: did.append(f"collect {generation}"))
    monkeypatch.setattr(ahead.gc, "freeze", lambda: did.append("freeze"))
    asyncio.run(ahead.read_ahead(object(), clock=clock, sleep=clock.sleep))
    assert did == ["collect 2", "freeze", *["collect 1", "freeze"] * 3]  # before it, after 3, 6 and all 7


@pytest.mark.parametrize("fault", [psycopg.OperationalError("away"), KeyError("line_id")])
def test_what_goes_wrong_is_said_once_and_tried_again_a_few_times(monkeypatch, caplog, fault):
    clock = Clock()
    tried: list[int] = []

    def parts(app: Any) -> Any:
        tried.append(1)
        yield 40
        raise fault

    monkeypatch.setattr(ahead, "parts", parts)
    with caplog.at_level(logging.INFO, logger="pos.api.read_ahead"):
        asyncio.run(ahead.read_ahead(object(), clock=clock, sleep=clock.sleep))
    assert len(tried) == ahead.TRIES
    assert clock.rests.count(ahead.AGAIN_SECONDS) == ahead.TRIES - 1
    assert len(caplog.records) == 2 and type(fault).__name__ in caplog.records[0].message


def test_only_a_hub_that_made_its_own_log_reads_ahead_and_it_ends_with_the_hub(monkeypatch):
    went: list[str] = []

    async def reading(app: Any) -> None:
        went.append("begun")
        try:
            await asyncio.Event().wait()
        finally:
            went.append("ended")

    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.setattr("pos.api.app.read_ahead", reading)
    app = create_app()
    closes = app.state.close_stores
    app.state.close_stores = lambda: (went.append("the stores are closed"), closes())
    with TestClient(app) as c:
        assert c.get("/health").status_code == 200
        assert went == ["begun"]
    assert went == ["begun", "ended", "the stores are closed"]
    del went[:]
    with TestClient(create_app(OpStore())) as c:  # a test's log, another program's: theirs to look after
        assert c.get("/health").status_code == 200
    assert went == []
