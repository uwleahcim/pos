"""The old POS's folder read straight, on a hub on the same computer (pos.oldpos.folder): a folder stands in for
`pos-cdrive/WELLGIN`, the stations' writes are made to it, and the watch and the hub take what the mirror then
holds. The restaurant's own menu, made-up orders."""

from __future__ import annotations

import json
import os
import stat
from datetime import date
from decimal import Decimal
from pathlib import Path
from typing import Any

from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.menu.gloriafood import load_restaurant_menu
from pos.menu.service import MenuService
from pos.oldpos import folder as folder_mod
from pos.oldpos.cable import STATUS
from pos.oldpos.folder import SWEEP, Folder, newest_day
from pos.oldpos.place import order_id_for
from pos.oldpos.reader import RECORD
from pos.oldpos.watch import KEPT, MENU, Watch, words
from pos.orders.numbers import OrderNumbers
from pos.printing.jobs import JobStore
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from .test_reader import dish, menu_dat, record

NOW = 1_777_000_000_000
DAY = "2026-04-23"
NAME = "042326"
OLD_MENU = menu_dat(("C13", "BASIL CHICKEN"), ("801", "MISO SOUP"), ("~11", "NO MSG"))
AT = 1_776_960_000.0  # 23 April 2026, for the folder's clock


class Station:
    """The old POS's folder as the stations keep it: the day's file, record for record, and MENU.DAT."""

    def __init__(self, source: Path) -> None:
        source.mkdir(parents=True, exist_ok=True)
        self.source = source
        (source / MENU).write_bytes(OLD_MENU)
        (source / NAME).write_bytes(bytes(RECORD))  # record 0 is empty, as the old POS makes the file

    def write(self, number: int, kind: int, *dishes: bytes, paid: bool = False, **head: Any) -> None:
        raw = bytearray(record(number, kind, list(dishes), **head))
        raw[258] = 1 if paid else 0
        with open(self.source / NAME, "r+b") as file:
            file.seek(number * RECORD)
            file.write(raw)


class Hub:
    def __init__(self, tmp: Path, *, prints: bool, ran_before: bool = True) -> None:
        self.station = Station(tmp / "WELLGIN")
        self.mirror = tmp / "oldpos"
        self.mirror.mkdir()
        if ran_before:
            (self.mirror / KEPT).write_text(json.dumps({"file": "042226", "most": 40}))
        self.at = AT
        self.folder = Folder(self.station.source, self.mirror, now=lambda: self.at)
        self.store = OpStore(physical=lambda: NOW)
        self.jobs = JobStore()
        printers = [
            Printer("wok", "w:9100", stations=("wok1", "wok2")),
            Printer("front", "f:9100", stations=("takeout",)),
        ]
        self.app = create_app(
            self.store,
            menu=MenuService(load_restaurant_menu()[0]),
            taxes=massachusetts(),
            printing=PrintService(printers, store=self.jobs, direct=False, now=lambda: NOW),
            numbers=OrderNumbers(self.store, now_ms=lambda: NOW),
            today=lambda: localtime.day_of(NOW),
            settings=SettingStore(),
            location="The Restaurant",
            oldpos=Watch(self.mirror, now=lambda: self.at),
        )
        from pos.api.oldpos import add_old_pos

        add_old_pos(self.app, self.app.state.oldpos, prints=prints)
        self.client = TestClient(self.app)

    def look(self) -> int:
        self.at += 1
        self.folder.step()
        return self.app.state.take_old_pos()

    def order(self, number: int) -> dict:
        return self.client.get(f"/orders/{order_id_for(str(number), DAY)}").json()


def test_the_days_file_is_the_newest_date_and_nothing_far_ahead():
    names = ["041926", "042326", "042226", "042326.BIL", "012425.SVR", "CUSTOMER.DAT", "123125", "042526"]
    assert newest_day(names, date(2026, 4, 23)) == "042326"
    assert newest_day(names + ["042426"], date(2026, 4, 23)) == "042426"  # the clock a little behind
    assert newest_day(["123125", "010126"], date(2026, 1, 1)) == "010126"  # across the new year
    assert newest_day(["CUSTOMER.DAT"], date(2026, 4, 23)) is None


def test_an_order_rung_on_a_station_is_a_check_here_and_prints_nothing(tmp_path: Path):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995, mods=("~11",)), dish("801", 350), table="K3", server="AMY")
    assert hub.look() == 1
    order = hub.order(1)
    assert (order["fields"]["order_type"], order["fields"]["table"]) == ("dine_in", "K3")
    assert [line["item"] for line in order["lines"].values()] == ["Basil Chicken", "Miso Soup"]
    assert list(hub.jobs.pending()) == []  # the old POS's own print bridge printed it
    # a dish rung later, and the void of one: on the check, and still nothing prints
    hub.station.write(1, 8, dish("C13", 1995, mods=("~11",)), dish("801", 350, deleted=8), dish("801", 350))
    assert hub.look() == 1
    lines = list(hub.order(1)["lines"].values())
    assert len(lines) == 3 and sum(1 for line in lines if line.get("voided")) == 1
    assert list(hub.jobs.pending()) == []
    assert hub.look() == 0  # the same file again: nothing


def test_with_printing_on_what_is_rung_prints(tmp_path: Path):
    hub = Hub(tmp_path, prints=True)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    assert hub.look() == 1
    assert list(hub.jobs.pending())


def test_a_record_that_changes_between_the_two_reads_waits_for_the_next_look(tmp_path: Path, monkeypatch):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    real = Folder._read
    reads = {"n": 0}

    def caught(self: Folder, name: str) -> bytes:
        data = real(self, name)
        reads["n"] += 1
        if reads["n"] == 2:  # a station wrote order 1 between the two reads
            hub.station.write(1, 8, dish("C13", 1995), dish("801", 350), table="K3")
            data = real(self, name)
        return data

    monkeypatch.setattr(Folder, "_read", caught)
    assert hub.look() == 0  # the two reads disagreed: nothing of it is in the mirror yet
    assert hub.folder.unsettled == {1}
    monkeypatch.setattr(Folder, "_read", real)
    assert hub.look() == 1
    assert len(hub.order(1)["lines"]) == 2


def test_a_look_with_nothing_changed_reads_nothing(tmp_path: Path, monkeypatch):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    hub.look()
    reads = {"n": 0}
    real = Folder._read

    def counted(self: Folder, name: str) -> bytes:
        reads["n"] += 1
        return real(self, name)

    monkeypatch.setattr(Folder, "_read", counted)
    hub.look()
    assert reads["n"] == 0
    hub.at += SWEEP  # a sweep reads it all the same
    hub.look()
    assert reads["n"] == 2


def test_the_old_pos_folder_is_never_written(tmp_path: Path):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    for path in hub.station.source.iterdir():
        path.chmod(stat.S_IRUSR)
    hub.station.source.chmod(stat.S_IRUSR | stat.S_IXUSR)
    try:
        before = {p.name: p.read_bytes() for p in hub.station.source.iterdir()}
        assert hub.look() == 1  # a read-only folder is all it needs
        assert {p.name: p.read_bytes() for p in hub.station.source.iterdir()} == before
    finally:
        hub.station.source.chmod(0o755)


def test_the_menu_is_copied_and_a_switched_on_bridge_prints_nothing_old(tmp_path: Path):
    hub = Hub(tmp_path, prints=True, ran_before=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    hub.station.write(2, 8, dish("801", 350), table="K4")
    hub.look()  # the folder is read once: the watch begins with the day as it stands
    hub.look()
    assert (hub.mirror / MENU).read_bytes() == OLD_MENU
    assert hub.order(1)["lines"] and hub.order(2)["lines"]
    assert list(hub.jobs.pending()) == []
    hub.station.write(3, 8, dish("C13", 1995), table="K5")
    assert hub.look() == 1
    assert list(hub.jobs.pending())  # rung after it began: prints, printing being on


def test_a_folder_that_cannot_be_read_says_so(tmp_path: Path, monkeypatch):
    hub = Hub(tmp_path, prints=False)
    hub.look()
    lines, well = words(hub.mirror, hub.at)
    assert well and any("folder was read" in line for line in lines)
    monkeypatch.setattr(folder_mod.os, "listdir", lambda _p: (_ for _ in ()).throw(PermissionError("denied")))
    monkeypatch.setattr(folder_mod, "LIST_SECONDS", 0.0)
    hub.at += 120
    hub.folder.step()
    status = json.loads((hub.mirror / STATUS).read_text())
    assert "denied" in status["problem"]
    lines, well = words(hub.mirror, hub.at)
    assert not well and any("NOT being read" in line for line in lines)


def test_a_new_days_file_is_taken_up(tmp_path: Path):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    hub.look()
    (hub.station.source / "042426").write_bytes(bytes(RECORD) + record(1, 8, [dish("801", 350)], table="K9"))
    hub.at += 86_400
    os.utime(hub.station.source / "042426")
    hub.look()
    assert hub.folder.name == "042426"
    assert (hub.mirror / "042426").exists()


def test_paid_on_the_old_pos_closes_the_check_here_and_counts_its_money(tmp_path: Path):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    hub.look()
    assert hub.order(1)["status"] == "open"
    hub.station.write(1, 8, dish("C13", 1995), table="K3", paid=True)
    assert hub.look() == 1
    order = hub.order(1)
    assert order["status"] == "closed"
    (payment,) = order["payments"].values()
    assert (payment["method"], payment["note"]) == ("elsewhere", "Paid on the old POS")
    assert Decimal(payment["amount"]) >= Decimal("19.95")  # the dish and its tax
    assert hub.look() == 0  # read again: nothing more


def test_changed_on_the_old_pos_after_it_was_paid_opens_changes_and_closes_again(tmp_path: Path):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3", paid=True)
    hub.look()
    assert hub.order(1)["status"] == "closed"
    hub.station.write(1, 8, dish("C13", 1995), dish("801", 350), table="K3", paid=True)
    hub.look()
    order = hub.order(1)
    assert order["status"] == "closed" and len(order["lines"]) == 2
    assert len(order["payments"]) == 2  # the first payment, and what the soup added
    hub.station.write(1, 8, dish("C13", 1995), dish("801", 350), table="K3", paid=False)
    hub.look()
    assert hub.order(1)["status"] == "open"  # opened again on the old POS


def test_a_screen_here_cannot_change_or_pay_the_old_pos_s_check(tmp_path: Path):
    hub = Hub(tmp_path, prints=False)
    hub.station.write(1, 8, dish("C13", 1995), table="K3")
    hub.look()
    order_id = order_id_for("1", DAY)
    line_id = next(iter(hub.order(1)["lines"]))
    hlc = f"{NOW:013d}-0000-ipad1"

    def op(n: int, kind: str, data: dict) -> dict:
        return {
            "op_id": f"ipad1:{n}",
            "order_id": order_id,
            "hlc": hlc.replace("-0000-", f"-{n:04d}-"),
            "device": "ipad1",
            "kind": kind,
            "data": data,
        }

    sent = [
        op(1, "pay", {"payment_id": "p1", "method": "cash", "amount": "5.00"}),
        op(2, "void_line", {"line_id": line_id, "reason": "x"}),
        op(3, "done", {"station": "wok1", "line_ids": [line_id]}),
    ]
    answer = hub.client.post(f"/orders/{order_id}/ops", json=sent).json()
    assert answer["accepted"] == ["ipad1:3"]  # the kitchen's own word that it made the dish
    assert {r["op_id"] for r in answer["refused"]} == {"ipad1:1", "ipad1:2"}
    assert all("old DOS POS" in r["message"] for r in answer["refused"])
    assert hub.order(1)["payments"] == {}


def test_an_open_order_whose_subtotal_lags_its_dishes_is_taken_all_the_same(tmp_path: Path):
    """13 December 2026: an open order of twelve dishes whose subtotal counted only the first eight. The
    folder's two reads agree, so it is whole, and it goes on with every dish."""
    hub = Hub(tmp_path, prints=False)
    hub.station.write(6, 2, dish("C13", 1995), dish("801", 350), subtotal=1995)
    assert hub.look() == 1
    assert len(hub.order(6)["lines"]) == 2
