"""A list of numbers while one is being typed (docs/customers.md, "A list of numbers while typing").

Wherever a screen asks for a guest's phone number, the hub says which of the numbers it knows the digits
typed so far could become, each with the name that guest is known by: a tap on a line puts the whole number
in the box and the name in the name's.

The numbers it knows are the guest list's (docs/guest-list.md), one list: every number an order here
carries, however old; the customers from before this POS (`pos.customers_before`); a number a manager typed
a name, an e-mail address or an address for (`pos.guest_details`); and a number that carries a tag
(`pos.guest_tags`). Thousands of them, so the hub does the matching and hands a screen a few lines: no
screen ever holds the list.

- `PhoneBook` is the hub's memory of which numbers there are, when each was last heard of and how often it
  ordered. It is read off the stores, kept for half a minute, and in no database of its own.
- `matching` picks the numbers that fit what was typed: the number itself first, then the ones that begin
  the way the typing does, then the ones that do after their area code (somebody types `729 1234` for
  `781 729 1234`). Among those of a kind, whoever was heard of last comes first.
- The name of each line is asked for when the list is (`pos.customers.name_of`): it is what the customer's
  card says of that number, so a line and the form it fills never call a guest two things.
"""

from __future__ import annotations

import re
import threading
import time
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass
from datetime import date
from typing import Any, Protocol

from . import localtime
from .customers import SHORTEST
from .guest_details import Typed, says
from .sync.oplog import Carries

TYPED_FROM = 3
"""Digits typed before there is a list: fewer fit nearly every number there is."""
LIST_MOST = 6
"""How many lines a list has at most: what a phone shows under a box, as the list of addresses does."""
BOOK_SECONDS = 30.0
"""How old the book may be before the numbers are read again."""
LONGEST = 15
"""No phone number has more digits. What is typed past that is no number, and gets no list."""
_AREA = 3  # the digits of an area code
_WHOLE = 10  # a number with its area code

_NOT_DIGITS = re.compile(r"\D")


@dataclass(frozen=True)
class Known:
    """One number of the book. `seen_ms` is when the restaurant last heard of it: its latest order here,
    noon of the latest day the list from before has it on, or when a manager last typed something about
    it; 0 where nobody knows. `orders` is how many orders it placed, here and before. `here` says that an
    order here carries it, so its name may be on one. `older` is the name the list from before has for it
    and `tagged` the name it was tagged by, each empty for none."""

    phone: str
    seen_ms: int = 0
    orders: int = 0
    here: bool = False
    older: str = ""
    tagged: str = ""


class _Store(Protocol):
    def numbers(self) -> list[Carries]: ...


class _Before(Protocol):
    def everybody(self) -> Mapping[str, Any]: ...


class _Details(Protocol):
    def everybody(self) -> Mapping[str, Mapping[str, Typed]]: ...


class _Tags(Protocol):
    def all(self) -> Mapping[str, Sequence[str]]: ...
    def names(self) -> Mapping[str, str]: ...


def _is_number(phone: str) -> bool:
    """Whether these digits can be a guest's number: long enough to be a customer's (`SHORTEST`), and no
    longer than a number is."""
    return SHORTEST <= len(phone) <= LONGEST and phone.isdigit()


def gather(
    store: _Store,
    before: _Before | None = None,
    details: _Details | None = None,
    tags: _Tags | None = None,
) -> list[Known]:
    """Every number the hub knows a guest by, whoever was heard of last first (then whoever ordered more
    often, then by the number, so two readings list alike). A voided order says nothing of its number, and
    neither does a number too short to be a customer's."""
    seen: dict[str, int] = {}
    orders: dict[str, int] = {}
    here: set[str] = set()
    # the store says each number once, with its count and its newest order: the orders themselves are not
    # read here, however many there are (docs/customers.md, "What the two lists read of the orders")
    for said in store.numbers():
        if not _is_number(said.phone):
            continue
        here.add(said.phone)
        orders[said.phone] = said.orders
        seen[said.phone] = max(0, said.last_ms)
    older: dict[str, str] = {}
    noons: dict[date, int] = {}  # a sheet's customers share their days: each day's noon is worked out once
    for phone, listed in (before.everybody() if before is not None else {}).items():
        if not _is_number(phone):
            continue
        older[phone] = str(listed.name or "")
        orders[phone] = orders.get(phone, 0) + max(int(listed.orders or 0), 0)
        day = listed.last_day or listed.first_day
        if day is not None:
            noon = noons.get(day)
            if noon is None:
                noon = noons[day] = localtime.noon_ms(day)
            seen[phone] = max(seen.get(phone, 0), noon)
        else:
            seen.setdefault(phone, 0)
    for phone, typed in (details.everybody() if details is not None else {}).items():
        if _is_number(phone) and says(typed):
            seen[phone] = max(seen.get(phone, 0), *(one.at_ms for one in typed.values() if one.said))
    tagged = dict(tags.names()) if tags is not None else {}
    for phone in tags.all() if tags is not None else ():
        if _is_number(phone):
            seen.setdefault(phone, 0)
    book = [
        Known(
            phone,
            seen_ms=at,
            orders=orders.get(phone, 0),
            here=phone in here,
            older=older.get(phone, ""),
            tagged=str(tagged.get(phone) or ""),
        )
        for phone, at in seen.items()
    ]
    book.sort(key=lambda one: (-one.seen_ms, -one.orders, one.phone))
    return book


class PhoneBook:
    """Which numbers the hub knows a guest by (`gather`), read again when it is `every` seconds old. It is
    the hub's memory of its own stores and nothing more: it is in no database. A number that ordered for
    the first time a moment ago is in the list half a minute later; its name is never older than the
    asking, since a line's name is read when the list is."""

    def __init__(self, *, every: float = BOOK_SECONDS, ticks: Callable[[], float] = time.monotonic) -> None:
        self._every, self._ticks = every, ticks
        self._lock = threading.Lock()
        self._listed: list[Known] = []
        self._read_at: float | None = None  # None until the numbers were read through once
        self._reading = False

    def listed(
        self,
        store: _Store,
        before: _Before | None = None,
        details: _Details | None = None,
        tags: _Tags | None = None,
    ) -> list[Known]:
        """The numbers, whoever was heard of last first. To read, not to change. While another asking reads
        them again, this one is handed the book as it was."""
        now = self._ticks()
        with self._lock:
            if self._reading or (self._read_at is not None and now - self._read_at < self._every):
                return self._listed
            self._reading = True
        try:
            listed = gather(store, before, details, tags)
            with self._lock:
                self._listed = listed
                self._read_at = now
            return listed
        finally:
            with self._lock:
                self._reading = False


def digits_typed(typed: object) -> str:
    """What was typed in a phone box as its digits, however it was written: `(781) 555-01` is `78155501`."""
    return _NOT_DIGITS.sub("", str(typed or ""))


def matching(typed: object, book: Iterable[Known], *, most: int = LIST_MOST) -> list[Known]:
    """The numbers of `book` that what was typed could become, at most `most`, in three kinds:

    1. the number itself, where what was typed is one the book has;
    2. the numbers that begin the way the typing does (the 1 a number is dialled with counts for nothing:
       `1 781 55` begins `781 555 0142`);
    3. the numbers with an area code that go on the way the typing begins after it: `555 01` is the start of
       `781 555 0142` for whoever leaves the area code out.

    Each kind keeps the book's order, whoever was heard of last first. Nothing for fewer than `TYPED_FROM`
    digits, and for more than a number has."""
    digits = digits_typed(typed)
    if not TYPED_FROM <= len(digits) <= LONGEST:
        return []
    starts = [digits]
    if digits[0] == "1" and len(digits) > TYPED_FROM:
        starts.append(digits[1:])  # dialled with the country's 1 in front, which no number is kept with
    after_area = len(digits) <= _WHOLE - _AREA
    itself: list[Known] = []
    begins: list[Known] = []
    local: list[Known] = []
    for one in book:
        phone = one.phone
        if phone in starts:
            itself.append(one)
        elif phone.startswith(digits) or (len(starts) > 1 and phone.startswith(starts[1])):
            if len(begins) < most:
                begins.append(one)
        elif after_area and len(phone) == _WHOLE and phone.startswith(digits, _AREA) and len(local) < most:
            local.append(one)
    return [*itself, *begins, *local][:most]
