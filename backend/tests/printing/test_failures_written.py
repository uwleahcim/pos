"""Review of PR #234: what the hub's printing writes down of a failure, under a clock that is set, under two
threads, and for a loop that is started from two places at once."""

from __future__ import annotations

import logging
import threading
from dataclasses import replace

from pos.printing.bill import SAMPLE
from pos.printing.jobs import PrintJob

from ..conftest import T0
from .test_print_log import Wires, service

HOUR = 3_600_000


def test_a_failure_is_written_down_again_after_the_hub_s_clock_was_set_back():
    """The same failure is written once a minute. With the clock set back an hour, "less than a minute ago"
    stayed true for that hour: nothing more was written of a printer that went on failing."""
    wires, clock = Wires(), [T0]
    wires.down = {"10.0.0.2"}
    printing = service(clock=clock, wires=wires)
    printing.queue(SAMPLE, printing.printers[1], job_id="bill")
    clock[0] = T0 + 3000
    printing.retry_pending()
    assert printing.log.get("bill")[0].tries == 1
    clock[0] = T0 - HOUR  # the hub's clock is put right
    for _ in range(3):
        clock[0] += 3000
        printing.retry_pending()
    entry = printing.log.get("bill")[0]
    assert (entry.tries, entry.error_ms) == (2, T0 - HOUR + 3000)  # written at once, then once a minute again


def test_what_was_last_written_of_a_job_is_let_go_once_the_job_no_longer_waits():
    wires, clock = Wires(), [T0]
    printing = service(clock=clock, wires=wires)
    job = printing.queue(SAMPLE, printing.printers[1], job_id="bill")
    assert printing.retry_pending() == 1 and printing._written == {}  # printed: nothing is kept of it
    # a failed try told after the paper printed, as the job store passed it on before this review
    printing._happened(replace(job, data=b""), "failed", "no route")
    wires.down = {"10.0.0.2"}
    printing.queue(SAMPLE, printing.printers[1], job_id="next")
    clock[0] = T0 + 61_000
    assert printing.retry_pending() == 0  # the next paper fails, and is written down
    assert list(printing._written) == ["next"]


def test_a_step_that_fails_in_a_new_way_is_written_down_at_once(caplog):
    clock = [T0]
    printing = service(clock=clock)
    how: list[Exception] = [RuntimeError("the database went away"), OSError("no room on the disk")]

    def broken() -> list[PrintJob]:
        raise how[0]

    printing.release_due = broken  # type: ignore[method-assign]
    printing.wake_lines = lambda: None  # type: ignore[method-assign]
    with caplog.at_level(logging.WARNING, logger="pos.printing"):
        printing.retry_step()
        printing.retry_step()
        how.reverse()  # three seconds on it fails for another reason
        printing.retry_step()
        printing.retry_step()
        how.reverse()
        printing.retry_step()  # and the first reason again, inside its minute: not again
    said = [record.getMessage() for record in caplog.records]
    assert len(said) == 2 and "RuntimeError" in said[0] and "OSError" in said[1]


class Looked:
    """Stands where the loop's thread is kept, and lets another caller in at the moment the first one has
    looked whether the loop runs and has not started it yet."""

    def __init__(self, start) -> None:
        self._start = start
        self.asked = False

    def is_alive(self) -> bool:
        if not self.asked:
            self.asked = True
            other = threading.Thread(target=self._start)
            other.start()
            other.join(0.3)  # through at once where nothing keeps it out; kept waiting where something does
            self.other = other
        return False


def test_the_loop_started_from_two_places_at_once_runs_once():
    printing = service()
    before = set(threading.enumerate())
    looked = printing._retrying = Looked(lambda: printing.start_retrying(interval=3600))  # type: ignore[assignment]
    try:
        printing.start_retrying(interval=3600)
        looked.other.join(10)
        loops = [t for t in threading.enumerate() if t not in before and t.name == "print-retry"]
        assert len(loops) == 1
        printing.stop()
        assert not loops[0].is_alive()
    finally:
        for thread in threading.enumerate():
            if thread not in before and thread.name == "print-retry":
                printing._stopping.set()  # whatever was left running by a hub that started two
