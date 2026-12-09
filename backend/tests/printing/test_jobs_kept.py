"""Audit of 2026-11-29, 4.1: what the hub keeps of a print job once it is on paper. A hub runs for weeks
between updates and every ticket is a picture of some hundred kilobytes, with one more for each fallback
printer: kept for good, a busy month is the hub's memory. A job that printed lets go of its bytes, and is
forgotten altogether after a while. One that has not printed is kept whole for as long as it takes."""

from __future__ import annotations

import logging

from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.api.printing import job_out
from pos.printing.jobs import DONE_KEPT, DONE_KEPT_SECONDS, FALLBACK_AFTER, JobStore, PgJobStore, PrintJob
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.sync.oplog import OpStore

from .. import both

kept_in = both.versions("print_job")
"""Every test here is run on both versions of the store (tests/both.py)."""


def job_store(**how) -> JobStore:
    """A hub's jobs, in the version the test is about."""
    return both.store(lambda: JobStore(**how), lambda dsn: PgJobStore(dsn, **how))


PAPER = b"\x1b@" + b"a kitchen ticket, drawn" * 4000
OTHER = b"\x1b@" + b"the same ticket for the next printer" * 4000


def refuses(printer: str, data: bytes) -> None:
    raise OSError("out of paper")


def takes(printer: str, data: bytes) -> None:
    return None


def test_a_job_that_printed_lets_go_of_its_paper_and_still_says_how_big_it_was():
    store = job_store()
    job = store.create("10.0.0.1", PAPER, job_id="j1", fallbacks=[("10.0.0.2", OTHER)])
    assert store.write(job, send=takes) == "printed"
    kept = store.get("j1")
    assert kept is not None and kept.status == "done"
    assert kept.data == b"" and kept.fallbacks == [("10.0.0.2", b"")]  # where it could have gone, not the bytes
    assert job_out(kept)["bytes"] == len(PAPER)
    # asked for again, it is the same job: nothing prints twice
    assert store.create("10.0.0.1", PAPER, job_id="j1") == kept and store.pending() == []


def test_a_job_a_relay_printed_lets_go_of_its_paper_too():
    store = job_store()
    store.create("10.0.0.1", PAPER, job_id="j1", fallbacks=[("10.0.0.2", OTHER)])
    claimed = store.claim(["10.0.0.1"], "ipad1")
    assert claimed is not None and claimed.data == PAPER  # the relay is handed the bytes
    done = store.done("j1", "ipad1")
    assert done.data == b"" and done.fallbacks == [("10.0.0.2", b"")] and job_out(done)["bytes"] == len(PAPER)
    assert store.done("j1", "ipad2").done_by == "ipad1"  # told twice: the first one printed it


def test_a_job_that_has_not_printed_keeps_its_paper_however_long_it_waits():
    clock = [1000.0]
    store = job_store(clock=lambda: clock[0])
    job = store.create("10.0.0.1", PAPER, job_id="j1", fallbacks=[("10.0.0.2", OTHER)])
    assert store.write(job, send=refuses) == "failed"
    clock[0] += 30 * 24 * 3600
    store.create("10.0.0.1", b"x", job_id="j2")
    waiting = store.get("j1")
    assert waiting is not None and waiting.data == PAPER and waiting.fallbacks == [("10.0.0.2", OTHER)]
    assert [j.job_id for j in store.pending()] == ["j1", "j2"]


def test_printed_jobs_are_forgotten_after_a_while():
    clock = [1000.0]
    store = job_store(clock=lambda: clock[0])
    for n in range(3):
        store.write(store.create("10.0.0.1", PAPER, job_id=f"old{n}"), send=takes)
    clock[0] += DONE_KEPT_SECONDS - 60
    store.write(store.create("10.0.0.1", PAPER, job_id="new"), send=takes)
    assert {j.job_id for j in store.all()} == {"old0", "old1", "old2", "new"}  # still known: asked again, no reprint
    clock[0] += 120
    store.create("10.0.0.1", PAPER, job_id="next")
    assert [j.job_id for j in store.all()] == ["new", "next"]
    assert store.get("old0") is None


def test_no_more_printed_jobs_are_remembered_than_a_busy_night_makes():
    store = job_store()
    waits = store.create("10.0.0.9", PAPER, job_id="waits")
    for n in range(DONE_KEPT + 25):
        store.write(store.create("10.0.0.1", b"t", job_id=f"j{n}"), send=takes)
    kept = [j.job_id for j in store.all()]
    assert len(kept) == DONE_KEPT + 1 and kept[0] == "waits" and waits.data == PAPER
    assert kept[1] == "j25" and kept[-1] == f"j{DONE_KEPT + 24}"  # the oldest printed ones went


def test_whoever_watches_is_told_of_the_job_as_it_stood_when_it_happened():
    """The print log is told what became of a job after the store's lock is let go, on whichever thread it
    happened: by then the job may have moved on again. It is handed the job as it was, not the job."""
    store = job_store()
    told: list[tuple[PrintJob, str, str]] = []
    store.watch = lambda job, what, detail: told.append((job, what, detail))
    job = store.create("10.0.0.1", PAPER, job_id="j1", fallbacks=[("10.0.0.2", OTHER), ("10.0.0.3", OTHER)])
    for _ in range(FALLBACK_AFTER):
        store.write(job, send=refuses)
    first_move = next(seen for seen, what, _ in told if what == "moved")
    assert first_move.printer == "10.0.0.2" and first_move.attempts == FALLBACK_AFTER
    for _ in range(FALLBACK_AFTER):
        store.write(job, send=refuses)
    assert job.printer == "10.0.0.3"
    assert first_move.printer == "10.0.0.2" and first_move.attempts == FALLBACK_AFTER  # as it stood then
    assert all(seen is not job and seen.data == b"" for seen, _, _ in told)
    assert all(paper == b"" for seen, _, _ in told for _, paper in seen.fallbacks)
    store.write(job, send=takes)
    printed = told[-1]
    assert (printed[1], printed[0].printer, printed[0].attempts) == ("printed", "10.0.0.3", 2 * FALLBACK_AFTER + 1)


def test_the_list_of_jobs_still_shows_a_printed_one_and_its_size():
    service = PrintService([Printer("kitchen", "10.0.0.1", id="kitchen")], direct=True, send=takes, store=job_store())
    service._start = lambda job: None  # type: ignore[method-assign] - the test hands the papers over itself
    c = TestClient(create_app(OpStore(), printing=service))
    asked = c.post("/print/test", json={"printer": "kitchen"})
    assert asked.status_code == 202 and asked.json()["bytes"] > 100
    assert service.retry_pending() == 1
    (job,) = c.get("/print/jobs").json()["jobs"]
    assert job["status"] == "done" and job["bytes"] > 100
    assert service.store.all()[0].data == b""


def test_a_step_of_the_hubs_printing_loop_that_fails_is_written_down_once_a_minute(caplog):
    clock = [1_800_000_000_000]
    service = PrintService([Printer("kitchen", "10.0.0.1")], direct=True, send=takes, now=lambda: clock[0])

    def broken() -> list[PrintJob]:
        raise RuntimeError("the database went away")

    service.release_due = broken  # type: ignore[method-assign]
    woken: list[int] = []
    service.wake_lines = lambda: woken.append(1)  # type: ignore[method-assign]
    with caplog.at_level(logging.WARNING, logger="pos.printing"):
        for _ in range(5):
            service.retry_step()
        assert len(woken) == 5  # one step failing never stops the other
        said = [r.getMessage() for r in caplog.records]
        assert len(said) == 1 and "release_due" in said[0] and "RuntimeError" in said[0]
        clock[0] += 61_000
        service.retry_step()
        assert len(caplog.records) == 2


def test_the_loop_ends_when_the_hub_stops():
    service = PrintService([Printer("kitchen", "10.0.0.1")], direct=True, send=takes)
    turns: list[int] = []
    service.retry_step = lambda: turns.append(1)  # type: ignore[method-assign]
    service.start_retrying(interval=0.01)
    loop = service._retrying
    assert loop is not None and loop.is_alive()
    service.stop(timeout=10)
    assert not loop.is_alive()
    after = len(turns)
    service.stop()  # twice is once
    assert len(turns) == after
