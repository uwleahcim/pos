"""The old POS's orders put on the hub (pos.api.oldpos): frames as the relay sends them go into the cable's
end, the hub looks at the mirror, and the checks and the tickets are looked at. The restaurant's own menu,
three printers, made-up orders."""

from __future__ import annotations

import json
import struct
from pathlib import Path

from fastapi.testclient import TestClient

from pos import localtime
from pos.api import oldpos as oldpos_api
from pos.api.app import create_app
from pos.menu.gloriafood import load_restaurant_menu
from pos.menu.service import MenuService
from pos.oldpos.cable import HELLO, ORDER, Cable, digest_of, frame
from pos.oldpos.place import VOIDED, order_id_for
from pos.oldpos.watch import KEPT, MENU, Watch
from pos.orders.numbers import OrderNumbers
from pos.printing.jobs import JobStore
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from ..printing.fake_printer import decode
from .test_reader import dish, menu_dat, record

NOW = 1_777_000_000_000
DAY = "2026-04-23"
OLD_MENU = menu_dat(("C13", "BASIL CHICKEN"), ("801", "MISO SOUP"), ("W13", "<MAI TAI"), ("~11", "NO MSG"))


class Bridge:
    """A hub with the cable. The bridge ran the day before, so the day is a new day to it and what is rung
    prints; `ran_before=False` is a bridge switched on for the first time, in the middle of a day."""

    def __init__(self, directory: Path, *, ran_before: bool = True) -> None:
        directory.mkdir(parents=True, exist_ok=True)
        (directory / MENU).write_bytes(OLD_MENU)
        if ran_before:
            (directory / KEPT).write_text(json.dumps({"file": "042226", "most": 40}))
        self.at = 1000.0
        self.seq = 0
        self.store = OpStore(physical=lambda: NOW)
        self.jobs = JobStore()
        printers = [
            Printer("wok", "w:9100", stations=("wok1", "wok2")),
            Printer("sushi", "s:9100", stations=("sushi",)),
            Printer("front", "f:9100", stations=("takeout",)),
        ]
        self.cable = Cable(directory, now=lambda: self.at)
        self.watch = Watch(directory, now=lambda: self.at)
        self.app = create_app(
            self.store,
            menu=MenuService(load_restaurant_menu()[0]),
            taxes=massachusetts(),
            printing=PrintService(printers, store=self.jobs, direct=False, now=lambda: NOW),
            numbers=OrderNumbers(self.store, now_ms=lambda: NOW),
            today=lambda: localtime.day_of(NOW),
            settings=SettingStore(),
            location="The Restaurant",
            oldpos=self.watch,
        )
        self.client = TestClient(self.app)
        self.hello(1)

    def hello(self, records: int, *, settled: bool = False) -> None:
        """The relay's hello. `settled`: it says the hub holds every order of the file, as the hub does."""
        self.seq += 1
        self.at += 2
        held = (len(self.cable.held), digest_of(self.cable.held)) if settled else (0, 0)
        said = struct.pack("<HBHHBHH", records, settled, *held, 2, 0, 0)
        self.cable.feed(frame(HELLO, self.seq, 0, b"042326" + said))

    def sent(self, number: int, kind: int, *dishes: bytes, **head: str) -> None:
        """The old POS wrote this order and the relay sent it."""
        self.seq += 1
        self.at += 2
        raw = record(number, kind, list(dishes), **head)
        self.cable.feed(frame(ORDER, self.seq, number, raw[: 512 + 36 * max(1, len(dishes))]))

    def ring(self, number: int, kind: int, *dishes: bytes, **head: str) -> int:
        """The old POS wrote this order, the relay sent it, and the hub looked."""
        self.sent(number, kind, *dishes, **head)
        return self.app.state.take_old_pos()

    def order(self, number: int) -> dict:
        return self.client.get(f"/orders/{order_id_for(str(number), DAY)}").json()

    def papers(self) -> dict[str, str]:
        return {job.job_id: "\n".join(decode(job.data).text) for job in self.jobs.pending()}


def test_a_table_order_becomes_a_check_and_its_ticket_prints(tmp_path: Path):
    bridge = Bridge(tmp_path)
    assert bridge.ring(1, 8, dish("C13", 1995, mods=("~11",)), dish("801", 350), table="K3", server="AMY") == 1
    order = bridge.order(1)
    assert (order["fields"]["order_type"], order["fields"]["table"]) == ("dine_in", "K3")
    assert order["fields"]["old_pos"] == {"number": "1", "day": DAY}
    assert [line["item"] for line in order["lines"].values()] == ["Basil Chicken", "Miso Soup"]
    papers = bridge.papers()
    assert papers, "no ticket was printed"
    assert any("NO MSG" in text for text in papers.values())


def test_the_same_order_again_changes_nothing_and_a_new_dish_prints_by_itself(tmp_path: Path):
    bridge = Bridge(tmp_path)
    bridge.ring(1, 8, dish("C13", 1995), table="K3")
    before = len(bridge.papers())
    assert bridge.ring(1, 8, dish("C13", 1995), table="K3") == 0
    assert len(bridge.papers()) == before
    assert bridge.ring(1, 8, dish("C13", 1995), dish("801", 350), table="K3") == 1
    assert len(bridge.papers()) > before
    assert [line["status"] for line in bridge.order(1)["lines"].values()] == ["active", "active"]


def test_a_dish_deleted_on_the_old_pos_is_voided_here(tmp_path: Path):
    bridge = Bridge(tmp_path)
    bridge.ring(1, 8, dish("C13", 1995), dish("801", 350), table="K3")
    bridge.ring(1, 8, dish("C13", 1995), dish("", 0, deleted=8), table="K3")
    first, second = bridge.order(1)["lines"].values()
    assert first["status"] == "active"
    assert (second["status"], second["void_reason"]) == ("void", VOIDED)
    assert any("VOID" in text for text in bridge.papers().values())


def test_a_togo_order_is_called_by_the_old_number_and_the_hubs_own_numbers_are_untouched(tmp_path: Path):
    bridge = Bridge(tmp_path)
    assert bridge.ring(7, 2, dish("C13", 1995), name="WONG", phone="6175550100") == 1
    fields = bridge.order(7)["fields"]
    assert (fields["order_type"], fields["order_no"], fields["customer_name"]) == ("takeout", 7, "WONG")


def test_a_dish_the_menu_lacks_goes_on_under_the_old_name(tmp_path: Path):
    bridge = Bridge(tmp_path)
    bridge.ring(1, 8, dish("W13", 900, printers=128), table="K3")
    assert [line["item"] for line in bridge.order(1)["lines"].values()] == ["MAI TAI"]


def test_one_order_that_cannot_go_on_does_not_hold_up_the_next(tmp_path: Path, caplog, monkeypatch):
    bridge = Bridge(tmp_path)
    real = oldpos_api.ops_for

    def refusing(old, *rest, **more):
        if old.number == "2":
            raise ValueError("made up")
        return real(old, *rest, **more)

    monkeypatch.setattr(oldpos_api, "ops_for", refusing)
    assert bridge.ring(2, 8, dish("C13", 1995), table="K2") == 0
    assert bridge.ring(3, 8, dish("C13", 1995), table="K4") == 1
    assert bridge.client.get(f"/orders/{order_id_for('2', DAY)}").status_code == 404
    assert sum("order 2 could not be put on" in line.message for line in caplog.records) == 1  # said once
    monkeypatch.setattr(oldpos_api, "ops_for", real)
    assert bridge.app.state.take_old_pos() == 1  # it was not given up: it goes on at the next look
    assert bridge.order(2)["fields"]["table"] == "K2"


def test_a_hub_without_the_cable_looks_at_nothing(tmp_path: Path):
    app = create_app(OpStore(physical=lambda: NOW), settings=SettingStore(), location="The Restaurant")
    assert app.state.oldpos is None
    assert app.state.take_old_pos() == 0


def test_a_hub_with_the_cable_numbers_its_own_to_go_orders_from_901(tmp_path: Path, monkeypatch):
    """The old POS's numbers (1 to 900) stay on its orders, so the hub's own begin past them. A hub without
    the cable counts from 1 as it did."""
    monkeypatch.delenv("DATABASE_URL", raising=False)

    def hub(watch: Watch | None):
        store = OpStore(physical=lambda: NOW)
        return create_app(store, menu=MenuService(load_restaurant_menu()[0]), taxes=massachusetts(), oldpos=watch)

    bridged = hub(Watch(tmp_path))
    assert [bridged.state.numbers.next() for _ in range(2)] == [901, 902]
    assert hub(None).state.numbers.next() == 1


def test_a_bridge_switched_on_in_the_middle_of_a_day_prints_nothing_of_what_was_rung_before(tmp_path: Path):
    """The kitchen had those orders from the old POS's own printers. They are checks here all the same, on
    the screens, and what is rung from then on prints."""
    bridge = Bridge(tmp_path, ran_before=False)
    bridge.hello(3)
    bridge.sent(1, 8, dish("C13", 1995), dish("801", 350), table="K3")
    bridge.sent(2, 2, dish("C13", 1995), name="WONG")
    assert bridge.app.state.take_old_pos() == 0  # the relay has not said that this is the whole day
    bridge.hello(3, settled=True)
    assert bridge.app.state.take_old_pos() == 2
    assert [line["item"] for line in bridge.order(1)["lines"].values()] == ["Basil Chicken", "Miso Soup"]
    assert bridge.order(2)["fields"]["order_no"] == 2
    assert bridge.papers() == {}
    assert bridge.store.owed() == []  # and nothing is left for the hub to print later

    assert bridge.ring(3, 8, dish("801", 350), table="K5") == 1  # rung after the bridge began
    new = bridge.papers()
    assert new and all("K5" in text for text in new.values())
    assert bridge.ring(1, 8, dish("C13", 1995), dish("801", 350), dish("C13", 1995, mods=("~11",)), table="K3") == 1
    added = {job: text for job, text in bridge.papers().items() if job not in new}
    assert added and all("NO MSG" in text and "Miso" not in text for text in added.values())  # the new dish alone


def test_a_dish_of_such_an_order_voided_later_prints_its_void(tmp_path: Path):
    bridge = Bridge(tmp_path, ran_before=False)
    bridge.hello(2)
    bridge.sent(1, 8, dish("C13", 1995), dish("801", 350), table="K3")
    bridge.hello(2, settled=True)
    assert bridge.app.state.take_old_pos() == 1 and bridge.papers() == {}
    bridge.ring(1, 8, dish("C13", 1995), dish("", 0, deleted=8), table="K3")
    assert any("VOID" in text for text in bridge.papers().values())  # the kitchen had the dish: it is told
