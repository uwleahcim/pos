"""Review of PR #234: what the job store does with a word that comes late. A relay holds a job for a few
seconds; when it goes quiet the hub, or another relay, takes the job over. The first one may still tell
what became of its own try, long after the job printed or while somebody else has it: that word is about a
try nobody is waiting on any more. It must not count as a failed try of the job, move a printed job to
another printer, or be written into the print log after "printed"."""

from __future__ import annotations

from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.printing.jobs import DONE_KEPT_SECONDS, FALLBACK_AFTER, JobStore, Lines, PgJobStore, PrintJob
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.sync.oplog import OpStore

from .. import both

kept_in = both.versions("print_job")
"""Every test here is run on both versions of the store (tests/both.py)."""


def job_store(**how) -> JobStore:
    """A hub's jobs, in the version the test is about."""
    return both.store(lambda: JobStore(**how), lambda dsn: PgJobStore(dsn, **how))


WOK, BAR = "10.0.0.1", "10.0.0.2"
PAPER, OTHER = b"the ticket drawn for the wok", b"the same ticket drawn for the bar"


class Bench:
    def __init__(self) -> None:
        self.now = 100.0
        self.store = job_store(clock=lambda: self.now, lease=8.0)
        self.told: list[tuple[str, str, str]] = []
        self.store.watch = lambda job, what, detail: self.told.append((job.job_id, what, detail))
        self.store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])

    @property
    def job(self) -> PrintJob:
        """The job as the store has it now. In memory that is one job from first to last; from PostgreSQL
        it is read again, since what a relay did to a job is in its row."""
        kept = self.store.get("j1")
        assert kept is not None
        return kept

    def quiet(self) -> None:
        """Whoever holds the job says nothing until its lease has run out."""
        self.now += 9


def takes(printer: str, data: bytes) -> None:
    return None


def test_a_failure_told_after_the_job_printed_changes_nothing():
    bench = Bench()
    store = bench.store
    assert store.claim([WOK], "ipad1") is not None
    bench.quiet()
    assert store.write(bench.job, send=takes) == "printed"  # the hub printed it meanwhile
    for _ in range(FALLBACK_AFTER):
        store.failed("j1", "ipad1", "no route")  # the relay's own try, told at last
    job = bench.job
    assert job.status == "done" and job.done_by == "hub"
    assert (job.printer, job.failures, job.moved, job.last_error) == (WOK, 0, 0, None)
    assert job.fallbacks == [(BAR, b"")]
    assert bench.told == [("j1", "printed", "hub")]


def test_a_failure_from_a_relay_that_no_longer_holds_the_job_counts_for_nothing():
    bench = Bench()
    store = bench.store
    assert store.claim([WOK], "ipad1") is not None
    bench.quiet()
    assert store.claim([WOK], "mac1") is not None  # mac1 is printing it now
    for _ in range(FALLBACK_AFTER):
        store.failed("j1", "ipad1", "no route")
    job = bench.job
    assert (job.status, job.leased_to, job.printer, job.data) == ("leased", "mac1", WOK, PAPER)
    assert (job.failures, job.moved, job.last_error) == (0, 0, None) and bench.told == []
    store.failed("j1", "mac1", "out of paper")  # the one who holds it is heard
    job = bench.job
    assert (job.status, job.failures, job.last_error) == ("queued", 1, "out of paper")
    assert bench.told == [("j1", "failed", "out of paper")]


def test_a_failure_told_twice_is_one_failed_try():
    bench = Bench()
    store = bench.store
    assert store.claim([WOK], "ipad1") is not None
    store.failed("j1", "ipad1", "no route")
    store.failed("j1", "ipad1", "no route")  # the report sent again: the relay had no answer to the first
    job = bench.job
    assert (job.status, job.printer, job.failures, job.moved) == ("queued", WOK, 1, 0)
    assert bench.told == [("j1", "failed", "no route")]


def test_the_hub_s_write_failing_after_a_relay_printed_the_job_leaves_it_printed():
    bench = Bench()
    store = bench.store

    def printed_by_the_relay_meanwhile(printer: str, data: bytes) -> None:
        store.done("j1", "ipad1")  # the relay the hub took it from had printed it, and says so now
        raise OSError("the printer is busy")

    assert store.claim([WOK], "ipad1") is not None
    bench.quiet()
    assert store.write(bench.job, send=printed_by_the_relay_meanwhile) == "printed"
    job = bench.job
    assert job.status == "done" and job.done_by == "ipad1"
    assert (job.printer, job.failures, job.moved, job.last_error) == (WOK, 0, 0, None)
    assert bench.told == [("j1", "printed", "ipad1")]


def test_what_a_relay_was_handed_stays_one_printer_s_ticket_when_the_job_moves_on():
    bench = Bench()
    store = bench.store
    handed = store.claim([WOK], "ipad1")
    assert handed is not None and (handed.printer, handed.data) == (WOK, PAPER)
    store.failed("j1", "ipad1", "no route")
    for _ in range(FALLBACK_AFTER - 1):
        assert store.claim([WOK], "mac1") is not None
        store.failed("j1", "mac1", "no route")
    assert (bench.job.printer, bench.job.data) == (BAR, OTHER)  # the job is the bar's now
    assert (handed.printer, handed.data) == (WOK, PAPER)  # what was handed over is still the wok's paper
    assert handed.job_id == "j1" and handed.leased_to == "ipad1"


def test_what_a_relay_was_handed_keeps_its_bytes_when_somebody_else_prints_the_job():
    bench = Bench()
    handed = bench.store.claim([WOK], "ipad1")
    bench.store.done("j1", "mac1")
    assert handed is not None and handed.data == PAPER and bench.job.data == b""


def test_a_job_is_not_written_from_the_line_of_a_printer_it_has_left():
    bench = Bench()
    store = bench.store
    sent: list[tuple[str, bytes]] = []
    store.missed([bench.job], WOK, "out of paper")
    store.missed([bench.job], WOK, "out of paper")
    job = bench.job
    assert job.printer == BAR and job.attempts == FALLBACK_AFTER == 2
    assert store.write(job, send=lambda printer, data: sent.append((printer, data)), at=WOK) == "moved"
    job = bench.job
    assert sent == [] and (job.status, job.attempts, job.leased_to) == ("queued", 2, None)
    assert store.write(job, send=lambda printer, data: sent.append((printer, data)), at=BAR) == "printed"
    assert sent == [(BAR, OTHER)]


class MovedJustBefore:
    """A store where the paper ahead fails on another thread between a line's look at a job and its write:
    the job is at its fallback by the time the store takes it for itself. Laid over either version."""

    def write(self, job: PrintJob, **how) -> str:
        for _ in range(FALLBACK_AFTER):
            self.missed([job], WOK, "out of paper")  # type: ignore[attr-defined]
        return super().write(job, **how)  # type: ignore[misc]


class MovedInMemory(MovedJustBefore, JobStore):
    pass


class MovedInPostgres(MovedJustBefore, PgJobStore):
    pass


def test_a_line_leaves_a_job_that_moved_under_its_hands_to_the_other_printer_s_line():
    store = both.store(MovedInMemory, MovedInPostgres)
    job = store.create(WOK, PAPER, job_id="j1", fallbacks=[(BAR, OTHER)])
    sent: list[tuple[str, bytes]] = []
    lines = Lines(store, lambda printer, data: sent.append((printer, data)))
    assert lines.hand_over(WOK, [job]) == (0, True)
    assert sent == []  # the bar's line hands the bar its papers, one at a time: not the wok's as well
    job = store.get("j1")
    assert (job.status, job.printer) == ("queued", BAR)


def app_with(store: JobStore | None = None):
    service = PrintService([Printer("kitchen", WOK)], direct=False, store=store or job_store())
    service._start = lambda job: None
    client = TestClient(create_app(OpStore(), printing=service), raise_server_exceptions=False)
    return service, client


def test_a_report_about_a_job_forgotten_a_moment_ago_is_a_404_not_a_crash():
    now = [1000.0]
    service, client = app_with(job_store(clock=lambda: now[0]))
    job = service.store.create(WOK, PAPER, job_id="gone")
    assert service.store.write(job, send=takes) == "printed"
    # known when the route looks, forgotten by the time it writes: a printed job's six hours ran out
    service.store.get = lambda job_id: job  # type: ignore[method-assign]
    now[0] += DONE_KEPT_SECONDS + 1
    service.store.create(WOK, PAPER, job_id="the next one")  # a job made is when the old ones are forgotten
    assert "gone" not in [kept.job_id for kept in service.store.all()]
    assert client.post("/print/jobs/gone/done", json={"by": "ipad1"}).status_code == 404
    assert client.post("/print/jobs/gone/failed", json={"by": "ipad1", "error": "no route"}).status_code == 404
