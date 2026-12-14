"""The old POS's day file read straight from its own folder, on a hub that runs on the same computer.

The old POS now runs as DOSBox-X stations on a Linux box, every station on one shared folder (`pos-cdrive`,
the old server's C: drive). When the hub runs on that box too, no relay PC and no cable are needed: this
reads the day's file in `WELLGIN` itself and keeps the same mirror and `status.json` the cable's end keeps
(`pos.oldpos.cable`), so the watch (`pos.oldpos.watch`) and the API take it as they take the cable's.

**It never writes to the old POS's folder.** The folder is mounted read-only into the container that runs
this, and the file is opened read-only and closed again at once. It takes no lock of any kind. The stations'
record locks and sharing modes are the host's advisory locks (DOSBox-X `share=true`), which a reader that
takes none neither waits for nor holds up: a station saving an order never waits for this. The stations'
other files (`UTIL`, where a stray file can print; `B<n>`, the held orders) are never opened.

**A record caught while a station writes it.** Nothing stops a station from writing while the file is read.
So the file is read twice, one read after the other, and a record is taken into the mirror only when both
reads give the same bytes. One that differs is read again at the next look. The reader then checks it too
(its dishes add up to its subtotal, its number is its place) and leaves out a record that does not.

**Light on a busy box.** A look asks the file its size and time and reads nothing when they have not changed.
It reads the whole file (2 MB at most, from the page cache) when they have, and every `SWEEP` seconds in case
a write ever left them as they were. The folder's listing, to see which day's file is the newest, is read
every `LIST_SECONDS`.

**The day's file** is the newest one named by a date (`121326`), as the stations name it: the first station
started on a new day makes the new file, and until then the old day goes on. A name dated more than a day
ahead of the hub's clock is not taken.

**The old POS's menu** (`MENU.DAT`, the words for its modifiers) is copied into the mirror's directory
whenever it changes in the folder, so it never has to be given by hand.

**The customers' remarks.** The old POS's order form has two remark lines, which it keeps with the customer
(`CUSTOMER.DAT`, by phone number) and not in the order. So for the phone numbers on the day's orders, and
for no other customer, the remark lines are looked up there and written beside the mirror (`remarks.json`),
where the watch reads them. The customer file is read like the day's file: read only, no lock, a part at a
time, only when its size or time changed or an order brought a new number, and a customer's record is taken
only when a second read of it says the same. Nothing else of it is copied: no name, no address, no number
that is not on an order of the day.

`python -m pos.oldpos.folder /source --dir /oldpos` runs it.
"""

from __future__ import annotations

import argparse
import binascii
import json
import logging
import os
import sys
import time
from collections.abc import Callable
from datetime import date, timedelta
from pathlib import Path

from .cable import STATUS
from .reader import (
    CUSTOMER_RECORD,
    CUSTOMERS,
    PHONE_DIGITS,
    RECORD,
    customer_phone,
    customer_remarks,
    order_phone,
)
from .watch import MENU, REMARKS, day_of

log = logging.getLogger("pos.oldpos.folder")

LOOK_SECONDS = 1.0
SWEEP = 30.0
"""Seconds after which the whole file is read again, whether its size and time changed or not."""
LIST_SECONDS = 10.0
"""Seconds between readings of the folder's listing (for a new day's file)."""
MOST_RECORDS = 3000
CUSTOMERS_AT_ONCE = 2048
"""How many of the customer file's records are read at a time (1 MB): the container is a small one."""
MOST_CUSTOMERS = 400_000
"""The most records of the customer file that are looked through (200 MB); the restaurant's has 10,000."""


def newest_day(names: list[str], today: date) -> str | None:
    """The day's file among the folder's names: the newest date, and none more than a day ahead of today."""
    best: tuple[str, str] | None = None
    for name in names:
        day = day_of(name)
        if day is None or date.fromisoformat(day) > today + timedelta(days=1):
            continue
        if best is None or day > best[0]:
            best = (day, name)
    return best[1] if best else None


class Folder:
    """The old POS's folder (`source`, read only) mirrored into `directory`, with a status the watch reads."""

    def __init__(self, source: Path, directory: Path, *, now: Callable[[], float] = time.time) -> None:
        self.source = source
        self.directory = directory
        self._now = now
        self.name: str | None = None
        self.records = 0
        self.held: dict[int, int] = {}  # record -> crc32 of what the mirror holds for it
        self.unsettled: set[int] = set()  # records the last two reads disagreed on
        self.whole: int | None = None
        self.whole_at: float | None = None
        self.heard_at: float | None = None
        self.orders_in = 0
        self.unsettled_reads = 0
        self._stat: tuple[int, int] | None = None
        self._read_at = 0.0
        self._listed_at = -LIST_SECONDS
        self._menu_stat: tuple[int, int] | None = None
        self._problem: str | None = None
        self._phones: dict[int, str] = {}  # record -> the phone number on the order the mirror holds there
        self._customers_stat: tuple[int, int] | None = None
        self._remarks_for: frozenset[str] | None = None  # the numbers the remarks were last looked up for
        self._remarks: dict[str, list[str]] | None = None  # what remarks.json says; None before it is written

    def step(self) -> None:
        """One look at the folder: what changed goes into the mirror, and the status is written."""
        now = self._now()
        try:
            self._look(now)
            self.heard_at = now
            self._say(None)
        except OSError as err:
            # the folder is away (not mounted, not readable): the status stops saying it was heard, and after a
            # minute `hubctl oldpos status` says so
            self._say(f"the old POS's folder could not be read ({err})")
        self._write_status(now)

    def _look(self, now: float) -> None:
        if now - self._listed_at >= LIST_SECONDS or self.name is None:
            self._listed_at = now
            name = newest_day(os.listdir(self.source), date.fromtimestamp(now))
            if name != self.name and name is not None:
                self._open(name)
            self._copy_menu()
            self._copy_remarks()  # a remark typed for a customer whose order is already here
        if self.name is None:
            return
        stat = os.stat(self.source / self.name)
        size_time = (stat.st_mtime_ns, stat.st_size)
        if size_time == self._stat and not self.unsettled and now - self._read_at < SWEEP:
            return
        self._mirror(size_time, now)
        self._copy_remarks()  # an order with a number not seen yet today

    def _mirror(self, size_time: tuple[int, int], now: float) -> None:
        """The day's file read twice, and every record both reads agree on written into the mirror."""
        assert self.name is not None
        first = self._read(self.name)
        second = self._read(self.name)
        self._stat, self._read_at = size_time, now
        records = min(len(first), len(second)) // RECORD
        unsettled: set[int] = set()
        fd = os.open(self.directory / self.name, os.O_WRONLY | os.O_CREAT, 0o640)
        try:
            for place in range(1, min(records, MOST_RECORDS)):
                at = slice(place * RECORD, (place + 1) * RECORD)
                one, two = first[at], second[at]
                if one != two:
                    unsettled.add(place)
                    continue
                crc = binascii.crc32(one)
                if self.held.get(place) == crc:
                    continue
                os.pwrite(fd, one, place * RECORD)
                self.held[place] = crc
                self._phones[place] = order_phone(one)
                self.orders_in += 1
        finally:
            os.close(fd)
        if unsettled:
            self.unsettled_reads += 1
        self.unsettled = unsettled
        self.records = records
        if not unsettled:
            # the mirror is the whole file as it stood at this look
            self.whole, self.whole_at = records, now

    def _read(self, name: str) -> bytes:
        """The whole file, read only, and closed again at once. No lock is asked for and none is held."""
        with open(self.source / name, "rb", buffering=0) as file:
            data: bytes = file.read(MOST_RECORDS * RECORD)
        return data

    def _open(self, name: str) -> None:
        self.directory.mkdir(parents=True, exist_ok=True)
        self.name = name
        self.held, self.unsettled = {}, set()
        self._phones, self._remarks_for = {}, None
        self.records, self.whole, self.whole_at = 0, None, None
        self._stat, self._read_at = None, 0.0
        log.info("old POS: the day's file is %s", name)

    def _copy_menu(self) -> None:
        """The old POS's MENU.DAT into the mirror's directory, when it changed: read twice to the same bytes."""
        path = self.source / MENU
        try:
            stat = path.stat()
        except FileNotFoundError:
            return
        size_time = (stat.st_mtime_ns, stat.st_size)
        if size_time == self._menu_stat:
            return
        one, two = path.read_bytes(), path.read_bytes()
        if one != two or not one:
            return  # being written: the next listing tries again
        tmp = self.directory / (MENU + ".new")
        tmp.write_bytes(one)
        os.replace(tmp, self.directory / MENU)
        self._menu_stat = size_time
        log.info("old POS: its MENU.DAT was copied (%d bytes)", len(one))

    def _copy_remarks(self) -> None:
        """The remark lines the old POS keeps about the customers of the day's orders, written beside the
        mirror by phone number, when the customer file or the day's numbers changed. A customer's record
        caught while a station writes it (two reads differ) is looked up again at the next listing."""
        wanted = frozenset(phone for phone in self._phones.values() if phone)
        path = self.source / CUSTOMERS
        try:
            stat = path.stat()
        except FileNotFoundError:
            return
        size_time = (stat.st_mtime_ns, stat.st_size)
        if size_time == self._customers_stat and wanted == self._remarks_for:
            return
        found: dict[str, list[str]] = {}
        settled = True
        digits = {phone.encode() for phone in wanted}  # as the file begins a record: the number's digits
        if wanted:
            fd = os.open(path, os.O_RDONLY)
            try:
                for first in range(0, MOST_CUSTOMERS, CUSTOMERS_AT_ONCE):
                    part = os.pread(fd, CUSTOMERS_AT_ONCE * CUSTOMER_RECORD, first * CUSTOMER_RECORD)
                    for at in range(0, len(part) - CUSTOMER_RECORD + 1, CUSTOMER_RECORD):
                        if part[at : at + PHONE_DIGITS] not in digits:
                            continue  # (nearly all of them: this is all that is done for another customer)
                        record = part[at : at + CUSTOMER_RECORD]
                        phone = customer_phone(record)
                        if phone not in wanted:
                            continue
                        if os.pread(fd, CUSTOMER_RECORD, first * CUSTOMER_RECORD + at) != record:
                            settled = False  # being written
                        elif lines := customer_remarks(record):
                            found[phone] = list(lines)
                    if len(part) < CUSTOMERS_AT_ONCE * CUSTOMER_RECORD:
                        break
            finally:
                os.close(fd)
        if settled:
            self._customers_stat, self._remarks_for = size_time, wanted
        elif self._remarks is not None:
            # what could not be read stays as it was known; the rest is as it now is
            found = {**{phone: lines for phone, lines in self._remarks.items() if phone in wanted}, **found}
        if found == self._remarks:
            return
        tmp = self.directory / (REMARKS + ".new")
        tmp.write_text(json.dumps({"by_phone": found}))
        os.replace(tmp, self.directory / REMARKS)
        self._remarks = found

    def _say(self, problem: str | None) -> None:
        if problem != self._problem and problem is not None:
            log.error("old POS: %s", problem)
        elif problem is None and self._problem is not None:
            log.warning("old POS: its folder is read again")
        self._problem = problem

    def status(self) -> dict[str, object]:
        return {
            "source": "folder",
            "file": self.name,
            "records": self.records,
            "held": len(self.held),
            "settled": not self.unsettled,
            "whole": self.whole,
            "whole_at": self.whole_at,
            "heard_at": self.heard_at,
            "orders_in": self.orders_in,
            "problem": self._problem,
            "relay_busy": self.unsettled_reads,
            "relay_late": 0,
        }

    def _write_status(self, now: float) -> None:
        try:
            self.directory.mkdir(parents=True, exist_ok=True)
            tmp = self.directory / (STATUS + ".tmp")
            tmp.write_text(json.dumps({**self.status(), "at": now}))
            os.replace(tmp, self.directory / STATUS)
        except OSError as err:
            log.warning("old POS: the status could not be written (%s)", err)


def run(source: Path, directory: Path, every: float = LOOK_SECONDS) -> None:
    folder = Folder(source, directory)
    log.info("old POS: reading its orders from %s into %s", source, directory)
    while True:
        folder.step()
        time.sleep(every)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="python -m pos.oldpos.folder", description=__doc__.split("\n")[0])
    parser.add_argument("source", type=Path, help="the old POS's WELLGIN folder, mounted read-only")
    parser.add_argument("--dir", type=Path, required=True, help="the mirror's directory (/oldpos)")
    parser.add_argument("--every", type=float, default=LOOK_SECONDS)
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    try:
        run(args.source, args.dir, args.every)
    except KeyboardInterrupt:
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main())


__all__ = ["LIST_SECONDS", "SWEEP", "Folder", "main", "newest_day"]
