"""Print jobs: kept until a printer accepts them, delivered directly by a hub or through a terminal relay.

Every job has an id and lives until it is done. A hub sends it straight to the printer's port 9100. When
the hubs are down, a terminal on the LAN asks the cloud for jobs it can reach (`claim`), writes the bytes to
the printer, and reports `done`. A claim is a short lease: a relay that goes quiet loses the job to the next
one; a relay that reports twice changes nothing. So a job prints once, by whichever path works.

Whoever writes a job has it to itself for as long as that takes. The hub's own write is such a lease too
(`write`), one no clock ends: handing a ticket over takes as long as the printer takes, and a job that is on
its way is not one that still has to go. The hub's second chance (`pending`) and a relay's `claim` both
pass it over until the write has ended, one way or the other.

The hub keeps a line for each printer (`Lines`): a printer prints one paper at a time, so it is handed one
at a time, the oldest first, the next when it has taken the one before. Printers are worked side by side,
each by a thread of its own, so one that is off or out of paper holds up nobody else's tickets. A printer
that fails a paper has failed every paper waiting behind it too: they would have met the same, so each
counts the try without being sent, and a printer that is down costs two tries in all before everything in
its line moves on to the fallbacks.

A job may carry fallbacks: the same ticket rendered for other printers, in the order the manager listed
them. After `FALLBACK_AFTER` failed attempts at the printer it is on, the job moves to the next one (and
round again when every one has failed), so a dead printer costs seconds, not the ticket.

What happens to a job is told to whoever watches (`JobStore.watch`: the print log, `pos.printing.log`): that
a try failed, that the job moved on to a fallback, that it printed.

A test and a laptop keep the jobs in memory (`JobStore`). A hub keeps them in PostgreSQL (`PgJobStore`, the
table `print_job`): a paper that waits for its printer, one that is on its way, a future order's ticket and
the ids of the ones that printed are there after the hub started again, and on the hub that takes over.
"""

from __future__ import annotations

import logging
import os
import socket
import struct
import sys
import threading
import time
import uuid
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass, field, fields, replace
from typing import Any, TypeVar

from .. import db, migrations
from ..sync.pgstore import ReadOnlyError

log = logging.getLogger(__name__)

T = TypeVar("T")

LEASE_SECONDS = 8.0
PRINTER_PORT = 9100
FALLBACK_AFTER = 2
"""Failed attempts at one printer before the job moves to its next fallback."""


@dataclass
class PrintJob:
    job_id: str
    printer: str  # host or host:port of the printer
    data: bytes
    created: float
    status: str = "queued"  # queued | leased | done | failed
    attempts: int = 0
    leased_to: str | None = None
    lease_until: float = 0.0
    done_by: str | None = None
    done_at: float | None = None
    last_error: str | None = None
    not_before: float = 0.0  # a future order's ticket: nobody prints it before this (the store's clock)
    fallbacks: list[tuple[str, bytes]] = field(default_factory=list)
    """Where the job goes when its printer keeps failing: (printer address, the ticket rendered for it), in
    order; the printer it leaves joins the end, so the job rounds them all until one prints."""
    failures: int = 0  # failed attempts at the printer it is on now
    moved: int = 0  # how many times it moved to a fallback
    size: int = 0
    """How many bytes the paper that printed was: a job that is done has let go of them (`JobStore.done`)."""

    @property
    def bytes(self) -> int:
        """How big the job's paper is, or was when it printed."""
        return self.size or len(self.data)


DONE_KEPT_SECONDS = 6 * 3600.0
"""How long a job that printed is still known by its id (so that asked for again it is the same job, and
prints once), without its bytes. After that it is forgotten: the print log has what became of it."""
DONE_KEPT = 2000
"""And no more printed jobs than this are remembered, the oldest going first: more than a busy night makes."""

DRAIN_LONGEST = 30.0
"""How long a printer that keeps talking is listened to after a job, in all: a paper is long out by then."""


WRITE_LONGEST = 60.0
WRITE_SLOWEST = 2048
"""A job may take a minute, and a second more for every `WRITE_SLOWEST` bytes of it: fifty times slower than
paper comes out of a printer. One that is still taking the job then is not printing it (a byte every few
seconds never stands still for long enough to time out), and holds up every paper behind it."""


TAKEN_LOOKS = (0.001, 0.05)
"""How long the hub waits between two looks at how much of a job its printer has taken (`_taken`): a
millisecond after the first look, since a printer on the LAN has a ticket in a few, then twice as long each
time, up to a twentieth of a second."""


def unacknowledged(sock: socket.socket) -> int | None:
    """How many of the bytes written to the connection the other end has not acknowledged yet: what this
    machine still holds of them, to send or to send again. Nothing left means the printer's end of the
    wire has every byte. None where the system cannot say.

    Linux says (`SIOCOUTQ`, which is `TIOCOUTQ` asked of a socket), and every hub runs on it. Anywhere else
    (a laptop that tries the hub out) nothing is asked, and a job counts as handed over when this machine's
    own end has taken it, as it did everywhere until the shift test of 2026-12-25."""
    if not sys.platform.startswith("linux"):
        return None
    try:
        import fcntl
        import termios

        return int(struct.unpack("i", fcntl.ioctl(sock.fileno(), termios.TIOCOUTQ, bytes(4)))[0])
    except (ImportError, AttributeError, OSError, ValueError):
        return None  # no such question here after all, or no connection left to ask about


SIOCOUTQNSD = 0x894B
"""What Linux is asked for the bytes of a connection it has not put on the wire yet (`unsent`)."""


def unsent(sock: socket.socket) -> int | None:
    """How many of the unacknowledged bytes this machine has not put on the wire yet: the other end has
    said it has no room for them, and this machine holds them back until it says it has. What is left of
    `unacknowledged` is on the wire, sent and not acknowledged. None where the system cannot say (anything
    but Linux, as `unacknowledged`).

    This is what tells a printer that has gone silent from one that answers "not now". A printer whose
    cable is out leaves bytes on the wire unacknowledged for as long as it is out. A printer that is out
    of paper, or has its cover open, or prints slower than it is sent to, acknowledges what its buffer
    takes and says it has no room for more: nothing is on the wire, and the rest waits here."""
    if not sys.platform.startswith("linux"):
        return None
    try:
        import fcntl

        return int(struct.unpack("i", fcntl.ioctl(sock.fileno(), SIOCOUTQNSD, bytes(4)))[0])
    except (ImportError, AttributeError, OSError, ValueError):
        return None


def _taken(sock: socket.socket, size: int, *, timeout: float, give_up: float) -> None:
    """Returns when the printer's end has acknowledged every byte of the job, or the system cannot say
    (`unacknowledged`). Raises OSError when it will not: the printer left bytes on the wire unacknowledged
    for `timeout` seconds, the job's time is over (`give_up`, by `time.monotonic`), or the connection
    ended with bytes the printer never took.

    **Silent, or no room.** The `timeout` seconds are for a printer that does not answer: what was put on
    the wire stays unacknowledged (its cable is out, it has lost power, it has hung). A printer that has
    acknowledged everything put on the wire and has no room for the rest (`unsent`) is answering: its
    cover is open for a new roll, it is out of paper, or it prints slower than it is sent to. It is waited
    for as a slow printer is, until the job's time is over, and gets the ticket once when it reads on.
    Counted as failed after `timeout`, the try would be cut off with the top of the ticket in the printer,
    and the ticket sent again behind it: the top, and the whole ticket run into it, on one paper.

    Between two looks the hub listens: what the printer says meanwhile (its status) is read and dropped
    as it is after the job, and a connection that ends is heard at once. A connection that ends when
    nothing was left is no failure here: the printer had the whole job, and the hub knows no more."""
    left = unacknowledged(sock)
    if left is None:
        return
    least, since, look = left, time.monotonic(), TAKEN_LOOKS[0]
    while left:
        now = time.monotonic()
        if left < least:
            least, since = left, now  # it took some more: the time it may stand still starts again
        elif unsent(sock) == left:
            since = now  # nothing is on the wire: it has answered for all it was sent, and has no room
        if now >= give_up:
            raise TimeoutError("the printer took too long over the job")
        if now - since >= timeout:
            raise TimeoutError(f"timed out: the printer stopped taking the job, {left} of its {size} bytes short")
        sock.settimeout(min(look, since + timeout - now, give_up - now))  # no wait runs past either end
        try:
            heard = sock.recv(4096)
        except TimeoutError:
            look = min(look * 2, TAKEN_LOOKS[1])
        except OSError:
            if unacknowledged(sock):
                raise  # cut off part way
            return
        else:
            if not heard and (short := unacknowledged(sock)):
                raise ConnectionResetError(
                    f"connection reset: the printer hung up {short} of the job's {size} bytes short"
                )
        left = unacknowledged(sock) or 0


def _cut(sock: socket.socket) -> None:
    """The connection ends at once when it is closed, and what this machine still holds of the job is
    thrown away. Without this a closed connection goes on handing the printer the rest for a minute or
    two: a job the hub gave up could still come out whole behind its back, and once more when it is sent
    again. Where the system will not have it, the connection is closed as it was."""
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    except OSError:
        pass


def send_raw(
    printer: str,
    data: bytes,
    *,
    timeout: float = 4.0,
    linger: float = 2.0,
    longest: float = DRAIN_LONGEST,
    write_longest: float | None = None,
) -> None:
    """Write the job to the printer's raw port. Raises OSError when the printer cannot be reached, or stops
    taking the job.

    `timeout` is how long the printer may stand still, not how long the job may take: to answer the
    connection, and then to take some more of the job. A printer prints as it reads, so a long ticket (a
    catering order's) is handed over at the speed of the paper and can take longer than any fixed time; as
    long as it keeps going in, it is going well. Given up halfway, it would be sent again whole and come
    out twice. There is an end to it all the same, far beyond any paper's: `write_longest` seconds for the
    whole job (`WRITE_LONGEST` and its size, unless given). And a printer whose end of the wire takes
    nothing at all has failed the job at once.

    **Handed over means the printer has it.** This machine's own end of the wire takes a whole ticket
    whether or not anybody reads it, so that the bytes are written says nothing. The job is handed over
    when the printer's end has acknowledged every byte (`_taken`): a printer whose cable is pulled part
    way, one that cuts the connection with bytes still to come, one that takes the connection and then
    never has room for the job have all failed it, as one that does not answer has. A printer that
    answers that it has no room just now (a new roll is going in) is waited for, for as long as a job
    may take. A job that failed is cut off (`_cut`), so the copy that is sent again is the only whole
    one. What the hub cannot know stays as it was: once the printer's end has every byte, whatever
    becomes of the connection, the job counts as printed. A printer that hung with the whole ticket in
    its own buffer, or lost power while the paper was coming out, looks no different from here; only the
    printer could say.

    Printers answer on this port with status bytes (Star sends them unasked). Closing a socket that still
    holds unread input makes the kernel send a reset instead of an orderly close, and a printer that sees
    the reset may drop what it has not printed yet, stuck mid-command. So: send, wait until the printer has
    it, say we are done writing, then read and discard whatever comes back until the printer hangs up or
    goes quiet for `linger` seconds; and for `longest` seconds at most, so a printer that never stops
    talking does not keep the ones behind this job waiting for good.
    """
    host, _, port = printer.partition(":")
    with socket.create_connection((host, int(port or PRINTER_PORT)), timeout=timeout) as sock:
        left = memoryview(data)
        if write_longest is None:
            write_longest = WRITE_LONGEST + len(data) / WRITE_SLOWEST
        give_up = time.monotonic() + write_longest
        try:
            while left:
                wait = min(timeout, give_up - time.monotonic())
                if wait <= 0:
                    raise TimeoutError("the printer took too long over the job")
                sock.settimeout(wait)  # never past the end of the job's time: the last wait is what is left of it
                sent = sock.send(left)  # waits that long for room, then hands over what fits
                if sent <= 0:
                    raise OSError("the printer took none of the job")
                left = left[sent:]
            _taken(sock, len(data), timeout=timeout, give_up=give_up)
        except OSError:
            _cut(sock)
            raise
        try:
            sock.shutdown(socket.SHUT_WR)
        except OSError:
            return  # the connection ended after the printer had every byte: see above
        sock.settimeout(linger)
        until = time.monotonic() + longest
        try:
            while sock.recv(4096) and time.monotonic() < until:
                pass
        except OSError:
            pass  # quiet for `linger` seconds, or the printer closed first: either way the job is delivered


class JobStore:
    """The jobs in memory: a test, a laptop. A hub keeps them in PostgreSQL, with the same calls (`PgJobStore`)."""

    def __init__(self, *, clock: Callable[[], float] = time.monotonic, lease: float = LEASE_SECONDS) -> None:
        self._jobs: dict[str, PrintJob] = {}
        self._clock = clock
        self._lease = lease
        self._lock = threading.Lock()
        self._done: dict[str, None] = {}  # the jobs that printed, the one that printed first at the front
        self.watch: Callable[[PrintJob, str, str], None] | None = None
        """Told what happens to a job, after it happened: `failed` with what went wrong and `moved` with the
        address the job left (it is at its next printer by then), `printed` with who printed it, and
        `readdressed` with the address its printer stood at before (`readdress`). Called
        outside the store's lock, from whichever thread it happened on, with the job as it stood when it
        happened (a copy without its bytes: the job itself may have moved on by then); what it raises is
        dropped, since a job prints whether or not anybody is writing it down."""

    @staticmethod
    def _seen_unlocked(job: PrintJob) -> PrintJob:
        """The job as it stands now, for whoever watches: taken under the lock, since the job itself may be
        on its way to another printer by the time they read it. Without its bytes, which nobody watching
        has a use for."""
        return replace(job, data=b"", fallbacks=[(address, b"") for address, _ in job.fallbacks], size=job.bytes)

    @classmethod
    def _seen_at(cls, job: PrintJob, at: str | None) -> PrintJob:
        """`_seen_unlocked`, of a job that printed at the printer `at` (where the job stands, unless said)."""
        seen = cls._seen_unlocked(job)
        return seen if at is None or at == seen.printer else replace(seen, printer=at)

    def _tell(self, seen: PrintJob, happened: list[tuple[str, str]]) -> None:
        """`seen` is the job as it stood when it happened (`_seen_unlocked`)."""
        watch = self.watch
        if watch is None:
            return
        for what, detail in happened:
            try:
                watch(seen, what, detail)
            except Exception as err:  # noqa: BLE001 - see `watch`
                log.debug("a print job's watcher failed on %s (%s)", what, type(err).__name__)

    def _forget_unlocked(self) -> None:
        """Drops the jobs that printed long enough ago, and the oldest of them past `DONE_KEPT`. A job that
        has not printed is never dropped: it still has to."""
        before = self._clock() - DONE_KEPT_SECONDS
        while self._done:
            job_id = next(iter(self._done))
            job = self._jobs.get(job_id)
            if job is not None and len(self._done) <= DONE_KEPT and (job.done_at or 0.0) > before:
                break  # in the order they printed: every one behind this is newer
            del self._done[job_id]
            self._jobs.pop(job_id, None)

    def create(
        self,
        printer: str,
        data: bytes,
        *,
        job_id: str | None = None,
        delay: float = 0.0,
        fallbacks: list[tuple[str, bytes]] | None = None,
    ) -> PrintJob:
        """Queues a job; `delay` seconds keeps it from every printer and relay until then (a future order);
        `fallbacks` are the printers it moves to, with the ticket rendered for each, when this one fails."""
        with self._lock:
            self._forget_unlocked()
            job_id = job_id or uuid.uuid4().hex
            if job_id in self._jobs:
                return self._jobs[job_id]  # the same job asked for twice is one job
            now = self._clock()
            job = PrintJob(
                job_id=job_id,
                printer=printer,
                data=data,
                created=now,
                not_before=now + delay if delay > 0 else 0.0,
                fallbacks=list(fallbacks or ()),
            )
            self._jobs[job_id] = job
            return job

    def get(self, job_id: str) -> PrintJob | None:
        return self._jobs.get(job_id)

    def due_in(self, job: PrintJob) -> float:
        """Seconds until a scheduled job may print; 0 for one that may print now."""
        return max(0.0, job.not_before - self._clock())

    def all(self) -> list[PrintJob]:
        with self._lock:
            return list(self._jobs.values())

    def pending(self, printers: list[str] | None = None) -> list[PrintJob]:
        """Jobs nobody is printing right now: queued, or leased to a relay that went quiet."""
        with self._lock:
            return self._pending_unlocked(printers)

    def claim(self, printers: list[str], relay: str) -> PrintJob | None:
        """Hand the oldest job for one of `printers` to `relay` for a few seconds. What is given is the job
        as it was handed over, a copy taken under the lock: its printer and the bytes drawn for that printer
        belong together, whatever becomes of the job while the relay is told (it may print elsewhere and
        let go of its bytes, or move on to its next printer)."""
        with self._lock:
            for job in self._pending_unlocked(printers):
                job.status = "leased"
                job.leased_to = relay
                job.lease_until = self._clock() + self._lease
                job.attempts += 1
                return replace(job, fallbacks=list(job.fallbacks))
        return None

    def _pending_unlocked(self, printers: list[str] | None) -> list[PrintJob]:
        now = self._clock()
        jobs = [
            j
            for j in self._jobs.values()
            if j.status in ("queued", "leased")
            and (j.status == "queued" or j.lease_until <= now)
            and j.not_before <= now
            and (printers is None or j.printer in printers)
        ]
        return sorted(jobs, key=lambda j: j.created)

    def done(self, job_id: str, by: str, *, at: str | None = None) -> PrintJob:
        """Idempotent: the first report wins, later ones are acknowledged and ignored. `at`: the printer the
        paper came out of, when whoever reports knows it (the hub's own write does): whoever watches is
        told it printed there, also when the job has moved on to another printer since it was handed over."""
        with self._lock:
            job = self._jobs[job_id]
            first = job.status != "done"
            if first:
                job.status = "done"
                job.done_by = by
                job.done_at = self._clock()
                # on paper: its bytes, and the same ticket drawn for every fallback, are of no more use;
                # where it could have gone is still said (the list of jobs shows it)
                job.size, job.data = len(job.data), b""
                job.fallbacks = [(address, b"") for address, _ in job.fallbacks]
                self._done[job_id] = None
                seen = self._seen_at(job, at)
                self._forget_unlocked()
        if first:
            self._tell(seen, [("printed", by)])
        return job

    def failed(self, job_id: str, by: str, error: str) -> PrintJob:
        """The relay could not reach the printer; the job goes back to the queue at once, or on to its next
        fallback when this printer has failed it enough.

        Only whoever holds the job is heard. A relay that went quiet lost it to the hub or to another relay,
        and may tell of its own try long after: about a job that printed meanwhile, or one somebody else is
        printing right now, or one it already told about (a report sent twice). That is no failed try of
        the job as it stands, and nothing to write down after "printed"."""
        with self._lock:
            job = self._jobs[job_id]
            if not self._holds_unlocked(job, by):
                return job
            self._back_unlocked(job, by)
            happened = self._failed_unlocked(job, error)
            seen = self._seen_unlocked(job)
        self._tell(seen, happened)
        return job

    def _failed_unlocked(self, job: PrintJob, error: str) -> list[tuple[str, str]]:
        """Gives what happened, for whoever watches: the failure, and the move to a fallback it brought."""
        happened = [("failed", error)]
        job.last_error = error
        job.failures += 1
        if job.fallbacks and job.failures >= FALLBACK_AFTER:
            left = job.printer
            job.fallbacks.append((job.printer, job.data))
            job.printer, job.data = job.fallbacks.pop(0)
            job.failures = 0
            job.moved += 1
            happened.append(("moved", left))
        return happened

    def write(
        self,
        job: PrintJob,
        *,
        send: Callable[[str, bytes], None] = send_raw,
        by: str = "hub",
        at: str | None = None,
    ) -> str:
        """The hub path: write to the printer now. The job is leased to the hub for as long as the write
        takes, so nobody writes it a second time meanwhile. Says what became of it: `printed`; `failed`,
        and the job is back in the queue for another try, a relay, or on its way to a fallback; or `taken`
        for a job somebody is writing already (this hub on another thread, or a relay whose lease still
        runs), which is left to them; or `moved` for a job that is no longer at the printer `at`, when the
        caller says whose line it is writing from (the job is the other printer's line's, and a printer is
        handed one paper at a time).

        Whatever goes wrong with the write is a failed try, an address that cannot be read as much as a
        printer that does not answer: the job is never left as the hub's for good, and one that cannot be
        written where it is still moves on to its fallbacks."""
        with self._lock:
            if job.status == "done":
                return "printed"
            if at is not None and job.printer != at:
                return "moved"  # looked at here, under the lock: it can move between a line's look and now
            if job.status == "leased" and job.lease_until > self._clock():
                return "taken"
            job.status = "leased"
            job.leased_to = by
            job.lease_until = float("inf")  # the write ends it, not the clock: see `_back_unlocked`
            job.attempts += 1
            printer, data = job.printer, job.data
        try:
            send(printer, data)
        except Exception as err:  # noqa: BLE001 - see above
            with self._lock:
                if not self._holds_unlocked(job, by):
                    # a relay the hub took it from had printed it after all, and said so during the write
                    return "printed" if job.status == "done" else "taken"
                self._back_unlocked(job, by)
                happened = self._failed_unlocked(job, str(err) or type(err).__name__)
                seen = self._seen_unlocked(job)
            self._tell(seen, happened)
            return "failed"
        except BaseException:
            with self._lock:
                self._back_unlocked(job, by)  # the hub is stopping: a job left leased would never print
            raise
        try:
            self.done(job.job_id, by, at=printer)
        except KeyError:
            pass  # printed and reported by a relay meanwhile, and forgotten since: it printed
        return "printed"

    def missed(self, jobs: Iterable[PrintJob], printer: str, error: str) -> None:
        """The printer at `printer` failed the paper ahead of these, with `error`: a failed try for each of
        them too, as it would have been had the hub gone on and written them. A job that no longer waits
        there (printed, taken by a relay, moved on) is passed over."""
        told = []
        with self._lock:
            for job in jobs:
                if job.status == "queued" and job.printer == printer:
                    job.attempts += 1
                    happened = self._failed_unlocked(job, error)
                    told.append((self._seen_unlocked(job), happened))
        for seen, happened in told:
            self._tell(seen, happened)

    def readdress(self, moves: Mapping[str, str]) -> list[PrintJob]:
        """The printers that stood at these addresses stand at others now (`moves`: the old address, the
        new one): a manager typed the spare's address on a dead printer's card. Every job that has not
        printed waits at its printer's new address from here on, and names it there among its fallbacks;
        one that printed stays said of where it printed. A job that moved has failed nothing at the
        printer it is on now. All of them change in one step, so two printers that change places take each
        other's papers. Gives the jobs that changed, as they stand, without their bytes.

        The bytes stay as they were drawn: whoever calls knows that the printer still speaks the language
        they are in (`PrintService.follow`)."""
        changed, told = [], []
        with self._lock:
            for job in self._jobs.values():
                if job.status == "done":
                    continue
                was, printer = job.printer, moves.get(job.printer, job.printer)
                fallbacks = [(moves.get(address, address), data) for address, data in job.fallbacks]
                if printer == was and fallbacks == job.fallbacks:
                    continue
                job.fallbacks = fallbacks
                if printer != was:
                    job.printer, job.failures = printer, 0
                    told.append((self._seen_unlocked(job), was))
                changed.append(self._seen_unlocked(job))
        for seen, was in told:
            self._tell(seen, [("readdressed", was)])
        return changed

    @staticmethod
    def _holds_unlocked(job: PrintJob, by: str) -> bool:
        """Whether the job is `by`'s to report on: handed to it, and not printed or taken over since."""
        return job.status == "leased" and job.leased_to == by

    @staticmethod
    def _back_unlocked(job: PrintJob, by: str) -> None:
        """The job goes back to the queue from whoever had it, unless it was done or taken on meanwhile."""
        if job.status == "leased" and job.leased_to == by:
            job.status = "queued"
            job.leased_to = None
            job.lease_until = 0.0


HUB_LEASE = 15.0
"""How long the hub's own write holds a job in the database without saying again that it does. While the
write goes on the hub says so every third of this (`PgJobStore._hold_on`), so a paper that takes a minute to
hand over is the hub's for that minute; a hub that died in the middle of one stops saying so, and the job is
whoever comes next's this many seconds later."""

LINES_END = 4.0
"""How long a hub that is stopping waits for the papers its printers are taking in that moment (`Lines.stop`):
a ticket is handed over in a second or two, and the printer is then listened to for two more (`send_raw`)."""

FORGETTING = 7_033
"""The advisory lock one program holds while it forgets the jobs that printed long ago (`PgJobStore._forget`):
for the length of that one transaction. (7030 is the migrations', 7031 the order log's appender, 7032 the
menu's writer.)"""

_ROW = (
    "job_id, printer, data, created, status, attempts, leased_to, lease_until, done_by, done_at, last_error, "
    "not_before, fallback_printers, fallback_data, failures, moved, size, lease_id"
)
# the same without the paper: how big it is, and where it could still go
_LIGHT = (
    "job_id, printer, ''::bytea, created, status, attempts, leased_to, lease_until, done_by, done_at, last_error, "
    "not_before, fallback_printers, '{}'::bytea[], failures, moved, "
    "CASE WHEN size > 0 THEN size ELSE octet_length(data) END, lease_id"
)
# a job nobody is printing right now and that may print: queued, or leased to somebody whose lease ran out
# (or runs further ahead than any lease is given: the clock was set back since, and nobody holds it)
_WAITS = (
    "status IN ('queued', 'leased') AND (status = 'queued' OR lease_until <= %(now)s OR lease_until > %(far)s) "
    "AND not_before <= %(now)s"
)


# whether the database asked takes no writes: a standby, or one that was told to refuse them
_READS = "pg_is_in_recovery() OR current_setting('transaction_read_only') = 'on'"
_READS_ONLY = f"SELECT {_READS}"


class PgJobStore(JobStore):
    """The same calls for a hub, with the jobs in PostgreSQL (`print_job`, one row a job): what waits, what
    is on its way and what printed are there after a restart and on the hub that takes over.

    **One at a time, whoever asks.** Every call that changes a job is one transaction that takes the job's
    row for itself first (`SELECT ... FOR UPDATE`), looks at it as it stands then, and writes what it
    decided: a relay's `claim`, the hub's `write`, `done`, `failed` and the move to a fallback are each
    whole or not there, between threads, between programs and between hubs. Two relays that ask for work
    in the same moment are handed two jobs; a job that two ask for is handed to one. A job asked for twice
    by its id is one row (`create`), so one paper.

    **The clock is the wall clock** (`time.time`), where the store in memory counts by a clock of its own
    program: a lease and a ticket's time are read by another program, and after a restart.

    **The hub's own write** is a lease that the hub keeps saying it holds (`HUB_LEASE`, `_hold_on`), where in
    memory it is one that no clock ends. While the hub lives, nobody takes the job from it, however long
    the printer takes. A hub that died in the middle stops saying so: within seconds the job is the next
    one's, the same hub started again or the one that took over. Whether the paper came out before the
    hub died nobody knows, so such a job prints again: twice, rather than not at all, and only the one
    that was on its way in that moment. A job that only waited prints once.

    **What printed** lets go of its bytes and is remembered by its id for `DONE_KEPT_SECONDS`, `DONE_KEPT`
    at the most, as in memory: asked for again after a restart, it is still the job that printed.

    **A standby** has the rows its primary writes and changes none. `pending` gives nothing there, so its
    lines hand no paper to a printer: the hub in charge prints, and this one from the moment it is
    promoted (every few seconds its loop asks again). What changes a job raises `ReadOnlyError` (`create`,
    `claim`, `done`, `failed`; the API answers 503 `read_only` and the screen or relay asks the hub in
    charge), but for `write`, which says `taken`, and `missed`, which does nothing. `claim` raises it
    whether or not a job waits: a relay is sent to the hub in charge, not told "nothing" by the standby.
    A hub whose database stops taking writes while a printer has one of its papers (it was made the
    standby in that moment) raises nothing either: `write` says `printed` of the paper that came out and
    `taken` of the one that did not, and the job is the hub in charge's when the lease has run out.

    What `pending` and `all` give are the jobs without their bytes (`PrintJob.bytes` says how big): a line
    of papers for a printer that is off is asked for every few seconds. `get` and `claim` give the bytes.
    A job handed to `write` or `missed` is brought up to how its row stands when they return."""

    def __init__(
        self,
        dsn: str,
        *,
        clock: Callable[[], float] = time.time,
        lease: float = LEASE_SECONDS,
        hold: float = HUB_LEASE,
    ) -> None:
        super().__init__(clock=clock, lease=lease)

        self._hold = hold
        self._pool = db.pool(dsn)

    def close(self) -> None:
        self._pool.close()

    # Rows ------------------------------------------------------------------------------------------------

    @staticmethod
    def _job(row: Sequence[Any]) -> PrintJob:
        papers = [bytes(paper) for paper in row[13] or ()]
        return PrintJob(
            job_id=str(row[0]),
            printer=str(row[1]),
            data=bytes(row[2]),
            created=float(row[3]),
            status=str(row[4]),
            attempts=int(row[5]),
            leased_to=None if row[6] is None else str(row[6]),
            lease_until=float(row[7]),
            done_by=None if row[8] is None else str(row[8]),
            done_at=None if row[9] is None else float(row[9]),
            last_error=None if row[10] is None else str(row[10]),
            not_before=float(row[11]),
            fallbacks=[
                (str(address), papers[n] if n < len(papers) else b"") for n, address in enumerate(row[12] or ())
            ],
            failures=int(row[14]),
            moved=int(row[15]),
            size=int(row[16]),
        )

    @staticmethod
    def _into(job: PrintJob, now: PrintJob) -> None:
        """The job somebody handed in, brought up to how its row stands now."""
        if job is not now:
            for each in fields(PrintJob):
                setattr(job, each.name, getattr(now, each.name))

    def _when(self) -> dict[str, float]:
        now = self._clock()
        return {"now": now, "far": now + 4 * max(self._lease, self._hold)}

    def _runs(self, job: PrintJob, when: dict[str, float]) -> bool:
        """Whether somebody's lease on the job still runs (`_WAITS`, said of one job)."""
        return job.status == "leased" and when["now"] < job.lease_until <= when["far"]

    def _read(self, sql: str, args: Any = None) -> list[tuple[Any, ...]]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                return conn.execute(sql, args).fetchall()
        except errors.UndefinedTable:
            return []  # a standby whose primary has not been updated yet

    def _writing(self, work: Callable[[Any], T]) -> T:
        """One transaction of `work`, which is handed its connection. On a hub that took over from one that
        ran before the jobs were kept, the database is brought up to date first. Where it takes no writes
        (this hub is the standby), that is the answer: `ReadOnlyError`."""
        from psycopg import errors

        def run() -> T:
            with self._pool.connection() as conn:
                return work(conn)

        try:
            try:
                return run()
            except errors.UndefinedTable:
                # this database was a standby of an older hub when this one started. It says so itself if
                # it still is one (nothing is raised for that): heard here, not tried again for nothing
                if not migrations.migrate(self._pool).current:
                    raise ReadOnlyError("standby database") from None
                return run()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("standby database") from err

    def _mine(self, conn: Any, job_id: str) -> tuple[PrintJob | None, str]:
        """The job's row, taken for this transaction (nobody else changes it until it ends), and the mark of
        the lease it is under."""
        row = conn.execute(f"SELECT {_ROW} FROM print_job WHERE job_id = %s FOR UPDATE", (job_id,)).fetchone()
        return (None, "") if row is None else (self._job(row), str(row[17]))

    @staticmethod
    def _save(conn: Any, job: PrintJob, *, lease_id: str = "", paper: bool = False) -> None:
        """Writes the job back as this transaction left it. `paper`: with its printer, its bytes and its
        fallbacks, which change only when it moves on to the next printer."""
        conn.execute(
            """
            UPDATE print_job
               SET status = %s, attempts = %s, leased_to = %s, lease_until = %s, lease_id = %s, last_error = %s,
                   failures = %s, moved = %s
             WHERE job_id = %s
            """,
            (
                job.status,
                job.attempts,
                job.leased_to,
                job.lease_until,
                lease_id,
                job.last_error,
                job.failures,
                job.moved,
                job.job_id,
            ),
        )
        if paper:
            conn.execute(
                """
                UPDATE print_job
                   SET printer = %s, data = %s, fallback_printers = %s::text[], fallback_data = %s::bytea[]
                 WHERE job_id = %s
                """,
                (
                    job.printer,
                    job.data,
                    [address for address, _ in job.fallbacks],
                    [data for _, data in job.fallbacks],
                    job.job_id,
                ),
            )

    def _forget(self) -> None:
        """Drops the jobs that printed long enough ago, and the oldest of them past `DONE_KEPT`: one
        statement, by one program at a time (another that comes meanwhile leaves it to the first). A job
        that has not printed is never dropped. Never raises: a job prints whether or not old ones were
        forgotten, and a standby forgets what its primary does."""
        try:
            with self._pool.connection() as conn:
                alone = conn.execute("SELECT pg_try_advisory_xact_lock(%s)", (FORGETTING,)).fetchone()
                if alone is None or not alone[0]:
                    return
                conn.execute(
                    """
                    DELETE FROM print_job
                     WHERE status = 'done'
                       AND (done_at <= %s
                            OR job_id IN (SELECT job_id FROM print_job WHERE status = 'done'
                                           ORDER BY done_at DESC, seq DESC OFFSET %s))
                    """,
                    (self._clock() - DONE_KEPT_SECONDS, DONE_KEPT),
                )
        except Exception as err:  # noqa: BLE001 - see above
            log.debug("print jobs: the old ones could not be forgotten (%s)", type(err).__name__)

    # The calls -------------------------------------------------------------------------------------------

    def create(
        self,
        printer: str,
        data: bytes,
        *,
        job_id: str | None = None,
        delay: float = 0.0,
        fallbacks: list[tuple[str, bytes]] | None = None,
    ) -> PrintJob:
        self._forget()
        job_id = job_id or uuid.uuid4().hex
        now = self._clock()
        also = list(fallbacks or ())
        new = (
            job_id,
            printer,
            data,
            now,
            now + delay if delay > 0 else 0.0,
            [address for address, _ in also],
            [paper for _, paper in also],
        )

        def work(conn: Any) -> tuple[Any, ...]:
            for _ in range(3):
                row = conn.execute(
                    f"""
                    INSERT INTO print_job (job_id, printer, data, created, not_before, fallback_printers, fallback_data)
                    VALUES (%s, %s, %s, %s, %s, %s::text[], %s::bytea[])
                    ON CONFLICT (job_id) DO NOTHING RETURNING {_ROW}
                    """,
                    new,
                ).fetchone()
                if row is None:  # the same job asked for twice is one job: the one that is there
                    row = conn.execute(f"SELECT {_ROW} FROM print_job WHERE job_id = %s", (job_id,)).fetchone()
                if row is not None:
                    return tuple(row)
            raise RuntimeError(f"print job {job_id} could neither be made nor found")  # forgotten each time between

        return self._job(self._writing(work))

    def get(self, job_id: str) -> PrintJob | None:
        found = self._read(f"SELECT {_ROW} FROM print_job WHERE job_id = %s", (job_id,))
        return self._job(found[0]) if found else None

    def all(self) -> list[PrintJob]:
        """Every job the hub knows, in the order they were queued, without their bytes."""
        return [self._job(row) for row in self._read(f"SELECT {_LIGHT} FROM print_job ORDER BY seq")]

    def pending(self, printers: list[str] | None = None) -> list[PrintJob]:
        """Jobs nobody is printing right now, oldest first, without their bytes: queued, or leased to
        somebody who went quiet. Nothing on a database that takes no writes: a standby's papers are its
        primary's to print."""
        mine = "" if printers is None else "AND printer = ANY(%(printers)s::text[])"
        return [
            self._job(row)
            for row in self._read(
                f"""
                SELECT {_LIGHT} FROM print_job
                 WHERE {_WAITS} {mine} AND NOT ({_READS})
                 ORDER BY seq
                """,
                {**self._when(), "printers": list(printers or ())},
            )
        ]

    def claim(self, printers: list[str], relay: str) -> PrintJob | None:
        """The oldest job for one of `printers`, handed to `relay` for a few seconds, with its bytes. Each
        that waits is tried in turn with a statement that takes it only if it still waits in that moment,
        so of two relays asking at once each gets a job of its own, or one of them none.

        On a database that takes no writes this is `ReadOnlyError` whether or not a job waits, and for no
        printers at all: "nothing for you" from a standby would keep a relay asking the standby, and the
        papers that wait are the hub in charge's to hand out."""
        asked: dict[str, Any] = {**self._when(), "printers": list(printers), "relay": relay}
        asked["until"] = asked["now"] + self._lease

        def work(conn: Any) -> tuple[Any, ...] | None:
            reads: Any = conn.execute(_READS_ONLY).fetchone()
            if reads[0]:
                raise ReadOnlyError("standby database")
            while True:
                waiting = conn.execute(
                    f"""
                    SELECT job_id FROM print_job
                     WHERE {_WAITS} AND printer = ANY(%(printers)s::text[]) ORDER BY seq LIMIT 8
                    """,
                    asked,
                ).fetchall()
                for (job_id,) in waiting:
                    row = conn.execute(
                        f"""
                        UPDATE print_job
                           SET status = 'leased', leased_to = %(relay)s, lease_until = %(until)s,
                               lease_id = %(mark)s, attempts = attempts + 1
                         WHERE job_id = %(job_id)s AND {_WAITS} AND printer = ANY(%(printers)s::text[])
                        RETURNING {_ROW}
                        """,
                        {**asked, "job_id": job_id, "mark": uuid.uuid4().hex},
                    ).fetchone()
                    if row is not None:
                        return tuple(row)
                if not waiting:
                    return None
                # every one of them was taken by somebody else in that moment: look again

        row = self._writing(work)
        return self._job(row) if row is not None else None

    def done(self, job_id: str, by: str, *, at: str | None = None) -> PrintJob:
        """Idempotent: the first report wins, later ones are acknowledged and ignored. `KeyError` for a job
        that was never made, or printed so long ago that it is forgotten. `at` as in memory."""

        def work(conn: Any) -> tuple[PrintJob | None, bool]:
            job, _ = self._mine(conn, job_id)
            if job is None or job.status == "done":
                return job, False
            row = conn.execute(
                f"""
                UPDATE print_job
                   SET status = 'done', done_by = %s, done_at = %s, size = octet_length(data), data = '',
                       fallback_data = %s::bytea[]
                 WHERE job_id = %s
                RETURNING {_ROW}
                """,
                (by, self._clock(), [b""] * len(job.fallbacks), job_id),
            ).fetchone()
            return self._job(row), True

        job, first = self._writing(work)
        if job is None:
            raise KeyError(job_id)
        if first:
            self._forget()
            self._tell(self._seen_at(job, at), [("printed", by)])
        return job

    def failed(self, job_id: str, by: str, error: str) -> PrintJob:
        def work(conn: Any) -> tuple[PrintJob | None, list[tuple[str, str]]]:
            job, _ = self._mine(conn, job_id)
            if job is None or not self._holds_unlocked(job, by):
                return job, []  # only whoever holds the job is heard
            self._back_unlocked(job, by)
            happened = self._failed_unlocked(job, error)
            self._save(conn, job, paper=len(happened) > 1)
            return job, happened

        job, happened = self._writing(work)
        if job is None:
            raise KeyError(job_id)
        self._tell(self._seen_unlocked(job), happened)
        return job

    def write(
        self,
        job: PrintJob,
        *,
        send: Callable[[str, bytes], None] = send_raw,
        by: str = "hub",
        at: str | None = None,
    ) -> str:
        """The hub path, as in memory: `printed`, `failed`, `taken` or `moved`. The job is this write's
        under a mark of its own for as long as the write takes (`_hold_on`), so what the write says at its
        end is said of this lease and no later one. On a database that takes no writes: `taken`, and
        nothing is sent (the hub in charge prints)."""
        mark = uuid.uuid4().hex

        def take(conn: Any) -> tuple[PrintJob | None, str]:
            mine, _ = self._mine(conn, job.job_id)
            if mine is None or mine.status == "done":
                return mine, "printed"  # (one that is gone printed so long ago that it is forgotten)
            if at is not None and mine.printer != at:
                return mine, "moved"
            when = self._when()
            if self._runs(mine, when):
                return mine, "taken"
            mine.status, mine.leased_to, mine.lease_until = "leased", by, when["now"] + self._hold
            mine.attempts += 1
            self._save(conn, mine, lease_id=mark)
            return mine, ""

        try:
            mine, said = self._writing(take)
        except ReadOnlyError:
            return "taken"
        if mine is not None:
            self._into(job, mine)
        if said or mine is None:
            return said
        held = self._hold_on(job.job_id, mark)
        try:
            send(mine.printer, mine.data)
        except Exception as err:  # noqa: BLE001 - whatever goes wrong with the write is a failed try
            held.set()
            error = str(err) or type(err).__name__

            def lost(conn: Any) -> tuple[PrintJob | None, str, list[tuple[str, str]]]:
                now, lease = self._mine(conn, job.job_id)
                if now is None or not (self._holds_unlocked(now, by) and lease == mark):
                    # a relay the hub took it from had printed it after all, or somebody took it on since
                    return now, "printed" if now is None or now.status == "done" else "taken", []
                self._back_unlocked(now, by)
                happened = self._failed_unlocked(now, error)
                self._save(conn, now, paper=len(happened) > 1)
                return now, "failed", happened

            try:
                now, said, happened = self._writing(lost)
            except ReadOnlyError:
                # the database stopped taking writes while the printer had the job (this hub was made the
                # standby): the try cannot be written down here, and that is no fault of this hub's. The
                # job is the hub in charge's once this write's lease has run out.
                log.warning(
                    "print job %s: the printer at %s failed it (%s), and this hub's database takes no writes "
                    "now: the hub in charge has the job from here on",
                    job.job_id,
                    mine.printer,
                    error,
                )
                return "taken"
            if now is not None:
                self._into(job, now)
                self._tell(self._seen_unlocked(now), happened)
            return said
        except BaseException:
            held.set()

            def back(conn: Any) -> None:
                now, lease = self._mine(conn, job.job_id)
                if now is not None and self._holds_unlocked(now, by) and lease == mark:
                    self._back_unlocked(now, by)  # the hub is stopping: the job waits for the next start
                    self._save(conn, now)

            try:
                self._writing(back)
            except Exception as err:  # noqa: BLE001 - the lease runs out by itself in a few seconds
                log.debug("print job %s was not put back as the hub stopped (%s)", job.job_id, type(err).__name__)
            raise
        held.set()
        # The paper is out, at `mine.printer`: that is what is said of it, whatever became of the job while
        # the printer took it (a relay that took it over may have moved it on to a fallback meanwhile).
        try:
            self._into(job, self.done(job.job_id, by, at=mine.printer))
        except KeyError:
            pass  # printed and reported by a relay meanwhile, and forgotten since: as where `take` finds none
        except ReadOnlyError:
            # as above. It is still this write's by its row, so when the lease has run out the hub in
            # charge prints it once more: twice, rather than said to have printed by nobody who can write it.
            log.warning(
                "print job %s came out at %s, and this hub's database takes no writes now: that it printed "
                "could not be written down, and the hub in charge prints it once more",
                job.job_id,
                mine.printer,
            )
        return "printed"

    def readdress(self, moves: Mapping[str, str]) -> list[PrintJob]:
        """As in memory, in one transaction that takes each job it changes for itself first. On a database
        that takes no writes: `ReadOnlyError` (the hub in charge saves the printers, and moves the jobs)."""
        left = list(moves)
        if not left:
            return []

        def work(conn: Any) -> tuple[list[tuple[Any, ...]], dict[str, str]]:
            rows = conn.execute(
                """
                SELECT job_id, printer, fallback_printers FROM print_job
                 WHERE status <> 'done' AND (printer = ANY(%s::text[]) OR fallback_printers && %s::text[])
                 ORDER BY seq FOR UPDATE
                """,
                (left, left),
            ).fetchall()
            for job_id, printer, fallbacks in rows:
                now = moves.get(printer, printer)
                conn.execute(
                    """
                    UPDATE print_job
                       SET printer = %s, fallback_printers = %s::text[],
                           failures = CASE WHEN printer = %s THEN failures ELSE 0 END
                     WHERE job_id = %s
                    """,
                    (now, [moves.get(address, address) for address in fallbacks or ()], now, job_id),
                )
            found: list[tuple[Any, ...]] = conn.execute(
                f"SELECT {_LIGHT} FROM print_job WHERE job_id = ANY(%s::text[]) ORDER BY seq",
                ([row[0] for row in rows],),
            ).fetchall()
            return found, {str(job_id): str(printer) for job_id, printer, _ in rows if printer in moves}

        found, stood = self._writing(work)
        changed = [self._job(row) for row in found]
        for job in changed:
            if job.job_id in stood:
                self._tell(self._seen_unlocked(job), [("readdressed", stood[job.job_id])])
        return changed

    def _hold_on(self, job_id: str, mark: str) -> threading.Event:
        """Says every third of `HUB_LEASE` that the hub still holds the job it is writing, until the event
        it gives is set (the write ended) or the lease is no longer this one. A round the database does not
        answer is tried again at the next."""
        ended = threading.Event()

        def hold() -> None:
            while not ended.wait(self._hold / 3):
                try:
                    with self._pool.connection() as conn:
                        still = conn.execute(
                            "UPDATE print_job SET lease_until = %s "
                            "WHERE job_id = %s AND status = 'leased' AND lease_id = %s",
                            (self._clock() + self._hold, job_id, mark),
                        ).rowcount
                    if not still:
                        return
                except db.Closed:
                    return  # the hub is stopping
                except Exception as err:  # noqa: BLE001 - see above
                    log.debug("print job %s: the hub could not say it still holds it (%s)", job_id, type(err).__name__)

        threading.Thread(target=hold, name=f"print-hold {job_id}", daemon=True).start()
        return ended

    def missed(self, jobs: Iterable[PrintJob], printer: str, error: str) -> None:
        handed = list(jobs)
        if not handed:
            return

        def work(conn: Any) -> list[tuple[PrintJob, list[tuple[str, str]]]]:
            told = []
            rows = conn.execute(
                f"""
                SELECT {_ROW} FROM print_job
                 WHERE job_id = ANY(%s::text[]) AND status = 'queued' AND printer = %s
                 ORDER BY seq FOR UPDATE
                """,
                ([job.job_id for job in handed], printer),
            ).fetchall()
            for row in rows:
                job = self._job(row)
                job.attempts += 1
                happened = self._failed_unlocked(job, error)
                self._save(conn, job, paper=len(happened) > 1)
                told.append((job, happened))
            return told

        try:
            told = self._writing(work)
        except ReadOnlyError:
            return  # a standby: its primary counts the tries
        now = {job.job_id: job for job, _ in told}
        for job in handed:
            if job.job_id in now:
                self._into(job, now[job.job_id])
        for job, happened in told:
            self._tell(self._seen_unlocked(job), happened)


def default_jobs() -> JobStore:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    return PgJobStore(dsn) if dsn else JobStore()


class Lines:
    """The hub's side of delivery: a line for each printer, by its address.

    A printer prints one paper at a time. Handed several at once, on a connection each, it takes them in
    whatever order it likes, lets the ones it has no room for wait or turns them away, and a wait looks to
    the hub like a printer that does not answer. So the hub hands a printer one job, waits until it has
    taken it, and hands it the next: the oldest first, which for the tickets of one order is the order the
    stations stand in on the printer.

    Each line is worked by a thread of its own, started when there is something in it (`wake`) and gone
    when it is empty, so printers print side by side and a slow one keeps only its own papers waiting. A
    line stops at the first paper its printer fails: the try counts for every paper behind it
    (`JobStore.missed`), the ones that have had enough of this printer move to their fallbacks, whose lines
    are woken, and the rest wait for the next `wake`. The hub's loop wakes every line with work every few
    seconds (`wake_all`); that is the pace a printer that is down is tried at.

    `sweep` is the same hand-over without the threads, each printer's line in turn on the caller's own: one
    go at everything that waits, for a test, or a hub that wants it done before it goes on.

    The lock here (`_lock`) is held for a look at who works which line and no longer: never while the store
    is asked anything (on a hub that is a question to its database) and never while a printer is written
    to. `wake` is called with every order that is sent, and must not wait for either.

    A hub that stops tells the lines so (`stop`): none is started, each that is being worked ends after the
    paper its printer is taking, and that paper is waited for a few seconds, so that it is written down as
    printed while the hub still has its database."""

    def __init__(self, store: JobStore, send: Callable[[str, bytes], None] = send_raw, *, by: str = "hub") -> None:
        self.store = store
        self._send = send
        self._by = by
        self._lock = threading.Lock()
        self._working: dict[str, threading.Thread] = {}
        self._woken: set[str] = set()  # the lines woken again while somebody worked them
        self._ending = False

    def wake(self, printer: str) -> None:
        """Somebody works the line of the printer at this address from now until it is empty or the printer
        fails a paper. When somebody already does, they are left word (`_woken`) and look once more before
        they leave. Nothing on a hub that is stopping: what waits prints after the next start."""
        with self._lock:
            if self._ending:
                return
            if printer in self._working:
                self._woken.add(printer)
                return
            worker = threading.Thread(target=self._work, args=(printer,), name=f"print-line {printer}", daemon=True)
            self._working[printer] = worker
            worker.start()

    def wake_all(self) -> None:
        """Every line with a paper that may print now is worked: the ones a failed printer left waiting,
        and whatever a relay took and did not print."""
        for printer in dict.fromkeys(job.printer for job in self.store.pending()):
            self.wake(printer)

    def working(self) -> list[str]:
        """The printers whose lines are being worked right now."""
        with self._lock:
            return list(self._working)

    @property
    def ending(self) -> bool:
        """Whether the hub is stopping and waits for its lines right now (`stop`)."""
        return self._ending

    def stop(self, timeout: float = LINES_END) -> bool:
        """The hub is stopping. No line is started from here on, and each that is being worked ends after
        the paper its printer is taking now. Those papers are waited for, `timeout` seconds for them all at
        the most, so that each is written down as printed while the hub still has its database: a paper
        that comes out after that could not be, and would come out once more after the start. Gives whether
        every line ended in time; one that did not is left to it (its printer takes longer over the paper).
        When this returns the lines can be woken again: a hub that serves again works them as before."""
        with self._lock:
            self._ending = True
            working = [worker for worker in self._working.values() if worker is not threading.current_thread()]
        try:
            until = time.monotonic() + timeout
            for worker in working:
                worker.join(max(0.0, until - time.monotonic()))
        finally:
            with self._lock:
                self._ending = False
        return not any(worker.is_alive() for worker in working)

    def _work(self, printer: str) -> None:
        me = threading.current_thread()
        try:
            while True:
                with self._lock:
                    self._woken.discard(printer)  # whatever was queued before this is seen by the look below
                _, took_all = self.hand_over(printer, wake=True)
                # Asked with nothing held: on a hub this is a question to its database, and `wake` (every
                # order that is sent, for every printer) is not to wait for the answer.
                more = took_all and not self._ending and bool(self.store.pending([printer]))
                with self._lock:
                    # A paper queued since that answer left word (`wake` found the line worked): either it is
                    # seen here, or its `wake` comes after this and finds the line unworked and starts it.
                    if self._ending or not took_all or not (more or printer in self._woken):
                        del self._working[printer]
                        self._woken.discard(printer)
                        return
        except Exception as err:  # noqa: BLE001 - a hub's jobs are in its database, which can be away
            # for a moment, or let go of by a hub that is stopping: the line ends here without a word on
            # the hub's console for each thread, and is worked again at the next round (`wake_all`)
            level = logging.DEBUG if isinstance(err, db.Closed) else logging.WARNING
            log.log(level, "printing: the line of the printer at %s stopped (%s: %s)", printer, type(err).__name__, err)
        finally:
            with self._lock:
                if self._working.get(printer) is me:  # stopped by something else than the end of the line
                    del self._working[printer]
                    self._woken.discard(printer)

    def hand_over(
        self, printer: str, jobs: Sequence[PrintJob] | None = None, *, wake: bool = False
    ) -> tuple[int, bool]:
        """Hands the printer at this address its papers one after another, oldest first: `jobs`, or
        everything that waits for it now. Stops at the first one it fails, which is a failed try for every
        one behind it as well. Gives how many printed, and whether the printer took all it was handed.
        `wake` works the lines of the printers that papers moved on to."""
        waiting = list(self.store.pending([printer]) if jobs is None else jobs)
        printed = 0
        for nth, job in enumerate(waiting):
            if self._ending:
                return printed, False  # the hub is stopping: the rest waits for the next start, untried
            if job.printer != printer:
                continue  # it moved on meanwhile (a relay reported a failure): it is another line's
            went = self.store.write(job, send=self._send, by=self._by, at=printer)
            if went == "printed":
                printed += 1
            elif went == "failed":
                behind = waiting[nth + 1 :]
                self.store.missed(behind, printer, job.last_error or "")
                if wake:
                    for moved_to in dict.fromkeys(j.printer for j in (job, *behind) if j.printer != printer):
                        self.wake(moved_to)
                return printed, False
        return printed, True

    def sweep(self) -> int:
        """One go at every paper that may print now, on the caller's thread: each printer's line in turn,
        in the order their oldest papers were queued. A paper that moves on to a fallback in this sweep is
        that printer's in the next. Gives how many printed. Called by `PrintService.retry_pending` alone,
        which is for the tests: a hub's lines hand their papers over on threads of their own (`_work`)."""
        lines: dict[str, list[PrintJob]] = {}
        for job in self.store.pending():
            lines.setdefault(job.printer, []).append(job)
        return sum(self.hand_over(printer, jobs)[0] for printer, jobs in lines.items())
