"""A new thing a screen names itself is made once, however its call arrives (`pos.api.once`).

Each of the five is held, in its own tests, to a call that comes a second time after the first was done
(tests/test_waitlist.py and the rest: "sent twice"). Here the same call comes several times at the same
moment. That is what a slow hub is sent: the app hears nothing from the hub's first address for as long as
it waits, asks its second with the same body, and the hub has both in hand at once (`PosApi._send`). Neither
finds the other's thing made yet, so each makes it, and it is the store that has to end with one: every one
of them writes over the id it is given, in memory and in PostgreSQL.
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from typing import Any

from pos import localtime
from pos.notes import NoteStore, PgNoteStore, ShiftNotes
from pos.reservations import BookStore, PgBookStore, Reservations
from pos.waitlist import PgWaitStore, Waitlist, WaitStore
from pos.waste import PgWasteStore, WasteLog, WasteStore

from . import both

kept_in = both.versions("waitlist_party", "reservation", "shift_note", "shift_note_seen", "manager_log", "waste_entry")
"""Every test here is run on both versions of the store (tests/both.py)."""

NAMED = "0f" * 16
SCREENS = 8


def now() -> int:
    """Six in the evening of Monday 16 November 2026 on the restaurant's own clock, in wall-clock milliseconds."""
    return int(datetime(2026, 11, 16, 18, tzinfo=localtime.zone()).timestamp() * 1000)


def at_once(make: Callable[[], Any]) -> list[Any]:
    """What `make` gave each of several callers that all began at the same moment."""
    together = threading.Barrier(SCREENS)

    def one() -> Any:
        together.wait(timeout=30)
        return make()

    with ThreadPoolExecutor(SCREENS) as pool:
        return [made.result(timeout=60) for made in [pool.submit(one) for _ in range(SCREENS)]]


def test_a_party_sent_several_times_at_the_same_moment_is_on_the_list_once():
    waitlist = Waitlist(both.store(WaitStore, PgWaitStore), now_ms=now)
    made = at_once(lambda: waitlist.add("Chen", 4, quoted_minutes=20, by_id="s4", by="Holly", party_id=NAMED))
    assert {party.party_id for party in made} == {NAMED}
    assert [party["id"] for party in waitlist.tonight()["waiting"]] == [NAMED]
    assert waitlist.add("Chen", 4, by_id="s4", by="Holly", party_id=NAMED) == waitlist.store.get(NAMED)


def test_a_reservation_sent_several_times_at_the_same_moment_is_in_the_book_once():
    book = Reservations(both.store(BookStore, PgBookStore), now_ms=now)
    made = at_once(lambda: book.add("Chen", 4, "2026-11-16", "19:30", by_id="s4", by="Holly", booking_id=NAMED))
    assert {booking.booking_id for booking in made} == {NAMED}
    assert [booking["id"] for booking in book.book()["booked"]] == [NAMED]
    assert book.book()["counts"]["guests"] == 4


def test_a_note_sent_several_times_at_the_same_moment_is_up_once():
    notes = ShiftNotes(both.store(NoteStore, PgNoteStore), now_ms=now)
    made = at_once(lambda: notes.write("Out tonight: lobster", "tonight", by_id="s3", by="Mike", note_id=NAMED))
    assert {note.note_id for note in made} == {NAMED}
    assert [note["id"] for note in notes.for_staff("s1")["notes"]] == [NAMED]
    assert notes.for_staff("s3")["unseen"] == 0  # the manager who wrote it has seen it, once


def test_an_entry_of_the_log_sent_several_times_at_the_same_moment_is_written_once():
    notes = ShiftNotes(both.store(NoteStore, PgNoteStore), now_ms=now)
    made = at_once(lambda: notes.log_write("money", "Deposit matched.", by_id="s3", by="Mike", entry_id=NAMED))
    assert {entry.entry_id for entry in made} == {NAMED}
    told = notes.log_read()
    assert [entry["id"] for entry in told["entries"]] == [NAMED] and told["count"] == 1


def test_an_entry_of_the_waste_log_sent_several_times_at_the_same_moment_is_counted_once():
    log = WasteLog(both.store(WasteStore, PgWasteStore), now_ms=now)
    rice = {"name": "Rice", "qty": 3, "reason": "Dropped", "reasons": ["Dropped"], "by_id": "s1", "by": "Amy"}
    made = at_once(lambda: log.log(**rice, entry_id=NAMED))
    assert {entry.entry_id for entry in made} == {NAMED}
    told = log.day()
    assert [entry["id"] for entry in told["entries"]] == [NAMED]
    assert (told["total"]["entries"], told["total"]["count"]) == (1, 3)
