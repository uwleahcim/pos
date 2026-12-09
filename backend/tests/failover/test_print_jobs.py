"""Audit of 2026-11-29, workstream 7, item 1: the print jobs are kept in PostgreSQL.

They were in the hub's memory. A hub that started again (every `hubctl update`) had forgotten the papers that
waited for a printer that was off, the future orders' tickets and which jobs had printed; the hub that took
over had never known them. A job is a row now (`print_job`), changed one transaction at a time by whoever
has it: the hub's own lines, a relay, another hub."""

from __future__ import annotations

import threading
from typing import Any

import pytest

from pos import db
from pos.printing import jobs as module
from pos.printing.jobs import (
    DONE_KEPT_SECONDS,
    FALLBACK_AFTER,
    HUB_LEASE,
    LEASE_SECONDS,
    JobStore,
    Lines,
    PgJobStore,
    PrintJob,
    default_jobs,
)
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.printing.ticket import DEMO
from pos.sync.pgstore import ReadOnlyError

from ..migrations.conftest import (
    BEFORE,
    STANDBY,
    Scratch,
    a_hub_on,
    has_followed,
    needs_database,
    the_build_before,
    until,
)

pytestmark = needs_database

T0 = 1_800_000_000.0  # the hub's wall clock, in seconds
WOK, BAR, PASS = "10.0.0.1", "10.0.0.2", "10.0.0.3"
PAPER = b"\x1b@" + b"a kitchen ticket, drawn " * 4000
OTHER = b"\x1b@" + b"the same ticket for the next printer " * 4000


class Hub:
    """A hub's job store whose clock the test holds, and what its printers were handed. `again()` is the hub
    started again on the same database: a new program, nothing in its memory."""

    def __init__(self, scratch: Scratch, *, url: str | None = None, hold: float = HUB_LEASE) -> None:
        self.now = T0
        self.got: list[tuple[str, bytes]] = []
        self.down: set[str] = set()
        self.told: list[tuple[str, str, str, str]] = []  # job, what, detail, the printer it stood at
        self._made = (url or scratch.url, hold)
        self.store: PgJobStore | None = None
        self.again()

    def again(self) -> PgJobStore:
        if self.store is not None:
            self.store.close()
        url, hold = self._made
        self.store = PgJobStore(url, clock=lambda: self.now, hold=hold)
        self.store.watch = lambda job, what, detail: self.told.append((job.job_id, what, detail, job.printer))
        self.lines = Lines(self.store, self.send)
        return self.store

    def send(self, printer: str, data: bytes) -> None:
        if printer in self.down:
            raise OSError("out of paper")
        self.got.append((printer, data))

    def close(self) -> None:
        assert self.store is not None
        self.store.close()


@pytest.fixture
def hub(scratch: Scratch):
    made = Hub(scratch)
    try:
        yield made
    finally:
        made.close()


def kept(scratch: Scratch) -> dict[str, dict[str, Any]]:
    """The rows as they are, by job."""
    return {row["job_id"]: row for row in scratch.records("print_job")}


def waiting(store: JobStore, printers: list[str] | None = None) -> list[str]:
    return [job.job_id for job in store.pending(printers)]


# The same calls as in memory ---------------------------------------------------------------------------------


def test_a_job_is_a_row_and_is_handed_back_whole(scratch: Scratch, hub: Hub):
    job = hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])
    assert (job.job_id, job.printer, job.data, job.status, job.created) == ("j1", WOK, PAPER, "queued", T0)
    assert job.fallbacks == [(BAR, OTHER)] and (job.attempts, job.failures, job.moved, job.not_before) == (0, 0, 0, 0)
    assert hub.store.get("j1") == job and hub.store.get("nope") is None
    row = kept(scratch)["j1"]
    assert (row["printer"], row["status"], row["fallback_printers"]) == (WOK, "queued", [BAR])
    # the lists a hub asks for every few seconds carry no paper, and still say how big it is
    (listed,) = hub.store.pending()
    assert (listed.job_id, listed.data, listed.fallbacks, listed.bytes) == ("j1", b"", [(BAR, b"")], len(PAPER))
    assert [(j.job_id, j.bytes) for j in hub.store.all()] == [("j1", len(PAPER))]
    assert len(hub.store.create(WOK, PAPER).job_id) == 32  # and one that is given no id gets one


def test_the_same_job_asked_for_twice_is_one_job(scratch: Scratch, hub: Hub):
    hub.store.create(WOK, PAPER, job_id="j1")
    again = hub.store.create(BAR, OTHER, job_id="j1", delay=600)
    assert (again.printer, again.data, again.not_before) == (WOK, PAPER, 0.0)
    assert list(kept(scratch)) == ["j1"]


def test_the_hub_writes_a_job_and_it_lets_go_of_its_paper(scratch: Scratch, hub: Hub):
    job = hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])
    hub.now += 5
    assert hub.store.write(job, send=hub.send) == "printed"
    assert hub.got == [(WOK, PAPER)]
    # the job that was handed in is brought up to date, as the one in memory is the job itself
    assert (job.status, job.done_by, job.done_at, job.attempts) == ("done", "hub", T0 + 5, 1)
    assert job.data == b"" and job.fallbacks == [(BAR, b"")] and job.bytes == len(PAPER)
    assert hub.store.get("j1") == job and waiting(hub.store) == []
    assert hub.told == [("j1", "printed", "hub", WOK)]
    row = kept(scratch)["j1"]
    assert (row["size"], row["data"], row["fallback_data"]) == (len(PAPER), "\\x", ["\\x"])
    # asked for again, it is the same job: nothing prints twice
    assert hub.store.create(WOK, PAPER, job_id="j1").status == "done"
    assert hub.store.write(job, send=hub.send) == "printed" and len(hub.got) == 1


def test_a_relay_is_handed_the_oldest_job_for_a_while_and_the_first_report_wins(hub: Hub):
    hub.store.create(WOK, b"first", job_id="j1")
    hub.store.create(WOK, b"second", job_id="j2")
    hub.store.create(BAR, b"a drink", job_id="j3")
    claimed = hub.store.claim([WOK], "ipad1")
    assert claimed is not None and (claimed.job_id, claimed.data, claimed.leased_to) == ("j1", b"first", "ipad1")
    assert (claimed.status, claimed.attempts, claimed.lease_until) == ("leased", 1, T0 + LEASE_SECONDS)
    assert waiting(hub.store, [WOK]) == ["j2"]  # what is leased is nobody else's
    second = hub.store.claim([WOK], "ipad2")
    assert second is not None and second.job_id == "j2"
    assert hub.store.claim([WOK], "ipad3") is None and hub.store.claim([], "ipad3") is None
    done = hub.store.done("j1", "ipad1")
    assert (done.status, done.done_by, done.data, done.bytes) == ("done", "ipad1", b"", 5)
    assert hub.store.done("j1", "ipad2").done_by == "ipad1"  # told twice: the first one printed it
    assert [told[:3] for told in hub.told] == [("j1", "printed", "ipad1")]
    with pytest.raises(KeyError):
        hub.store.done("never-made", "ipad1")
    with pytest.raises(KeyError):
        hub.store.failed("never-made", "ipad1", "no route")


def test_a_relay_that_goes_quiet_loses_the_job_to_the_next(hub: Hub):
    hub.store.create(WOK, PAPER, job_id="j1")
    assert hub.store.claim([WOK], "ipad1") is not None
    hub.now += LEASE_SECONDS - 1
    assert hub.store.claim([WOK], "ipad2") is None and waiting(hub.store) == []
    hub.now += 1
    assert waiting(hub.store) == ["j1"]
    taken = hub.store.claim([WOK], "ipad2")
    assert taken is not None and (taken.leased_to, taken.attempts) == ("ipad2", 2)
    # the one that went quiet tells of its try long after: nothing of the job as it stands
    stale = hub.store.failed("j1", "ipad1", "no route to host")
    assert (stale.status, stale.leased_to, stale.failures, stale.last_error) == ("leased", "ipad2", 0, None)
    assert hub.told == []


def test_a_job_moves_to_its_fallback_after_two_failed_tries_and_round_again(scratch: Scratch, hub: Hub):
    hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])
    for nth in range(FALLBACK_AFTER):
        assert hub.store.claim([WOK], "ipad1") is not None
        failed = hub.store.failed("j1", "ipad1", "cover open")
        assert failed.status == "queued" and failed.leased_to is None  # back in the queue at once
        assert failed.last_error == "cover open"
        if nth < FALLBACK_AFTER - 1:
            assert (failed.printer, failed.failures, failed.moved) == (WOK, nth + 1, 0)
    assert (failed.printer, failed.data, failed.fallbacks) == (BAR, OTHER, [(WOK, PAPER)])
    assert (failed.failures, failed.moved, failed.attempts) == (0, 1, FALLBACK_AFTER)
    assert hub.told == [
        ("j1", "failed", "cover open", WOK),
        ("j1", "failed", "cover open", BAR),  # (told with the job as it stood after: at its next printer)
        ("j1", "moved", WOK, BAR),
    ]
    row = kept(scratch)["j1"]
    assert (row["printer"], row["fallback_printers"], row["moved"]) == (BAR, [WOK], 1)
    assert hub.store.claim([WOK], "ipad1") is None  # no longer this printer's
    for _ in range(FALLBACK_AFTER):  # the fallback fails it too: round again, to where it began
        assert hub.store.claim([BAR], "ipad1") is not None
        back = hub.store.failed("j1", "ipad1", "no paper")
    assert (back.printer, back.data, back.fallbacks, back.moved) == (WOK, PAPER, [(BAR, OTHER)], 2)


def test_what_the_hubs_write_says_of_a_job(hub: Hub):
    job = hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])
    # a relay has it: left to the relay
    assert hub.store.claim([WOK], "ipad1") is not None
    assert hub.store.write(job, send=hub.send) == "taken" and job.leased_to == "ipad1"
    assert hub.store.failed("j1", "ipad1", "no route").status == "queued"
    # written from another printer's line: not that line's
    assert hub.store.write(job, send=hub.send, at=BAR) == "moved" and hub.got == []
    # the printer does not take it: a failed try, and the job is back for the next
    hub.down.add(WOK)
    assert hub.store.write(job, send=hub.send, at=WOK) == "failed"
    assert (job.status, job.leased_to, job.last_error, job.printer, job.moved) == (
        "queued",
        None,
        "out of paper",
        BAR,
        1,
    )
    assert hub.told[-2:] == [("j1", "failed", "out of paper", BAR), ("j1", "moved", WOK, BAR)]
    assert hub.store.write(job, send=hub.send) == "printed" and hub.got == [(BAR, OTHER)]
    assert hub.store.write(job, send=hub.send) == "printed" and len(hub.got) == 1  # done already
    # a job that printed so long ago that it is forgotten is one that printed
    assert hub.store.write(PrintJob("long-gone", WOK, b"", T0), send=hub.send) == "printed" and len(hub.got) == 1


def test_a_write_that_is_cut_off_by_the_hub_stopping_puts_the_job_back(hub: Hub):
    job = hub.store.create(WOK, PAPER, job_id="j1")

    def stopping(printer: str, data: bytes) -> None:
        raise KeyboardInterrupt

    with pytest.raises(KeyboardInterrupt):
        hub.store.write(job, send=stopping)
    now = hub.store.get("j1")
    assert now is not None and (now.status, now.leased_to, now.attempts, now.failures) == ("queued", None, 1, 0)
    assert waiting(hub.store) == ["j1"]


def test_a_future_orders_ticket_is_nobodys_before_its_time(hub: Hub):
    job = hub.store.create(WOK, PAPER, job_id="later", delay=1800)
    hub.store.create(WOK, b"now", job_id="now")
    assert job.not_before == T0 + 1800 and hub.store.due_in(job) == 1800
    assert waiting(hub.store) == ["now"]
    claimed = hub.store.claim([WOK], "ipad1")
    assert claimed is not None and claimed.job_id == "now" and hub.store.claim([WOK], "ipad1") is None
    hub.store.done("now", "ipad1")
    hub.now += 1799
    assert waiting(hub.store) == [] and hub.store.due_in(job) == 1
    hub.now += 1
    assert waiting(hub.store) == ["later"] and hub.store.due_in(job) == 0


def test_a_printer_that_fails_a_paper_has_failed_the_ones_behind_it(hub: Hub):
    leased = hub.store.create(WOK, b"taken", job_id="j4")  # the oldest at the wok, and a relay has it
    behind = [hub.store.create(WOK, f"paper {n}".encode(), job_id=f"j{n}", fallbacks=[(BAR, b"x")]) for n in (1, 2)]
    elsewhere = hub.store.create(BAR, b"a drink", job_id="j3")
    taken = hub.store.claim([WOK], "ipad1")
    assert taken is not None and taken.job_id == "j4"
    hub.store.missed([*behind, elsewhere, leased, PrintJob("gone", WOK, b"", T0)], WOK, "timed out")
    assert [(j.attempts, j.failures, j.last_error, j.printer) for j in behind] == [(1, 1, "timed out", WOK)] * 2
    # what a relay is printing is passed over: the try is not its, and nothing is said of it
    held = hub.store.get("j4")
    assert held is not None
    assert (held.status, held.leased_to, held.attempts, held.failures) == ("leased", "ipad1", 1, 0)
    assert held.last_error is None
    assert (leased.status, leased.attempts, leased.last_error) == ("queued", 0, None)  # nor is it brought up to date
    assert hub.store.get("j3").attempts == 0 and hub.store.get("j3").last_error is None  # not this printer's
    assert [told[:2] for told in hub.told] == [("j1", "failed"), ("j2", "failed")]
    hub.store.missed(behind, WOK, "timed out")
    assert [(j.attempts, j.printer, j.moved) for j in behind] == [(2, BAR, 1)] * 2  # brought up to date, in place
    assert [told[:3] for told in hub.told if told[1] == "moved"] == [("j1", "moved", WOK), ("j2", "moved", WOK)]
    hub.store.missed([], WOK, "nothing behind")


def test_a_line_hands_a_printer_its_papers_oldest_first_and_stops_at_the_first_it_fails(hub: Hub):
    for n in (1, 2, 3):
        hub.store.create(WOK, f"wok {n}".encode(), job_id=f"w{n}", fallbacks=[(PASS, f"wok {n} at the pass".encode())])
    hub.store.create(BAR, b"bar 1", job_id="b1")
    hub.down.add(WOK)
    assert hub.lines.sweep() == 1 and hub.got == [(BAR, b"bar 1")]  # the bar prints; the wok costs one try each
    assert [(j.job_id, j.attempts, j.printer) for j in hub.store.pending()] == [(f"w{n}", 1, WOK) for n in (1, 2, 3)]
    assert hub.lines.sweep() == 0  # the second try: everything in the line moves on
    assert [(j.job_id, j.printer) for j in hub.store.pending()] == [(f"w{n}", PASS) for n in (1, 2, 3)]
    assert hub.lines.sweep() == 3
    assert hub.got[1:] == [(PASS, f"wok {n} at the pass".encode()) for n in (1, 2, 3)]
    assert waiting(hub.store) == []


def test_the_lines_threads_print_side_by_side_from_the_database(hub: Hub):
    for n in range(6):
        hub.store.create(WOK if n % 2 else BAR, f"paper {n}".encode(), job_id=f"j{n}")
    hub.lines.wake_all()
    assert until(lambda: len(hub.got) == 6 and not hub.lines.working())
    assert [data for printer, data in hub.got if printer == WOK] == [b"paper 1", b"paper 3", b"paper 5"]
    assert [data for printer, data in hub.got if printer == BAR] == [b"paper 0", b"paper 2", b"paper 4"]
    assert all(row["status"] == "done" for row in kept_rows(hub))


def kept_rows(hub: Hub) -> list[dict[str, Any]]:
    assert hub.store is not None
    return [{"job_id": job.job_id, "status": job.status} for job in hub.store.all()]


# What printed is forgotten after a while ----------------------------------------------------------------------


def test_a_job_that_printed_is_forgotten_after_six_hours_and_one_that_waits_never(scratch: Scratch, hub: Hub):
    printed = hub.store.create(WOK, PAPER, job_id="printed")
    hub.store.create(WOK, PAPER, job_id="waits", fallbacks=[(BAR, OTHER)])
    assert hub.store.write(printed, send=hub.send) == "printed"
    hub.now += DONE_KEPT_SECONDS - 1
    hub.store.create(BAR, b"x", job_id="later")
    assert sorted(kept(scratch)) == ["later", "printed", "waits"]
    hub.now += 1
    hub.store.create(BAR, b"x", job_id="later still")
    assert sorted(kept(scratch)) == ["later", "later still", "waits"]
    hub.now += 30 * 24 * 3600
    hub.store.create(BAR, b"x", job_id="a month on")
    still = hub.store.get("waits")
    assert still is not None and still.data == PAPER and still.fallbacks == [(BAR, OTHER)]
    with pytest.raises(KeyError):
        hub.store.done("printed", "ipad1")  # so long ago that it is forgotten


def test_no_more_printed_jobs_are_remembered_than_the_most_kept(scratch: Scratch, hub: Hub, monkeypatch):
    monkeypatch.setattr(module, "DONE_KEPT", 3)
    for n in range(6):
        job = hub.store.create(WOK, b"x", job_id=f"j{n}")
        hub.now += 1
        assert hub.store.write(job, send=hub.send) == "printed"
    hub.store.create(WOK, b"x", job_id="waits")
    assert sorted(kept(scratch)) == ["j3", "j4", "j5", "waits"]  # the oldest went first


# A hub that starts again ---------------------------------------------------------------------------------------


def test_what_waited_when_the_hub_stopped_prints_once_after_the_start(hub: Hub):
    """The wok's printer was off through a `hubctl update`: its papers are still the hub's to print, in the
    order they were sent, and the ones that printed before the stop do not print again."""
    hub.down.add(WOK)
    for n in (1, 2):
        hub.store.create(WOK, f"wok {n}".encode(), job_id=f"w{n}")
    hub.store.create(BAR, b"bar 1", job_id="b1")
    assert hub.lines.sweep() == 1
    store = hub.again()  # the hub after the update: nothing in its memory
    assert [(j.job_id, j.attempts, j.last_error) for j in store.pending()] == [
        ("w1", 1, "out of paper"),
        ("w2", 1, "out of paper"),
    ]
    hub.down.clear()  # and somebody switched the printer on
    assert hub.lines.sweep() == 2
    assert hub.got == [(BAR, b"bar 1"), (WOK, b"wok 1"), (WOK, b"wok 2")]
    for job_id, paper in (("b1", b"bar 1"), ("w1", b"wok 1")):  # the order's tickets asked for again
        assert store.create(BAR, paper, job_id=job_id).status == "done"
    assert hub.lines.sweep() == 0 and len(hub.got) == 3


def test_everything_about_a_job_is_there_after_the_start(hub: Hub):
    hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER), (PASS, b"at the pass")])
    hub.store.create(WOK, b"a ticket for later", job_id="later", delay=3600)
    for _ in range(FALLBACK_AFTER + 1):
        assert hub.store.claim([WOK, BAR], "ipad1") is not None
        hub.store.failed("j1", "ipad1", "cover open")
    before = hub.store.get("j1")
    assert before is not None and (before.printer, before.moved, before.failures, before.attempts) == (BAR, 1, 1, 3)
    store = hub.again()
    assert store.get("j1") == before
    assert before.fallbacks == [(PASS, b"at the pass"), (WOK, PAPER)] and before.data == OTHER
    later = store.get("later")
    assert later is not None and (later.not_before, store.due_in(later)) == (T0 + 3600, 3600)
    assert waiting(store) == ["j1"]
    hub.now += 3600
    assert waiting(store) == ["j1", "later"]  # and the future order's ticket prints when its time has come


def test_a_paper_that_was_on_its_way_when_the_hub_died_is_printed_by_the_hub_that_comes_next(scratch: Scratch):
    """Nobody knows whether it came out: the hub died between handing it over and writing that down. The
    job is still the dead hub's for a few seconds (it may be writing still, for all the database knows),
    and then it prints, once more rather than never. The papers that only waited print once."""
    died = Hub(scratch)
    handed: list[bytes] = []

    def dies(printer: str, data: bytes) -> None:
        handed.append(data)
        raise SystemExit("the power went")  # (not caught as a failed try, and nothing is put back below)

    on_its_way = died.store.create(WOK, b"on its way", job_id="j1")
    died.store.create(WOK, b"waited", job_id="j2")
    real = PgJobStore._writing
    refused: list[str] = []

    def until_it_dies(work):  # type: ignore[no-untyped-def]
        if not handed:
            return real(died.store, work)
        refused.append(work.__name__)
        raise RuntimeError("no database: the hub is gone")

    died.store._writing = until_it_dies  # type: ignore[method-assign]
    with pytest.raises(SystemExit):
        died.store.write(on_its_way, send=dies)
    assert refused == ["back"]  # it was the dead hub's last word that found no database, and nothing else
    died.close()

    next_hub = Hub(scratch)
    try:
        next_hub.now = T0 + 1
        row = kept(scratch)["j1"]
        assert (row["status"], row["leased_to"], row["attempts"]) == ("leased", "hub", 1)
        assert waiting(next_hub.store) == ["j2"]  # not yet: its lease runs a few seconds more
        assert next_hub.store.write(next_hub.store.get("j1"), send=next_hub.send) == "taken"
        next_hub.now = T0 + HUB_LEASE
        assert waiting(next_hub.store) == ["j1", "j2"]
        assert next_hub.lines.sweep() == 2
        assert next_hub.got == [(WOK, b"on its way"), (WOK, b"waited")]
        assert next_hub.store.get("j1").attempts == 2
    finally:
        next_hub.close()


# After the printer answered (PR #261, review) ----------------------------------------------------------------


def test_a_paper_is_said_to_have_printed_where_it_came_out_whatever_became_of_its_job_meanwhile(hub: Hub):
    """The hub could not say that it still held the job (its database was away for a moment), a relay took
    it, could not reach the printer and moved it on to the bar. Then the paper came out at the wok after
    all: the print log said "printed at the bar"."""
    job = hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])

    def meanwhile(printer: str, data: bytes) -> None:
        hub.now += HUB_LEASE + 1
        for _ in range(FALLBACK_AFTER):
            assert hub.store.claim([WOK], "ipad1") is not None
            hub.store.failed("j1", "ipad1", "no route")
        moved = hub.store.get("j1")
        assert moved is not None and (moved.printer, moved.status) == (BAR, "queued")
        hub.send(printer, data)

    assert hub.store.write(job, send=meanwhile) == "printed"
    assert hub.got == [(WOK, PAPER)]
    assert hub.told[-1] == ("j1", "printed", "hub", WOK)
    assert waiting(hub.store) == [] and hub.lines.sweep() == 0  # and the bar is not handed it as well


def test_a_paper_whose_job_was_forgotten_while_it_printed_has_printed(scratch: Scratch, hub: Hub):
    """A relay the hub took the job from had printed it after all and said so during the hub's write, and
    the job was forgotten before the write ended (a printed job is kept six hours, two thousand at the most).
    As where the write begins and where it fails: a job that is gone has printed. It raised `KeyError`."""
    job = hub.store.create(WOK, PAPER, job_id="j1")

    def meanwhile(printer: str, data: bytes) -> None:
        hub.send(printer, data)
        hub.store.done("j1", "ipad1")
        hub.now += DONE_KEPT_SECONDS + 1
        hub.store.create(BAR, b"a drink", job_id="j2")  # whoever queues a job forgets the old ones
        assert list(kept(scratch)) == ["j2"]

    assert hub.store.write(job, send=meanwhile) == "printed"
    assert [told[:3] for told in hub.told] == [("j1", "printed", "ipad1")]  # said once, by who said it first


def test_a_hub_that_became_the_standby_while_the_printer_had_the_paper_raises_nothing(
    scratch: Scratch, hub: Hub, caplog
):
    """The job was taken while this hub's database took writes; by the time the printer answered, it took
    none (the other hub was put in charge). What became of the paper cannot be written down here, and that
    is no fault: `ReadOnlyError` came out of `write`, and ended the line's thread with a warning."""
    printed = hub.store.create(WOK, PAPER, job_id="j1")
    refused = hub.store.create(BAR, OTHER, job_id="j2", fallbacks=[(PASS, PAPER)])
    writes, reads = hub.store._pool, db.pool(scratch.read_only)

    def then_the_standby(printer: str, data: bytes) -> None:
        hub.store._pool = reads
        hub.send(printer, data)

    caplog.set_level("WARNING", logger="pos.printing.jobs")
    try:
        assert hub.store.write(printed, send=then_the_standby) == "printed"  # the paper is out
        hub.store._pool, hub.down = writes, {BAR}
        assert hub.store.write(refused, send=then_the_standby) == "taken"  # the hub in charge's from here on
    finally:
        hub.store._pool = writes
        reads.close()
    assert hub.got == [(WOK, PAPER)] and hub.told == []
    rows = kept(scratch)
    # both are still this hub's by the row, for the seconds its lease runs: then the hub in charge has them,
    # and the one that came out comes out once more rather than being lost
    assert [(rows[j]["status"], rows[j]["leased_to"], rows[j]["failures"]) for j in ("j1", "j2")] == [
        ("leased", "hub", 0)
    ] * 2
    said = [record.getMessage() for record in caplog.records]
    assert len(said) == 2 and "j1" in said[0] and "j2" in said[1] and all("takes no writes" in line for line in said)
    hub.now += HUB_LEASE
    assert waiting(hub.store) == ["j1", "j2"]


def test_a_paper_its_printer_is_taking_when_the_hub_stops_is_written_down_before_the_database_is_let_go(
    scratch: Scratch,
):
    """`hubctl update` with a ticket in the printer's hands: the hub closed its database under the write,
    "printed" was never written, and the ticket came out again after the start. The hub now waits a few
    seconds for it (`PrintService.stop`), and only then lets go."""
    hub = Hub(scratch)
    taking, go, closed = threading.Event(), threading.Event(), threading.Event()

    def slow(printer: str, data: bytes) -> None:
        taking.set()
        assert go.wait(10)
        hub.send(printer, data)

    service = PrintService([Printer("wok", WOK)], store=hub.store, send=slow)
    try:
        hub.store.create(WOK, PAPER, job_id="j1")
        service.wake_lines()
        assert taking.wait(10)

        def stops() -> None:
            service.stop()
            hub.close()
            closed.set()

        stopping = threading.Thread(target=stops, daemon=True)
        stopping.start()
        closed.wait(0.5)  # (a hub that does not wait is closed by now)
        go.set()
        stopping.join(10)
        assert closed.is_set() and not stopping.is_alive()
    finally:
        go.set()
        service.stop()
        hub.close()
    assert hub.got == [(WOK, PAPER)]
    row = kept(scratch)["j1"]
    assert (row["status"], row["done_by"]) == ("done", "hub")
    next_hub = Hub(scratch)
    try:
        next_hub.now += 3600
        assert next_hub.lines.sweep() == 0 and next_hub.got == []  # and it does not come out a second time
    finally:
        next_hub.close()


def test_the_hub_keeps_saying_that_it_holds_a_paper_it_is_still_writing(scratch: Scratch):
    """A catering order's ticket takes a minute to hand over. The lease in the database is seconds long, and
    the hub says again that it holds it for as long as the write goes on: nobody takes the job meanwhile,
    however far the clock has gone."""
    hub = Hub(scratch, hold=0.3)  # (it says so every tenth of a second here; nothing below counts them)
    before = {thread.ident for thread in threading.enumerate()}
    try:
        job = hub.store.create(WOK, PAPER, job_id="long")
        seen: dict[str, Any] = {}

        def slow(printer: str, data: bytes) -> None:
            hub.now += 3600  # an hour by the clock, in the middle of the write
            seen["held"] = until(lambda: hub.store.get("long").lease_until > hub.now)
            seen["claim"] = hub.store.claim([WOK], "ipad1")
            seen["waiting"] = waiting(hub.store)
            seen["other hub"] = hub.store.write(hub.store.get("long"), send=hub.send)

        assert hub.store.write(job, send=slow) == "printed"
        assert seen == {"held": True, "claim": None, "waiting": [], "other hub": "taken"}
        assert hub.got == [] and job.attempts == 1
        # and it stops saying so when the write has ended
        assert until(
            lambda: not [t for t in threading.enumerate() if t.ident not in before and t.name.startswith("print-hold")]
        )
    finally:
        hub.close()


def test_a_lease_that_runs_further_ahead_than_any_is_given_holds_nothing(hub: Hub):
    """The hub's clock was wrong when it took the job (a mini PC that started before it knew the time) and
    was put right since: by the clock as it is, the lease ends next year. Nobody holds it."""
    job = hub.store.create(WOK, PAPER, job_id="j1")
    hub.now += 365 * 24 * 3600
    assert hub.store.claim([WOK], "ipad1") is not None
    hub.now = T0
    assert waiting(hub.store) == ["j1"]
    assert hub.store.write(job, send=hub.send) == "printed"


# At the same moment --------------------------------------------------------------------------------------------


def together(count: int, work) -> list[Any]:  # type: ignore[no-untyped-def]
    """`work(nth)` on `count` threads that all start at once; what each gave, or raised."""
    go = threading.Barrier(count)
    gave: list[Any] = [None] * count

    def one(nth: int) -> None:
        try:
            go.wait(timeout=30)
            gave[nth] = work(nth)
        except BaseException as err:  # noqa: BLE001 - told to the test, on its own thread
            gave[nth] = err

    threads = [threading.Thread(target=one, args=(nth,)) for nth in range(count)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=120)
    assert not any(thread.is_alive() for thread in threads)
    assert not [each for each in gave if isinstance(each, BaseException)], gave
    return gave


def test_relays_that_ask_at_the_same_moment_are_each_handed_a_job_of_their_own(scratch: Scratch, hub: Hub):
    """Eight relays, forty jobs, each relay asking until there is nothing left: every job handed out once."""
    for n in range(40):
        hub.store.create(WOK if n % 2 else BAR, f"paper {n}".encode(), job_id=f"j{n:02d}")

    def ask(nth: int) -> list[str]:
        mine = []
        while (job := hub.store.claim([WOK, BAR], f"ipad{nth}")) is not None:
            assert job.leased_to == f"ipad{nth}" and job.data == f"paper {int(job.job_id[1:])}".encode()
            mine.append(job.job_id)
        return mine

    handed = together(8, ask)
    assert sorted(job_id for mine in handed for job_id in mine) == [f"j{n:02d}" for n in range(40)]
    assert all(row["attempts"] == 1 and row["status"] == "leased" for row in kept(scratch).values())


def test_two_hubs_working_the_same_lines_hand_each_paper_to_its_printer_once(scratch: Scratch, hub: Hub):
    """Two programs that both believe they print (a hub and the one that is taking over from it, in the
    moment both are up): no paper comes out twice."""
    other = Hub(scratch)
    try:
        for n in range(30):
            hub.store.create((WOK, BAR, PASS)[n % 3], f"paper {n}".encode(), job_id=f"j{n:02d}")
        together(2, lambda nth: (hub, other)[nth].lines.sweep())
        got = hub.got + other.got
        assert sorted(data for _, data in got) == sorted(f"paper {n}".encode() for n in range(30))
        assert all(row["status"] == "done" and row["attempts"] == 1 for row in kept(scratch).values())
        printed = [told for told in hub.told + other.told if told[1] == "printed"]
        assert len(printed) == 30  # and each is written down as printed once
    finally:
        other.close()


def test_a_job_asked_for_by_many_at_once_is_one_job_and_done_is_heard_once(scratch: Scratch, hub: Hub):
    made = together(8, lambda nth: hub.store.create(WOK, f"paper from {nth}".encode(), job_id="the-one"))
    assert len({job.data for job in made}) == 1 and list(kept(scratch)) == ["the-one"]
    assert hub.store.claim([WOK], "ipad0") is not None
    done = together(8, lambda nth: hub.store.done("the-one", f"ipad{nth}"))
    assert len({job.done_by for job in done}) == 1
    assert [told[:2] for told in hub.told] == [("the-one", "printed")]


def test_the_hub_and_a_relay_reaching_for_the_same_job_do_not_both_print_it(scratch: Scratch, hub: Hub):
    for n in range(20):
        hub.store.create(WOK, f"paper {n}".encode(), job_id=f"j{n:02d}")
    relayed: list[str] = []

    def relay(nth: int) -> None:
        while (job := hub.store.claim([WOK], "ipad1")) is not None:
            relayed.append(job.data.decode())
            hub.store.done(job.job_id, "ipad1")

    together(2, lambda nth: hub.lines.sweep() if nth == 0 else relay(nth))
    assert hub.lines.sweep() == 0
    on_paper = sorted([data.decode() for _, data in hub.got] + relayed)
    assert on_paper == sorted(f"paper {n}" for n in range(20))


# A standby -------------------------------------------------------------------------------------------------

DOORS = [
    "refuses writes",
    pytest.param(
        "a real standby",
        marks=pytest.mark.skipif(not STANDBY, reason="set POS_TEST_STANDBY_URL to a streaming standby"),
    ),
]


@pytest.mark.parametrize("door", DOORS)
def test_a_standby_knows_the_jobs_and_prints_none_of_them(scratch: Scratch, hub: Hub, door: str):
    hub.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])
    hub.store.create(BAR, b"a drink", job_id="j2")
    assert hub.store.claim([BAR], "ipad1") is not None
    if door == "a real standby":
        assert STANDBY is not None
        following = Scratch(scratch.name, STANDBY)
        assert has_followed(following)
        url = following.url
    else:
        url = scratch.read_only
    standby = Hub(scratch, url=url)
    try:
        standby.now += 3600  # every lease has long run out
        assert [j.job_id for j in standby.store.all()] == ["j1", "j2"]
        known = standby.store.get("j1")
        assert known is not None and known.data == PAPER
        assert standby.store.pending() == [] and standby.lines.sweep() == 0  # nothing of it is this hub's to print
        standby.lines.wake_all()
        assert standby.lines.working() == []
        assert standby.store.write(known, send=standby.send) == "taken"
        assert standby.store.write(known, send=standby.send) != "printed"  # and asked again, the same
        standby.store.missed([known], WOK, "timed out")
        assert standby.got == [] and standby.told == []
        for refused in (
            lambda: standby.store.create(WOK, b"x", job_id="j3"),
            lambda: standby.store.claim([WOK], "ipad2"),
            lambda: standby.store.done("j1", "ipad2"),
            lambda: standby.store.failed("j2", "ipad1", "no route"),
        ):
            for _ in range(2):  # and the same the next time
                with pytest.raises(ReadOnlyError, match="standby"):
                    refused()
    finally:
        standby.close()
    rows = kept(scratch)
    assert sorted(rows) == ["j1", "j2"]
    assert (rows["j1"]["status"], rows["j1"]["attempts"], rows["j2"]["status"]) == ("queued", 0, "leased")
    assert hub.lines.sweep() == 1 and hub.got == [(WOK, PAPER)]  # the hub in charge prints it, once


@pytest.mark.parametrize("door", DOORS)
def test_a_standby_with_nothing_waiting_still_sends_a_relay_to_the_hub_in_charge(scratch: Scratch, hub: Hub, door: str):
    """A relay asks every second or two, and most of the time nothing waits for its printers. A standby
    answered that with "no job" (it only refused when there was one to hand over), so the relay stayed with
    it and never asked the hub in charge, whose papers are the ones that wait. PR #261, review."""
    hub.store.create(BAR, b"a drink", job_id="j1")
    hub.store.done("j1", "hub")  # the table is there, and nothing in it waits
    if door == "a real standby":
        assert STANDBY is not None
        following = Scratch(scratch.name, STANDBY)
        assert has_followed(following)
        url = following.url
    else:
        url = scratch.read_only
    standby = Hub(scratch, url=url)
    try:
        for printers in ([WOK], [WOK, BAR], []):
            with pytest.raises(ReadOnlyError, match="standby"):
                standby.store.claim(printers, "ipad2")
    finally:
        standby.close()
    for printers in ([WOK], [WOK, BAR], []):
        assert hub.store.claim(printers, "ipad1") is None  # the hub in charge says "nothing", as it did


def test_a_standby_of_a_hub_from_before_this_table_has_no_jobs_and_says_it_is_the_standby(scratch: Scratch):
    scratch.run(BEFORE)
    shape = scratch.shape()
    store = PgJobStore(scratch.read_only)
    try:
        assert store.pending() == [] and store.all() == [] and store.get("j1") is None
        assert Lines(store, lambda printer, data: None).sweep() == 0
        for _ in range(2):
            with pytest.raises(ReadOnlyError, match="standby"):
                store.create(WOK, PAPER, job_id="j1")
            with pytest.raises(ReadOnlyError, match="standby"):
                store.claim([WOK], "ipad1")
    finally:
        store.close()
    assert scratch.written() == [] and scratch.shape() == shape


def test_the_same_hub_once_it_took_over_brings_the_table_and_prints(scratch: Scratch, monkeypatch):
    scratch.run(BEFORE)
    with the_build_before(monkeypatch):  # it started as a standby: nothing was applied then
        store = PgJobStore(scratch.url)
    got: list[bytes] = []
    try:
        assert scratch.written() == [] and "print_job" not in scratch.tables()
        job = store.create(WOK, PAPER, job_id="j1")
        assert store.write(job, send=lambda printer, data: got.append(data)) == "printed" and got == [PAPER]
    finally:
        store.close()


# The print service and the hub itself ---------------------------------------------------------------------------

KITCHEN = Printer("kitchen", "10.0.0.1")


def test_a_ticket_queued_again_after_the_hub_started_again_is_the_one_that_printed(scratch: Scratch):
    """A screen sends an order's operations again when it did not hear the answer (the hub was stopping).
    The ticket's job has the same id as the first time, and the hub that started since still knows it."""
    sent: list[bytes] = []
    first = PgJobStore(scratch.url)
    try:
        service = PrintService([KITCHEN], store=first, send=lambda printer, data: sent.append(data))
        job = service.queue(DEMO, KITCHEN, job_id="order-7:wok")
        assert until(lambda: first.get(job.job_id).status == "done" and not service.lines.working())
        assert len(sent) == 1
        assert service.status(service.log.get("order-7:wok")[0]) == "printed"
    finally:
        first.close()
    again = PgJobStore(scratch.url)
    try:
        service = PrintService([KITCHEN], store=again, send=lambda printer, data: sent.append(data))
        assert service.queue(DEMO, KITCHEN, job_id="order-7:wok").status == "done"
        assert service.retry_pending() == 0 and len(sent) == 1
    finally:
        again.close()


def test_a_hub_on_a_database_keeps_its_jobs_there_and_a_relay_finds_them_after_a_restart(scratch: Scratch, monkeypatch):
    assert type(default_jobs()) is JobStore  # no DATABASE_URL: a test, a laptop
    monkeypatch.setenv("POS_PRINTERS", "kitchen=10.255.255.1/escpos")
    monkeypatch.setenv("POS_PRINT_DIRECT", "0")  # the hub writes nothing itself here: a relay does
    with a_hub_on(scratch, monkeypatch) as client:
        assert isinstance(client.app.state.printing.store, PgJobStore)
        queued = client.post("/print/test", json={"printer": "kitchen"})
        assert queued.status_code == 202
        job_id = queued.json()["job_id"]
    with a_hub_on(scratch, monkeypatch) as client:  # the hub after `hubctl update`
        listed = client.get("/print/jobs").json()["jobs"]
        assert [(j["job_id"], j["status"], j["attempts"]) for j in listed] == [(job_id, "queued", 0)]
        assert listed[0]["bytes"] > 100
        claimed = client.post("/print/jobs/claim", json={"relay": "ipad1", "printers": ["10.255.255.1"]}).json()["job"]
        assert claimed["job_id"] == job_id and len(claimed["data_b64"]) > 100
        assert client.post("/print/jobs/claim", json={"relay": "ipad2", "printers": ["10.255.255.1"]}).json() == {
            "job": None
        }
        done = client.post(f"/print/jobs/{job_id}/done", json={"by": "ipad1"}).json()
        assert (done["status"], done["done_by"]) == ("done", "ipad1")
    with a_hub_on(scratch, monkeypatch) as client:  # and once more: it stays printed
        assert client.post(f"/print/jobs/{job_id}/done", json={"by": "ipad2"}).json()["done_by"] == "ipad1"
        assert client.post("/print/jobs/claim", json={"relay": "ipad2", "printers": ["10.255.255.1"]}).json() == {
            "job": None
        }
        assert client.post("/print/jobs/never-made/done", json={"by": "ipad1"}).status_code == 404
        assert client.post("/print/jobs/never-made/failed", json={"by": "ipad1"}).status_code == 404


def test_a_standby_hub_answers_a_relay_and_a_test_print_as_it_answers_an_order(scratch: Scratch, monkeypatch):
    """503 `read_only`, on which a screen or a relay moves to the hub in charge. Without the jobs in the
    database a standby printed what it was asked from its own memory, and its relays saw its own queue."""
    monkeypatch.setenv("POS_PRINTERS", "kitchen=10.255.255.1/escpos")
    monkeypatch.setenv("POS_PRINT_DIRECT", "0")
    with a_hub_on(scratch, monkeypatch) as client:
        job_id = client.post("/print/test", json={"printer": "kitchen"}).json()["job_id"]
        printing = client.app.state.printing
        real = printing.store
        standby = PgJobStore(scratch.read_only)
        try:
            printing.store = standby
            for asked in (
                client.post("/print/jobs/claim", json={"relay": "ipad1", "printers": ["10.255.255.1"]}),
                # (also for a printer nothing waits for, and for none: PR #261, review)
                client.post("/print/jobs/claim", json={"relay": "ipad1", "printers": ["10.255.255.9"]}),
                client.post("/print/jobs/claim", json={"relay": "ipad1", "printers": []}),
                client.post(f"/print/jobs/{job_id}/done", json={"by": "ipad1"}),
                client.post(f"/print/jobs/{job_id}/failed", json={"by": "ipad1", "error": "no route"}),
                client.post("/print/test", json={"printer": "kitchen"}),
            ):
                assert (asked.status_code, asked.json()) == (503, {"detail": {"error": "read_only"}})
            listed = client.get("/print/jobs").json()["jobs"]  # and it can still be asked what there is
            assert [(j["job_id"], j["status"]) for j in listed] == [(job_id, "queued")]
        finally:
            printing.store = real
            standby.close()
