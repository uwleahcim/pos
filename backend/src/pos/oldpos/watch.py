"""What changed in the mirror of the old POS's file since the hub last looked.

The cable's end (`pos.oldpos.cable`) keeps the mirror of the day's file and a `status.json` beside it. `Watch`
looks at the two and gives the orders that are new or changed, read by `pos.oldpos.reader`. Whoever puts them
on the POS says so order by order (`taken`): one that could not be stored is given again at the next look.

**Nothing is taken from a record that cannot be trusted.** A record caught half written waits for the relay
to send it whole. The mirror is read only as far as the relay says the file goes: the cable never makes the
mirror shorter, so what lies past that is an earlier day's or an earlier length's.

**A day's file that got shorter stops the day.** The old POS never shortens a day's file by itself. Its
repair tool does (`FH.EXE` closes up the empty orders and renumbers the rest), and after that the numbers
the hub knows the day's checks by are other orders'. So the watch stops taking that day and says so. The stop
is written down (`<day>.stopped`) and holds through a restart, until somebody deletes that file. Then the
day is taken up as it now is: the checks are made to say what the renumbered orders say, and what differs
prints.

**A bridge that begins in the middle of a day prints nothing old.** When nothing is kept about the bridge
(it was never on, or it was switched off: `hubctl oldpos off` forgets), the day's file may hold a whole day
of orders the kitchen had long ago from the old POS's own printers. So the watch first waits until the relay
has sent the whole file as it now is (the cable's end says when the two last agreed on that, and how long
the file was then), and the orders the file held at that moment are given as `quiet`: whoever puts them on
the POS makes no ticket for them. Each is quiet once. What is rung after that moment, and a dish added later
to one of those orders, is given as any other. (A dish added to one of them between that moment and the
look that follows it, a second or two, goes with the quiet ones.) A new day's file that a running bridge
meets is not a beginning: all of it prints.

**The old POS's own menu.** The modifiers on an order are codes (`07`), and their words (BRN RICE) are in the
old POS's `MENU.DAT`. A copy of it has to be in the mirror's directory. Without one nothing is taken, and the
status says why.

Nothing here knows the API: `look` reads files and gives orders. `python -m pos.oldpos.watch /oldpos` says
how the bridge stands, in words (`hubctl oldpos status`).
"""

from __future__ import annotations

import argparse
import binascii
import json
import logging
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass, replace
from datetime import date
from pathlib import Path
from typing import Any

from .cable import STATUS
from .place import OldOrder
from .reader import RECORD, OldMenu, order_phone, read_menu, read_order

log = logging.getLogger("pos.oldpos.watch")

MENU = "MENU.DAT"
KEPT = "watch.json"
"""What is kept through a restart: the day's file, how long it was at its longest, and the orders that are
still to go on quietly. That the file is there at all says the bridge has begun."""
REMARKS = "remarks.json"
"""The remark lines the old POS keeps about the customers of the day's orders, by phone number
(`{"by_phone": {"7815550142": ["NUT ALLERGY", "SIDE DOOR"]}}`): written beside the mirror by
`pos.oldpos.folder`, which can read the old POS's customer file. Not there on the cable, which brings the
day's file alone."""
LIVE_SECONDS = 10.0
"""A beginning goes by a status no older than this: the cable's end runs and the relay was just heard."""
SILENT_SECONDS = 60.0
"""The relay says hello every 2 seconds. A minute without one is a relay that is off or a cable that is out."""


@dataclass(frozen=True)
class Look:
    """What one look found. `day` is the business day of the file (YYYY-MM-DD), None when there is nothing
    to read. `waiting` are the records that changed and cannot be read yet. `quiet` are the numbers of the
    orders among `orders` that the file held when the bridge began: they go on without a ticket."""

    day: str | None = None
    orders: tuple[OldOrder, ...] = ()
    waiting: tuple[int, ...] = ()
    quiet: frozenset[str] = frozenset()


def day_of(name: str) -> str | None:
    """The business day of a file named as the old POS names it: `042326` is 2026-04-23."""
    if len(name) != 6 or not (name.isascii() and name.isdigit()):
        return None
    try:
        return date(2000 + int(name[4:6]), int(name[0:2]), int(name[2:4])).isoformat()
    except ValueError:
        return None


class Watch:
    def __init__(self, directory: Path, *, now: Callable[[], float] = time.time) -> None:
        self.directory = directory
        self._now = now
        self.name: str | None = None
        self.problem: str | None = None  # no_menu | shorter: why nothing is taken; None when all is well
        self.waiting: tuple[int, ...] = ()
        self.taken_orders = 0
        self.beginning = False  # nothing is kept: the relay is waited for, and what the file holds goes on quietly
        self.began_with: int | None = None  # the orders the day's file held when the bridge began on it
        self._quiet: set[int] = set()  # the records of those that are still to be taken, quietly
        self._most = 0  # records the day's file had at its longest
        self._seen: dict[int, int] = {}  # record -> crc of it as it was last taken
        self._read: dict[int, int] = {}  # record -> crc of it as the last look read it
        self._stat: tuple[int, int] | None = None
        self._open = False  # something of the last look is still to be taken
        self._menu: OldMenu | None = None
        self._menu_stat: tuple[int, int] | None = None
        self._remarks: dict[str, tuple[str, ...]] = {}
        self._remarks_stat: tuple[int, int] | None = None
        self._relay: dict[str, Any] = {}

    def look(self) -> Look:
        """The orders that are new or changed since they were last taken. Cheap when nothing changed: two
        files are asked their size and time."""
        relay = self._status()
        self._relay = relay
        name = relay.get("file")
        day = day_of(name) if isinstance(name, str) else None
        if name is None or day is None:
            return Look()
        if name != self.name:
            self._begin(name)
        menu = self._old_menu()
        if menu is None:
            self.problem = "no_menu"
            return Look()
        if (self.directory / f"{name}.stopped").exists():
            self.problem = "shorter"
            return Look()
        self.problem = None
        records = relay.get("records")
        if not isinstance(records, int) or records < 1:
            return Look(day)  # the relay sees no file just now: nothing is known, and nothing is done
        if self.beginning:
            whole = self._whole(relay)
            if whole is None:
                return Look(day)  # the relay is still sending the day as it stands
            self.beginning = False
            self._quiet = set(range(1, whole))
            self.began_with = whole - 1
            self._most = max(records, whole)
            self._keep()
            if self._quiet:
                log.warning(
                    "old POS: the bridge begins on %s with %d orders already rung. They go on without tickets; "
                    "what is rung from now on prints.",
                    name,
                    len(self._quiet),
                )
        if records < self._most:
            self._stop(name, records)
            return Look()
        if records > self._most:
            self._most = records
            self._keep()
        try:
            stat = (self.directory / name).stat()
        except OSError:
            return Look(day)
        now = (stat.st_mtime_ns, stat.st_size)
        if self._customers_remarks():
            self._stat = None  # a remark changed: the orders of that customer are given again
        if now == self._stat and not self._open:
            return Look(day)
        try:
            data = (self.directory / name).read_bytes()
        except OSError:
            return Look(day)
        orders: list[OldOrder] = []
        waiting: list[int] = []
        self._read = {}
        for place in range(1, min(records, len(data) // RECORD)):
            record = data[place * RECORD : (place + 1) * RECORD]
            # what is taken of an order is its record and what the old POS says about its customer
            remarks = self._remarks.get(order_phone(record), ())
            crc = binascii.crc32("\n".join(remarks).encode(), binascii.crc32(record))
            if self._seen.get(place) == crc:
                continue
            if not any(record):
                continue  # not sent yet: the mirror has a gap where the relay has not been
            order = read_order(record, place, menu, by_subtotal=relay.get("source") != "folder")
            if order is None:
                waiting.append(place)
                continue
            self._read[place] = crc
            orders.append(replace(order, remarks=remarks) if remarks else order)
        self._stat = now
        self._open = bool(orders or waiting)
        self.waiting = tuple(waiting)
        quiet = frozenset(order.number for order in orders if int(order.number) in self._quiet)
        return Look(day, tuple(orders), tuple(waiting), quiet)

    def taken(self, number: str) -> None:
        """The order the last look gave under this number is on the POS as it was read: it is not given
        again until its record changes."""
        place = int(number)
        if place in self._read:
            self._seen[place] = self._read.pop(place)
            self.taken_orders += 1
            if place in self._quiet:
                self._quiet.discard(place)  # quiet once: what changes in it from now on prints
                self._keep()
        if not self._read and not self.waiting:
            self._open = False

    def status(self) -> dict[str, Any]:
        """How the bridge stands, for the hub's status and `hubctl`."""
        heard = self._relay.get("heard_at")
        silent = not isinstance(heard, (int, float)) or self._now() - heard > SILENT_SECONDS
        return {
            "file": self.name,
            "day": day_of(self.name) if self.name else None,
            "problem": self.problem,
            "relay_silent": silent,
            "heard_at": heard if isinstance(heard, (int, float)) else None,
            "records": self._most,
            "beginning": self.beginning,
            "began_with": self.began_with,
            "taken": self.taken_orders,
            "waiting": list(self.waiting),
            "relay_busy": self._relay.get("relay_busy", 0),
            "relay_late": self._relay.get("relay_late", 0),
        }

    # --- what is kept ---------------------------------------------------------------------------

    def _status(self) -> dict[str, Any]:
        try:
            said = json.loads((self.directory / STATUS).read_text())
        except (OSError, ValueError):
            return {}
        return said if isinstance(said, dict) else {}

    def _begin(self, name: str) -> None:
        """Another day's file than the last look's (or the first look): nothing of it is taken yet. What is
        kept of it is read back: how long it was at its longest, so that a file that got shorter while the
        hub was off shows, and which of its orders are still to go on quietly. Nothing kept at all is a
        bridge that begins here. Another day's file kept is a new day on a bridge that runs."""
        self.name = name
        self._seen, self._read, self._stat, self._open = {}, {}, None, False
        self.waiting = ()
        self._most = 0
        self._quiet, self.began_with = set(), None
        kept = kept_in(self.directory)
        self.beginning = kept is None
        if kept is not None and kept.get("file") == name and isinstance(kept.get("most"), int):
            self._most = kept["most"]
            quiet = kept.get("quiet")
            self._quiet = {place for place in quiet if isinstance(place, int)} if isinstance(quiet, list) else set()
            self.began_with = kept["began"] if isinstance(kept.get("began"), int) else None

    def _whole(self, relay: dict[str, Any]) -> int | None:
        """How many records the file had when the two ends last agreed that the mirror was all of it
        (`whole` in the cable's status: the relay said the hub held every order, and the hub did). None
        when they have not agreed just now: a status left by an earlier run of the cable's end is old, and
        a cable's end that has just started holds nothing until the relay has sent the file again. An order
        rung after that hello is past that length, and is not one of the quiet ones."""
        whole, agreed, at = relay.get("whole"), relay.get("whole_at"), relay.get("at")
        if not isinstance(whole, int) or whole < 1:
            return None
        now = self._now()
        fresh = all(isinstance(when, (int, float)) and now - when <= LIVE_SECONDS for when in (agreed, at))
        return whole if fresh else None

    def _keep(self) -> None:
        try:
            tmp = self.directory / (KEPT + ".tmp")
            kept = {"file": self.name, "most": self._most, "quiet": sorted(self._quiet), "began": self.began_with}
            tmp.write_text(json.dumps(kept))
            tmp.replace(self.directory / KEPT)
        except OSError as err:
            log.warning("old POS: where the day stands could not be written down (%s)", err)

    def _stop(self, name: str, records: int) -> None:
        self.problem = "shorter"
        log.error(
            "old POS: the day's file %s went from %d records to %d. Its orders were renumbered: nothing more "
            "of this day is taken. Delete %s to take it again.",
            name,
            self._most,
            records,
            self.directory / f"{name}.stopped",
        )
        try:
            (self.directory / f"{name}.stopped").write_text(f"{self._most} -> {records}\n")
        except OSError as err:
            log.warning("old POS: the stop could not be written down (%s)", err)
        self._most = records  # the length it is taken up from, if somebody says go on
        self._keep()

    def _customers_remarks(self) -> bool:
        """Reads the customers' remarks again when the folder's reader wrote them anew; whether they changed.
        None are known where the file is not there (the cable) or cannot be read."""
        path = self.directory / REMARKS
        try:
            stat = path.stat()
            now: tuple[int, int] | None = (stat.st_mtime_ns, stat.st_size)
        except OSError:
            now = None
        if now == self._remarks_stat:
            return False
        self._remarks_stat = now
        found: dict[str, tuple[str, ...]] = {}
        if now is not None:
            try:
                said = json.loads(path.read_text()).get("by_phone")
            except (OSError, ValueError, AttributeError):
                said = None
            if isinstance(said, dict):
                for phone, lines in said.items():
                    if isinstance(phone, str) and isinstance(lines, list):
                        found[phone] = tuple(str(line) for line in lines if isinstance(line, str) and line.strip())
        changed = found != self._remarks
        self._remarks = found
        return changed

    def _old_menu(self) -> OldMenu | None:
        """The old POS's own menu, read again when the copy here is replaced."""
        path = self.directory / MENU
        try:
            stat = path.stat()
            now = (stat.st_mtime_ns, stat.st_size)
            if now != self._menu_stat:
                self._menu = read_menu(path.read_bytes())
                self._menu_stat = now
        except OSError:
            self._menu, self._menu_stat = None, None
        return self._menu


def kept_in(directory: Path) -> dict[str, Any] | None:
    """What the watch keeps there, or None when it keeps nothing: the bridge has not begun."""
    try:
        kept = json.loads((directory / KEPT).read_text())
    except (OSError, ValueError):
        return None
    return kept if isinstance(kept, dict) and "file" in kept else None


def words(directory: Path, now: float) -> tuple[list[str], bool]:
    """How the bridge stands, as lines for somebody at the hub's terminal, and whether all is well. It reads
    what the cable's end and the API's watch wrote down, and asks neither."""
    try:
        relay = json.loads((directory / STATUS).read_text())
    except (OSError, ValueError):
        relay = None
    if not isinstance(relay, dict):
        return ["Nothing has come down the cable yet: no relay has been heard on this hub."], False
    out: list[str] = []
    well = True
    name = relay.get("file")
    day = day_of(name) if isinstance(name, str) else None
    heard = relay.get("heard_at")
    ago = now - heard if isinstance(heard, (int, float)) else None
    folder = relay.get("source") == "folder"
    if ago is None or ago > SILENT_SECONDS:
        well = False
        since = "never" if ago is None else f"{int(ago // 60)} min ago"
        if folder:
            why = relay.get("problem") or "is the oldpos service running?"
            out.append(f"The old POS's folder is NOT being read: last read {since} ({why}).")
        else:
            out.append(f"The relay is SILENT: last heard {since}. Is the relay PC on, and the serial cable in?")
    elif folder:
        out.append(f"The old POS's folder was read {int(ago)} s ago.")
    else:
        out.append(f"The relay was heard {int(ago)} s ago.")
    if day is None:
        out.append("The old POS has no file for today yet.")
    else:
        out.append(f"The day's file is {name} ({day}): {max(0, int(relay.get('records') or 0) - 1)} orders.")
    kept = kept_in(directory)
    if day is not None and kept is None:
        sending = "the folder is read" if folder else "the relay is sending the day"
        out.append(
            f"The bridge is beginning: {sending} as it stands ({relay.get('held', 0)} orders so far). "
            "Those go on without tickets; what is rung after that prints."
        )
    elif kept is not None and kept.get("file") == name and isinstance(kept.get("began"), int) and kept["began"] > 0:
        out.append(
            f"The bridge began on this day with {kept['began']} orders already rung: those went on without tickets."
        )
    busy, late = relay.get("relay_busy", 0), relay.get("relay_late", 0)
    if folder:
        out.append(f"{busy} reads caught a station writing an order, and took it at the next read.")
    else:
        out.append(f"The relay found the file busy {busy} times, and {late} changes only on a slow sweep.")
    if relay.get("damaged"):
        out.append(f"{relay['damaged']} frames came damaged and were sent again.")
    if not (directory / MENU).exists():
        well = False
        out.append(f"The old POS's {MENU} is NOT here, so no order is taken: hubctl oldpos menu <{MENU}>")
    if isinstance(name, str) and (directory / f"{name}.stopped").exists():
        well = False
        out.append(
            "STOPPED: the day's file got shorter, so its orders were renumbered on the old POS. Nothing more "
            "of this day is taken (docs/old-pos-orders.md). To take it up as it now is: hubctl oldpos resume"
        )
    return out, well


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="python -m pos.oldpos.watch", description=__doc__.split("\n")[0])
    parser.add_argument("directory", type=Path)
    parser.add_argument("--resume", action="store_true", help="take up a day that was stopped, as it now is")
    parser.add_argument("--forget", action="store_true", help="the bridge is off: the next time it begins anew")
    args = parser.parse_args(argv)
    if args.forget:
        # Without these the next `on` is a beginning: it waits for the relay to send the day as it then is,
        # and prints nothing of it. The mirror itself stays; the relay sends it again all the same.
        for name in (KEPT, STATUS, REMARKS):
            (args.directory / name).unlink(missing_ok=True)
        print("The bridge is forgotten: switched on again, it begins with the day as it then stands.")
        return 0
    if args.resume:
        stopped = sorted(args.directory.glob("*.stopped"))
        for path in stopped:
            path.unlink()
        print(f"{len(stopped)} stopped day(s) taken up again." if stopped else "No day is stopped.")
        return 0
    lines, well = words(args.directory, time.time())
    print("\n".join(lines))
    return 0 if well else 1


if __name__ == "__main__":
    sys.exit(main())


__all__ = [
    "KEPT",
    "LIVE_SECONDS",
    "MENU",
    "REMARKS",
    "SILENT_SECONDS",
    "Look",
    "Watch",
    "day_of",
    "kept_in",
    "words",
]
