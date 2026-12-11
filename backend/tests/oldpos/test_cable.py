"""The hub's end of the serial cable from the old POS's network (pos.oldpos.cable), tried without a cable:
frames as RELAY.EXE sends them go in, and what the hub answers and mirrors is looked at. The two real ends
were tried against each other in a DOS emulator by hand (docs/old-pos-orders.md, "The cable")."""

from __future__ import annotations

import json
import struct
from pathlib import Path

from pos.oldpos.cable import ACK, HELLO, NAK, ORDER, RESEND, STATUS, Cable, crc16, digest_of, frame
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


def test_a_newer_relay_says_what_its_slow_sweeps_found(tmp_path: Path):
    end, _ = cable(tmp_path)
    older = DAY + struct.pack("<HBHHBH", 3, False, 0, 0, 1, 4)
    assert end.feed(frame(HELLO, 1, 0, older)) == bytes((ACK, 1))
    assert (end.version, end.relay_busy, end.relay_late) == (1, 4, 0)
    newer = DAY + struct.pack("<HBHHBHH", 3, False, 0, 0, 2, 4, 7)
    assert end.feed(frame(HELLO, 2, 0, newer)) == bytes((ACK, 2))
    assert (end.version, end.relay_late, end.status()["relay_late"]) == (2, 7, 7)
