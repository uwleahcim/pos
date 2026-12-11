"""The hub's end of the serial cable from the old POS's network.

A DOS PC on the old network runs `RELAY.EXE` (infra/hub/oldpos-relay/relay.c): it reads the old POS's order file
an order or two at a time and sends each order that is new or changed down a serial cable. This is what
listens at the other end. It keeps a **mirror** of the day's file under the name the old POS gives it
(`042326`), record for record, which `pos.oldpos.reader` reads as it reads the file itself.

**The cable's words.** 8N1, no flow control. Numbers are little-endian.

    from the relay:  A5 5A  type  seq  record(2)  length(2)  bytes...  crc(2)
                     'R'  one order: its head (512 bytes) and the dishes in use (36 bytes each)
                     'H'  hello: file name(6) records(2) settled(1) held(2) digest(2) version(1) busy(2)
                          late(2), from version 2
    to the relay:    06 seq  got it     15 seq  damaged, send again     12 seq  send everything again

The crc is CRC-16/CCITT (0x1021 from 0xFFFF) over `type` to the last byte. The relay sends an order again
until it is told `got it`, so a frame lost or damaged on the cable costs a second and nothing else.

**The two ends agree, or start over.** The relay's hello says how many orders it believes the hub holds and
a digest of them. When that is not what is held here (the hub was restarted, a new day's file began), the
answer is `send everything again`, and the relay does. Nothing is ever asked of the old POS itself.

Nothing here knows what an order means: `Cable.feed` takes bytes and gives the bytes to answer with, so it is
tried without a cable. `python -m pos.oldpos.cable /dev/ttyUSB0` runs it on a port.
"""

from __future__ import annotations

import argparse
import binascii
import errno
import json
import logging
import os
import struct
import sys
import time
from collections.abc import Callable
from pathlib import Path

from .reader import DISH, DISHES, HEAD, RECORD

log = logging.getLogger("pos.oldpos.cable")

SYNC = b"\xa5\x5a"
ACK, NAK, RESEND = 0x06, 0x15, 0x12
ORDER, HELLO = ord("R"), ord("H")
MOST_RECORDS = 3000
"""Orders in a day, at most: the relay's own limit."""
STALE = 1.0
"""Seconds after which the start of a frame that never ended is thrown away."""
STATUS = "status.json"
BAUDS = (9600, 19200, 38400, 57600, 115200)
QUIET_READ = 0.05
"""Seconds: a read that gave nothing sooner than this did not wait for the line (it waits half a second)."""
HUNG_UP = 20
"""Such reads in a row after which the port is taken for hung up."""


def crc16(data: bytes, start: int = 0xFFFF) -> int:
    return binascii.crc_hqx(data, start)


def digest_of(held: dict[int, int]) -> int:
    """The relay's digest of the orders the hub holds: the same sum, of the same crcs."""
    return sum(crc ^ ((record * 40503) & 0xFFFF) for record, crc in held.items()) & 0xFFFF


def frame(kind: int, seq: int, record: int, payload: bytes) -> bytes:
    """A frame as the relay sends it (for the tests, and for anything that stands in for the relay)."""
    body = struct.pack("<BBHH", kind, seq, record, len(payload)) + payload
    return SYNC + body + struct.pack("<H", crc16(body))


class Cable:
    """The hub's end: bytes in, bytes to answer with out, and the day's file mirrored in `directory`."""

    def __init__(self, directory: Path, *, now: Callable[[], float] = time.time) -> None:
        self.directory = directory
        self._now = now
        self._buf = bytearray()
        self._fed_at = 0.0
        self.name: str | None = None
        self.held: dict[int, int] = {}  # record -> crc of what was written for it
        self.records = 0
        self.settled = False
        self.whole: int | None = None  # the file's records when the two ends last agreed that all are held here
        self.whole_at: float | None = None
        self.relay_busy = 0
        self.relay_late = 0
        self.version = 0
        self.heard_at: float | None = None
        self.damaged = 0
        self.orders_in = 0
        self._fd: int | None = None
        self._status_at = 0.0

    # --- bytes ---------------------------------------------------------------------------------

    def feed(self, data: bytes) -> bytes:
        """Takes what came off the cable and gives what to send back. Called with nothing when nothing came,
        so that the status is still written."""
        now = self._now()
        if self._buf and now - self._fed_at > STALE:
            self._buf.clear()  # the start of a frame whose end was lost
        if data:
            self._fed_at = now
            self._buf += data
        out = bytearray()
        while True:
            at = self._buf.find(SYNC)
            if at < 0:
                del self._buf[: max(0, len(self._buf) - 1)]  # a lone A5 may be the start of the next
                break
            del self._buf[:at]
            if len(self._buf) < 8:
                break
            kind, seq, record, length = struct.unpack_from("<BBHH", self._buf, 2)
            if length > RECORD or kind not in (ORDER, HELLO):
                del self._buf[:1]  # not a frame: those two bytes were inside something else
                continue
            if len(self._buf) < 8 + length + 2:
                break
            body = bytes(self._buf[2 : 8 + length])
            (crc,) = struct.unpack_from("<H", self._buf, 8 + length)
            if crc != crc16(body):
                self.damaged += 1
                out += bytes((NAK, seq))
                del self._buf[:2]
                continue
            del self._buf[: 8 + length + 2]
            self.heard_at = now
            out += bytes((self._take(kind, record, body[6:]), seq))
        self._write_status(now)
        return bytes(out)

    def _take(self, kind: int, record: int, payload: bytes) -> int:
        if kind == HELLO:
            return self._hello(payload)
        if self.name is None or self._fd is None:
            return RESEND  # no file yet to put it in: the relay starts over, with a hello first
        dishes, rest = divmod(len(payload) - HEAD, DISH)
        if not 1 <= record < MOST_RECORDS or len(payload) < HEAD or rest or dishes > DISHES:
            self.damaged += 1
            return NAK
        os.pwrite(self._fd, payload.ljust(RECORD, b"\0"), record * RECORD)
        self.held[record] = crc16(payload)
        self.orders_in += 1
        if record >= self.records:
            # a new order comes before the hello that counts it: the file is at least this long
            self.records = record + 1
            self._status_at = 0.0  # and whoever reads the status hears of it now
        return ACK

    def _hello(self, payload: bytes) -> int:
        if len(payload) < 16:
            self.damaged += 1
            return NAK
        name = payload[:6].decode("ascii", "replace")
        before = self.records
        self.records, settled, held, digest, self.version, self.relay_busy = struct.unpack_from("<HBHHBH", payload, 6)
        if self.records != before:
            self._status_at = 0.0  # the file's length is news: the status is written now
        if len(payload) >= 18:
            (self.relay_late,) = struct.unpack_from("<H", payload, 16)
        self.settled = bool(settled)
        if not (name.isascii() and name.isdigit()):
            return ACK  # the relay has no file yet
        if name != self.name:
            self._open(name)
        if held > len(self.held) or (self.settled and (held, digest) != (len(self.held), digest_of(self.held))):
            self.held.clear()
            return RESEND
        if self.settled:
            # The two ends agree: the mirror is the whole file as it stood at this hello. Said with the
            # file's length then, for whoever has to know what was there before a moment (`pos.oldpos.watch`).
            if self.whole_at is None:
                self._status_at = 0.0  # news: the status is written now
            self.whole, self.whole_at = self.records, self.heard_at
        return ACK

    # --- the mirror ----------------------------------------------------------------------------

    def _open(self, name: str) -> None:
        """A new day's file (or the first hello since the hub's end started): its mirror is opened, and
        nothing of it is held until the relay has sent it."""
        self.close()
        self.directory.mkdir(parents=True, exist_ok=True)
        self._fd = os.open(self.directory / name, os.O_RDWR | os.O_CREAT, 0o640)
        self.name = name
        self.held = {}
        self.whole, self.whole_at = None, None
        log.info("old POS: the day's file is %s", name)

    def close(self) -> None:
        if self._fd is not None:
            os.close(self._fd)
            self._fd = None

    def status(self) -> dict[str, object]:
        return {
            "file": self.name,
            "records": self.records,
            "held": len(self.held),
            "settled": self.settled,
            "whole": self.whole,
            "whole_at": self.whole_at,
            "heard_at": self.heard_at,
            "orders_in": self.orders_in,
            "damaged": self.damaged,
            "relay_busy": self.relay_busy,
            "relay_late": self.relay_late,
            "relay_version": self.version,
        }

    def _write_status(self, now: float) -> None:
        """How things stand, once a second at most, for the hub and for `hubctl` to read."""
        if now - self._status_at < 1.0:
            return
        self._status_at = now
        try:
            self.directory.mkdir(parents=True, exist_ok=True)
            tmp = self.directory / (STATUS + ".tmp")
            tmp.write_text(json.dumps({**self.status(), "at": now}))
            os.replace(tmp, self.directory / STATUS)
        except OSError as err:
            log.warning("old POS: the status could not be written (%s)", err)


# --- on a port --------------------------------------------------------------------------------------


def open_port(path: str, baud: int) -> int:
    """The serial port, raw, 8N1, with reads that give up after half a second. What is no serial port is an
    `OSError` like a port that is not there."""
    import termios

    fd = os.open(path, os.O_RDWR | os.O_NOCTTY)
    ready = False
    try:
        speed = getattr(termios, f"B{baud}")
        attrs = termios.tcgetattr(fd)
        attrs[0] = 0  # input: as it comes
        attrs[1] = 0  # output: as it is
        attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
        attrs[3] = 0
        attrs[4] = attrs[5] = speed
        attrs[6][termios.VMIN] = 0
        attrs[6][termios.VTIME] = 5
        termios.tcsetattr(fd, termios.TCSANOW, attrs)
        termios.tcflush(fd, termios.TCIOFLUSH)
        ready = True
    except termios.error as err:
        raise OSError(errno.ENOTTY, f"{path} is not a serial port ({err})") from err
    finally:
        if not ready:
            os.close(fd)
    return fd


def listen(
    fd: int,
    cable: Cable,
    *,
    read: Callable[[int, int], bytes] = os.read,
    write: Callable[[int, bytes], int] = os.write,
    clock: Callable[[], float] = time.monotonic,
) -> None:
    """Hands the cable what the port gives, and the port what the cable answers, until the port is lost.

    A read that gives nothing after its half second is a quiet line. One that gives nothing at once, time
    after time, is a port that hung up: an adapter that was pulled reads so, for ever and without an error.
    That is a lost port too, said as the `OSError` it would otherwise never be."""
    at_once = 0
    while True:
        before = clock()
        data = read(fd, 4096)
        if data or clock() - before >= QUIET_READ:
            at_once = 0
        else:
            at_once += 1
            if at_once >= HUNG_UP:
                raise OSError(errno.EIO, "the port hung up")
        answer = cable.feed(data)
        if answer:
            write(fd, answer)


def run(path: str, baud: int, directory: Path) -> None:
    """Listens on the port for good. A port that goes away (the adapter was pulled) is let go of, so that it
    can come back under its own name, and opened again."""
    cable = Cable(directory)
    while True:
        try:
            fd = open_port(path, baud)
        except OSError as err:
            log.warning("old POS: %s cannot be opened (%s); trying again", path, err)
            time.sleep(5)
            continue
        log.info("old POS: listening on %s at %d baud", path, baud)
        try:
            listen(fd, cable)
        except OSError as err:
            log.warning("old POS: %s was lost (%s); opening it again", path, err)
            time.sleep(2)
        finally:
            os.close(fd)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="python -m pos.oldpos.cable", description=__doc__.split("\n\n")[0])
    parser.add_argument("port", help="the serial port the cable is on, e.g. /dev/ttyUSB0")
    parser.add_argument("--baud", type=int, default=38400, choices=BAUDS)
    parser.add_argument("--dir", type=Path, default=Path(os.environ.get("POS_OLDPOS_DIR", "/var/lib/pos/oldpos")))
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
    run(args.port, args.baud, args.dir)
    return 0


if __name__ == "__main__":
    sys.exit(main())
