"""The customers the restaurant had before this POS, by phone number (docs/customer-list.md).

A customer of this POS is a phone number that ordered here: the name, the count and the past orders are read
from the order log (`pos.customers`). The restaurant had customers long before its first order here, in the
POS it used before and on its website. Their list is brought over as a sheet with one row a phone number and
loaded at the hub's terminal (`hubctl customers import`). What is kept of a row is what a screen can use when
that number calls before it ever ordered here: the name, the e-mail address, where a delivery went, and how
often and between which days they ordered before.

- Nothing here is an order, and nothing here is written by a screen. The sheet is the whole list: loading one
  puts the hub's list in step with it (a row that is new is added, one that changed is changed, a number the
  sheet no longer has is taken off).
- What this POS learns itself wins. A name on an order placed here is newer than the sheet's; the sheet's is
  what the customer is called until then (`pos.customers.customer_card`).
- A note in the sheet is not kept here: it becomes the customer's note (`CustomerNotes.fill`), where the
  number has none of its own, and goes again with the list where nobody changed it since.
- A row is a person's name, number and address. No program here prints one: what `hubctl customers` says is
  counts, and the sheet itself stays out of the repository.
- A text that looks like a payment card number is never kept, whatever column it stands in.

    python -m pos.customers_before import [--apply]     (the sheet on standard input, as CSV)
    python -m pos.customers_before status
    python -m pos.customers_before forget
"""

from __future__ import annotations

import csv
import io
import os
import re
import sys
import threading
import time
from collections import Counter
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, field
from datetime import date
from typing import Any, TextIO

from . import db, localtime, migrations
from .customers import SHORTEST, CustomerNotes, clean_note, default_notes
from .sync.oplog import phone_digits

NAME_MAX = 60
"""How long a customer's name may be: a line of the order's name box."""
EMAIL_MAX = 254
"""How long an e-mail address may be: what the order keeps (`pos.online.place.EMAIL_MAX`)."""
ADDRESS_MAX = 200
"""How long an address may be: what the delivery form takes (`pos.maps.ADDRESS_MAX`)."""
LONGEST = 15
"""A number with more digits is no phone number anywhere."""
ROWS_MOST = 200_000
"""How many rows a sheet may have: a restaurant's customers, with room. More is not a customer list."""
ORDERS_MOST = 100_000
"""More orders than this is a slip of the sheet, not a customer."""
BY = "Customer list"
"""Who a note brought over with the list is said to be written by."""

COLUMNS = ("phone", "name", "email", "address", "note", "orders", "first_seen", "last_seen")
"""The columns that are read, by their heading in the sheet's first row. `phone` must be there; a column that
is missing is empty for everybody; any other column is not read. Without an `orders` column the count is
`orders_old_pos` and `orders_website` together, as the combined sheet of December 2026 names them."""

_CARD = re.compile(r"(?<!\d)(?:\d[ \-*.]?){12,18}\d(?!\d)")
_EMAIL = re.compile(r"[^@\s]+@[^@\s]+\.[^@\s]+")


class ReadOnlyError(RuntimeError):
    """This database is a standby: the list is loaded on the hub in charge."""


@dataclass(frozen=True)
class Before:
    """One customer from before: what the sheet says of a phone number."""

    phone: str
    name: str = ""
    email: str = ""
    address: str = ""
    orders: int = 0
    first_day: date | None = None
    last_day: date | None = None

    def said(self) -> dict[str, Any]:
        """What a screen is told of them (the number apart: it asked by it)."""
        return {
            "name": self.name,
            "email": self.email,
            "address": self.address,
            "orders": self.orders,
            "first_day": self.first_day,
            "last_day": self.last_day,
        }


@dataclass
class Sheet:
    """A sheet as it was read: the customers, the notes of those that have one, and what was not taken."""

    rows: list[Before] = field(default_factory=list)
    notes: dict[str, str] = field(default_factory=dict)
    lines: int = 0
    left_out: Counter[str] = field(default_factory=Counter)
    cards: int = 0
    """How many texts were dropped for looking like a payment card number."""


def looks_like_a_card(text: str) -> bool:
    """Whether a run of 13 to 19 digits stands in the text, with spaces, dashes or stars between them or
    not: what a payment card number looks like. A customer list made from an old system's free text can
    carry one; the hub keeps none."""
    return bool(_CARD.search(text))


def _line(text: object, most: int) -> str:
    """A text on one line, what cannot be printed taken out, cut to `most`."""
    words = "".join(ch if ch.isprintable() else " " for ch in str(text or ""))
    return " ".join(words.split())[:most].rstrip()


def _day(text: object) -> date | None:
    """A day written `2026-11-03`; none for anything else, and for a day no customer of a restaurant that
    is open today can have ordered on (before 1990, or still to come)."""
    try:
        day = date.fromisoformat(str(text or "").strip())
    except ValueError:
        return None
    return day if date(1990, 1, 1) <= day <= localtime.today() else None


def _count(text: object) -> int:
    try:
        count = int(str(text or "").strip() or 0)
    except ValueError:
        return 0
    return count if 0 <= count <= ORDERS_MOST else 0


def read_sheet(lines: Iterable[str]) -> Sheet:
    """Reads a customer list: CSV, its first row the headings (`COLUMNS`). A row is taken when its `phone`
    is a number (seven to fifteen digits, compared as the POS compares every number); the first row of a
    number stands and a later one is left out. Each text is put on one line and cut to what the POS keeps.
    Raises ValueError for a sheet that has no `phone` column or more than `ROWS_MOST` rows."""
    reader = csv.DictReader(lines)
    # (a spreadsheet that saves "CSV UTF-8" puts a mark before the first heading: it is no part of the name)
    headings = {(name or "").strip("\ufeff \t").lower(): name for name in reader.fieldnames or ()}
    if "phone" not in headings:
        raise ValueError("the sheet has no column called phone in its first row")

    def cell(row: Mapping[str, Any], column: str) -> object:
        return row.get(headings[column]) if column in headings else None

    sheet = Sheet()
    seen: set[str] = set()
    for row in reader:
        sheet.lines += 1
        if sheet.lines > ROWS_MOST:
            raise ValueError(f"the sheet has more than {ROWS_MOST:,} rows")
        digits = phone_digits(cell(row, "phone"))
        if not SHORTEST <= len(digits) <= LONGEST:
            sheet.left_out["no phone number"] += 1
            continue
        if digits in seen:
            sheet.left_out["a number that is in the sheet already"] += 1
            continue
        seen.add(digits)
        texts = {
            "name": _line(cell(row, "name"), NAME_MAX),
            "address": _line(cell(row, "address"), ADDRESS_MAX),
            "note": clean_note(_line(cell(row, "note"), 400)),
        }
        for key, text in texts.items():
            if looks_like_a_card(text):
                texts[key] = ""
                sheet.cards += 1
        email = "".join(str(cell(row, "email") or "").split())
        if len(email) > EMAIL_MAX or not _EMAIL.fullmatch(email):
            email = ""
        if "orders" in headings:
            orders = _count(cell(row, "orders"))
        else:
            orders = min(_count(cell(row, "orders_old_pos")) + _count(cell(row, "orders_website")), ORDERS_MOST)
        first, last = _day(cell(row, "first_seen")), _day(cell(row, "last_seen"))
        if first is not None and last is not None and first > last:
            first = None  # the sheet contradicts itself: the later day is the one a screen says
        sheet.rows.append(Before(digits, texts["name"], email, texts["address"], orders, first, last))
        if texts["note"]:
            sheet.notes[digits] = texts["note"]
    return sheet


class CustomersBefore:
    """The customers from before, by the number's digits. In memory: tests and a laptop. Every hub and the
    cloud use `PgCustomersBefore`."""

    def __init__(self) -> None:
        self._rows: dict[str, Before] = {}
        self._lock = threading.Lock()

    def of(self, phone: str) -> Before | None:
        """The customer at this number as the list has them, or None for a number it does not have."""
        with self._lock:
            return self._rows.get(phone)

    def get(self, phone: str) -> dict[str, Any] | None:
        """What the list says of this number (`Before.said`), or None for a number it does not have."""
        kept = self.of(phone)
        return kept.said() if kept else None

    def count(self) -> int:
        return len(self.everybody())

    def everybody(self) -> dict[str, Before]:
        """The whole list, by the number's digits: what a load compares a sheet with, and what the guest
        list reads (`pos.orders.guests`). To read, not to change."""
        with self._lock:
            return dict(self._rows)

    def _write(self, put: Sequence[Before], gone: Sequence[str], at_ms: int) -> None:
        with self._lock:
            for phone in gone:
                self._rows.pop(phone, None)
            for row in put:
                self._rows[row.phone] = row

    def replace(self, rows: Sequence[Before], *, at_ms: int, apply: bool = True) -> dict[str, int]:
        """Puts the list in step with these rows, and says what that took: how many are `new`, how many
        `changed`, how many are the `same`, and how many are `gone` (on the hub, not in the rows). With
        `apply` false nothing is written and the counts are what it would take. Raises `ReadOnlyError` on a
        standby."""
        have = self.everybody()
        wanted = {row.phone: row for row in rows}
        new = [row for phone, row in wanted.items() if phone not in have]
        changed = [row for phone, row in wanted.items() if phone in have and have[phone] != row]
        gone = [phone for phone in have if phone not in wanted]
        if apply and (new or changed or gone):
            self._write([*new, *changed], gone, at_ms)
        return {
            "new": len(new),
            "changed": len(changed),
            "same": len(wanted) - len(new) - len(changed),
            "gone": len(gone),
        }


class PgCustomersBefore(CustomersBefore):
    """The same calls, in PostgreSQL, so the list is there after a restart and on the hub that takes over."""

    def __init__(self, dsn: str) -> None:
        super().__init__()

        self._pool = db.pool(dsn)
        self._read: tuple[Any, dict[str, Before]] | None = None  # the list as it was last read whole

    def close(self) -> None:
        self._pool.close()

    def of(self, phone: str) -> Before | None:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                row = conn.execute(
                    "SELECT name, email, address, orders, first_day, last_day FROM customer_before WHERE phone = %s",
                    (phone,),
                ).fetchone()
        except errors.UndefinedTable:
            return None  # a standby whose primary has not been updated yet
        return None if row is None else Before(phone, row[0], row[1], row[2], int(row[3]), row[4], row[5])

    def count(self) -> int:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                row = conn.execute("SELECT count(*) FROM customer_before").fetchone()
        except errors.UndefinedTable:
            return 0
        return int(row[0]) if row else 0

    def everybody(self) -> dict[str, Before]:
        """The whole list. It is some thousands of rows that change when a sheet is loaded and at no other
        time, and the guest list reads all of them each time it is opened: what was read is kept while the
        table says it is as it was (how many rows, when the newest was loaded, and all their moments
        added up), whichever program loaded it."""
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                stands = conn.execute("SELECT count(*), max(loaded_ms), sum(loaded_ms) FROM customer_before").fetchone()
                with self._lock:
                    if self._read is not None and self._read[0] == stands:
                        return dict(self._read[1])
                rows = conn.execute(
                    "SELECT phone, name, email, address, orders, first_day, last_day FROM customer_before"
                ).fetchall()
        except errors.UndefinedTable:
            return {}
        everybody = {str(r[0]): Before(str(r[0]), r[1], r[2], r[3], int(r[4]), r[5], r[6]) for r in rows}
        with self._lock:
            self._read = (stands, everybody)
        return dict(everybody)

    def _write(self, put: Sequence[Before], gone: Sequence[str], at_ms: int) -> None:
        """One transaction: the list is the old one or the new one, never half of each."""
        from psycopg import errors

        def write() -> None:
            with self._pool.connection() as conn, conn.transaction():
                if gone:
                    conn.execute("DELETE FROM customer_before WHERE phone = ANY(%s)", (list(gone),))
                with conn.cursor() as cursor:
                    cursor.executemany(
                        """
                        INSERT INTO customer_before
                            (phone, name, email, address, orders, first_day, last_day, loaded_ms)
                        VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                        ON CONFLICT (phone) DO UPDATE
                            SET name = EXCLUDED.name, email = EXCLUDED.email, address = EXCLUDED.address,
                                orders = EXCLUDED.orders, first_day = EXCLUDED.first_day,
                                last_day = EXCLUDED.last_day, loaded_ms = EXCLUDED.loaded_ms
                        """,
                        [(r.phone, r.name, r.email, r.address, r.orders, r.first_day, r.last_day, at_ms) for r in put],
                    )

        try:
            try:
                write()
            except errors.UndefinedTable:
                # this database was a standby when the program started. It says so itself if it still is
                # one (nothing is raised for that): heard here, or the write is tried again for nothing
                if not migrations.migrate(self._pool).current:
                    raise ReadOnlyError("this database is a standby") from None
                write()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err


def default_before() -> CustomersBefore:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    return PgCustomersBefore(dsn) if dsn else CustomersBefore()


# ------------------------------------------------------------------------------------- at the hub's terminal


def _many(count: int, one: str, more: str | None = None) -> str:
    return f"{count:,} {one if count == 1 else more or one + 's'}"


def load(
    sheet: Sheet, before: CustomersBefore, notes: CustomerNotes, *, apply: bool, at_ms: int
) -> tuple[dict[str, int], dict[str, int]]:
    """Puts the hub's list in step with the sheet and its notes where the numbers have none of their own
    (`apply` false: only counts what that would take). The counts of the list (`CustomersBefore.replace`)
    and of the notes (`CustomerNotes.fill`)."""
    listed = before.replace(sheet.rows, at_ms=at_ms, apply=apply)
    noted = notes.fill(sheet.notes, by=BY, at_ms=at_ms, apply=apply)
    return listed, noted


def told(sheet: Sheet, listed: Mapping[str, int], noted: Mapping[str, int], *, apply: bool) -> str:
    """What the terminal says of a sheet that was loaded, or would be. Counts only: no name, no number."""
    lines = [f"The sheet: {_many(sheet.lines, 'row')}, {_many(len(sheet.rows), 'customer')} with a phone number."]
    if sheet.left_out:
        why = ", ".join(f"{count:,} with {reason}" for reason, count in sorted(sheet.left_out.items()))
        lines.append(f"Left out: {why}.")
    if sheet.cards:
        lines.append(
            f"Not kept: {_many(sheet.cards, 'text')} that {'looks' if sheet.cards == 1 else 'look'} like a "
            "payment card number. The hub keeps no card numbers; take them out of the sheet too."
        )
    done = (
        f"{'Added' if apply else 'Would add'} {listed['new']:,}, "
        f"{'changed' if apply else 'change'} {listed['changed']:,}, "
        f"{'took off' if apply else 'take off'} {listed['gone']:,} "
        f"(no longer in the sheet); {listed['same']:,} already as the sheet has them."
    )
    lines.append(done)
    if sheet.notes or noted["gone"]:
        gone = (
            f"; {noted['gone']:,} of an earlier sheet {'taken off' if apply else 'would be taken off'}"
            if noted["gone"]
            else ""
        )
        lines.append(
            f"Notes: {len(sheet.notes):,} in the sheet. {noted['written']:,} "
            f"{'written' if apply else 'would be written'}; {noted['same']:,} already there; "
            f"{noted['kept']:,} left alone, where somebody wrote the customer's note in the POS{gone}."
        )
    if apply:
        lines.append("Done. A call from one of these numbers, or the number typed on an order, now shows the customer.")
    else:
        lines.append("Nothing was changed. To do it, run the same line again with --apply at its end.")
    return "\n".join(lines)


NONE_YET = "No customers from before this POS are on this hub. To load a list: hubctl customers import <file>"
STANDBY = "This hub is the standby: its database takes no writes. Run this on the hub in charge. Nothing was changed."


def main(
    argv: Sequence[str] | None = None,
    *,
    stdin: TextIO | None = None,
    out: TextIO | None = None,
    before: CustomersBefore | None = None,
    notes: CustomerNotes | None = None,
) -> int:
    """What `hubctl customers` runs inside the API's container. The stores are the hub's own unless they
    are handed in (a test's)."""
    args = list(sys.argv[1:] if argv is None else argv)
    if stdin is None and isinstance(sys.stdin, io.TextIOWrapper):
        # the sheet is UTF-8 whatever this program's own surroundings say, with or without a spreadsheet's mark
        sys.stdin.reconfigure(encoding="utf-8-sig", errors="strict")
    stdin, out = stdin or sys.stdin, out or sys.stdout
    what = args[0] if args else "status"
    more = args[1:]
    if what not in ("import", "status", "forget") or (more and (what != "import" or more != ["--apply"])):
        print("usage: python -m pos.customers_before import [--apply] | status | forget", file=sys.stderr)
        return 2
    mine = [default_before() if before is None else None, default_notes() if notes is None else None]
    before = before if before is not None else mine[0]
    notes = notes if notes is not None else mine[1]
    assert before is not None and notes is not None
    try:
        return _run(what, more == ["--apply"], before, notes, stdin, out)
    except ReadOnlyError:
        print(STANDBY, file=sys.stderr)
        return 1
    finally:
        for store in mine:  # what this program opened of the database, it lets go of
            close = getattr(store, "close", None)
            if close is not None:
                close()


def _run(what: str, apply: bool, before: CustomersBefore, notes: CustomerNotes, stdin: TextIO, out: TextIO) -> int:
    if what == "status":
        count = before.count()
        are = "is" if count == 1 else "are"
        print(f"{_many(count, 'customer')} from before this POS {are} on this hub." if count else NONE_YET, file=out)
        return 0
    now_ms = int(time.time() * 1000)
    if what == "forget":
        listed = before.replace([], at_ms=now_ms)
        noted = notes.fill({}, by=BY, at_ms=now_ms)
        print(
            f"Took off {_many(listed['gone'], 'customer')} from before this POS, and "
            f"{_many(noted['gone'], 'note')} that came with them. The orders taken here stay, and so does "
            "every note somebody wrote or changed in the POS.",
            file=out,
        )
        return 0
    try:
        sheet = read_sheet(stdin)
    except (ValueError, csv.Error, UnicodeError) as err:
        print(f"The sheet could not be read: {err}. Nothing was changed.", file=sys.stderr)
        return 1
    if not sheet.rows:
        # an empty or a wrong file must not empty the hub's list: taking it off is `forget`
        print("The sheet has no row with a phone number. Nothing was changed.", file=sys.stderr)
        return 1
    listed, noted = load(sheet, before, notes, apply=apply, at_ms=now_ms)
    print(told(sheet, listed, noted, apply=apply), file=out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
