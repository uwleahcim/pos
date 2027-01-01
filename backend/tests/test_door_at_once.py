"""Two hosts and one party in the same moment: the waitlist and the reservation book (docs/waitlist.md,
docs/reservations.md).

Each thing a host does to a party reads the party, decides, and writes the party back whole. With nothing
held in between, two hosts both read a party that waits: both were told it sits at their table, and the
list kept whichever wrote last; a party that was seated while another screen called it went back to
waiting, with a check open in its name (the shift test of 2026-12-25).

No test here waits for chance. Each lets the second host's whole call come between the first host's read
and its write, which is the moment that went wrong, and goes on once that call is over or waits its turn.
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from types import TracebackType
from typing import Any

from pos.reservations import BookStore, Reservations
from pos.waitlist import Refused, Waitlist, WaitStore

from .test_reservations import MON, book_at
from .test_waitlist import list_at


class Turnstile:
    """The lock of a list, which also says when somebody has to wait at it (`waits`)."""

    def __init__(self, waits: threading.Event) -> None:
        self._lock = threading.Lock()
        self._waits = waits

    def __enter__(self) -> None:
        if not self._lock.acquire(blocking=False):
            self._waits.set()
            self._lock.acquire()

    def __exit__(self, kind: type[BaseException] | None, err: BaseException | None, at: TracebackType | None) -> None:
        self._lock.release()


def in_between(
    rules: Waitlist | Reservations, second: Callable[[], Any], *, store: Any = None, name: str = "get"
) -> dict[str, Any]:
    """Arranges that `second`, another host's whole call, comes right after the next read of a party or a
    reservation from the store of `rules` and before whatever that reader writes. What `second` answered
    (or was refused with) is under `second` once `joined` is called. `store` and `name` are another store and
    the read of it that it comes after: what a rule decides by may be kept elsewhere."""
    moved = threading.Event()  # the second host's call is over, or it waits for the first host's
    rules.one_at_a_time = Turnstile(moved)  # type: ignore[assignment]
    store = rules.store if store is None else store
    read = getattr(store, name)
    out: dict[str, Any] = {}
    hosts: list[threading.Thread] = []

    def other_host() -> None:
        try:
            out["second"] = second()
        except Refused as err:
            out["second"] = err
        moved.set()

    def get(*asked: Any) -> Any:
        found = read(*asked)
        if not hosts:
            hosts.append(threading.Thread(target=other_host))
            hosts[0].start()
            assert moved.wait(60), "the second host neither answered nor waited"
        return found

    def joined() -> None:
        hosts[0].join(60)
        assert not hosts[0].is_alive()

    setattr(store, name, get)
    out["joined"] = joined
    return out


# --- the waitlist -----------------------------------------------------------------------------------------


def test_two_hosts_seating_one_party_in_the_same_moment_are_told_one_table():
    wl, _ = list_at(store=WaitStore())
    chen = wl.add("Chen", 4, by_id="s4", by="Holly")
    other = in_between(wl, lambda: wl.seat(chen.party_id, "B5", order_id="o-2", by="Amy"))
    first = wl.seat(chen.party_id, "A7", order_id="o-1", by="Holly")
    other["joined"]()
    kept = wl.store.get(chen.party_id)
    assert kept is not None and (kept.table, kept.order_id) == ("A7", "o-1")
    # the first table counts, and the second host is told so
    assert (first.table, other["second"].table, other["second"].order_id) == ("A7", "A7", "o-1")


def test_a_party_seated_while_another_screen_calls_it_stays_seated():
    wl, _ = list_at(store=WaitStore())
    chen = wl.add("Chen", 4, by_id="s4", by="Holly")
    other = in_between(wl, lambda: wl.seat(chen.party_id, "A7", order_id="o-1", by="Amy"))
    wl.call(chen.party_id)
    other["joined"]()
    kept = wl.store.get(chen.party_id)
    assert kept is not None and (kept.status, kept.table, kept.order_id) == ("seated", "A7", "o-1")
    assert kept.called_ms is not None  # and it was called first, which is kept too


def test_a_party_that_left_while_another_screen_seats_it_is_one_or_the_other_and_both_are_told():
    wl, _ = list_at(store=WaitStore())
    chen = wl.add("Chen", 4, by_id="s4", by="Holly")
    other = in_between(wl, lambda: wl.seat(chen.party_id, "A7", order_id="o-1", by="Amy"))
    left = wl.leave(chen.party_id, "left", by="Holly")
    other["joined"]()
    kept = wl.store.get(chen.party_id)
    assert kept is not None and kept.status == left.status == "left"
    assert isinstance(other["second"], Refused) and other["second"].code == "not_waiting"


# --- the reservation book ---------------------------------------------------------------------------------


def booked(book: Reservations) -> str:
    return book.add("Chen", 4, MON, "19:00", by_id="s4", by="Holly").booking_id


def test_two_hosts_seating_one_reservation_in_the_same_moment_are_told_one_table():
    book, _ = book_at(store=BookStore())
    chen = booked(book)
    other = in_between(book, lambda: book.seat(chen, "B5", order_id="o-2", by="Amy"))
    first = book.seat(chen, "A7", order_id="o-1", by="Holly")
    other["joined"]()
    kept = book.store.get(chen)
    assert kept is not None and (kept.seated_table, kept.order_id) == ("A7", "o-1")
    assert (first.seated_table, other["second"].seated_table, other["second"].order_id) == ("A7", "A7", "o-1")


def test_a_reservation_cancelled_while_another_screen_seats_it_is_cancelled_and_the_host_is_told():
    book, _ = book_at(store=BookStore())
    chen = booked(book)
    other = in_between(book, lambda: book.seat(chen, "A7", order_id="o-1", by="Amy"))
    ended = book.cancel(chen, "cancelled", by="Holly")
    other["joined"]()
    kept = book.store.get(chen)
    assert kept is not None and kept.status == ended.status == "cancelled"
    assert isinstance(other["second"], Refused) and other["second"].code == "not_booked"


def test_a_party_that_arrives_while_another_screen_seats_it_stays_seated():
    book, _ = book_at(store=BookStore())
    chen = booked(book)
    other = in_between(book, lambda: book.seat(chen, "A7", order_id="o-1", by="Amy"))
    book.arrive(chen)
    other["joined"]()
    kept = book.store.get(chen)
    assert kept is not None and (kept.status, kept.seated_table) == ("seated", "A7")
