"""What a manager typed about a guest in the guest list: their name, their e-mail address and their address
(docs/guest-list.md, "A guest's name, e-mail and address").

A guest is a phone number, and what the POS knows of one it reads off their orders: the name on the latest
order that has one, the e-mail address on it, where their latest delivery went (`pos.customers`); and for a
customer from before this POS, what the restaurant's own list says until an order here says more
(`pos.customers_before`). Any of the three can be wrong, or missing, and the guest list is where a manager
puts it right. What is typed there is kept here, each thing by itself, by the number's digits, with who typed
it and when.

- What was typed stands (`stands`): it is what every screen says of the guest, whatever an order says, until
  somebody types something else.
- A box that was emptied is kept too, as nothing: what the hub knew of that thing until then (an older
  order's, the old list's) is not said any more, and an order placed after that moment is heard again. So a
  wrong address is taken off by emptying its box, and the guest's next delivery brings the right one.
- A number nobody ordered from can be typed in with a name. It is a guest of the list from then on, for as
  long as something typed about it stands (`says`).
- A text that looks like a payment card number is never kept (`looks_like_a_card`), and none is kept from the
  list of the customers from before, which asks the same question here (`pos.customers_before`).

Nothing here is an order, and nothing here moves a visit, a sale or a point: those are of the orders.
"""

from __future__ import annotations

import os
import re
import threading
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

from . import db, migrations

NAME, EMAIL, ADDRESS = "name", "email", "address"
WHATS = (NAME, EMAIL, ADDRESS)
"""The things about a guest that are typed by hand, each kept by itself."""

NAME_MAX = 60
"""How long a guest's name may be: a line of the order's name box, and what the list of the customers from
before keeps (`pos.customers_before.NAME_MAX`; a test holds the three of these to that list's)."""
EMAIL_MAX = 254
"""How long an e-mail address may be: what the order keeps."""
ADDRESS_MAX = 200
"""How long an address may be: what the delivery form takes."""

_MOST = {NAME: NAME_MAX, ADDRESS: ADDRESS_MAX}
_CARD = re.compile(r"(?<!\d)(?:\d[ \-*.]?){12,18}\d(?!\d)")


@dataclass(frozen=True)
class Typed:
    """One thing typed about a guest: what was typed (nothing, for a box that was emptied), who typed it and
    when, by the clock the orders go by."""

    said: str
    by: str = ""
    at_ms: int = 0

    def as_json(self) -> dict[str, Any]:
        return {"said": self.said, "by": self.by, "at_ms": self.at_ms}


def looks_like_a_card(text: str) -> bool:
    """Whether a run of 13 to 19 digits stands in the text, with spaces, dashes or stars between them or
    not: what a payment card number looks like. A customer list made from an old system's free text can
    carry one, and so can a box somebody typed in; the hub keeps none."""
    return bool(_CARD.search(text))


def clean(what: str, text: object) -> str:
    """One thing typed about a guest, as it may be kept: on one line, what cannot be printed taken out, cut
    to what the POS keeps of it; an e-mail address with no space in it. Nothing typed is nothing kept.
    Raises ValueError, in a sentence for the screen, for an e-mail address that is none, for a text that
    looks like a payment card number, and for a thing nobody types (`WHATS`)."""
    if what not in WHATS:
        raise ValueError(f"Nobody types a guest's {what}.")
    words = "".join(ch if ch.isprintable() else " " for ch in str(text or ""))
    if looks_like_a_card(words):
        raise ValueError("That looks like a payment card number. The POS keeps none: take it out.")
    if what == EMAIL:
        email = "".join(words.split())
        # one @, something before it, a dot after it: what the list of the customers from before takes
        name, at, host = email.partition("@")
        if email and (not at or not name or "@" in host or "." not in host.strip(".") or len(email) > EMAIL_MAX):
            raise ValueError("That is not an e-mail address.")
        return email
    return " ".join(words.split())[: _MOST[what]].rstrip()


def stands(typed: Typed | None, learnt: tuple[str, int] | None, older: str = "") -> str:
    """What is said of one thing about a guest. `typed` is what a manager typed of it (None where nobody
    did), `learnt` what the newest order that says it says, with when that order was opened (None where no
    order says it), and `older` what the list of the customers from before this POS says.

    What was typed stands. A box that was emptied says nothing, and takes with it everything known until
    then: only an order opened after it is heard. With nothing typed it is what the newest order says, and
    the old list for want of one."""
    if typed is None:
        return learnt[0] if learnt else older
    if typed.said:
        return typed.said
    return learnt[0] if learnt and learnt[1] > typed.at_ms else ""


def says(kept: Mapping[str, Typed] | None) -> bool:
    """Whether something typed about a number stands: a name, an e-mail address or an address that is not
    nothing. Such a number is a guest of the list whether it ever ordered or not."""
    return any(typed.said for typed in (kept or {}).values())


class GuestDetails:
    """What was typed about each number, by its digits. In memory: tests and a laptop. Every hub and the
    cloud use `PgGuestDetails`."""

    def __init__(self) -> None:
        self._kept: dict[str, dict[str, Typed]] = {}
        self._lock = threading.Lock()

    def of(self, phone: str) -> dict[str, Typed]:
        """What was typed about this number, by what it is (`WHATS`); empty for a number nobody typed
        anything about."""
        with self._lock:
            return dict(self._kept.get(phone, {}))

    def everybody(self) -> dict[str, dict[str, Typed]]:
        """Every number somebody typed something about: what the guest list reads. To read, not to change."""
        with self._lock:
            return {phone: dict(kept) for phone, kept in self._kept.items()}

    def put(self, phone: str, typed: Mapping[str, str], *, by: str, at_ms: int) -> dict[str, Typed]:
        """Keeps these things about the number, each as it was typed (nothing too: its box was emptied), with
        who typed them and when. A thing that is not among them stays as it is. All of them are kept or none
        is. What is kept about the number after it."""
        rows = [(what, said) for what, said in typed.items() if what in WHATS]
        if rows:
            self._write(phone, rows, by, at_ms)
        return self.of(phone)

    def _write(self, phone: str, rows: Sequence[tuple[str, str]], by: str, at_ms: int) -> None:
        with self._lock:
            kept = self._kept.setdefault(phone, {})
            for what, said in rows:
                kept[what] = Typed(said, by, at_ms)


class ReadOnlyError(RuntimeError):
    """This database is a standby: what was typed is saved on the primary."""


class PgGuestDetails(GuestDetails):
    """The same calls, in PostgreSQL, so what was typed is there after a restart and on the hub that takes
    over."""

    def __init__(self, dsn: str) -> None:
        super().__init__()

        self._pool = db.pool(dsn)

    def close(self) -> None:
        self._pool.close()

    def of(self, phone: str) -> dict[str, Typed]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    "SELECT what, said, updated_by, updated_ms FROM guest_detail WHERE phone = %s", (phone,)
                ).fetchall()
        except errors.UndefinedTable:
            return {}  # a standby whose primary has not been updated yet
        return {str(what): Typed(str(said), str(by), int(at_ms)) for what, said, by, at_ms in rows if what in WHATS}

    def everybody(self) -> dict[str, dict[str, Typed]]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                rows = conn.execute("SELECT phone, what, said, updated_by, updated_ms FROM guest_detail").fetchall()
        except errors.UndefinedTable:
            return {}  # a standby whose primary has not been updated yet
        everybody: dict[str, dict[str, Typed]] = {}
        for phone, what, said, by, at_ms in rows:
            if what in WHATS:
                everybody.setdefault(str(phone), {})[str(what)] = Typed(str(said), str(by), int(at_ms))
        return everybody

    def _write(self, phone: str, rows: Sequence[tuple[str, str]], by: str, at_ms: int) -> None:
        """One transaction: everything typed in one go is kept, or none of it. Where there is no table yet
        (this hub took over from one that ran before this was kept, and has not been restarted since), the
        database is brought up to date and the write is made again. Where it cannot be (this hub is still
        the standby), that is the answer: a screen tries the other hub."""
        from psycopg import errors

        def write() -> None:
            with self._pool.connection() as conn, conn.transaction(), conn.cursor() as cursor:
                cursor.executemany(
                    """
                    INSERT INTO guest_detail (phone, what, said, updated_by, updated_ms) VALUES (%s, %s, %s, %s, %s)
                    ON CONFLICT (phone, what) DO UPDATE
                        SET said = EXCLUDED.said, updated_by = EXCLUDED.updated_by, updated_ms = EXCLUDED.updated_ms
                    """,
                    [(phone, what, said, by, at_ms) for what, said in rows],
                )

        try:
            try:
                write()
            except errors.UndefinedTable:
                # this database was a standby when the hub started. It says so itself if it still is one
                # (nothing is raised for that): heard here, or the write is tried again for nothing
                if not migrations.migrate(self._pool).current:
                    raise ReadOnlyError("this database is a standby") from None
                write()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err


def default_guest_details() -> GuestDetails:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    return PgGuestDetails(dsn) if dsn else GuestDetails()
