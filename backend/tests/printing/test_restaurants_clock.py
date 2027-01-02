"""Audit of 2026-11-29, 4.1: every time on paper and in a text is read off the restaurant's own clock
(`POS_TIMEZONE`), not off the clock of the machine the hub happens to run on. The hub's own container is
given the restaurant's zone as `TZ`, so there the two agree; the same image in the cloud, or on a hub
somebody set up by hand, runs in UTC, and a ticket sent at 6:05 PM said 23:05."""

from __future__ import annotations

import time
from datetime import datetime
from zoneinfo import ZoneInfo

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.messaging import LogMessenger, Notifier
from pos.printing.bill import Bill, bill_for
from pos.printing.day import DayPaper
from pos.printing.labels import BagLabels
from pos.printing.pack import PackSheet
from pos.printing.prep import PrepPaper, prep_paper
from pos.printing.printers import Printer
from pos.printing.reading import taken_offline, ticket_for
from pos.printing.service import PrintService
from pos.printing.ticket import Ticket
from pos.sync.oplog import OpStore, replay

from ..conftest import T0, make_op, own_dishes
from .fake_printer import decode
from .test_service import op, payload

HOME = ZoneInfo("America/New_York")
MINUTE = 60_000
NOW = T0 + 30 * MINUTE


def at_home(ms: int) -> datetime:
    return datetime.fromtimestamp(ms / 1000, HOME)


@pytest.fixture(autouse=True)
def a_machine_far_from_the_restaurant(monkeypatch):
    """The machine's own clock is fourteen hours ahead of UTC; the restaurant is in Massachusetts."""
    monkeypatch.setenv("POS_TIMEZONE", "America/New_York")
    monkeypatch.setenv("TZ", "Pacific/Kiritimati")
    time.tzset()
    yield
    monkeypatch.undo()
    time.tzset()


def kitchen() -> tuple[TestClient, PrintService]:
    service = PrintService([Printer("kitchen", "10.0.0.1")], direct=False, now=lambda: NOW)
    return TestClient(create_app(OpStore(physical=lambda: NOW), printing=service)), service


def test_the_fixture_does_put_the_machine_somewhere_else():
    assert datetime.fromtimestamp(NOW / 1000).hour != at_home(NOW).hour


def test_a_ticket_is_timed_by_the_restaurants_clock():
    client, service = kitchen()
    due = NOW + 10 * MINUTE  # soon enough that its ticket prints as it is sent
    batch = [
        op("a", "create", 29 * MINUTE, order_type="takeout", customer_name="Linda", promised_at=due),
        op("b", "add_line", 29 * MINUTE + 1, line_id="L1", item="Spring Roll", course="1"),
        op("c", "fire", 29 * MINUTE + 2, course="*"),
    ]
    sent = client.post("/orders/o1/ops", json=own_dishes(client, [payload(o) for o in batch]))
    assert sent.json()["print_jobs"] == ["c:kitchen"]
    text = decode(service.store.all()[0].data).text
    assert f"READY BY {localtime.clock_words(at_home(due))}" in text
    assert any(line.endswith(f"{at_home(NOW):%Y-%m-%d %H:%M:%S}") for line in text)
    assert any(line.rstrip().endswith(localtime.clock_words(at_home(NOW))) and line.startswith("#") for line in text)


def test_a_late_ticket_says_when_it_was_taken_by_the_restaurants_clock():
    client, service = kitchen()
    taken = 12 * MINUTE
    batch = [
        op("a", "create", taken, table="A7", offline=True),
        op("b", "add_line", taken + 1, line_id="L1", item="Spring Roll", course="1", offline=True),
        op("c", "fire", taken + 2, course="*", offline=True),
    ]
    client.post("/orders/o1/ops", json=own_dishes(client, [payload(o) for o in batch]))
    text = decode(service.store.all()[0].data).text
    then, printed = localtime.clock_words(at_home(T0 + taken)), localtime.clock_words(at_home(NOW))
    assert f"taken {then} offline, printed {printed}" in text


def test_when_a_batch_was_taken_offline_is_a_time_on_the_restaurants_clock():
    late = taken_offline([make_op("create", at=0, offline=True)], NOW)
    assert late is not None and late.utcoffset() == at_home(T0).utcoffset()
    assert f"{late:%H:%M}" == f"{at_home(T0):%H:%M}"


def promised(value: object) -> datetime | None:
    """What a ticket and the bag labels make of an order's promised time."""
    state = replay(
        [
            make_op("create", at=0, order_type="takeout", customer_name="Linda", promised_at=value),
            make_op("add_line", at=1, line_id="L1", item="Spring Roll", course="1"),
            make_op("fire", at=2, course="*"),
        ]
    )
    ticket = ticket_for(state, list(state.lines.values()), station="kitchen", ticket_no=3)
    labels = PrintService([], direct=False, now=lambda: NOW).bag_labels(state, 2)
    assert ticket is not None and labels is not None and labels.promised == ticket.promised
    assert f"{labels.at:%Y-%m-%d %H:%M}" == f"{at_home(NOW):%Y-%m-%d %H:%M}"
    return ticket.promised


def test_a_promised_time_is_read_on_the_restaurants_clock_and_only_a_number_is_a_time():
    due = promised(NOW)
    assert due is not None and f"{due:%a %H:%M}" == f"{at_home(NOW):%a %H:%M}"
    assert promised(True) is None  # `true` is not one millisecond past 1970
    assert promised(None) is None and promised("1800000000000") is None


def test_a_paper_made_with_no_time_given_is_timed_by_the_restaurants_clock():
    """Every paper that stamps itself when nobody hands it a time: a ticket, bag labels, a pack sheet, a
    prep list, a day's report and a bill."""
    before = localtime.now()
    papers = [
        Ticket(station="KITCHEN", kind="", order_id="o1", ticket_no=1, table="A7", lines=()),
        BagLabels(order_id="o1", bags=1),
        PackSheet(order_id="o1", lines=()),
        PrepPaper(prep={}),
        prep_paper({}),
        DayPaper(day="Friday, January 15, 2027", blocks=()),
        Bill(order_id="o1", where="Table 12", lines=(), total="0.00"),
        bill_for({"lines": [], "total": "0.00"}, {"table": "12"}),
    ]
    for paper in papers:
        assert paper.at.tzinfo is not None, type(paper).__name__
        assert paper.at.utcoffset() == before.utcoffset(), type(paper).__name__


def test_a_text_that_an_order_runs_late_gives_the_new_time_on_the_restaurants_clock():
    was, now = NOW + 30 * MINUTE, NOW + 50 * MINUTE
    how = {"order_type": "takeout", "customer_name": "Linda", "phone": "+17815550101"}
    ops = [
        make_op("create", at=0, **how, promised_at=was),
        make_op("add_line", at=1, line_id="L1", item="Spring Roll", course="1"),
        make_op("fire", at=2, course="*"),
    ]
    before = replay(ops)
    after = replay([*ops, make_op("set_field", at=3, promised_at=now)])
    told = Notifier(LogMessenger(), location="China Sky", unpaid=lambda state: False)._change(before, after)
    assert told is not None and told.kind == "delayed" and f"at {localtime.clock_words(at_home(now))}." in told.body


def test_an_order_whose_time_was_no_time_is_not_said_to_run_late_when_it_is_given_one():
    """Review of PR #234, the optional points. `True` is an `int` to Python, and less than any time: an
    order promised for `true` and then given a time was texted that it would be late."""
    how = {"order_type": "takeout", "customer_name": "Linda", "phone": "+17815550101"}
    ops = [
        make_op("create", at=0, **how, promised_at=True),
        make_op("add_line", at=1, line_id="L1", item="Spring Roll", course="1"),
        make_op("fire", at=2, course="*"),
    ]
    before = replay(ops)
    assert before.fields.get("promised_at") is True  # it is on the order as it was sent
    after = replay([*ops, make_op("set_field", at=3, promised_at=NOW + 50 * MINUTE)])
    notifier = Notifier(LogMessenger(), location="China Sky", unpaid=lambda state: False)
    assert notifier._change(before, after) is None
    assert notifier._change(after, replay([*ops, make_op("set_field", at=3, promised_at=True)])) is None
