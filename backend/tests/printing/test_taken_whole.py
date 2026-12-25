"""A ticket is written down as printed when the printer has taken all of it (shift test of 2026-12-25,
kitchen 1 and 2).

The hub used to call a job handed over once its bytes were in this machine's own end of the wire, and that
end takes a whole ticket whether or not anybody reads it. A printer whose cable was pulled half way
through a ticket, or one that took the connection and then nothing, got the top of the ticket or none of
it; the hub wrote "printed", tried nothing again and told nobody.

`send_raw` asks the system how much of the job the other end has not acknowledged (`unacknowledged`) and
ends the job when that is nothing. The first half of this file is the wire with that count in the test's
hands, under a clock only the test moves. The second half is the wire itself, where the system can say
(Linux, so every hub and CI): pretend printers on this machine with as little room at their end as a
printer on the LAN has, a healthy one, one that cuts the connection part way, one that takes the
connection and reads nothing. Through it all a healthy printer gets every ticket once."""

from __future__ import annotations

import socket
import struct
import threading
from collections.abc import Sequence
from typing import Any

import pytest

from pos.printing.jobs import FALLBACK_AFTER, JobStore, Lines, PgJobStore, PrintJob, send_raw, unacknowledged
from pos.printing.log import PgPrintLog, PrintLog
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.printing.ticket import DEMO

from .. import both
from ..conftest import T0
from .fake_printer import decode

kept_in = both.versions("print_job", "print_log", every=False)
"""The tests of what becomes of a job are run on both versions of the store (tests/both.py); the wire by
itself has no store in it."""

TICKET = b"\x1b@" + bytes(range(256)) * 30 + b"\x1dV\x00"  # the size of a kitchen ticket with Chinese on it
CUT = struct.pack("ii", 1, 0)  # SO_LINGER, on and no time: the connection ends at once and what waits is dropped


# The wire in the test's hands ------------------------------------------------------------------------------


class Wire:
    """The hub's end of a connection to a printer, with what the system would say of it in the test's
    hands. Nothing here waits: a wait with nothing to hear moves the test's clock on by as long as the hub
    said it may take. `then` is what the printer does and when, in seconds from the start: `(1.0, "takes",
    2000)` acknowledges that many bytes more, `(2.0, "resets")` cuts the connection, `(2.0, "hangs up")`
    ends it in order, `(0.5, "says", b"...")` sends status bytes. `did` is what the hub did with the
    connection, in order: `sent`, `ended` (it said it was done writing), `cut`, `closed`."""

    def __init__(
        self, clock: list[float], then: Sequence[tuple[Any, ...]] = (), *, stays: bool = False, deaf: bool = False
    ) -> None:
        self.clock, self.began = clock, clock[0]
        self.then = sorted(then, key=lambda step: step[0])
        self.stays = stays  # a printer that keeps the connection open after the job
        self.deaf = deaf  # one whose end takes nothing at all, not even into the wire
        self.left = 0  # how many bytes the printer has not acknowledged
        self.left_when_ended: int | None = None
        self.did: list[str] = []
        self.may_wait = 0.0
        self.reset = self.hung_up = False

    def __enter__(self) -> Wire:
        return self

    def __exit__(self, *exc: object) -> None:
        self.did.append("closed")

    def settimeout(self, seconds: float) -> None:
        self.may_wait = seconds

    def setsockopt(self, level: int, name: int, value: bytes) -> None:
        if (level, name, value) == (socket.SOL_SOCKET, socket.SO_LINGER, CUT):
            self.did.append("cut")

    def send(self, data: bytes) -> int:
        if self.deaf:
            return 0
        self.left += len(data)
        self.did.append("sent")
        return len(data)

    def shutdown(self, how: int) -> None:
        if self.reset:
            raise OSError(107, "Transport endpoint is not connected")
        self.left_when_ended = self.left
        self.did.append("ended")
        self.hung_up = not self.stays  # a printer hangs up when the hub has: the job is over

    def recv(self, size: int) -> bytes:
        until = self.clock[0] + self.may_wait
        while self.then and self.began + self.then[0][0] <= until:
            at, what, *more = self.then.pop(0)
            self.clock[0] = max(self.clock[0], self.began + at)
            if what == "takes":
                self.left -= more[0]  # the hub hears nothing of it: it finds out when it looks
            elif what == "says":
                return bytes(more[0])
            elif what == "resets":
                self.reset = True
            elif what == "hangs up":
                self.hung_up = True
        if self.reset:
            raise ConnectionResetError(104, "Connection reset by peer")
        if self.hung_up:
            return b""
        self.clock[0] = until
        raise TimeoutError("timed out")


@pytest.fixture
def clock(monkeypatch: pytest.MonkeyPatch) -> list[float]:
    """The clock the hub waits by, in the test's hands, and the system's count read off the test's wire."""
    clock = [1000.0]
    monkeypatch.setattr("pos.printing.jobs.time.monotonic", lambda: clock[0])
    monkeypatch.setattr("pos.printing.jobs.unacknowledged", lambda sock: sock.left)
    return clock


def over(monkeypatch: pytest.MonkeyPatch, wire: Wire) -> Wire:
    monkeypatch.setattr("pos.printing.jobs.socket.create_connection", lambda *a, **k: wire)
    return wire


def test_a_job_is_ended_when_the_printer_has_taken_all_of_it_and_not_before(monkeypatch, clock):
    whole = len(TICKET)
    wire = over(monkeypatch, Wire(clock, [(0.3, "takes", 4000), (0.6, "takes", whole - 4000)]))
    send_raw("10.0.0.1", TICKET)
    assert wire.did == ["sent", "ended", "closed"] and wire.left_when_ended == 0
    assert 0.6 <= clock[0] - wire.began < 0.7  # as long as the printer took over it, and no two seconds more


def test_a_printer_that_takes_the_connection_and_then_nothing_has_not_printed_the_ticket(monkeypatch, clock):
    """Kitchen 2: a printer that hung, or a network box that still answers for one. The four seconds a
    printer may stand still are over, and the try has failed as it does when nothing answers at all."""
    wire = over(monkeypatch, Wire(clock))
    with pytest.raises(OSError, match="timed out") as failed:
        send_raw("10.0.0.1", TICKET, timeout=4.0)
    assert f"{len(TICKET)} of its {len(TICKET)} bytes" in str(failed.value)
    assert clock[0] - wire.began == pytest.approx(4.0)
    # never told "that was all", and cut off: what the hub's end still holds must not arrive later, behind
    # the copy that is sent when the printer is tried again
    assert wire.did == ["sent", "cut", "closed"]


def test_a_printer_that_stops_part_way_through_a_ticket_has_not_printed_it(monkeypatch, clock):
    """Kitchen 1, as it is on a real wire: the cable is pulled and nothing more is heard."""
    wire = over(monkeypatch, Wire(clock, [(0.1, "takes", 2000)]))
    with pytest.raises(OSError, match=f"timed out.*{len(TICKET) - 2000} of its {len(TICKET)} bytes"):
        send_raw("10.0.0.1", TICKET, timeout=4.0)
    assert 4.1 <= clock[0] - wire.began <= 4.2  # four seconds from when it last took some
    assert wire.did == ["sent", "cut", "closed"]


def test_a_ticket_goes_in_as_slowly_as_the_printer_takes_it_while_it_keeps_taking_it(monkeypatch, clock):
    """The limit is on standing still, as it is while the job is written: counted as failed for being
    slow, a ticket would be sent again whole and come out twice."""
    steps = [(3.9 * n, "takes", 1000) for n in range(1, 8)] + [(3.9 * 8, "takes", len(TICKET) - 7000)]
    wire = over(monkeypatch, Wire(clock, steps))
    send_raw("10.0.0.1", TICKET, timeout=4.0)
    assert clock[0] - wire.began > 30 and wire.did == ["sent", "ended", "closed"]


def test_a_ticket_the_printer_never_finishes_taking_is_given_up_in_the_end(monkeypatch, clock):
    wire = over(monkeypatch, Wire(clock, [(3.9 * n, "takes", 1) for n in range(1, 100)]))
    with pytest.raises(OSError, match="too long"):
        send_raw("10.0.0.1", TICKET, timeout=4.0, write_longest=20.0)
    assert clock[0] - wire.began == pytest.approx(20.0)  # no wait ran past the end of the job's time
    assert wire.did == ["sent", "cut", "closed"]


def test_a_printer_that_talks_and_takes_nothing_has_stood_still_all_the_same(monkeypatch, clock):
    """A Star sends its status unasked. What it says is read and dropped; it is no sign that the ticket
    is going in."""
    wire = over(monkeypatch, Wire(clock, [(0.25 * n, "says", b"\x14\x00\x00\x0f") for n in range(1, 400)]))
    with pytest.raises(OSError, match="timed out"):
        send_raw("10.0.0.1", TICKET, timeout=4.0)
    assert 4.0 <= clock[0] - wire.began < 4.3 and wire.did == ["sent", "cut", "closed"]


@pytest.mark.parametrize("ending", ["resets", "hangs up"])
def test_a_connection_that_ends_before_the_printer_took_the_whole_ticket_is_a_failed_try(monkeypatch, clock, ending):
    wire = over(monkeypatch, Wire(clock, [(0.2, "takes", 200), (0.2, ending)]))
    with pytest.raises(OSError, match="reset") as failed:
        send_raw("10.0.0.1", TICKET)
    assert isinstance(failed.value, ConnectionError)  # the screens say "the printer hung up part way"
    assert wire.did == ["sent", "cut", "closed"]


@pytest.mark.parametrize("ending", ["resets", "hangs up"])
def test_a_connection_that_ends_after_the_printer_took_everything_is_a_ticket_that_printed(monkeypatch, clock, ending):
    """Here the hub cannot know more: the printer had every byte, and what it did with them only the
    printer could say. As before, that is a ticket that printed; sent again, a healthy printer that ends
    its connections this way would print every ticket twice."""
    wire = over(monkeypatch, Wire(clock, [(0.2, "takes", len(TICKET)), (0.2, ending)]))
    send_raw("10.0.0.1", TICKET)
    assert "cut" not in wire.did and wire.did[-1] == "closed"


def test_a_printer_that_took_everything_and_keeps_the_connection_is_listened_to_as_before(monkeypatch, clock):
    wire = over(monkeypatch, Wire(clock, [(0.0, "takes", len(TICKET))], stays=True))
    send_raw("10.0.0.1", TICKET, linger=2.0)
    assert wire.did == ["sent", "ended", "closed"] and 2.0 <= clock[0] - wire.began < 2.1


def test_a_job_given_up_while_it_is_written_is_cut_off_too(monkeypatch, clock):
    wire = over(monkeypatch, Wire(clock, deaf=True))
    with pytest.raises(OSError, match="took none of the job"):
        send_raw("10.0.0.1", TICKET)
    assert wire.did == ["cut", "closed"]


def test_where_the_system_cannot_say_what_the_printer_took_a_job_goes_as_it_always_did(monkeypatch, clock):
    """Anything but Linux (a laptop that tries the hub out): what this machine's end took counts, as it
    did everywhere before."""
    monkeypatch.setattr("pos.printing.jobs.unacknowledged", lambda sock: None)
    wire = over(monkeypatch, Wire(clock))  # a printer that acknowledges nothing, and nobody can tell
    send_raw("10.0.0.1", TICKET)
    assert wire.did == ["sent", "ended", "closed"] and clock[0] == wire.began


def test_the_system_is_asked_on_linux_alone_and_an_answer_it_cannot_give_is_none(monkeypatch):
    with socket.socket() as closed:
        pass
    assert unacknowledged(closed) is None  # no connection to ask about
    monkeypatch.setattr("pos.printing.jobs.sys.platform", "darwin")
    with socket.socket() as fresh:
        assert unacknowledged(fresh) is None


# The wire itself -------------------------------------------------------------------------------------------


def _says() -> bool:
    with socket.socket() as fresh:
        return unacknowledged(fresh) is not None


wire_that_says = pytest.mark.skipif(not _says(), reason="the system here cannot say what a printer has taken")


class Pretend:
    """A printer on this machine with as little room at its end of the wire as the system gives (about a
    kilobyte, less than any ticket with a line of Chinese on it): on one machine the wire would otherwise
    take a whole ticket off the hub's hands whether or not anybody reads it, which a printer on the LAN
    does not.

    `how` is what it does with a connection, and can be changed while it runs: `well` reads the ticket to
    its end and hangs up; `rude` reads it to its end and cuts the connection instead; `cuts` reads `after`
    bytes and cuts the connection; `deaf` takes the connection and reads nothing; `off` is a printer that
    is not there (nothing listens). `tickets` is what came out whole, `torn` what it had of the others."""

    def __init__(self, how: str = "well", *, after: int = 0) -> None:
        self._server = socket.socket()
        self._server.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1)  # the least there is; set before `listen`
        self._server.bind(("127.0.0.1", 0))
        self.address = f"127.0.0.1:{self._server.getsockname()[1]}"
        self.how, self.after = how, after
        self.tickets: list[bytes] = []
        self.torn: list[bytes] = []
        self._kept: list[socket.socket] = []
        if how == "off":
            self._server.close()
            return
        self._server.listen()
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self) -> None:
        while True:
            try:
                conn, _ = self._server.accept()
            except OSError:
                return
            how = self.how
            if how == "deaf":
                self._kept.append(conn)
                continue
            got = b""
            try:
                while how != "cuts" or len(got) < self.after:
                    chunk = conn.recv(4096 if how != "cuts" else self.after - len(got))
                    if not chunk:
                        break
                    got += chunk
            except OSError:
                pass
            # Written down before the connection ends: the hub waits for that end, so whoever sent the
            # ticket finds it here when `send_raw` returns.
            (self.torn if how == "cuts" else self.tickets).append(got)
            if how != "well":
                conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, CUT)
            conn.close()

    def close(self) -> None:
        self._server.close()
        for conn in self._kept:
            conn.close()


@pytest.fixture
def printers():
    made: list[Pretend] = []

    def make(how: str = "well", *, after: int = 0) -> Pretend:
        made.append(Pretend(how, after=after))
        return made[-1]

    yield make
    for printer in made:
        printer.close()


@pytest.fixture
def looks(monkeypatch: pytest.MonkeyPatch):
    """The clock the hub waits by, counted in looks at it: `looks(1.0)` makes every look find a second
    gone, so a printer that stands still has had its four seconds after a few looks, and no test waits for
    time to pass. Until it is called a look finds a millisecond gone: a printer that is well has minutes of
    the machine's own time before it is late, and a test that waits for what never comes still ends."""
    now, step = [1000.0], [0.001]

    def tick() -> float:
        now[0] += step[0]
        return now[0]

    monkeypatch.setattr("pos.printing.jobs.time.monotonic", tick)

    def each(seconds: float) -> None:
        step[0] = seconds

    return each


def job_store() -> JobStore:
    """A hub's jobs, in the version the test is about."""
    return both.store(JobStore, PgJobStore)


def told_of(store: JobStore) -> list[tuple[str, str, str]]:
    """What whoever watches the store is told from here on (the print log listens there on a hub)."""
    told: list[tuple[str, str, str]] = []
    store.watch = lambda job, what, detail: told.append((job.job_id, what, detail))
    return told


def kept(store: JobStore, job_id: str) -> PrintJob:
    job = store.get(job_id)
    assert job is not None
    return job


@wire_that_says
def test_a_healthy_printer_gets_every_ticket_once(kept_in, printers, looks):
    printer, store = printers("well"), job_store()
    papers = [TICKET + bytes([n]) for n in range(3)]
    for n, paper in enumerate(papers):
        store.create(printer.address, paper, job_id=f"t{n}")
    lines = Lines(store)
    assert lines.sweep() == 3
    assert printer.tickets == papers
    assert [(kept(store, f"t{n}").status, kept(store, f"t{n}").attempts) for n in range(3)] == [("done", 1)] * 3
    assert lines.sweep() == 0 and printer.tickets == papers  # and nothing is sent again


@wire_that_says
def test_a_printer_that_ends_a_ticket_it_took_whole_by_cutting_the_connection_is_not_sent_it_again(
    kept_in, printers, looks
):
    """What the hub cannot know is left as it was: such a printer has printed, and gets one copy."""
    printer, store = printers("rude"), job_store()
    store.create(printer.address, TICKET, job_id="t1")
    lines = Lines(store)
    assert lines.sweep() == 1 and lines.sweep() == 0
    assert printer.tickets == [TICKET] and kept(store, "t1").attempts == 1


@wire_that_says
@pytest.mark.parametrize("after", [200, 0])
def test_a_ticket_cut_off_part_way_has_not_printed_and_comes_out_whole_once_the_printer_is_well(
    kept_in, printers, looks, after
):
    """Kitchen 1. The printer read 200 bytes of the ticket (or none) and the connection was cut: the job
    said `done`, one attempt, no error, and the print log "Printed"."""
    printer, store = printers("cuts", after=after), job_store()
    told = told_of(store)
    job = store.create(printer.address, TICKET, job_id="t1")
    assert store.write(job) == "failed"
    waiting = kept(store, "t1")
    assert (waiting.status, waiting.attempts) == ("queued", 1) and "reset" in (waiting.last_error or "")
    assert [(job_id, what) for job_id, what, _ in told] == [("t1", "failed")]
    assert printer.torn == [TICKET[:after]] and printer.tickets == []
    printer.how = "well"  # plugged in again
    lines = Lines(store)
    assert lines.sweep() == 1 and lines.sweep() == 0
    assert printer.tickets == [TICKET]  # the whole ticket, once
    done = kept(store, "t1")
    assert (done.status, done.attempts) == ("done", 2) and told[-1][:2] == ("t1", "printed")


@wire_that_says
def test_a_printer_that_takes_the_connection_and_reads_nothing_has_not_printed_and_is_tried_again(
    kept_in, printers, looks
):
    """Kitchen 2. Three tickets were "printed" two seconds apart, and the printer had read none."""
    printer, store = printers("deaf"), job_store()
    told = told_of(store)
    for name in ("t1", "t2", "t3"):
        store.create(printer.address, TICKET + name.encode(), job_id=name)
    lines = Lines(store)
    looks(1.0)
    assert lines.sweep() == 0
    # the first was tried and the two behind it count the try, as with a printer that is switched off
    for name in ("t1", "t2", "t3"):
        waiting = kept(store, name)
        assert (waiting.status, waiting.attempts) == ("queued", 1) and "timed out" in (waiting.last_error or "")
    assert [(job_id, what) for job_id, what, _ in told] == [("t1", "failed"), ("t2", "failed"), ("t3", "failed")]
    looks(0.001)
    printer.how = "well"
    assert lines.sweep() == 3 and lines.sweep() == 0
    assert printer.tickets == [TICKET + name.encode() for name in ("t1", "t2", "t3")]  # each once, in order


@wire_that_says
@pytest.mark.parametrize("trouble", ["off", "deaf", "cuts"])
def test_whatever_the_printer_s_trouble_the_print_log_says_it_and_the_fallback_prints(
    kept_in, printers, looks, trouble
):
    """A printer that hung or lost its connection is one in trouble like one that is switched off: the
    print log's Problems lists the ticket as waiting with its failed try, the screens are told, and after
    the second failed try the ticket goes to the fallback, headed with whose it is."""
    wok, bar, clock = printers(trouble, after=200), printers("well"), [T0]
    cards = [Printer("wok", wok.address, id="wok", fallbacks=("bar",)), Printer("bar", bar.address, id="bar")]
    log = both.store(PrintLog, PgPrintLog)
    printing = PrintService(cards, store=job_store(), log=log, now=lambda: clock[0])
    printing._start = lambda job: None  # nothing is written as it is queued: `retry_pending` does it
    printing.station_names = lambda: {"wok": "Wok", "bar": "Bar"}
    said: list[int] = []
    printing.on_log = lambda: said.append(clock[0])
    printing.queue(DEMO, cards[0], job_id="t1")
    looks(1.0)
    for n in range(FALLBACK_AFTER):
        clock[0] = T0 + (n + 1) * 3000
        assert printing.retry_pending() == 0
        entry = printing.log.get("t1")[0]
        assert printing.status(entry) == "waiting" and entry.trouble
        if n == 0:
            assert (entry.tries, entry.events[-1].what) == (1, "failed") and entry.error
            assert said == [T0, T0 + 3000]  # the screens heard that it was queued, and that it failed
    entry = printing.log.get("t1")[0]
    assert [e.what for e in entry.events] == ["failed", "moved"] and entry.events[-1].text == "Bar"
    looks(0.001)
    clock[0] = T0 + 9000
    assert printing.retry_pending() == 1
    entry = printing.log.get("t1")[0]
    assert entry.printed and (entry.printed_name, entry.tries) == ("Bar", 2)
    assert wok.tickets == [] and len(bar.tickets) == 1
    assert decode(bar.tickets[0]).inverted[0] == "WOK PRINTER DOWN, PRINTED HERE"
    assert printing.retry_pending() == 0 and len(bar.tickets) == 1
