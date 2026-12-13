"""The hub's end of the serial cable from the old POS's network (pos.oldpos.cable), tried without a cable:
frames as RELAY.EXE sends them go in, and what the hub answers and mirrors is looked at. The two real ends
were tried against each other in a DOS emulator by hand (docs/old-pos-orders.md, "The cable")."""

from __future__ import annotations

import json
import os
import pty
import struct
from pathlib import Path

import pytest

from pos.oldpos.cable import (
    ACK,
    HELLO,
    HUNG_UP,
    NAK,
    ORDER,
    RESEND,
    STATUS,
    Cable,
    crc16,
    digest_of,
    frame,
    listen,
    open_port,
)
from pos.oldpos.reader import RECORD, read_orders

from .test_reader import MENU, dish, record

DAY = b"042326"


def order(number: int) -> bytes:
    """An order as the relay sends it: the head and the dishes in use, and nothing of what lies past them."""
    whole = record(number, 8, [dish("C13", 1995)], table="K3")
    return whole[: 512 + 36]


def hello(seq: int, held: dict[int, int] | None = None, *, name: bytes = DAY, records: int = 3, settled: bool = True):
    held = held or {}
    payload = name + struct.pack("<HBHHBH", records, settled, len(held), digest_of(held), 1, 0)
    return frame(HELLO, seq, 0, payload)


class Clock:
    def __init__(self) -> None:
        self.at = 1000.0

    def __call__(self) -> float:
        return self.at


def cable(tmp_path: Path) -> tuple[Cable, Clock]:
    clock = Clock()
    return Cable(tmp_path / "oldpos", now=clock), clock


def test_a_day_is_mirrored_and_read_as_the_file_itself(tmp_path: Path):
    end, _ = cable(tmp_path)
    assert end.feed(hello(1, settled=False)) == bytes((ACK, 1))
    assert end.feed(frame(ORDER, 2, 1, order(1)) + frame(ORDER, 3, 2, order(2))) == bytes((ACK, 2, ACK, 3))
    mirror = (tmp_path / "oldpos" / "042326").read_bytes()
    assert len(mirror) == 3 * RECORD
    reading = read_orders(mirror, MENU)
    assert [(o.number, o.table, o.lines[0].code) for o in reading.orders] == [("1", "K3", "C13"), ("2", "K3", "C13")]
    held = {1: crc16(order(1)), 2: crc16(order(2))}
    assert end.feed(hello(4, held)) == bytes((ACK, 4))  # the two ends agree


def test_a_frame_in_pieces_and_noise_between_frames(tmp_path: Path):
    end, _ = cable(tmp_path)
    end.feed(hello(1, settled=False))
    whole = b"\x00\xa5\x11" + frame(ORDER, 2, 1, order(1))
    answers = b"".join(end.feed(whole[at : at + 7]) for at in range(0, len(whole), 7))
    assert answers == bytes((ACK, 2))


def test_a_damaged_frame_is_asked_for_again_and_nothing_is_written(tmp_path: Path):
    end, _ = cable(tmp_path)
    end.feed(hello(1, settled=False))
    bad = bytearray(frame(ORDER, 2, 1, order(1)))
    bad[40] ^= 0x55
    assert end.feed(bytes(bad)) == bytes((NAK, 2))
    assert end.held == {} and end.damaged == 1
    assert end.feed(frame(ORDER, 3, 1, order(1))) == bytes((ACK, 3))


def test_the_start_of_a_frame_that_never_ended_is_dropped(tmp_path: Path):
    end, clock = cable(tmp_path)
    end.feed(hello(1, settled=False))
    assert end.feed(frame(ORDER, 2, 1, order(1))[:100]) == b""
    clock.at += 2
    assert end.feed(frame(ORDER, 3, 1, order(1))) == bytes((ACK, 3))


def test_a_hub_that_holds_less_than_the_relay_believes_asks_for_everything(tmp_path: Path):
    end, _ = cable(tmp_path)
    believed = {1: crc16(order(1))}
    assert end.feed(hello(1, believed)) == bytes((RESEND, 1))  # this end has just started
    assert end.feed(hello(2, settled=False)) == bytes((ACK, 2))
    assert end.feed(frame(ORDER, 3, 1, order(1))) == bytes((ACK, 3))
    assert end.feed(hello(4, believed)) == bytes((ACK, 4))
    assert end.feed(hello(5, {1: 0x1234})) == bytes((RESEND, 5))  # the same count, another order
    assert end.held == {}


def test_an_order_before_any_hello_starts_the_relay_over(tmp_path: Path):
    end, _ = cable(tmp_path)
    assert end.feed(frame(ORDER, 1, 1, order(1))) == bytes((RESEND, 1))
    assert not (tmp_path / "oldpos" / "042326").exists()


def test_a_new_day_is_a_new_mirror(tmp_path: Path):
    end, _ = cable(tmp_path)
    end.feed(hello(1, settled=False))
    end.feed(frame(ORDER, 2, 1, order(1)))
    assert end.feed(hello(3, settled=False, name=b"042426")) == bytes((ACK, 3))
    assert end.name == "042426" and end.held == {}
    assert end.feed(hello(4, settled=False, name=b"../../")) == bytes((ACK, 4))  # no file name: nothing opened
    assert end.name == "042426"


def test_an_order_of_no_shape_is_refused(tmp_path: Path):
    end, _ = cable(tmp_path)
    end.feed(hello(1, settled=False))
    assert end.feed(frame(ORDER, 2, 1, order(1)[:500])) == bytes((NAK, 2))
    assert end.feed(frame(ORDER, 3, 0, order(1))) == bytes((NAK, 3))
    assert end.feed(frame(ORDER, 4, 1, order(1) + b"x")) == bytes((NAK, 4))


def test_how_things_stand_is_written_down(tmp_path: Path):
    end, clock = cable(tmp_path)
    end.feed(hello(1, settled=False))
    clock.at += 2
    end.feed(frame(ORDER, 2, 1, order(1)))
    status = json.loads((tmp_path / "oldpos" / STATUS).read_text())
    assert (status["file"], status["held"], status["orders_in"], status["heard_at"]) == ("042326", 1, 1, 1002.0)


def test_the_status_says_when_the_two_ends_last_agreed_that_the_mirror_is_the_whole_file(tmp_path: Path):
    """What a hub that begins in the middle of a day goes by (pos.oldpos.watch): the file's length at the
    relay's last hello that said the hub holds every order, when the hub did."""
    end, clock = cable(tmp_path)

    def status() -> dict:
        return json.loads((tmp_path / "oldpos" / STATUS).read_text())

    assert end.feed(hello(1, {7: 1}, records=3)) == bytes([RESEND, 1])  # the relay believes more than is held
    assert status()["whole"] is None
    clock.at += 2
    end.feed(hello(2, records=3, settled=False))
    end.feed(frame(ORDER, 3, 1, order(1)))
    end.feed(frame(ORDER, 4, 2, order(2)))
    assert status()["whole"] is None  # all is here, and the relay has not said so
    clock.at += 0.3
    assert end.feed(hello(5, dict(end.held), records=3)) == bytes([ACK, 5])
    assert (status()["whole"], status()["whole_at"]) == (3, 1002.3)  # written at once, not a second later
    clock.at += 2
    end.feed(frame(ORDER, 6, 3, order(3)))  # a new order: the file is longer than what was agreed on
    assert (status()["records"], status()["whole"], status()["whole_at"]) == (4, 3, 1002.3)
    clock.at += 2
    end.feed(hello(7, name=b"042426", records=1, settled=False))  # a new day's file
    assert status()["whole"] is None


def test_a_newer_relay_says_what_its_slow_sweeps_found(tmp_path: Path):
    end, _ = cable(tmp_path)
    older = DAY + struct.pack("<HBHHBH", 3, False, 0, 0, 1, 4)
    assert end.feed(frame(HELLO, 1, 0, older)) == bytes((ACK, 1))
    assert (end.version, end.relay_busy, end.relay_late) == (1, 4, 0)
    newer = DAY + struct.pack("<HBHHBHH", 3, False, 0, 0, 2, 4, 7)
    assert end.feed(frame(HELLO, 2, 0, newer)) == bytes((ACK, 2))
    assert (end.version, end.relay_late, end.status()["relay_late"]) == (2, 7, 7)


class Port:
    """A serial port for `listen`: what it gives read by read (bytes, or an error to raise), how long each read
    took, and what was written to it. When it has nothing more to give it is pulled."""

    def __init__(self, *reads: tuple[bytes | OSError, float]) -> None:
        self.reads = list(reads)
        self.now = 0.0
        self.written = b""

    def read(self, fd: int, most: int) -> bytes:
        if not self.reads:
            raise OSError("pulled")
        data, took = self.reads.pop(0)
        self.now += took
        if isinstance(data, OSError):
            raise data
        return data

    def write(self, fd: int, data: bytes) -> int:
        self.written += data
        return len(data)

    def clock(self) -> float:
        return self.now


def test_what_the_port_gives_is_answered_on_the_port_and_a_quiet_line_is_waited_on(tmp_path: Path):
    quiet = (b"", 0.5)
    sent = (frame(ORDER, 2, 1, order(1)), 0.01)
    port = Port(quiet, (hello(1, records=2), 0.01), *[quiet] * (HUNG_UP * 3), sent)
    cable = Cable(tmp_path)
    with pytest.raises(OSError, match="pulled"):
        listen(7, cable, read=port.read, write=port.write, clock=port.clock)
    assert port.written == bytes([ACK, 1, ACK, 2])
    assert (tmp_path / DAY.decode()).stat().st_size == 2 * RECORD


def test_a_port_that_gives_nothing_at_once_again_and_again_has_hung_up(tmp_path: Path):
    at_once = (b"", 0.0)
    port = Port(*[at_once] * (HUNG_UP - 1), (b"", 0.5), *[at_once] * (HUNG_UP + 5))
    with pytest.raises(OSError, match="hung up"):
        listen(7, Cable(tmp_path), read=port.read, write=port.write, clock=port.clock)
    assert len(port.reads) == 5  # the quiet read between began the count again


def test_a_real_port_is_opened_raw_and_what_is_no_port_is_an_error_that_leaves_nothing_open():
    ours, theirs = pty.openpty()
    try:
        fd = open_port(os.ttyname(theirs), 38400)
        os.write(ours, b"\xa5\x5a\r\n\x03")
        assert os.read(fd, 16) == b"\xa5\x5a\r\n\x03"  # as it came: no line ends changed, no ^C taken
        assert os.read(fd, 16) == b""  # nothing more: the read gives up
        os.close(fd)
    finally:
        os.close(ours)
        os.close(theirs)
    before = set(os.listdir("/proc/self/fd"))
    with pytest.raises(OSError, match="not a serial port"):
        open_port("/dev/null", 38400)
    assert set(os.listdir("/proc/self/fd")) == before
