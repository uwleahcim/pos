from __future__ import annotations

import base64
import threading
import time
from dataclasses import replace

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.printing.printers import Printer
from pos.printing.reading import kitchen_changes, ticket_for
from pos.printing.service import PrintService, printers_from_env
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, OpStore, replay

from ..conftest import T0, own_dishes
from .fake_printer import FakePrinter, decode
from .one_fire import ticket_for_fire


def op(op_id: str, kind: str, at: int, **data) -> Op:
    return Op(op_id=op_id, order_id="o1", hlc=HLC(T0 + at, 0, "t1"), device="t1", kind=kind, data=data)


def payload(o: Op) -> dict:
    return {
        "op_id": o.op_id,
        "order_id": o.order_id,
        "hlc": str(o.hlc),
        "device": o.device,
        "kind": o.kind,
        "data": o.data,
    }


ORDER = [
    op("a", "create", 0, table=12, server="Amy", guests=4),
    op("b", "add_line", 1, line_id="L1", item="左宗鸡 (Qt)", qty=1, seat=2),
    op("c", "add_line", 2, line_id="L2", item="Kung Pao Chicken (Pt)", qty=2, note="allergy: peanut"),
    op("d", "add_line", 3, line_id="L3", item="Tsingtao", qty=2, course="drinks"),
    op("e", "void_line", 4, line_id="L3", reason="changed mind"),
]


def rung_in(client: TestClient) -> dict:
    """The table's order is in the log, its typed dishes as the hub's own (a screen rings a dish in from the
    menu, tests/orders/test_prices.py); what the hub answered to the rest."""
    return client.post("/orders/o1/ops", json=own_dishes(client, [payload(o) for o in ORDER])).json()


def test_printer_specs():
    assert printers_from_env("kitchen=172.19.1.162/escpos, bar=172.19.1.14:9100/star") == [
        Printer("kitchen", "172.19.1.162", "escpos"),
        Printer("bar", "172.19.1.14:9100", "star"),
    ]
    assert printers_from_env("") == []
    with pytest.raises(ValueError):
        Printer.parse("kitchen=172.19.1.162/dotmatrix")
    with pytest.raises(ValueError):
        Printer.parse("172.19.1.162")


def test_one_fire_read_by_itself_is_the_ticket_of_the_lines_a_hub_sends_for_it():
    """`ticket_for_fire` is the tests' own (tests/printing/one_fire.py). A hub holds the order before a
    batch against the order after it (`kitchen_changes`) and makes a ticket of what that finds
    (`ticket_for`). The two are the same ticket, for a course that is fired and for everything that is left."""
    log = [*ORDER[:4]]
    for fire, course in ((op("f", "fire", 5, course="drinks"), "drinks"), (op("g", "fire", 6, course="*"), None)):
        before, after = replay(log), replay([*log, fire])
        sent, voided = kitchen_changes(before, after)
        assert sent and not voided
        for station in ("Wok", "Bar"):
            hubs = ticket_for(after, sent, station=station, ticket_no=7, course=course)
            read = ticket_for_fire(after, fire, station=station, ticket_no=7)
            assert hubs is not None and read is not None and replace(read, at=hubs.at) == hubs  # made a moment apart
        log.append(fire)
    assert [line.line_id for line in replay(log).ordered_lines() if line.fired_at is None] == []


def test_fire_makes_a_ticket_of_the_active_lines():
    state = replay(ORDER)
    ticket = ticket_for_fire(state, op("f", "fire", 5, course="*"), station="Wok", ticket_no=7)
    assert ticket is not None
    assert ticket.table == "12" and ticket.server == "Amy" and ticket.guests == 4 and ticket.ticket_no == 7
    assert [(line.qty, line.label) for line in ticket.lines] == [(1, "左宗鸡 (Qt)"), (2, "Kung Pao Chicken (Pt)")]
    assert ticket.lines[1].note == "allergy: peanut" and ticket.lines[0].seat == 2
    assert ticket_for_fire(state, op("g", "fire", 6, course="drinks"), station="Bar", ticket_no=8) is None


def test_a_note_on_a_chosen_dish_prints_under_that_dish_s_line_with_the_order_line_s_note():
    """The soup station gets "extra hot" under the soup, and the order line's own note with it; the wok's
    line, where the soup is only a word, gets the order line's note alone."""
    soup = {
        "station": "soup",
        "qty": 1,
        "label": "Miso Soup",
        "labels": [],
        "header": "L01 Sweet & Sour Chicken",
        "note": "extra hot",
    }
    wok = {
        "station": "wok1",
        "qty": 1,
        "label": "Sweet & Sour Chicken",
        "labels": ["Miso Soup", "extra hot"],
        "depths": [0, 1],
    }
    state = replay(
        [
            op("a", "create", 0, table=3, server="Amy"),
            op("b", "add_line", 1, line_id="L1", item="Sweet & Sour Chicken", qty=1, priced={"kitchen": [wok, soup]}),
            op(
                "c",
                "add_line",
                2,
                line_id="L2",
                item="Sweet & Sour Chicken",
                qty=1,
                priced={"kitchen": [wok, soup]},
                note="allergy: peanut",
            ),
        ]
    )
    ticket = ticket_for_fire(state, op("f", "fire", 5, course="*"), station="Kitchen", ticket_no=1)
    assert ticket is not None
    assert [(line.label, line.header, line.note) for line in ticket.lines] == [
        ("Sweet & Sour Chicken", None, ""),
        ("Miso Soup", "L01 Sweet & Sour Chicken", "extra hot"),
        ("Sweet & Sour Chicken", None, "allergy: peanut"),
        ("Miso Soup", "L01 Sweet & Sour Chicken", "extra hot · allergy: peanut"),
    ]
    # at the wok the soup is a choice on the dish, and what was asked of the soup stands one step in under it
    assert (ticket.lines[0].modifiers, ticket.lines[0].depths) == (("Miso Soup", "extra hot"), (0, 1))


def wait_for(predicate, seconds: float = 3.0) -> None:
    deadline = time.monotonic() + seconds
    while not predicate():
        assert time.monotonic() < deadline, "timed out"
        time.sleep(0.02)


def test_hub_prints_on_fire_and_unrouted_lines_go_to_the_first_printer():
    epson, star = FakePrinter(), FakePrinter()
    try:
        printers = [Printer("kitchen", epson.address), Printer("bar", star.address, "star")]
        service = PrintService(printers, now=lambda: T0 + 1000)
        client = TestClient(create_app(OpStore(physical=lambda: T0 + 100), printing=service))
        assert rung_in(client)["print_jobs"] == []
        fired = client.post("/orders/o1/ops", json=[payload(op("f", "fire", 5, course="*"))]).json()
        assert fired["print_jobs"] == ["f:kitchen"]  # typed lines carry no station: the first printer
        wait_for(lambda: len(epson.jobs) == 1)
        out = decode(epson.jobs[0])
        assert out.text[0] == "KITCHEN" and any("Table 12  4 guests" in t for t in out.text)
        assert "2 x Kung Pao Chicken" in out.text and out.cuts == 1
        assert star.jobs == []
        wait_for(lambda: all(j["status"] == "done" for j in client.get("/print/jobs").json()["jobs"]))
        jobs = client.get("/print/jobs").json()["jobs"]
        assert {j["done_by"] for j in jobs} == {"hub"}
        # the same fire sent again (a retry from the terminal) is one job, not two
        again = client.post("/orders/o1/ops", json=[payload(op("f", "fire", 5, course="*"))]).json()
        assert again["accepted"] == [] and again["print_jobs"] == []
        assert len(client.get("/print/jobs").json()["jobs"]) == 1
    finally:
        epson.close()
        star.close()


def test_a_ticket_slow_to_hand_over_prints_once():
    """What doubled tickets at the restaurant (2026-11-27): one printer takes every station's ticket of an
    order, a ticket each, so the later ones wait for the printer to finish the ones before. The hub's loop
    gives every job that is not done another go every few seconds, and it took a job that was still being
    handed over for one that had not gone out: the ticket printed twice."""
    sent: list[bytes] = []
    taking, free = threading.Event(), threading.Event()

    def busy(printer: str, data: bytes) -> None:
        sent.append(data)
        taking.set()
        assert free.wait(5)

    service = PrintService([Printer("kitchen", "10.0.0.5")], send=busy)
    client = TestClient(create_app(OpStore(physical=lambda: T0 + 100), printing=service))
    rung_in(client)
    fired = client.post("/orders/o1/ops", json=[payload(op("f", "fire", 5, course="*"))]).json()
    assert fired["print_jobs"] == ["f:kitchen"]
    assert taking.wait(5)  # the printer has begun to take it
    assert service.retry_pending() == 0  # the loop comes round while it does
    listed = client.get("/print/jobs").json()["jobs"][0]
    assert listed["status"] == "leased" and listed["leased_to"] == "hub"  # being written, as the list says
    assert client.post("/print/jobs/claim", json={"relay": "ipad1", "printers": ["10.0.0.5"]}).json()["job"] is None
    free.set()
    wait_for(lambda: client.get("/print/jobs").json()["jobs"][0]["status"] == "done")
    assert len(sent) == 1
    assert client.get("/print/jobs").json()["jobs"][0]["attempts"] == 1


def test_cloud_leaves_jobs_for_a_relay():
    printer = FakePrinter()
    try:
        service = PrintService([Printer("kitchen", printer.address)], direct=False)
        client = TestClient(create_app(OpStore(physical=lambda: T0 + 100), printing=service))
        rung_in(client)
        client.post("/orders/o1/ops", json=[payload(op("f", "fire", 5, course="*"))])
        listed = client.get("/print/printers").json()
        assert listed["direct"] is False and listed["printers"][0]["address"] == printer.address
        assert client.get("/print/jobs", params={"status": "queued"}).json()["jobs"][0]["job_id"] == "f:kitchen"

        claim = client.post("/print/jobs/claim", json={"relay": "ipad1", "printers": [printer.address]}).json()
        job = claim["job"]
        assert job["job_id"] == "f:kitchen" and job["leased_to"] == "ipad1"
        data = base64.b64decode(job["data_b64"])
        assert decode(data).cuts == 1
        # nobody else gets it while the lease runs
        assert (
            client.post("/print/jobs/claim", json={"relay": "mac1", "printers": [printer.address]}).json()["job"]
            is None
        )
        assert client.post("/print/jobs/claim", json={"relay": "mac1", "printers": ["10.0.0.9"]}).json()["job"] is None

        failed = client.post("/print/jobs/f:kitchen/failed", json={"by": "ipad1", "error": "no route"}).json()
        assert failed["status"] == "queued" and failed["last_error"] == "no route"
        job = client.post("/print/jobs/claim", json={"relay": "mac1", "printers": [printer.address]}).json()["job"]
        assert job["job_id"] == "f:kitchen"
        done = client.post("/print/jobs/f:kitchen/done", json={"by": "mac1"}).json()
        assert done["status"] == "done" and done["done_by"] == "mac1"
        assert client.post("/print/jobs/f:kitchen/done", json={"by": "ipad1"}).json()["done_by"] == "mac1"
        assert client.post("/print/jobs/nope/done", json={"by": "mac1"}).status_code == 404
        assert client.get("/print/jobs", params={"status": "queued"}).json()["jobs"] == []
        assert printer.jobs == []  # the cloud never touched the printer itself
    finally:
        printer.close()


def test_test_print_by_name():
    printer = FakePrinter()
    try:
        service = PrintService([Printer("kitchen", printer.address)])
        client = TestClient(create_app(OpStore(physical=lambda: T0), printing=service))
        assert client.post("/print/test", json={"printer": "bar"}).status_code == 404
        job = client.post("/print/test", json={"printer": "kitchen"}).json()
        assert job["printer"] == printer.address and job["bytes"] > 1000
        wait_for(lambda: len(printer.jobs) == 1)
        assert decode(printer.jobs[0]).text[0] == "KITCHEN"
    finally:
        printer.close()
