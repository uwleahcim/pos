from __future__ import annotations

import socket
import threading
import time
from dataclasses import replace

import pytest

from pos.printing.escpos import Builder, find_font, is_plain
from pos.printing.jobs import JobStore, PgJobStore, PrintJob, send_raw
from pos.printing.ticket import DEMO, Ticket, TicketLine, drawer_kick, render

from .. import both
from .fake_printer import FakePrinter, decode

kept_in = both.versions("print_job", every=False)
"""The tests of the jobs here (the ones that ask for `kept_in`) run on both versions of the store
(tests/both.py). The tests of what is drawn on a ticket keep nothing, and run once."""


def job_store(**how) -> JobStore:
    """A hub's jobs, in the version the test is about."""
    return both.store(lambda: JobStore(**how), lambda dsn: PgJobStore(dsn, **how))


def as_kept(store: JobStore, job: PrintJob) -> PrintJob:
    """The job as the store has it now. In memory that is the job the test holds; from PostgreSQL it is
    read again, since what a relay did to a job is in its row and not in the test's hands."""
    kept = store.get(job.job_id)
    assert kept is not None
    return kept


def handed(job: PrintJob | None) -> tuple[str, str | None]:
    """Which job a relay was handed, and who has it."""
    assert job is not None
    return job.job_id, job.leased_to


def waiting(store: JobStore) -> list[str]:
    return [job.job_id for job in store.pending()]


@pytest.fixture
def printer():
    fake = FakePrinter()
    yield fake
    fake.close()


def test_plain_text_goes_as_text_and_chinese_as_image():
    job = bytes(Builder().line("Table 12", bold=True).line("左宗鸡 (Qt)", big=True).cut())
    out = decode(job)
    assert out.text == ["Table 12"]
    assert len(out.images) == 1 and out.images[0][0] == 576 and out.images[0][1] > 20
    assert "左宗鸡".encode() not in job  # never raw UTF-8 on the wire
    assert out.cuts == 1 and not out.unknown


def test_narrow_paper_and_columns():
    b = Builder(dots=384)
    b.columns("#3412  dine in", "16:42")
    line = decode(bytes(b)).text[0]
    assert len(line) == 32 and line.startswith("#3412") and line.endswith("16:42")


def test_demo_ticket_renders_once_and_the_same_every_time():
    first = render(DEMO, beep=False)
    assert first == render(DEMO, beep=False)
    out = decode(first)
    assert out.cuts == 1 and not out.unknown
    assert any("Table 12  4 guests" in t for t in out.text)
    assert "2 x Kung Pao Chicken" in out.text and "  (Pt) [s1]" in out.text  # wrapped double-width line
    assert any("allergy: peanut" in t for t in out.text)
    assert len(out.images) >= 4  # the Chinese label lines and modifiers


def test_modify_and_void_tickets_say_so():
    base = Ticket(
        station="Wok",
        kind="modify",
        order_id="o1",
        ticket_no=7,
        table="3",
        lines=(TicketLine(1, "Soup", changed=True),),
    )
    out = decode(render(base))
    assert out.text[0] == "*** MODIFY *** WOK" and any(t.startswith("CHG  1 x Soup") for t in out.text)
    assert out.beeps == 1  # a modify ticket beeps so the cook looks
    void = Ticket(
        station="Wok", kind="void", order_id="o1", ticket_no=7, table="3", lines=(TicketLine(1, "Soup", void=True),)
    )
    assert any(t.startswith("VOID 1 x Soup") for t in decode(render(void, beep=False)).text)


def test_long_big_lines_wrap_at_a_word():
    out = decode(bytes(Builder().line("2 x Kung Pao Chicken (Pt) [s1]", big=True)))
    assert out.text == ["2 x Kung Pao Chicken", "  (Pt) [s1]"]


def test_drawer_kick_bytes():
    out = decode(drawer_kick())
    assert out.drawer_pulses == 1 and not out.text and not out.images


def test_hub_path_prints_directly_and_marks_the_job_done(printer, kept_in):
    store = job_store()
    paper = render(DEMO)
    job = store.create(printer.address, paper)
    assert store.deliver_direct(job) is True
    time.sleep(0.05)
    assert printer.jobs == [paper] and job.status == "done" and job.done_by == "hub"
    assert job.data == b"" and job.bytes == len(paper)  # printed: the hub keeps how big it was, not the bytes
    assert store.claim([printer.address], relay="ipad1") is None  # nothing left for a relay


def test_relay_path_prints_once_even_when_the_relay_retries(printer, kept_in):
    now = [100.0]
    store = job_store(clock=lambda: now[0], lease=8.0)
    job = store.create(printer.address, render(DEMO))

    claimed = store.claim([printer.address], relay="ipad1")
    assert handed(claimed) == (job.job_id, "ipad1") and claimed.status == "leased"
    assert store.claim([printer.address], relay="mac1") is None  # leased to ipad1 for 8 s
    send_raw(claimed.printer, claimed.data)
    store.done(job.job_id, by="ipad1")
    store.done(job.job_id, by="ipad1")  # a retried report changes nothing
    time.sleep(0.05)
    assert len(printer.jobs) == 1 and as_kept(store, job).status == "done"


def test_a_quiet_relay_loses_the_job_and_a_failed_relay_returns_it(printer, kept_in):
    now = [100.0]
    store = job_store(clock=lambda: now[0], lease=8.0)
    job = store.create(printer.address, b"x")
    assert handed(store.claim([printer.address], relay="ipad1")) == (job.job_id, "ipad1")
    now[0] += 9  # the lease ran out with no report
    assert handed(store.claim([printer.address], relay="mac1")) == (job.job_id, "mac1")
    assert as_kept(store, job).attempts == 2
    store.failed(job.job_id, by="mac1", error="connection refused")
    assert as_kept(store, job).status == "queued"
    assert handed(store.claim([printer.address], relay="ipad1")) == (job.job_id, "ipad1")


def test_hub_path_falls_back_when_the_printer_is_unreachable(kept_in):
    store = job_store()
    dead = socket.create_server(("127.0.0.1", 0)).getsockname()[1]  # a port nothing listens on after close
    job = store.create(f"127.0.0.1:{dead}", b"x")
    assert store.deliver_direct(job) is False
    assert job.status == "queued" and job.last_error
    assert waiting(store) == [job.job_id]


class Busy:
    """A printer that is slow to take a ticket: it is still printing the one before. `send` keeps what it was
    handed and does not come back until `free` is set; `taking` is set once a write has begun."""

    def __init__(self, fail: str = "") -> None:
        self.sent: list[bytes] = []
        self.taking, self.free = threading.Event(), threading.Event()
        self.fail = fail

    def send(self, printer: str, data: bytes) -> None:
        self.sent.append(data)
        self.taking.set()
        assert self.free.wait(5)
        if self.fail:
            raise OSError(self.fail)


def test_a_job_the_hub_is_writing_is_not_sent_again_meanwhile(kept_in):
    """The restaurant's doubles (2026-11-27): a ticket whose printer was busy took seconds to hand over, the
    hub's own second chance came round in the meantime and wrote the same job again. While the hub writes a
    job it is nobody else's: not pending, not a relay's to claim, and not written by a second call."""
    store = job_store()
    job = store.create("p", b"ticket")
    busy = Busy()
    first = threading.Thread(target=store.deliver_direct, args=(job,), kwargs={"send": busy.send})
    first.start()
    assert busy.taking.wait(5)
    assert store.pending() == []
    assert store.claim(["p"], relay="ipad1") is None
    assert store.deliver_direct(job, send=busy.send) is False  # the retry, while the first write is on its way
    busy.free.set()
    first.join(5)
    assert busy.sent == [b"ticket"]
    assert job.status == "done" and job.done_by == "hub" and job.attempts == 1


def test_a_write_that_fails_gives_the_job_back(kept_in):
    store = job_store()
    job = store.create("p", b"ticket")
    busy = Busy(fail="timed out")
    first = threading.Thread(target=store.deliver_direct, args=(job,), kwargs={"send": busy.send})
    first.start()
    assert busy.taking.wait(5) and store.pending() == []
    busy.free.set()
    first.join(5)
    assert job.status == "queued" and job.last_error == "timed out" and waiting(store) == [job.job_id]
    assert handed(store.claim(["p"], relay="ipad1")) == (job.job_id, "ipad1")  # a relay may have it now


def test_a_write_that_breaks_is_a_failed_try_like_any_other(kept_in):
    """Whatever stops a write, the job is not left as the hub's for good, where it would never print: an
    address that cannot be read is a failed try as much as a printer that does not answer, and the job
    moves on to its fallback after as many."""
    store = job_store()
    job = store.create("10.0.0.1:nine", b"ticket", fallbacks=[("10.0.0.2", b"ticket for the bar")])
    sent: list[tuple[str, bytes]] = []

    def send(printer: str, data: bytes) -> None:
        if printer.endswith(":nine"):
            raise ValueError("invalid literal for int() with base 10: 'nine'")
        sent.append((printer, data))

    assert store.write(job, send=send) == "failed"
    assert job.status == "queued" and "nine" in job.last_error and waiting(store) == [job.job_id]
    assert store.write(job, send=send) == "failed" and job.printer == "10.0.0.2"
    assert store.write(job, send=send) == "printed"
    assert sent == [("10.0.0.2", b"ticket for the bar")]


def test_the_hub_leaves_a_job_a_relay_is_printing(kept_in):
    now = [100.0]
    store = job_store(clock=lambda: now[0], lease=8.0)
    job = store.create("p", b"ticket")
    sent: list[bytes] = []
    assert handed(store.claim(["p"], relay="ipad1")) == (job.job_id, "ipad1")
    assert store.deliver_direct(job, send=lambda printer, data: sent.append(data)) is False
    assert sent == [] and (as_kept(store, job).leased_to, as_kept(store, job).attempts) == ("ipad1", 1)
    now[0] += 9  # the relay went quiet: the job is anybody's again
    assert store.deliver_direct(job, send=lambda printer, data: sent.append(data)) is True
    assert sent == [b"ticket"] and job.done_by == "hub"


def test_same_job_id_twice_is_one_job(kept_in):
    store = job_store()
    a = store.create("p", b"x", job_id="order1-wok-3412")
    b = store.create("p", b"x", job_id="order1-wok-3412")
    assert a == b and len(store.pending()) == 1


def test_font_and_plain_detection():
    assert is_plain("Table 12") and not is_plain("左宗鸡") and not is_plain("café")
    assert find_font() is None or find_font().endswith((".ttc", ".ttf"))


def test_star_ticket_is_one_raster_block_with_one_cut():
    from PIL import Image

    from pos.printing.star import RASTER_IN, RASTER_OUT, StarBuilder

    job = render(DEMO, dialect="star")
    assert job.startswith(b"\x1b@" + RASTER_IN) and job.endswith(RASTER_OUT)
    assert job.count(RASTER_IN) == 1 and job.count(RASTER_OUT) == 1  # enter raster mode once: one cut
    assert "左宗鸡".encode() not in job and b"Kung Pao" not in job  # everything is drawn
    assert render(DEMO, dialect="star") == job
    body = job[len(b"\x1b@" + RASTER_IN) : -len(RASTER_OUT)]
    rows = 0
    while body:
        assert body[0:1] == b"b" and body[1] == 72 and body[2] == 0  # 576 dots = 72 bytes a row
        body = body[75:]
        rows += 1
    assert 400 < rows < 2000
    # the drawer is line-mode bytes after the image; a drawer-only job has no raster block at all
    assert drawer_kick(dialect="star") == b"\x1b@\x1b\x07\x14\x14\x07"
    assert RASTER_IN not in drawer_kick(dialect="star")
    assert bytes(StarBuilder().line("x").beep()) == bytes(StarBuilder().line("x"))
    # columns: something drawn at both edges of the strip
    strip = bytes(StarBuilder(dots=384).columns("#3412  dine in", "16:42"))
    rowdata = strip[len(b"\x1b@" + RASTER_IN) : -len(RASTER_OUT)]
    img = Image.frombytes(
        "1",
        (384, len(rowdata) // 51),
        bytes(255 - b for i in range(0, len(rowdata), 51) for b in rowdata[i + 3 : i + 51]),
    )
    cols = [x for x in range(384) if any(img.getpixel((x, y)) == 0 for y in range(img.height))]
    assert cols[0] < 10 and cols[-1] > 370


def test_ascii_demo_has_no_graphics():
    from pos.printing.ticket import ascii_only

    plain = ascii_only(DEMO)
    assert plain.lines[0].label == "[CJK]" and plain.lines[1].label == "Kung Pao Chicken (Pt)"
    out = decode(render(plain, beep=False))
    assert not out.images and out.cuts == 1 and not out.unknown


def test_a_choice_that_is_a_dish_prints_under_the_dish_it_came_with():
    """The soup of a lunch special at the soup station says which special it belongs to."""
    ticket = replace(
        DEMO,
        lines=(TicketLine(1, "Miso Soup", header="L01 Sweet & Sour Chicken"), TicketLine(2, "Wonton Soup")),
    )
    text = decode(render(ticket, beep=False)).text
    assert "    with L01 Sweet & Sour Chicken" in text
    assert text.index("1 x Miso Soup") < text.index("    with L01 Sweet & Sour Chicken") < text.index("2 x Wonton Soup")


def test_a_choice_s_own_choices_print_on_the_lines_under_it_one_step_further_in():
    """The spicy mayo on a roll of a combination stands under that roll, not in brackets after it."""
    line = TicketLine(
        1,
        "Maki Combo",
        modifiers=("Kappa Maki", "Tekka Maki", "Spicy mayo", "No wasabi", "Miso Soup"),
        depths=(0, 0, 1, 1, 0),
    )
    old = TicketLine(1, "Lo Mein", modifiers=("Add shrimp", "Wings (Extra spicy)"))  # a line sold before this
    text = decode(render(replace(DEMO, lines=(line, old)), beep=False)).text
    rows = [row for row in text if "+ " in row]
    assert rows == [
        "    + Kappa Maki",
        "    + Tekka Maki",
        "        + Spicy mayo",
        "        + No wasabi",
        "    + Miso Soup",
        "    + Add shrimp",
        "    + Wings (Extra spicy)",
    ]
