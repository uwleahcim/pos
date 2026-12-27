"""Audit of 2026-11-29, 4.1: a line too long for the paper goes on below, however long it is and whatever
it begins with. The builders used to call themselves for every line a text ran over: a note of a few
thousand words ran out of Python's stack, and a line that began with more spaces than the paper is wide
never got any shorter and ran out of it at once. Either way the ticket was never made."""

from __future__ import annotations

import pytest
from PIL import ImageFont

from pos.printing import escpos
from pos.printing.escpos import Builder
from pos.printing.jobs import send_raw
from pos.printing.star import StarBuilder

from .fake_printer import decode


def test_an_ordinary_long_line_wraps_as_it_always_did():
    text = decode(bytes(Builder().line("Kung Pao Chicken with extra peanuts and no celery, sauce on the side")))
    assert text.text == ["Kung Pao Chicken with extra peanuts and no", "  celery, sauce on the side"]
    big = decode(bytes(Builder().line("Kung Pao Chicken with extra peanuts", big=True)))
    assert big.text == ["Kung Pao Chicken with", "  extra peanuts"]
    one_word = decode(bytes(Builder(chars_per_line=10).line("abcdefghijklmnopqrstuvwxyz")))
    assert one_word.text == ["abcdefghij", "  klmnopqr", "  stuvwxyz"]


def test_a_note_of_thousands_of_words_prints_whole():
    note = " ".join(f"w{n}" for n in range(20_000))
    said = decode(bytes(Builder().line(note))).text
    assert len(said) > 2000 and all(len(line) <= 48 for line in said)
    assert " ".join(" ".join(said).split()) == note


@pytest.mark.parametrize("big", [False, True])
def test_a_line_that_begins_with_more_spaces_than_the_paper_is_wide_still_prints(big):
    said = decode(bytes(Builder().line(" " * 60 + "no peanuts", big=big))).text
    assert "".join(said).split() == ["no", "peanuts"]
    assert all(len(line) <= (24 if big else 48) for line in said)


@pytest.mark.parametrize("chars", [1, 2, 3])
def test_paper_a_few_characters_wide_still_ends(chars):
    said = decode(bytes(Builder(chars_per_line=chars).line("no peanuts please"))).text
    assert "".join("".join(said).split()) == "nopeanutsplease"
    assert all(len(line) <= chars for line in said)


def test_a_long_dish_beside_its_price_goes_on_below_however_long():
    name = " ".join(f"word{n}" for n in range(3_000))
    said = decode(bytes(Builder().columns(name, "12.50"))).text
    assert said[0].endswith("12.50") and len(said) > 300
    assert " ".join(" ".join(said).replace("12.50", "").split()) == name


def test_a_star_draws_a_note_of_thousands_of_words_whole():
    note = " ".join(f"w{n}" for n in range(6_000))
    b = StarBuilder()
    b.line(note)
    assert len(b._strips) > 600


def test_a_long_line_in_chinese_is_drawn_over_as_many_lines_as_it_takes():
    b = Builder()
    b.image_line("宫保鸡丁不要花生" * 4_000)
    assert len(decode(bytes(b)).images) > 1000


def test_a_font_is_read_from_the_disk_once_for_each_size(monkeypatch):
    """Every line that is drawn (all of a Star's, every Chinese one) used to open the font file again."""
    opened: list[tuple[object, int]] = []
    real = ImageFont.truetype

    def counted(font=None, size=10, *args, **kwargs):
        opened.append((font, size))
        return real(font, size, *args, **kwargs)

    monkeypatch.setattr(ImageFont, "truetype", counted)
    escpos.font_at.cache_clear()
    for _ in range(3):
        b = StarBuilder()
        for n in range(40):
            b.line(f"{n} x 宫保鸡丁")
            b.line("TABLE 12", big=True)
            b.columns("Kung Pao Chicken", "12.50")
    assert len(opened) == len(set(opened)) <= 2  # the ordinary size and the big one


class Stuck:
    """A printer's end of the wire that takes the connection and then nothing, the way one does that is
    switched off mid-job behind a switch that keeps the connection: `send` says it took no bytes."""

    def __init__(self) -> None:
        self.sends = 0

    def __enter__(self) -> Stuck:
        return self

    def __exit__(self, *exc: object) -> None:
        return None

    def send(self, data: bytes) -> int:
        self.sends += 1
        assert self.sends < 1000, "the hub is spinning on a printer that takes nothing"
        return 0

    def settimeout(self, seconds: float) -> None:
        return None

    def setsockopt(self, *how: object) -> None:
        return None  # a job that failed is cut off (tests/printing/test_taken_whole.py)


def test_a_printer_that_takes_no_bytes_is_a_failure_not_a_spin(monkeypatch):
    stuck = Stuck()
    monkeypatch.setattr("pos.printing.jobs.socket.create_connection", lambda *a, **k: stuck)
    with pytest.raises(OSError, match="took none of the job"):
        send_raw("10.0.0.1", b"ticket")
    assert stuck.sends == 1


class Trickle(Stuck):
    """Takes a byte at a time, each just inside the time it may stand still: never a timeout, never done."""

    def __init__(self, clock: list[float]) -> None:
        super().__init__()
        self.clock = clock
        self.took = 0

    def send(self, data: bytes) -> int:
        self.clock[0] += 3.9
        self.took += 1
        assert self.took < 100_000, "the hub would have fed this printer for days"
        return 1


def test_a_printer_that_takes_a_job_a_byte_at_a_time_is_given_up_in_the_end(monkeypatch):
    clock = [1000.0]
    trickle = Trickle(clock)
    monkeypatch.setattr("pos.printing.jobs.socket.create_connection", lambda *a, **k: trickle)
    monkeypatch.setattr("pos.printing.jobs.time.monotonic", lambda: clock[0])
    with pytest.raises(OSError, match="too long"):
        send_raw("10.0.0.1", b"t" * 200_000, timeout=4.0)
    assert trickle.took < 1000  # minutes of the printer's line, not days


class Waits(Trickle):
    """Writes down how long each of its waits may be, and when it was told."""

    def __init__(self, clock: list[float]) -> None:
        super().__init__(clock)
        self.may_wait: list[tuple[float, float]] = []

    def settimeout(self, seconds: float) -> None:
        self.may_wait.append((self.clock[0], seconds))


def test_no_wait_for_the_printer_is_allowed_to_run_past_the_end_of_the_job_s_time(monkeypatch):
    """Review of PR #234: the time for the whole job was looked at between two waits, and each wait could
    still be the full four seconds: the last one ran past the end."""
    clock = [1000.0]
    waits = Waits(clock)
    monkeypatch.setattr("pos.printing.jobs.socket.create_connection", lambda *a, **k: waits)
    monkeypatch.setattr("pos.printing.jobs.time.monotonic", lambda: clock[0])
    with pytest.raises(OSError, match="too long"):
        send_raw("10.0.0.1", b"t" * 100, timeout=4.0, write_longest=10.0)
    assert waits.took == 3  # at 0, 3.9 and 7.8 seconds; by 11.7 the ten seconds are over
    assert [(round(at - 1000.0, 1), round(seconds, 1)) for at, seconds in waits.may_wait] == [
        (0.0, 4.0),
        (3.9, 4.0),
        (7.8, 2.2),  # what is left of the ten seconds, not four more
    ]


# --- review of PR #234: three edges of a line ------------------------------------------------------------------------


def test_a_line_with_nothing_but_spaces_past_the_edge_prints_no_empty_line_below():
    assert escpos.wrapped("no peanuts" + " " * 60, 20) == ["no peanuts"]
    assert decode(bytes(Builder().line("no peanuts" + " " * 60))).text == ["no peanuts"]
    # what goes on below still does
    assert escpos.wrapped("no peanuts and no celery" + " " * 60, 20) == ["no peanuts and no", "  celery"]


def test_a_drawn_line_that_begins_with_more_spaces_than_the_paper_is_wide_loses_them():
    """As a plain line does (`wrapped`). Kept, the first character was drawn past the paper's edge and the
    line began with an empty strip."""
    dish = "宫保鸡丁"
    assert bytes(Builder().image_line(" " * 300 + dish)) == bytes(Builder().image_line(dish))
    assert bytes(Builder().image_line("    " + dish)) != bytes(Builder().image_line(dish))  # a few are kept


def by_the_character(part: str) -> int:
    return 30 * len(part)


def test_a_single_character_wider_than_its_room_is_cut_as_itself_and_not_as_nothing():
    assert escpos.fit("宫", by_the_character, 10) == ("宫", "")
    assert escpos.fit("宫 保", by_the_character, 10) == ("宫", "保")
    assert escpos.fit("  宫", by_the_character, 70) == ("  宫", "")  # 90 dots for 70: the one character stays
    assert escpos.fit("宫保", by_the_character, 10) == ("宫", "保")  # as before: one at the least


def test_a_character_wider_than_the_paper_is_drawn_once_with_no_empty_strip_before_it():
    narrow = Builder(dots=16)
    narrow.image_line("宫")
    assert len(decode(bytes(narrow)).images) == 1
    two = Builder(dots=16)
    two.image_line("宫保")
    assert len(decode(bytes(two)).images) == 2
