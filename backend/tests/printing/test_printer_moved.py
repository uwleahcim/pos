"""A printer that is given another address takes the papers that wait for it along (shift test of
2026-12-25, kitchen 6).

The wok's printer dies in the rush and its tickets pile up. The manager plugs in the spare, which has
another address, and types that on the wok's card. New tickets came out at once, so the kitchen took it
for mended; the tickets that had waited stayed with the dead address for the rest of the night, tried every
three seconds, and those tables were never cooked. A job is kept by its printer's address, and saving the
printers moved none."""

from __future__ import annotations

from dataclasses import replace

from pos.printing.jobs import JobStore, Lines, PgJobStore
from pos.printing.log import PgPrintLog, PrintLog
from pos.printing.printers import Printer, printers_from_setting
from pos.printing.service import PrintService
from pos.printing.ticket import DEMO
from pos.settings import SettingStore

from .. import both
from ..conftest import T0
from .test_stations import app_with, manager

kept_in = both.versions("print_job", "print_log")
"""Every test here is run on both versions of the stores (tests/both.py)."""

DEAD, SPARE, BAR, SUSHI = "10.0.0.1", "10.0.0.9", "10.0.0.2", "10.0.0.3"


class Wires:
    """The printers' side of the wire: what each address was sent, in order, and which do not answer."""

    def __init__(self, *down: str) -> None:
        self.down = set(down)
        self.got: list[tuple[str, bytes]] = []

    def __call__(self, address: str, data: bytes) -> None:
        if address in self.down:
            raise OSError("timed out")
        self.got.append((address, data))


def job_store() -> JobStore:
    """A hub's jobs, in the version the test is about."""
    return both.store(JobStore, PgJobStore)


def where(store: JobStore) -> dict[str, tuple[str, str, list[str]]]:
    """Every job the store has: where it stands, how, and where it could still go."""
    return {job.job_id: (job.printer, job.status, [address for address, _ in job.fallbacks]) for job in store.all()}


# The jobs ---------------------------------------------------------------------------------------------------


def test_the_papers_that_wait_for_a_printer_wait_at_its_new_address():
    wires, store = Wires(DEAD), job_store()
    store.write(store.create(DEAD, b"printed before it died", job_id="old"), send=Wires())
    store.create(DEAD, b"t1", job_id="t1")
    store.create(DEAD, b"t2", job_id="t2")
    store.create(BAR, b"a drink", job_id="bar", fallbacks=[(DEAD, b"a drink, at the wok")])
    store.create(SUSHI, b"a roll", job_id="sushi")
    lines = Lines(store, wires)
    assert lines.hand_over(DEAD)[0] == 0  # one failed try for both
    assert [store.get(name).failures for name in ("t1", "t2")] == [1, 1]  # type: ignore[union-attr]
    moved = store.readdress({DEAD: SPARE})
    assert sorted(job.job_id for job in moved) == ["bar", "t1", "t2"]
    assert where(store) == {
        "old": (DEAD, "done", []),  # what printed stays said of where it printed
        "t1": (SPARE, "queued", []),
        "t2": (SPARE, "queued", []),
        "bar": (BAR, "queued", [SPARE]),  # a fallback is the printer, wherever it stands
        "sushi": (SUSHI, "queued", []),
    }
    # the spare has failed nothing: its papers have both their tries at it before they look for a fallback
    assert [store.get(name).failures for name in ("t1", "t2")] == [0, 0]  # type: ignore[union-attr]
    assert [job.job_id for job in store.pending([SPARE])] == ["t1", "t2"] and store.pending([DEAD]) == []
    assert lines.hand_over(SPARE) == (2, True)
    assert wires.got == [(SPARE, b"t1"), (SPARE, b"t2")]  # each once, in the order they were queued
    assert store.readdress({}) == [] and store.readdress({"10.9.9.9": SPARE}) == []


def test_two_printers_that_change_places_take_each_other_s_papers():
    store = job_store()
    store.create(DEAD, b"wok", job_id="wok", fallbacks=[(BAR, b"wok at the bar")])
    store.create(BAR, b"bar", job_id="bar", fallbacks=[(DEAD, b"bar at the wok")])
    store.readdress({DEAD: BAR, BAR: DEAD})
    assert where(store) == {"wok": (BAR, "queued", [DEAD]), "bar": (DEAD, "queued", [BAR])}


def test_a_paper_the_hub_is_writing_as_its_printer_moves_is_the_new_address_s_when_that_try_fails():
    store = job_store()
    job = store.create(DEAD, b"t1", job_id="t1")
    store.create(DEAD, b"t2", job_id="t2")
    wires = Wires()

    def dies(address: str, data: bytes) -> None:
        store.readdress({DEAD: SPARE})  # the manager saves the card while the dead printer is being tried
        raise OSError("timed out")

    assert store.write(job, send=dies, at=DEAD) == "failed"
    assert where(store) == {"t1": (SPARE, "queued", []), "t2": (SPARE, "queued", [])}
    assert Lines(store, wires).sweep() == 2 and wires.got == [(SPARE, b"t1"), (SPARE, b"t2")]


# The hub's printing -----------------------------------------------------------------------------------------


def cards(wok: str, *, dialect: str = "escpos") -> list[Printer]:
    return [
        Printer("wok", wok, id="wok", dialect=dialect),
        Printer("bar", BAR, id="bar", fallbacks=("wok",)),
    ]


def printing_with(printers, wires: Wires, clock: list[int]) -> PrintService:
    made = PrintService(
        printers, store=job_store(), log=both.store(PrintLog, PgPrintLog), send=wires, now=lambda: clock[0]
    )
    made._start = lambda job: None  # nothing is written as it is queued: `retry_pending` does it
    made.station_names = lambda: {"wok": "Wok", "bar": "Bar"}
    return made


def test_a_spare_at_another_address_prints_what_waited_for_the_dead_printer():
    wires, clock = Wires(DEAD), [T0]
    printing = printing_with(cards(DEAD), wires, clock)
    for name in ("t1", "t2", "t3"):
        printing.queue(DEMO, printing.printers[0], job_id=name)
    clock[0] = T0 + 3000
    assert printing.retry_pending() == 0
    before, printing.printers = printing.printers, cards(SPARE)
    assert printing.follow(before, printing.printers) == 3
    clock[0] = T0 + 6000
    printing.queue(DEMO, printing.printers[0], job_id="t4")  # the next table's, as it always printed
    assert printing.retry_pending() == 4
    assert [address for address, _ in wires.got] == [SPARE] * 4  # the three that waited first, each once
    assert len({data for _, data in wires.got[:3]}) == 1 and printing.store.pending() == []
    for name in ("t1", "t2", "t3"):
        entry = printing.log.get(name)[0]
        # printed at its own printer, after the tries the dead one failed: not "at another printer instead"
        assert entry.printed and not entry.elsewhere and (entry.address, entry.tries) == (SPARE, 1)
        assert [e.what for e in entry.events] == ["failed", "printed"]
    assert printing.follow(printing.printers, printing.printers) == 0  # a save that moves no printer moves no paper


def test_a_paper_that_went_to_a_fallback_and_one_that_falls_back_to_the_printer_know_its_new_address():
    wires, clock = Wires(DEAD, BAR), [T0]
    printing = printing_with(cards(DEAD), wires, clock)
    printing.queue(DEMO, printing.printers[1], job_id="drink")  # the bar's, which falls back to the wok
    for n in range(2):
        clock[0] = T0 + (n + 1) * 3000
        assert printing.retry_pending() == 0
    assert printing.store.get("drink").printer == DEAD  # type: ignore[union-attr]  # at its fallback, which is dead too
    before, printing.printers = printing.printers, cards(SPARE)
    assert printing.follow(before, printing.printers) == 1
    clock[0] = T0 + 9000
    assert printing.retry_pending() == 1 and [address for address, _ in wires.got] == [SPARE]
    entry = printing.log.get("drink")[0]
    assert entry.elsewhere and (entry.address, entry.printed_on, entry.printed_name) == (BAR, SPARE, "Wok")


def test_a_printer_given_another_language_with_its_address_keeps_its_papers_where_they_were():
    """The papers were drawn in the old printer's language. Sent to a printer that speaks another they
    would come out as rubbish, so they are left as they were (in the print log's Problems, to reprint)."""
    wires, clock = Wires(DEAD), [T0]
    printing = printing_with(cards(DEAD), wires, clock)
    printing.queue(DEMO, printing.printers[0], job_id="t1")
    before, printing.printers = printing.printers, cards(SPARE, dialect="star")
    assert printing.follow(before, printing.printers) == 0
    assert printing.store.get("t1").printer == DEAD  # type: ignore[union-attr]
    assert printing.retry_pending() == 0 and wires.got == []


def test_saving_a_printer_s_card_with_another_address_moves_its_waiting_papers():
    wires, clock, settings = Wires(DEAD), [T0], SettingStore()
    printing = printing_with(lambda: printers_from_setting(settings.get("printers")), wires, clock)
    c = app_with(printing, settings)
    card = {"id": "wok", "stations": ["wok1"], "address": DEAD, "dialect": "escpos"}
    asked = {"printers": [card, {"id": "bar", "stations": ["bar"], "address": BAR}], "takeout_station": ""}
    assert c.put("/settings/printers", headers=manager(c), json=asked).status_code == 200
    for name in ("t1", "t2"):
        printing.queue(DEMO, printing.printers[0], job_id=name)
    assert printing.retry_pending() == 0
    asked["printers"][0] = replace_address(card, SPARE)
    assert c.put("/settings/printers", headers=manager(c), json=asked).status_code == 200
    assert printing.retry_pending() == 2 and [address for address, _ in wires.got] == [SPARE, SPARE]
    listed = c.get("/print/log", headers=manager(c), params={"only": "trouble"}).json()["prints"]
    assert sorted((p["job_id"], p["status"], p["address"]) for p in listed) == [
        ("t1", "printed", SPARE),
        ("t2", "printed", SPARE),
    ]


def replace_address(card: dict, address: str) -> dict:
    return {**card, "address": address}


@both.only("memory")  # no store is asked anything
def test_a_card_is_a_printer_by_its_id():
    """Nothing is asked of the job store for printers that stayed where they were, came new or went."""
    wok = Printer("wok", DEAD, id="wok")
    printing = PrintService([wok], store=JobStore())
    printing.store.readdress = None  # type: ignore[method-assign, assignment]
    assert printing.follow([wok], [wok, Printer("bar", BAR, id="bar")]) == 0
    assert printing.follow([wok], [replace(wok, id="other", address=SPARE)]) == 0
    assert printing.follow([wok], []) == 0
