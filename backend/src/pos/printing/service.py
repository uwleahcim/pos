"""Tickets from orders: a `fire` or a void of a sent line turns into one job per kitchen printer, delivered
by the hub or a relay.

Printers are the location's setting (`settings/printers`, a manager's screen in the app): each one serves
one kitchen station or several (wok1, fryer, bar, takeout, ...), speaks ESC/POS or StarPRNT (set, or as the
printer was found to speak when the setting says `auto`) and names the printers that take its tickets when
it fails, in order. `POS_PRINTERS` (name=host[:port][/dialect], e.g.
`kitchen=172.19.1.162/escpos,bar=172.19.1.14/star`) seeds a hub whose setting is still empty.

Routing: a line prints at the printer serving its station; a printer serving several stations prints their
lines on one ticket, headed with every station's name, or, when it is set to (`tickets: each`), on a ticket
for each station, the stations a manager grouped sharing one (`Printer.sets`); the first printer also takes
every station that has no printer, so nothing fired is ever left unprinted. A to-go order (counter, phone,
online, delivery, catering) prints whole at the takeout station's printer too, for the bag to be packed and
checked. A station's ticket leaves off the choices the menu hides from it (`Group.hidden_at`: the cooks do
not read the rice or the soup a dish comes with); the dish prints there all the same, and the bag's ticket
reads what the takeout station reads.

A screen can be told to print no ticket at some stations (`ticket_skips`, a manager's setting): what is sent
or voided from it prints nothing there, because the person ringing it in is the one who makes it (the bar's
own screen and the bar printer). The rest of the order prints where it always does.

A guest's bill (`pos.printing.bill`) is no kitchen ticket and is not routed by station: it prints where it
is asked for (`bill_printer`), on the same queue, with the same fallbacks.

An order sent ahead of its time (tonight at seven, Saturday's catering) prints nothing when it is sent:
the hub keeps which dishes wait (`pos.printing.held`, in the database, so a restart loses nothing) and
makes the ticket when the time comes, from the order as it stands then (`release_due`).

A hub writes jobs straight to the printers (`POS_PRINT_DIRECT=1`, the default), each printer's one at a
time and in the order they were queued (`pos.printing.jobs.Lines`); the cloud cannot reach a LAN printer, so
it runs with `POS_PRINT_DIRECT=0` and leaves jobs for a terminal relay to claim. Either way the job store is
the queue; the printing itself is done and retried in the background and never holds up the order call.

Every paper queued is written in the print log (`pos.printing.log`) with what became of it, and can be
printed again from there, headed REPRINT (`PrintService.reprint`).
"""

from __future__ import annotations

import itertools
import logging
import os
import threading
import uuid
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import replace
from datetime import datetime
from decimal import Decimal
from typing import Any

from .. import localtime
from ..orders.bag import FIELD as BAG
from ..orders.bag import bag_lines, bag_of
from ..orders.bags import FIELD as BAG_NAMES
from ..orders.bags import bag_names, bag_words, bags_of
from ..orders.closed import over
from ..restaurant import Restaurant
from ..sync.hlc import wall_clock_ms
from ..sync.oplog import Line, Op, OrderState, in_words, is_delivery, replay, whole_number
from .bill import Bill
from .day import DayPaper, render_day
from .escpos import find_font
from .held import Held, HeldTickets, Part
from .jobs import LINES_END, JobStore, Lines, PrintJob, send_raw
from .labels import BagLabels
from .layouts import match_profile, render_paper_with_profile, standard_elements
from .log import DAY_MS, KEEP_DAYS, Event, Print, PrintLog
from .pack import PackSheet
from .prep import PrepPaper, render_prep
from .printers import Printer
from .reading import (
    LATE_AFTER_MS,
    SOON_MS,
    Takes,
    allergies_told,
    allergy_lines,
    allergy_words,
    bag_changes,
    bag_money,
    bags_moved,
    bags_on_paper,
    bags_said,
    is_to_go,
    kitchen_changes,
    lead_delay,
    local_of,
    money_words,
    online_store,
    order_note,
    starts_ms,
    tab_changes,
    table_changes,
    taken_offline,
    ticket_for,
    ticket_lines,
)
from .script import Script, carried, pages, play, reprinted
from .seat_moves import onto_an_allergy
from .ticket import SCRIPT, Money, Ticket, bag_tickets, builder

log = logging.getLogger(__name__)

_UNREAD = object()
"""Not looked up yet (in `PrintService.send`: the money of each bag's check)."""

UNDRAWN = (ValueError, TypeError, LookupError, ArithmeticError, AttributeError, RuntimeError, OSError, MemoryError)
"""What drawing a paper with a saved layout has raised or can: Pillow refuses a shape with a `ValueError`
(the audit of 2026-12-10, fourth pass: a row past the edge of its box). `PrintService._drawn` prints the
paper with the standard fields instead."""


BAGS_SETTLE_MS = 15_000
"""How long the hub waits after the bags of a sent order last changed before it prints the slip that says
them: dishes are moved from bag to bag one at a time, and the takeout station gets one slip for all of it."""


def printers_from_env(value: str | None = None) -> list[Printer]:
    raw = os.environ.get("POS_PRINTERS", "") if value is None else value
    return [Printer.parse(spec) for spec in raw.split(",") if spec.strip()]


Paper = Ticket | Bill | DayPaper | PackSheet | PrepPaper | BagLabels
"""What a printer can be handed: a kitchen ticket, a guest's bill, the day's report, an order's pack sheet,
a day's prep list or the labels of an order's bags."""


def _called(order_no: int | None, customer: str) -> str:
    """A to-go order as it is called at the shelf: "#45 Wu"."""
    number = f"#{order_no}" if order_no is not None else ""
    return " ".join(part for part in (number, " ".join(customer.split())) if part)


def describe(paper: Paper) -> dict[str, str]:
    """What the print log says a paper is: its `sort` (ticket, bill, day or prices, pack, prep, labels), for
    a ticket its `kind`, what it is for in a few words (`title`: "Table 12", "#45 Wu", "Tab Sam"), the stations
    a ticket is headed with (`head`) and its order."""
    if isinstance(paper, Ticket):
        if paper.kind == "notice":
            title = paper.words[0] if paper.words else ""
        elif paper.tab:
            title = f"Tab {paper.customer}".strip()
        elif paper.table:
            title = f"Table {paper.table}"
        else:
            title = _called(paper.order_no, paper.customer) or "No table"
        if paper.one_bag is not None and paper.lines:
            # one bag's own ticket: the log says which, since the order has a ticket for each
            bag = paper.lines[0].seat
            title = f"{title}, {bag_words(bag, dict(paper.bags or ())) if bag else 'any bag'}"
        return {"sort": "ticket", "kind": paper.kind, "title": title, "head": paper.station, "order_id": paper.order_id}
    if isinstance(paper, Bill):
        title = paper.where or paper.detail
        if paper.where and paper.detail:
            # a bag's check has what the bag is called in brackets already: "Order #42, Bag 2 (Office)"
            title = f"{paper.where}, {paper.detail}" if "(" in paper.detail else f"{paper.where} ({paper.detail})"
        return {"sort": "bill", "title": title, "order_id": paper.order_id}
    if isinstance(paper, DayPaper):
        return {"sort": paper.sort, "title": paper.day}
    if isinstance(paper, PackSheet):
        return {"sort": "pack", "title": _called(paper.order_no, paper.customer), "order_id": paper.order_id}
    if isinstance(paper, PrepPaper):
        return {"sort": "prep", "title": str(paper.prep.get("day") or "")}
    title = " ".join(part for part in (_called(paper.order_no, paper.customer), f"{paper.bags} bags") if part)
    return {"sort": "labels", "title": title, "order_id": paper.order_id}


class NoSuchPrint(LookupError):
    """The print log has no print by that id: it was never there, or it is older than the log keeps."""


class NoPrinter(LookupError):
    """There is no printer to print it again at: the one it was made for is gone, or the one asked for is."""

    def __init__(self, asked: str) -> None:
        super().__init__(asked)
        self.asked = asked


class PrintService:
    def __init__(
        self,
        printers: list[Printer] | Callable[[], list[Printer]],
        *,
        store: JobStore | None = None,
        direct: bool = True,
        send: Callable[[str, bytes], None] = send_raw,
        font: str | None = None,
        dots: int = 576,
        now: Callable[[], int] = wall_clock_ms,
        late_after_ms: int = LATE_AFTER_MS,
        held: HeldTickets | None = None,
        log: PrintLog | None = None,
    ) -> None:
        self._printers = printers
        self.store = store or JobStore()
        self.store.watch = self._happened
        self.log = log if log is not None else PrintLog()
        """Every paper queued, with what became of it (`pos.printing.log`): kept in the database on a hub."""
        self.on_log: Callable[[], None] | None = None
        """Called when the print log has something new to show (a print, or how one ended): the API tells
        the screens that have it open."""
        # The last failure written of a job, and when. Read and changed under `_writing` (the papers are
        # handed over on a thread for each printer, and each tells what became of its own); a job's entry
        # goes when it prints, and whatever is left of jobs that no longer wait is swept once a minute.
        self._written: dict[str, tuple[str, int]] = {}
        self._writing = threading.Lock()
        self._swept = 0
        # the last time a step of the loop that fails was written down, for each way it failed
        self._complained: dict[tuple[str, str], int] = {}
        self._stopping = threading.Event()
        self._retrying: threading.Thread | None = None
        self._starting = threading.Lock()  # held to start the loop and to stop it: one loop, and one to stop
        self._pruned = 0  # when the log was last cleared of old prints (the hub's clock, ms)
        self.held = held if held is not None else HeldTickets()
        """What waits of the orders sent ahead of their time (`pos.printing.held`): kept in the database on a
        hub, so their tickets print when the time comes whatever happened to the hub in between."""
        self._holding = threading.Lock()  # one at a time decides what waits and what prints of an order
        self.direct = direct
        self._send = send
        self.lines = Lines(self.store, lambda printer, data: self._send(printer, data))
        """A hub's delivery: a line for each printer, handed one paper at a time (`pos.printing.jobs`)."""
        self._font = font or find_font()
        self._dots = dots
        self._now = now
        self._late_after_ms = late_after_ms
        self._tickets = itertools.count(1)
        self._lock = threading.Lock()
        # order -> when its BAGS CHANGED slip prints, its key, and what the paper said of the bags before
        self._bags_due: dict[str, tuple[int, str, dict[str, tuple[int | None, str]]]] = {}
        self.course_names: Callable[[], Mapping[str, str]] | None = None
        """Course id -> name as the manager set it (the API wires the coursing setting in); a ticket prints
        the name, or the id of a course that is no longer on the list."""
        self.station_names: Callable[[], Mapping[str, str]] | None = None
        """Station code -> name as the menu has it (`wok1` -> `Wok 1`), for the head of the ticket."""
        self.bar_stations: Callable[[], Iterable[str]] | None = None
        """The stations that are the bar's, by code: where the menu's drinks are made (the API works it out
        from the menu). The print log lists a ticket made there under the bar's, every other under the
        kitchen's (`places`). Until it is wired in, every station is the kitchen's."""
        self.takeout_station: Callable[[], str | None] = lambda: None
        """The station a to-go order prints whole at, besides its lines' own stations; None for none."""
        self.bag_stations: Callable[[], Iterable[str]] = lambda: ()
        """The stations that print a ticket for each bag of a to-go order rung into bags, as the takeout
        station does: a station that packs several dishes together itself (a sushi bar's tray) must know
        which go in which bag. None until the API wires the location's setting in."""
        self.allergen_names: Callable[[], Mapping[str, str]] = dict
        """Allergen code -> name as the menu has it (`peanut` -> `Peanuts`), for the allergies on a ticket; a
        code the menu does not name prints as it is."""
        self.ticket_words: Callable[[], Mapping[str, Any]] = dict
        """What a ticket says about the other tickets of the same send (the `tickets` setting): `numbered` for
        "Ticket 2 of 3", `also_at` for "Also at: Wok 2, Sushi Bar"; and `paid`, for PAID or NOT PAID on the
        takeout counter's copy of a to-go order. None of them until the API wires the setting in."""
        self.check_of: Callable[[OrderState], Mapping[str, Any]] | None = None
        """An order's check as the hub reckons it (`total`, `paid`, `due`, `unpriced`), for the takeout
        counter's PAID or NOT PAID. The API wires it in; without it no ticket speaks of money."""
        self.skips: Callable[[str], frozenset[str]] = lambda device: frozenset()
        """The stations a screen prints no ticket at, by its device name (the `ticket_skips` setting): what is
        sent or voided from it prints nothing there. None for any screen until the API wires the setting in."""
        self.bill_place: Callable[[], str | None] = lambda: None
        """The printer the location's bills print at, by id (the `bill` setting); None when the location has
        not said, and for a printer that is no longer there."""
        self.state_of: Callable[[str], OrderState | None] | None = None
        """An order as the log has it now, by id (the API wires the store in): what a ticket that waited for
        its time is made from. Without it nothing that waits is released."""
        self.layouts: Callable[[], Mapping[str, Any]] = dict
        """The location's customizable paper profiles and logos (`print_layouts` setting)."""
        self.location_name: Callable[[], str] = lambda: ""
        """The restaurant's name, for `{location}` on customized papers."""
        self.place: Callable[[], Restaurant | None] = lambda: None
        """What the restaurant says of itself besides (`pos.restaurant`: address, phone, fax, email, website,
        hours), for `{restaurant_phone}` and the like on customized papers."""

    @classmethod
    def from_env(cls) -> PrintService:
        return cls(printers_from_env(), direct=os.environ.get("POS_PRINT_DIRECT", "1") != "0")

    @property
    def printers(self) -> list[Printer]:
        """The printers as they stand now: the setting is read each time, so a save takes effect at once."""
        return list(self._printers() if callable(self._printers) else self._printers)

    @printers.setter
    def printers(self, printers: list[Printer] | Callable[[], list[Printer]]) -> None:
        self._printers = printers

    def printer(self, name: str) -> Printer | None:
        """By id, else the first printer on the station of that name."""
        return self._named(self.printers, name)

    @staticmethod
    def _named(printers: list[Printer], name: str) -> Printer | None:
        by_id = next((p for p in printers if p.id == name), None)
        return by_id or next((p for p in printers if name in p.stations), None)

    def bill_printer(self, asked: str | None = None, *, location: bool = True) -> Printer | None:
        """Where a guest's bill prints: the printer asked for (a screen that keeps its own, the one beside
        it), else the location's, else the takeout station's (the counter, where people pay), else the first
        printer. A printer that is no longer there is passed over, so a bill is never refused for a stale
        choice; None only when the location has no printer at all. `location=False` leaves the location's own
        choice out (a manager trying another before saving it)."""
        printers = self.printers
        for name in (asked, self.bill_place() if location else None, self.takeout_station()):
            found = self._named(printers, name) if name else None
            if found is not None:
                return found
        return printers[0] if printers else None

    def pack_printer(self, asked: str | None = None) -> Printer | None:
        """Where an order's pack sheet prints: the printer asked for, else the takeout station's (where the
        bag is packed), else where the location's bills print. None only when the location has no printer."""
        printers = self.printers
        for name in (asked, self.takeout_station()):
            found = self._named(printers, name) if name else None
            if found is not None:
                return found
        return self.bill_printer()

    def station_name(self, code: str) -> str:
        names = self.station_names() if self.station_names is not None else {}
        return names.get(code) or code

    def places(self, stations: Iterable[str | None]) -> tuple[str, ...]:
        """Where a ticket for these stations is made, as the print log has it: `bar` when one of them is the
        bar's (`bar_stations`), `kitchen` when one is not, both for a ticket with dishes of each. A ticket
        of no station at all is the kitchen's."""
        try:
            bar = frozenset(self.bar_stations()) if self.bar_stations is not None else frozenset()
        except Exception:  # noqa: BLE001 - the log files the ticket under the kitchen; the paper is not held up
            bar = frozenset()
        codes = list(stations)
        at_bar = any(code in bar for code in codes)
        in_kitchen = not codes or any(code not in bar for code in codes)
        return tuple(place for place, there in (("kitchen", in_kitchen), ("bar", at_bar)) if there)

    def head(self, printer: Printer, stations: Sequence[str] = ()) -> str:
        """What heads the printer's tickets: its station's name, or every one's when it serves several
        ("Wok 1 + Wok 2"; past three, "Wok 1 + 3 more"). `stations` names the ones of one ticket, for a
        printer that prints a ticket a station (`Takes.named`)."""
        names = [self.station_name(code) for code in stations or printer.stations]
        return " + ".join(names) if len(names) <= 3 else f"{names[0]} + {len(names) - 1} more"

    def _at(self) -> datetime:
        """Now, as a paper says it: the hub's own clock (`now`), read on the restaurant's."""
        return datetime.fromtimestamp(self._now() / 1000, localtime.zone())

    @staticmethod
    def _job_id(key: str, printer: Printer, takes: Takes) -> str:
        """The id of the job for one ticket of a send: by its printer, and by the first station it is headed
        with when the printer prints a ticket a station, since two jobs with one id are one job."""
        return f"{key}:{printer.id}:{takes.named[0]}" if takes.named else f"{key}:{printer.id}"

    def on_ops(self, ops_of: Callable[[str], list[Op]], ops: list[Op]) -> list[PrintJob]:
        """Called after operations are stored. Each order's tickets come from comparing the order before and
        after this batch, so a fire prints only lines not sent yet, a void of a sent line prints at once,
        and a change (void plus a new line plus a fire, sent together) prints as one ticket. A batch taken
        while no backend answered prints headed "late", with the time the operator took it, and not at all
        for a check that was closed on an earlier day (`pos.orders.closed.over`).

        An allergy told, changed or taken off after dishes went to the kitchen prints a ticket of its own at
        every station that has some of them, headed ALLERGY and listing those dishes: the tickets the cooks
        are working from were printed without it.

        A screen told to print no ticket at some stations (`skips`) sends and voids without one there. The
        ALLERGY notice and the MOVED slip print at every station all the same, whoever's screen they come from.

        Food on its way that changes table (the check moved, or its dishes went onto a check at another
        table) prints a slip headed MOVED at every station that has some of it, with the table on the cooks'
        tickets and the table it goes to now (`table_changes`; the location's `tickets.moved` turns it off).
        A dish that moves to another seat of its table prints nothing, except where that seat has an allergy:
        its station gets the ALLERGY notice for it (`pos.printing.seat_moves`).
        A bar tab that sits down is the same: the slip says whose tab the drinks were made for and the table
        they go to now (`tab_changes`).

        What goes in the bag of a to-go order (`pos.orders.bag`) is on the takeout station's ticket. When the
        answer changes after the order went to the kitchen, that station gets a slip headed BAG with the
        answer as it stands (`bag_slip`).

        A to-go order can leave in several bags (`pos.orders.bags`): the takeout station's ticket lists its
        dishes under a bar for each. When a dish the kitchen has changes bags, or a bag changes names, that
        station gets a slip headed BAGS CHANGED with those dishes by bag as they stand (`bags_slip`); the
        cooks get nothing, since they make the dish the same. A station the location lists as one that packs
        dishes together itself (`bag_stations`, a sushi bar) prints a ticket for each bag as the takeout
        station does, with its own dishes, and gets the slip when one of them changes bags. The slip prints once
        the bags have not changed for `BAGS_SETTLE_MS` (`release_due`), one for however many dishes were moved.

        An order sent ahead of its time prints nothing here: its dishes are put on hold (`_hold`) and print
        as one ticket a station when the time comes (`release_due`), with the allergies, the money and the bag
        as they stand then. A dish taken off while it waits was never on paper, so no void prints for it."""
        if not self.printers:
            return []
        jobs: list[PrintJob] = []
        by_order: dict[str, list[Op]] = {}
        for op in ops:
            by_order.setdefault(op.order_id, []).append(op)
        for order_id, batch in by_order.items():
            new = {op.op_id for op in batch}
            everything = ops_of(order_id)
            before = replay([op for op in everything if op.op_id not in new], order_id)
            after = replay(everything, order_id)
            now = self._now()
            if over(after, now):
                continue  # closed on an earlier day: whoever it was for has gone home
            sent, voided = kitchen_changes(before, after)
            waiting: frozenset[str] = frozenset()  # the dishes still on hold after this batch
            out: frozenset[str] = frozenset()  # the dishes that were on hold and print with this batch
            if is_to_go(after):
                key = next((op for op in batch if op.kind == "fire"), batch[0])
                released, waiting, out, sent, voided = self._hold(after, sent, voided, key=key, now=now)
                jobs.extend(released)
            printed = bool(sent) or bool(out)  # a ticket of this batch says the order as it stands now
            if sent or voided:
                key = next((op for op in batch if op.kind in ("fire", "void_line")), batch[0])
                late = taken_offline(batch, now, self._late_after_ms)
                skip = self.skips(key.device)
                jobs.extend(self.send(after, sent, voided, key=key.op_id, late=late, skip=skip))
            if printed:
                carried = {line.line_id for line in sent} | out
                skips = self.skips(next((op for op in batch if op.kind == "fire"), batch[0]).device)
                jobs.extend(self._pack_with(after, carried, key=f"{batch[0].op_id}:pack", skip=skips))
            if allergies_told(before) != allergies_told(after):
                gone = {line.line_id for line in sent} | out
                had = [
                    line
                    for line in after.ordered_lines()
                    if line.active
                    and line.fired_at is not None
                    and line.line_id not in gone
                    and line.line_id not in waiting  # not on paper yet: its ticket will say it
                ]
                if had:
                    key = next(op for op in batch if op.kind == "allergy")
                    late = taken_offline(batch, self._now(), self._late_after_ms)
                    jobs.extend(self.send(after, had, [], key=key.op_id, late=late, kind="allergy"))
            elif moved_on := onto_an_allergy(before, after, now):
                # a dish being cooked for one guest is another's now, who has an allergy: its cook is told
                key = next(op for op in batch if op.kind == "set_line" and "seat" in op.data)
                late = taken_offline(batch, now, self._late_after_ms)
                jobs.extend(self.send(after, moved_on, [], key=f"{key.op_id}:seat", late=late, kind="allergy"))
            bag = self.bag(after)
            if bag is not None and bag != self.bag(before) and not printed:
                # The answer changed and no ticket of this batch carries it. With dishes already at the
                # kitchen, the bag is being packed from a ticket that says otherwise.
                on_paper = (
                    line.active and line.fired_at is not None and line.line_id not in waiting
                    for line in after.lines.values()
                )
                if any(on_paper):
                    key = next(op for op in batch if op.kind in ("create", "set_field") and BAG in op.data)
                    jobs.extend(self.bag_slip(after, key=f"{key.op_id}:bag"))
            if bag_changes(before, after, waiting):
                # A dish the kitchen has changed bags, or its bag changed names: the bags are being packed
                # from a ticket that says otherwise. The cooks hear nothing: they make it the same (but for a
                # station that packs by bag itself, `bag_stations`, when the dish is its own). The slip
                # waits until the bags have stood still a moment, so moving five dishes prints one
                key = next(
                    op
                    for op in batch
                    if op.kind == "set_line" or (op.kind in ("create", "set_field") and BAG_NAMES in op.data)
                )
                if self.state_of is None:  # nothing to read the order from later: it prints now
                    moved = bags_moved(bags_said(before, waiting), bags_said(after, waiting))
                    jobs.extend(self.bags_slip(after, key=f"{key.op_id}:bags", waiting=waiting, moved=moved))
                else:
                    with self._lock:
                        # what the paper said before the first of the changes that wait: bags put back as
                        # they were before the slip is due print nothing
                        said = bags_said(before, waiting)
                        pending = self._bags_due.get(order_id)
                        was = {**said, **pending[2]} if pending is not None else said
                        self._bags_due[order_id] = (now + BAGS_SETTLE_MS, key.op_id, was)
            if self.ticket_words().get("moved"):
                for was_at, lines in table_changes(before, after, self._now()):
                    slip = f"{batch[0].op_id}:moved:{was_at}"
                    jobs.extend(self.send(after, lines, [], key=slip, kind="moved", was_at=was_at))
                for name, lines in tab_changes(before, after, self._now()):
                    slip = f"{batch[0].op_id}:moved:tab:{name}"
                    jobs.extend(self.send(after, lines, [], key=slip, kind="moved", was_tab=name))
        return jobs

    def _hold(
        self, after: OrderState, sent: list[Line], voided: list[Line], *, key: Op, now: int
    ) -> tuple[list[PrintJob], frozenset[str], frozenset[str], list[Line], list[Line]]:
        """What a batch on a to-go order means for the dishes that wait for its time. While the order's time
        is still ahead, the dishes it sends are put on hold and print nothing; a dish on hold that was taken
        off is dropped quietly, since no ticket of it is on paper. Once the time has come (the clock passed
        it, or the order was moved up), everything on hold prints with this batch, as one ticket.

        Gives the jobs it queued, the dishes still on hold, the dishes those jobs carry, and what is left of
        `sent` and `voided` to print the usual way: nothing of `sent` while the order waits or when it went
        out with the held ones, and only the voids of dishes that were on paper."""
        with self._holding:
            try:
                held = self.held.get(after.order_id)
            except Exception as err:  # noqa: BLE001 - what waits cannot be read: the order call goes through
                self._complain("reading what waits of an order sent ahead", err)
                held = None
            waits = after.status != "void" and lead_delay(after, now) > 0
            if held is None and not (waits and sent):
                return [], frozenset(), frozenset(), sent, voided
            was = held.lines if held is not None else frozenset()
            off = {line.line_id for line in voided if line.line_id in was}
            parts = list(held.without(off).parts) if held is not None else []
            if sent:
                skip = tuple(sorted(self.skips(key.device)))
                parts.append(Part(key.op_id, tuple(line.line_id for line in sent), skip))
            now_held = Held(after.order_id, starts_ms(after) or now, tuple(parts))
            voided = [line for line in voided if line.line_id not in was]
            if waits:
                try:
                    if now_held != held:
                        self.held.put(now_held)
                    return [], now_held.lines, frozenset(), [], voided
                except Exception as err:  # noqa: BLE001 - what waits could not be written down
                    # A ticket that prints early is on paper, with its day on it; one that was never written
                    # down would be lost. So it prints now, and from here on it is an order the kitchen has.
                    self._complain("writing down what waits of an order sent ahead (its ticket prints now)", err)
            jobs = self._print_held(now_held, after) if after.status != "void" else []
            try:
                self.held.drop(after.order_id)
            except Exception as err:  # noqa: BLE001 - still written down: it prints again at its time
                self._complain("crossing off what waited of an order sent ahead (it may print twice)", err)
            return jobs, frozenset(), now_held.lines, [], voided

    def _print_held(self, held: Held, state: OrderState) -> list[PrintJob]:
        """The tickets of dishes that waited for their time, from the order as it stands: the dishes still on
        it, one ticket a station. Dishes sent from a screen that prints no ticket at some station go on a
        ticket of their own, which leaves that station out as theirs would have."""
        by_skip: dict[tuple[str, ...], tuple[str, set[str]]] = {}
        for part in held.parts:
            by_skip.setdefault(part.skip, (part.key, set()))[1].update(part.lines)
        jobs: list[PrintJob] = []
        for skip, (key, ids) in by_skip.items():
            # the kitchen sees every one of them for the first time: none is a change to a ticket it has
            lines = [
                replace(line, modified_after_fire=False)
                for line in state.ordered_lines()
                if line.line_id in ids and line.active and line.fired_at
            ]
            if lines:
                jobs.extend(self.send(state, lines, [], key=key, skip=frozenset(skip)))
        return jobs

    def adopt(self, orders: Iterable[OrderState]) -> list[str]:
        """Puts on hold the sent dishes of orders whose time is still ahead and of which nothing is written
        down: what a hub does as it starts with a list of what waits that was only just begun
        (`HeldTickets.fresh`). Before hubs kept that list in the database, such an order's tickets waited in
        the hub's memory, and the restart that brought this in lost them. An order that has something on hold
        is left as it is. Gives the orders it took on."""
        now = self._now()
        taken = []
        for state in orders:
            if not is_to_go(state) or state.status == "void" or lead_delay(state, now) <= 0:
                continue
            with self._holding:
                if self.held.get(state.order_id) is not None:
                    continue
                lines = tuple(
                    line.line_id
                    for line in state.ordered_lines()
                    if line.active and line.fired_at is not None and not line.arrived_sent
                )
                if lines:
                    part = Part(f"held:{state.order_id}", lines)
                    self.held.put(Held(state.order_id, starts_ms(state) or now, (part,)))
                    taken.append(state.order_id)
        return taken

    def release_due(self) -> list[PrintJob]:
        """Prints the tickets of the orders sent ahead whose time has come: each from the order as the log has
        it now. The hub's loop calls it every few seconds (`start_retrying`), and so does a relay asking for
        work, so a ticket that was due while the hub was off prints as soon as it is back. An order voided
        whole prints nothing; one that was closed prints all the same, since closing a check does not cancel
        the food. An order whose time was moved since it was put on hold waits for the new one.

        It also prints the slips that say an order's bags changed after it was sent, once they have stood
        still for a moment (`_bags_settled`)."""
        if self.state_of is None or not self.printers:
            return []
        now = self._now()
        jobs: list[PrintJob] = self._bags_settled(now)
        for due in self.held.due(now + SOON_MS):
            with self._holding:
                held = self.held.get(due.order_id)  # as it stands now: a batch may have changed it meanwhile
                state = self.state_of(due.order_id) if held is not None else None
                if held is None or state is None:
                    continue
                if state.status == "void":
                    self.held.drop(held.order_id)
                elif lead_delay(state, now) > 0:
                    self.held.put(replace(held, start_ms=starts_ms(state) or now))
                else:
                    tickets = self._print_held(held, state)
                    jobs.extend(tickets)
                    if tickets:
                        # a sheet for the packer too, unless every screen that sent it prints nothing there
                        skips = frozenset.intersection(*(frozenset(part.skip) for part in held.parts))
                        key = f"{held.parts[0].key}:pack"
                        jobs.extend(self._pack_with(state, held.lines, key=key, skip=skips))
                    self.held.drop(held.order_id)
        return jobs

    def _bags_settled(self, now: int) -> list[PrintJob]:
        """The BAGS CHANGED slips of the orders whose bags changed after they were sent and have stood still
        since (`BAGS_SETTLE_MS`): each from the order as the log has it now. An order voided, handed over or
        gone out with its driver in the meantime gets none: nobody is packing it."""
        with self._lock:
            due = [(order_id, key, was) for order_id, (at, key, was) in self._bags_due.items() if at <= now]
            for order_id, _, _ in due:
                del self._bags_due[order_id]
        jobs: list[PrintJob] = []
        for order_id, key, was in due:
            state = self.state_of(order_id) if self.state_of is not None else None
            if state is None or state.status == "void" or state.fields.get("stage") in ("out", "picked_up"):
                continue
            try:
                held = self.held.get(order_id)
            except Exception:  # noqa: BLE001 - what waits cannot be read: the slip lists every sent dish
                held = None
            waiting = held.lines if held is not None else frozenset()
            moved = bags_moved(was, bags_said(state, waiting))
            if moved:  # not when they were put back as they were
                jobs.extend(self.bags_slip(state, key=f"{key}:bags", waiting=waiting, moved=moved))
        return jobs

    def not_yet(self) -> Callable[[OrderState], frozenset[str]]:
        """For a station's screen (`pos.printing.screen`): given an order, its sent dishes that are not in the
        kitchen yet, because the order was sent ahead of its time and its tickets still wait. That is what is
        on hold, read once for all the orders. A location with no printer puts nothing on hold, so there the
        clock alone says: every sent dish of an order whose time is still ahead."""
        if self.printers:
            try:
                held = {waits.order_id: waits.lines for waits in self.held.all()}
            except Exception:  # noqa: BLE001 - what waits cannot be read: the screen shows the dish early
                held = {}
            return lambda state: held.get(state.order_id, frozenset())
        now = self._now()

        def by_the_clock(state: OrderState) -> frozenset[str]:
            if not is_to_go(state) or lead_delay(state, now) <= 0:
                return frozenset()
            return frozenset(line.line_id for line in state.lines.values() if line.fired_at is not None)

        return by_the_clock

    def pack_sheet(self, state: OrderState) -> PackSheet | None:
        """The pack sheet of a to-go order as the log has it now (`pos.printing.pack`): every dish on it, in
        the words the takeout station's ticket uses, the ones nobody sent apart; who it is for and when, what
        its event needs, the allergies, the money and what else goes in the bag. None for a table's order and
        for an order with no dish on it."""
        lines = [line for line in state.ordered_lines() if line.active]
        if not is_to_go(state) or not lines:
            return None
        names = self.allergen_names()
        by_seat = {told["seat"]: allergy_words(told, names) for told in state.allergy_list() if told.get("seat")}
        reads = Takes(whole=self.takeout_station() or "")  # every dish, with the choices the packer reads
        sent = [line for line in lines if line.fired_at is not None or line.arrived_sent]
        unsent = [line for line in lines if line.fired_at is None and not line.arrived_sent]
        fields = state.fields
        guests = fields.get("event_guests")
        total, subtotal = self.totals_of(state)
        return PackSheet(
            order_id=state.order_id,
            lines=tuple(ticket_lines(sent, reads, void=False, allergies=by_seat)),
            unsent=tuple(ticket_lines(unsent, reads, void=False, allergies=by_seat)),
            count=sum(line.qty for line in lines),
            order_no=whole_number(fields, "order_no"),
            customer=in_words(fields, "customer_name"),
            phone=" ".join(in_words(fields, "phone").split()),
            channel=in_words(fields, "channel"),
            promised=local_of(fields.get("promised_at")),
            guests=guests if isinstance(guests, int) and not isinstance(guests, bool) and guests > 0 else None,
            handover=in_words(fields, "handover"),
            address=" ".join(in_words(fields, "address").split()),
            note=" ".join(in_words(fields, "event_note").split()),
            said=order_note(state),
            allergies=allergy_lines(state, names),
            money=self.money(state),
            bag=self.bag(state),
            at=self._at(),
            store=online_store(state)[0],
            test=online_store(state)[1],
            bags=bags_on_paper(state),
            total=total,
            subtotal=subtotal,
        )

    def print_pack(
        self, state: OrderState, *, asked: str | None = None, job_id: str | None = None
    ) -> tuple[PrintJob, Printer] | None:
        """Prints the order's pack sheet where pack sheets print (`pack_printer`), and says where. None when
        there is nothing to print it from, or nothing to print it on."""
        sheet = self.pack_sheet(state)
        printer = self.pack_printer(asked) if sheet is not None else None
        if sheet is None or printer is None:
            return None
        return self.queue(sheet, printer, job_id=job_id), printer

    def bag_labels(self, state: OrderState, bags: int) -> BagLabels | None:
        """The labels for the bags of a to-go order (`pos.printing.labels`), `bags` of them: the number and
        the name its ticket is headed with, that it is a delivery, and when it is due. None for a table's
        order and for an order with no dish on it: there is nothing to bag. Where the order's dishes were
        put in bags (`pos.orders.bags`) and a label is asked for each of them, a label says what its bag is
        called."""
        if not is_to_go(state) or not any(line.active for line in state.lines.values()):
            return None
        fields = state.fields
        held = bags_of(state)
        each = bool(held) and bags == held[-1]  # a label for each bag the dishes were put in
        total, subtotal = self.totals_of(state)
        return BagLabels(
            order_id=state.order_id,
            bags=bags,
            order_no=whole_number(fields, "order_no"),
            customer=" ".join(in_words(fields, "customer_name").split()),
            delivery=is_delivery(fields),
            promised=local_of(fields.get("promised_at")),
            at=self._at(),
            names=tuple(sorted(bag_names(fields).items())) if each else (),
            address=" ".join(in_words(fields, "address").split()) if is_delivery(fields) else "",
            phone=" ".join(in_words(fields, "phone").split()),
            total=total,
            subtotal=subtotal,
        )

    def print_labels(
        self, state: OrderState, bags: int, *, asked: str | None = None, job_id: str | None = None
    ) -> tuple[PrintJob, Printer] | None:
        """Prints a label for each of the order's `bags` where to-go orders are packed (`pack_printer`), as
        one job, and says where. None when there is nothing to label, or nothing to print on."""
        labels = self.bag_labels(state, bags)
        printer = self.pack_printer(asked) if labels is not None else None
        if labels is None or printer is None:
            return None
        return self.queue(labels, printer, job_id=job_id), printer

    def _pack_with(
        self, state: OrderState, carried: Iterable[str], *, key: str, skip: frozenset[str] = frozenset()
    ) -> list[PrintJob]:
        """The pack sheet that comes with a catering order's tickets, the first time dishes of it reach paper
        (`carried`: the dishes going out now): none when some dish was on paper before, so dishes added later
        print their tickets and no second sheet (anyone can print one again, with the order as it stands).
        The location's `tickets.pack` turns it off; a screen that prints no ticket at the takeout station
        (`skip`) gets no sheet there either."""
        if str(state.fields.get("channel") or "") != "catering" or state.status == "void":
            return []
        if not self.ticket_words().get("pack"):
            return []
        takeout = self.takeout_station()
        if takeout is not None and takeout in skip:
            return []
        now = set(carried)
        if any(line.active and line.fired_at is not None and line.line_id not in now for line in state.lines.values()):
            return []
        made = self.print_pack(state, job_id=key)
        return [made[0]] if made is not None else []

    def send(
        self,
        state: OrderState,
        sent: list[Line],
        voided: list[Line],
        *,
        key: str,
        late: datetime | None = None,
        kind: str | None = None,
        was_at: str = "",
        was_tab: str | None = None,
        skip: frozenset[str] = frozenset(),
    ) -> list[PrintJob]:
        """One ticket per printer that has lines in this change, or one per station (or group of stations) of
        a printer set to print them apart (`Printer.sets`). `skip` is the stations the screen that sent
        it prints no ticket at: their lines are on nobody's ticket but the bag's, and such a station is neither
        counted nor named on the other tickets, since no ticket of it is on its way. The takeout station's
        copy of a to-go order also says where the money stands (`money`) and what else goes in the bag
        (`bag`).
        `kind` is `allergy` for the notice that follows dishes already sent, which lists them again, and
        `moved` for the slip that says they now go to another table than `was_at`, the one they were sent for
        (or than the bar, when they were sent for the tab called `was_tab`).

        When the change has more than one station cooking, each ticket can say so (the `tickets` setting):
        "Ticket 2 of 3" numbers the tickets that have something to cook, in the order the printers stand, and
        "Also at: Wok 2, Sushi Bar" names the stations cooking the rest. The takeout counter packs and does not
        cook: its ticket is not numbered and it is not named on the cooks', but it reads where the food is
        coming from like any other."""
        with self._lock:
            ticket_no = next(self._tickets)
        printers = self.printers
        printed_at = self._at()  # by the hub's clock, like the times it reckons by
        courses = self.course_names() if self.course_names is not None else {}
        allergens = self.allergen_names()
        words = self.ticket_words() if kind is None else {}  # a notice is no send: nothing new is cooking
        money = self.money(state) if kind is None else None
        total, subtotal = self.totals_of(state) if kind is None else ("", "")
        bag = self.bag(state) if kind is None else None
        made: list[tuple[Printer, Takes, Ticket, tuple[str, ...], bool]] = []
        cooked_at = [k.get("station") for line in (*voided, *sent) for k in (line.priced or {}).get("kitchen") or ()]
        to_go = is_to_go(state)
        for printer, routes in self.routing(printers, to_go=to_go, skip=skip, cooked=cooked_at):
            ticket = ticket_for(
                state,
                sent,
                voided,
                station=self.head(printer, routes.named),
                ticket_no=ticket_no,
                routes=routes,
                late=late,
                allergens=allergens,
                kind=kind,
                was_at=was_at,
                was_tab=was_tab,
            )
            if ticket is None:
                continue
            ticket = replace(ticket, at=printed_at, total=total, subtotal=subtotal)
            if ticket.course is not None and ticket.course in courses:
                ticket = replace(ticket, course=courses[ticket.course])
            # The copy the bags are packed from, and the ticket of a station that packs dishes together itself
            # (`bag_stations`): their dishes stand under a bar for each bag.
            by_bags = routes.whole is not None or (to_go and self.packs_by_bag(routes, [*voided, *sent]))
            if by_bags:
                ticket = replace(ticket, by_bag=True)
            if routes.whole is not None and kind is None:
                # the copy that goes in the bag: where the money stands, and what else the customer wants in it
                ticket = replace(ticket, money=money, bag=bag)
            made.append((printer, routes, ticket, self.cooking(printer, routes, [*voided, *sent]), by_bags))
        cooks = sum(1 for _, _, _, cooked, _ in made if cooked)
        jobs, nth = [], 0
        own: Any = _UNREAD  # each bag's own money, read once and only for an order that prints a ticket a bag
        for printer, routes, ticket, cooked, by_bags in made:
            nth += bool(cooked)
            if words.get("numbered") and cooked and cooks > 1:
                ticket = replace(ticket, part=(nth, cooks))
            if words.get("also_at"):
                others = dict.fromkeys(name for _, _, _, there, _ in made for name in there if name not in cooked)
                ticket = replace(ticket, also_at=tuple(others))
            made_at = self.made_at(printer, routes, [*voided, *sent])
            job_id = self._job_id(key, printer, routes)
            # A to-go order in several bags: the copy the bags are packed from is a ticket for each bag, a
            # paper of its own that goes with its bag, and so is the ticket of a station that packs dishes
            # together itself. (A notice lists the dishes again on one paper.)
            papers = bag_tickets(ticket) if by_bags and kind is None else [ticket]
            for one in papers:
                if one.one_bag is None:
                    jobs.append(self.queue(one, printer, job_id=job_id, printers=printers, stations=made_at))
                    continue
                its_bag = one.lines[0].seat or None
                if routes.whole is not None:  # the money is said where the bag is handed over, and only there
                    if own is _UNREAD:
                        own = self.bags_money(state) if money is not None else None
                    one = replace(one, money=bag_money(money, own, its_bag))
                else:
                    # A cook's ticket cut by bag counts its bags under the bar ("Ticket 1 of 2, one for each
                    # bag"): the count of stations cooking ("Ticket 2 of 3") would be a second count on one
                    # paper, read as the same. It still names the other stations ("Also at").
                    one = replace(one, part=None)
                mine = f"{job_id}:bag{its_bag or 0}"
                jobs.append(self.queue(one, printer, job_id=mine, printers=printers, stations=made_at))
        return jobs

    def packs_by_bag(self, takes: Takes, lines: Iterable[Line]) -> bool:
        """Whether a ticket that takes these lines is one a station packs bags from itself: one of the dishes
        it lists is made, on this ticket, at a station the location says prints a ticket for each bag
        (`bag_stations`). A ticket for several stations (a group, or a printer that prints one for all) is such
        a ticket as soon as one of them has a dish on it."""
        stations = frozenset(self.bag_stations())
        if not stations:
            return False
        return any(
            k.get("station") in stations and takes.cooks(k.get("station"))
            for line in lines
            for k in (line.priced or {}).get("kitchen") or ()
        )

    def bags_money(self, state: OrderState) -> dict[int, Money] | None:
        """What each bag's own ticket says about the money when the order is paid a check a bag (a split "by
        seat", `pos.orders.split`: a to-go dish's seat is its bag): that bag's check, paid or what it still
        owes. None while the order is paid as one, which is what its tickets say then (`bag_money`)."""
        if self.check_of is None or not is_to_go(state):
            return None
        check = self.check_of(state)
        if (check.get("split") or {}).get("by") != "seat":
            return None
        own: dict[int, Money] = {}
        for part in check.get("checks") or ():
            words = money_words({**part, "unpriced": check.get("unpriced")})
            if words is not None and isinstance(part.get("check"), int):
                own[part["check"]] = words
        return own

    def bag(self, state: OrderState) -> tuple[str, ...] | None:
        """What the takeout counter's ticket for this order says goes in the bag besides the food, a line a
        choice; empty when the customer wanted nothing; None for a table's order and while nobody was asked."""
        answer = bag_of(state.fields) if is_to_go(state) else None
        return None if answer is None else bag_lines(answer)

    def bag_slip(self, state: OrderState, *, key: str) -> list[PrintJob]:
        """The slip the takeout station gets when what goes in the bag changes after the order was sent: the
        order as its ticket was headed, no dishes, and the answer as it stands now. The ticket the bag is
        packed from was printed with the old one."""
        printers = self.printers
        jobs = []
        for printer, routes in self.routing(printers, to_go=True):
            if routes.whole is None:
                continue
            with self._lock:
                ticket_no = next(self._tickets)
            head = self.head(printer, routes.named)
            ticket = ticket_for(state, [], station=head, ticket_no=ticket_no, kind="bag")
            if ticket is None:
                continue
            ticket = replace(ticket, bag=self.bag(state), allergies=())  # the dishes' business, not the bag's
            job_id = self._job_id(key, printer, routes)
            jobs.append(self.queue(ticket, printer, job_id=job_id, printers=printers, stations=routes.named or None))
        return jobs

    def bags_slip(
        self,
        state: OrderState,
        *,
        key: str,
        waiting: frozenset[str] = frozenset(),
        moved: frozenset[str] = frozenset(),
    ) -> list[PrintJob]:
        """The slip the takeout station gets when the bags of a to-go order change after it was sent: the
        order as its ticket was headed, and every dish the kitchen has under the bag it goes in now, with what
        each bag is called. The ticket the bags are packed from was printed with the old ones. `waiting` is
        the dishes sent ahead of their time whose ticket has not printed: that one will say their bags.

        A station that packs dishes together itself (`bag_stations`) printed a ticket for each bag too, so it
        gets the slip as well, with its own dishes by bag, when one of the dishes that changed (`moved`, by
        line id) is its own. The other cooks hear nothing."""
        lines = [
            replace(line, modified_after_fire=False)  # nothing about the dish changed: its bag did
            for line in state.ordered_lines()
            if line.active and line.fired_at is not None and line.line_id not in waiting
        ]
        if not lines:
            return []
        printers = self.printers
        allergens = self.allergen_names()
        changed = [line for line in lines if line.line_id in moved]
        cooked_at = [k.get("station") for line in lines for k in (line.priced or {}).get("kitchen") or ()]
        jobs = []
        for printer, routes in self.routing(printers, to_go=True, cooked=cooked_at):
            if routes.whole is None and not self.packs_by_bag(routes, changed):
                continue
            with self._lock:
                ticket_no = next(self._tickets)
            head = self.head(printer, routes.named)
            ticket = ticket_for(
                state, lines, station=head, ticket_no=ticket_no, routes=routes, allergens=allergens, kind="bags"
            )
            if ticket is None:
                continue
            at = self._at()
            # which bag is what this slip says; the bars are there even when the last dish left its bag
            ticket = replace(ticket, at=at, by_bag=True, bags=ticket.bags or (), course=None)
            job_id = self._job_id(key, printer, routes)
            jobs.append(self.queue(ticket, printer, job_id=job_id, printers=printers, stations=routes.named or None))
        return jobs

    def notice(self, words: Sequence[str], *, key: str) -> list[PrintJob]:
        """A slip that is no order: something a person has to look at (an online order that could not be
        put on the POS). `words` is its headline and then what there is to say, a line each. It prints where
        the to-go orders print, since that is where somebody packs and hands over; with no takeout station,
        at the first printer. Nothing with no printer."""
        printers = self.printers
        if not printers or not words:
            return []
        takeout = self.takeout_station()
        printer = next((p for p in printers if takeout is not None and takeout in p.stations), printers[0])
        with self._lock:
            ticket_no = next(self._tickets)
        slip = Ticket(
            station=self.head(printer, printer.set_of(takeout)),
            kind="notice",
            order_id=key,
            ticket_no=ticket_no,
            table="",
            lines=(),
            at=self._at(),
            words=tuple(words),
        )
        return [self.queue(slip, printer, job_id=f"{key}:notice:{printer.id}", printers=printers)]

    def money(self, state: OrderState) -> Money | None:
        """What the takeout counter's ticket for this order says about the money, as the order stands: None
        for a table's order, with the location's switch off (`tickets.paid`), or before the API wired the
        check in."""
        if self.check_of is None or not is_to_go(state) or not self.ticket_words().get("paid"):
            return None
        return money_words(self.check_of(state))

    def totals_of(self, state: OrderState) -> tuple[str, str]:
        """`(total, subtotal)` without `$` (matching `Bill.total`) when `check_of` is wired in and priced."""
        if self.check_of is None:
            return "", ""
        try:
            chk = self.check_of(state)
            if chk.get("unpriced"):
                return "", ""
            total = f"{Decimal(str(chk['total'])):,.2f}" if "total" in chk else ""
            subtotal = f"{Decimal(str(chk['subtotal'])):,.2f}" if "subtotal" in chk else ""
            return total, subtotal
        except Exception:  # noqa: BLE001
            return "", ""

    def cooking(self, printer: Printer, takes: Takes, lines: Iterable[Line]) -> tuple[str, ...]:
        """The stations these lines are cooked at on this printer's ticket, by name, in the order they stand on
        it: the stations the printer prints for itself, not what it only lists for the bag, and never the
        takeout counter, which packs. A line with no station is cooked where its ticket comes out."""
        takeout = self.takeout_station()
        names: dict[str, None] = {}
        for line in lines:
            for k in (line.priced or {}).get("kitchen") or [{}]:
                station = k.get("station")
                if takes.cooks(station) and (station is None or station != takeout):
                    names.setdefault(self.station_name(station) if station else self.head(printer, takes.named))
        return tuple(names)

    def made_at(self, printer: Printer, takes: Takes, lines: Iterable[Line]) -> tuple[str, ...]:
        """The stations these lines are made at on this printer's ticket, by code, for the print log to file
        the ticket by (`places`): the stations the printer prints for itself, a line with no station where
        its ticket comes out. A ticket that only lists the order for the bag is made at the stations it is
        headed with."""
        own = takes.named or printer.stations
        codes: dict[str, None] = {}
        for line in lines:
            for k in (line.priced or {}).get("kitchen") or [{}]:
                station = k.get("station")
                if takes.cooks(station):
                    for code in (station,) if station else own:
                        codes.setdefault(code)
        return tuple(codes) or tuple(own)

    def routing(
        self,
        printers: list[Printer],
        *,
        to_go: bool,
        skip: frozenset[str] = frozenset(),
        cooked: Iterable[str | None] = (),
    ) -> list[tuple[Printer, Takes]]:
        """Which lines each ticket takes, by station, a printer with each of its tickets in the order they
        print. A printer takes its own stations (the first printer on a station, when two list one), on one
        ticket, or on one for each station or group of stations when it is set to print them apart
        (`Printer.sets`); the first printer in the list also takes every station without a printer and lines
        with none, so nothing fired is left unprinted; and the takeout station's ticket takes every line of a
        to-go order, whole, for the bag. Each `Takes` also says for which stations a line prints there, which
        decides the choices it lists (`Group.hidden_at`). `skip` is the stations the sending screen prints no
        ticket at: nobody takes their lines, the first printer included, and the bag's copy is left out too
        when the takeout station itself is skipped.

        `cooked` is the stations of the lines being sent. A first printer that prints its stations apart does
        the same for the ones it stands in for: each station of `cooked` that has no printer gets a ticket of
        its own there, headed with its name, and lines with no station at all go on the printer's first."""
        served: dict[str, Printer] = {}
        for printer in printers:
            for station in printer.stations:
                served.setdefault(station, printer)
        takeout = self.takeout_station() if to_go else None
        if takeout in skip:
            takeout = None
        apart = bool(printers) and printers[0].separate
        loose = [code for code in dict.fromkeys(cooked) if code and code not in served and code not in skip]
        taken = frozenset(served) | frozenset(loose if apart else ())
        out = []
        for i, printer in enumerate(printers):
            for nth, stations in enumerate(printer.sets()):
                own = frozenset(station for station in stations if served[station] is printer)
                bagged = takeout is not None and printer is served.get(takeout) and takeout in stations
                whole = takeout if bagged else None
                named = stations if printer.separate else ()
                first = i == 0 and nth == 0
                out.append((printer, Takes(own, first=first, served=taken, whole=whole, skip=skip, named=named)))
            if i == 0 and apart:
                for station in loose:
                    out.append((printer, Takes(frozenset({station}), served=taken, skip=skip, named=(station,))))
        return out

    def queue(
        self,
        ticket: Paper,
        printer: Printer,
        *,
        job_id: str | None = None,
        delay: float = 0.0,
        printers: list[Printer] | None = None,
        title: str | None = None,
        stations: Iterable[str | None] | None = None,
        profile: Mapping[str, Any] | None = None,
        logos: Sequence[Mapping[str, Any]] | None = None,
        place: Restaurant | None = None,
    ) -> PrintJob:
        """Renders the ticket (or a guest's bill, the day's report, a pack sheet, a prep list, an order's
        labels) for the printer and for each of its fallbacks (headed with whose it is), and queues it; a hub
        starts writing it at once. The print is written in the log with the paper as it was made; `title` is
        what the log calls a paper that is nobody's order ("Test print"). `stations` is where a ticket's
        dishes are made, for the log to file it under the kitchen's or the bar's; without it, the stations
        the printer prints for. `place` is the restaurant a sample of a layout speaks of where it is not the
        location's own (a made-up one, while the location has said nothing of itself)."""
        eff_stations = tuple(printer.stations if stations is None else stations)
        data, fallbacks = self._rendered(
            ticket, printer, printers, stations=eff_stations, profile=profile, logos=logos, place=place
        )
        job_id = job_id or uuid.uuid4().hex
        if self.store.get(job_id) is None:  # the same job asked for twice is one job, and one print in the log
            about: dict[str, Any] = {**describe(ticket), **({"title": title} if title is not None else {})}
            if isinstance(ticket, Ticket) and ticket.kind != "notice" and title is None:
                about["places"] = self.places(eff_stations)
            self._write_down(
                job_id,
                printer,
                about,
                lambda: pages(
                    self._drawn(
                        ticket, SCRIPT, stations=eff_stations, profile=profile, logos=logos, place=place
                    )
                ),
            )
        job = self.store.create(printer.address, data, job_id=job_id, delay=delay, fallbacks=fallbacks)
        if delay <= 0:
            self._start(job)
        return job

    # The print log ------------------------------------------------------------------------------------------

    def _write_down(
        self, job_id: str, printer: Printer, about: Mapping[str, Any], script: Callable[[], Script]
    ) -> None:
        """One more print in the log, as its job is queued. Whatever goes wrong with the writing is the
        log's loss and not the print's: the paper comes out all the same."""
        try:
            now = self._now()
            entry = Print(job_id, now, printer=printer.id, name=self.head(printer), address=printer.address)
            self.log.add(replace(entry, **about), script())
            if now - self._pruned > DAY_MS // 24:  # once an hour is often enough to drop a day that is too old
                self._pruned = now
                self.log.prune(now - KEEP_DAYS * DAY_MS)
            self._said()
        except Exception as err:  # noqa: BLE001 - see above
            log.warning("print log: a print could not be written down (%s)", type(err).__name__)

    def _said(self) -> None:
        if self.on_log is not None:
            try:
                self.on_log()
            except Exception:  # noqa: BLE001 - the screens ask again by themselves
                pass

    def _happened(self, job: PrintJob, what: str, detail: str) -> None:
        """What became of a job (`JobStore.watch`), written to its print: a try that failed and why, the move
        to a fallback, that it printed and where. The same failure over and over (a printer that is off, tried
        every few seconds) is written once a minute, and the screens are not told of each."""
        try:
            now = self._now()
            if what == "failed":
                with self._writing:
                    last = self._written.get(job.job_id)
                    again = last is not None and last[0] == detail
                    # `0 <=`: a clock that was set back is no minute that has not passed yet
                    if last is not None and again and 0 <= now - last[1] < 60_000:
                        return
                    self._written[job.job_id] = (detail, now)
                    self._sweep_written_unlocked(now)
                tries = job.attempts

                def failed(entry: Print) -> Print:
                    times = max(1, tries - entry.tries)
                    after = entry.then(Event(now, "failed", detail, times))
                    return replace(after, tries=max(tries, entry.tries), error=detail, error_ms=now)

                self.log.change(job.job_id, failed)
                if again:
                    return
            elif what == "moved":
                name = self._name_at(job.printer)
                self.log.change(job.job_id, lambda entry: entry.then(Event(now, "moved", name or job.printer)))
            elif what == "readdressed":  # its own printer stands at another address now (`follow`)
                at = job.printer
                self.log.change(job.job_id, lambda e: replace(e, address=at) if e.address == detail else e)
            elif what == "printed":
                with self._writing:
                    self._written.pop(job.job_id, None)
                where, by, failed_tries = job.printer, detail, job.attempts - 1

                def printed(entry: Print) -> Print:
                    name = self._name_at(where) if where != entry.address else ""
                    missed = failed_tries - entry.tries  # the failures that were not written one by one
                    if missed > 0 and entry.events and entry.events[-1].what == "failed":
                        entry = entry.then(replace(entry.events[-1], ms=entry.events[-1].ms, times=missed))
                    after = replace(
                        entry,
                        printed_ms=now,
                        printed_by=by,
                        printed_on=where,
                        printed_name=name,
                        tries=max(entry.tries, failed_tries),
                    )
                    return after.then(Event(now, "printed", name or (where if where != entry.address else "")))

                self.log.change(job.job_id, printed)
            self._said()
        except Exception as err:  # noqa: BLE001 - the job goes its way whether or not it is written down
            log.warning("print log: what became of a print could not be written down (%s)", type(err).__name__)

    def follow(self, before: Iterable[Printer], now: Iterable[Printer]) -> int:
        """The printers were saved, and stood as `before` until then. A printer that kept its card (its id)
        and stands at another address now, a spare plugged in for one that died, takes the papers that
        waited for it along: they are tried at the new address at once and come out in the order they
        were queued, and the print log says of each where its printer stands now (`_happened`). Gives how
        many jobs changed. Only for a printer that still prints in the same language, which the waiting
        papers were drawn in: a card given another language with its address (a Star in an Epson's
        place), like a card taken away, leaves its papers in the print log's Problems, to reprint."""
        cards = {printer.id: printer for printer in now}
        moves = {
            was.address: cards[was.id].address
            for was in before
            if was.id in cards and cards[was.id].address != was.address and cards[was.id].dialect == was.dialect
        }
        moved = self.store.readdress(moves) if moves else []
        for job in moved:
            self._start(job)
        return len(moved)

    def _name_at(self, address: str) -> str:
        """What the printer at an address is called now; nothing for an address no printer has."""
        found = next((p for p in self.printers if p.address == address), None)
        return self.head(found) if found is not None else ""

    def status(self, entry: Print) -> str:
        """Where a print stands: `printed`; `waiting` while its job is still in the queue (not tried yet, or
        the printer does not answer and it is being tried again); `lost` when it never printed and its job is
        gone, which is what a hub that stopped with it still waiting left behind while the jobs were in
        memory (a hub's are in the database since migration 3, and wait on through a restart)."""
        if entry.printed:
            return "printed"
        return "waiting" if self.store.get(entry.job_id) is not None else "lost"

    def seen(self, entry: Print) -> dict[str, Any]:
        """A print as the screens read it: the log's own words, and where it stands now."""
        return {**entry.as_json(), "status": self.status(entry)}

    def paper(self, job_id: str) -> tuple[Print, Script] | None:
        """A print and its paper for the screen: as it came out, so with the line a fallback printer put on it
        when that is where it printed."""
        found = self.log.get(job_id)
        if found is None:
            return None
        entry, script = found
        return entry, carried(script, entry.head or entry.name) if entry.elsewhere else script

    def reprint(self, job_id: str, *, printer: str | None = None, by: str = "") -> tuple[PrintJob, Print]:
        """Prints a paper of the log again, as it was: at the printer it was made for, or at `printer` (an
        id). The copy is headed REPRINT, white on black, with when the first came out under it, so nobody
        takes it for a new ticket; it is a print of its own in the log, which names the first and who asked
        (`by`), and the first counts it. The paper is not made again from the order: it says what it said.

        A reprint printed again repeats the first paper, not the reprint, so it is headed once. `NoSuchPrint`
        when the log has no such print, `NoPrinter` when there is no printer to print it at."""
        found = self.log.get(job_id)
        if found is None:
            raise NoSuchPrint(job_id)
        entry, script = found
        printers = self.printers
        if printer is not None:
            target = self._named(printers, printer)
        else:  # its own printer, by its id, or whichever printer stands at its address now
            target = next((p for p in printers if p.id == entry.printer), None)
            target = target or next((p for p in printers if p.address == entry.address), None)
        if target is None:
            raise NoPrinter(printer if printer is not None else entry.printer)
        # The paper it repeats is the first one, whichever copy of it was asked for: when that came out, as
        # the log has it now, or that it never did.
        first_id = entry.reprint_of or entry.job_id
        began = found if not entry.reprint_of else self.log.get(first_id)
        first_ms = (began[0].printed_ms or began[0].at_ms) if began is not None else entry.first_ms
        when = local_of(first_ms)
        day = f" {when:%a %b} {when.day} {localtime.clock_words(when)}" if when is not None else ""
        if began is not None and began[0].printed:
            first = f"first printed{day}"
        else:
            first = f"first sent{day}, did not print" if began is not None else f"first sent{day}"
        script = reprinted(script, first.upper())

        def drawn(steps: Script, on: Printer) -> bytes:
            return play(steps, lambda: builder(on.dialect, dots=self._dots, font=self._font))

        by_id = {p.id: p for p in printers}
        fallbacks = [
            (other.address, drawn(reprinted(script, first.upper(), whose=self.head(target)), other))
            for other in (by_id.get(other_id) for other_id in target.fallbacks)
            if other is not None and other.address != target.address
        ]
        new_id = f"reprint:{uuid.uuid4().hex}"
        about: dict[str, Any] = {
            "sort": entry.sort,
            "kind": entry.kind,
            "title": entry.title,
            "head": entry.head,
            "order_id": entry.order_id,
            "places": entry.places,
            "reprint_of": first_id,
            "first_ms": first_ms,
            "by": by,
        }
        self._write_down(new_id, target, about, lambda: script)
        job = self.store.create(target.address, drawn(script, target), job_id=new_id, fallbacks=fallbacks)
        try:
            now, where = self._now(), self.head(target)
            said = " ".join(part for part in (f"by {by}" if by else "", f"at {where}") if part)
            self.log.change(
                first_id, lambda first: replace(first, reprints=first.reprints + 1).then(Event(now, "reprinted", said))
            )
        except Exception as err:  # noqa: BLE001 - the reprint is on its way; only the count is off
            log.warning("print log: a reprint could not be counted (%s)", type(err).__name__)
        self._start(job)
        made = self.log.get(new_id)
        return job, made[0] if made is not None else replace(
            Print(job_id=new_id, at_ms=self._now(), printer=target.id, name=self.head(target), address=target.address),
            **about,
        )

    def catch_up_log(self) -> int:
        """Brings the prints a hub from before the log's types wrote up to date (`PrintLog.restamp`), once
        as the hub starts: an order's ticket is filed under the kitchen's or the bar's by the stations its
        printer prints for now, which is as near as an old print can be told. Gives how many there were."""

        def placed(entry: Print) -> Print:
            if entry.sort != "ticket" or entry.places or entry.kind == "notice" or entry.title == "Test print":
                return entry
            own = next((p.stations for p in self.printers if p.id == entry.printer), ())
            return replace(entry, places=self.places(own))

        try:
            return self.log.restamp(placed)
        except Exception as err:  # noqa: BLE001 - old prints stay out of the filters; nothing else is lost
            log.warning("print log: the old prints could not be brought up to date (%s)", type(err).__name__)
            return 0

    def _drawn(
        self,
        paper: Paper,
        dialect: str,
        *,
        stations: Sequence[str | None] = (),
        profile: Mapping[str, Any] | None = None,
        logos: Sequence[Mapping[str, Any]] | None = None,
        place: Restaurant | None = None,
    ) -> bytes:
        """The paper in a printer's language, or written down step by step (`SCRIPT`). What it says of the
        restaurant is the location's own, unless `place` names another (a sample's)."""
        if isinstance(paper, DayPaper):
            return render_day(paper, dots=self._dots, font=self._font, dialect=dialect)
        if isinstance(paper, PrepPaper):
            return render_prep(paper, dots=self._dots, font=self._font, dialect=dialect)
        try:
            layouts = self.layouts()
        except Exception:  # noqa: BLE001 - a broken layout lookup never stops a paper from printing
            layouts = {}
        chosen = profile if profile is not None else match_profile(layouts, paper, stations=stations)
        eff_logos = logos if logos is not None else (layouts.get("logos") or ())
        try:
            loc, place = self.location_name(), place if place is not None else self.place()
        except Exception:  # noqa: BLE001 - a paper prints whether or not the restaurant's details can be read
            loc = ""
        how: dict[str, Any] = {"logos": eff_logos, "dots": self._dots, "font": self._font, "dialect": dialect}
        how |= {"location": loc, "place": place}
        try:
            return render_paper_with_profile(paper, chosen, **how)
        except UNDRAWN as err:
            if profile is not None or chosen is None:
                raise  # a draft somebody is trying out, or the standard paper itself: nothing else to print
            # A saved layout that cannot be drawn never stops a paper from printing: it prints with the
            # standard fields on the profile's own paper, and the log names the profile.
            self._complain(f"drawing the layout {chosen.get('name')!r} (printed with the standard fields)", err)
            plain = {**chosen, "elements": standard_elements(str(chosen.get("doc_type") or ""))}
            return render_paper_with_profile(paper, plain, **how)

    def _rendered(
        self,
        ticket: Paper,
        printer: Printer,
        printers: list[Printer] | None = None,
        *,
        stations: Sequence[str | None] = (),
        profile: Mapping[str, Any] | None = None,
        logos: Sequence[Mapping[str, Any]] | None = None,
        place: Restaurant | None = None,
    ) -> tuple[bytes, list[tuple[str, bytes]]]:
        """The ticket as the printer prints it, and as each of its fallbacks does (address, bytes), in order.
        A fallback's copy says whose it is: the ticket's station, or for a bill or a day's report the printer
        it was for."""
        eff_stations = stations or printer.stations

        def drawn(paper: Paper, on: Printer) -> bytes:
            return self._drawn(
                paper, on.dialect, stations=eff_stations, profile=profile, logos=logos, place=place
            )

        data = drawn(ticket, printer)
        fallbacks = []
        by_id = {p.id: p for p in (printers if printers is not None else self.printers)}
        whose = ticket.station if isinstance(ticket, Ticket) else self.head(printer)
        for fallback_id in printer.fallbacks:
            fallback = by_id.get(fallback_id)
            if fallback is None or fallback.address == printer.address:
                continue
            fallbacks.append((fallback.address, drawn(replace(ticket, reprinted_from=whose), fallback)))
        return data, fallbacks

    def _start(self, job: PrintJob) -> None:
        """A hub writes a job to its printer as soon as it is queued: its printer's line takes it, behind
        whatever that printer has not taken yet."""
        if self.direct:
            self.lines.wake(job.printer)

    def start_retrying(self, interval: float = 3.0) -> None:
        """A daemon that every `interval` seconds makes the tickets of the orders sent ahead whose time has
        come (`release_due`), and on a hub wakes the line of every printer that has papers waiting: one
        that failed them is tried again. Neither waits for a printer, so one that is off holds up nothing
        here. Nothing where it already runs: a hub that serves again after it stopped starts it again.
        Looked at and started as one step: asked from two places at once, one loop runs."""
        with self._starting:
            if self._retrying is not None and self._retrying.is_alive():
                return
            stopping = self._stopping = threading.Event()  # this loop's own: one told to stop stays told

            def loop() -> None:
                while not stopping.wait(interval):
                    self.retry_step()

            self._retrying = threading.Thread(target=loop, name="print-retry", daemon=True)
            self._retrying.start()

    def retry_step(self) -> None:
        """One turn of the loop `start_retrying` runs. A step that fails never stops the other, nor the
        loop; what went wrong is written down, once a minute for a step that keeps failing (a database that
        is away fails it every three seconds)."""
        for name in ("release_due", "wake_lines"):
            try:
                getattr(self, name)()
            except Exception as err:  # noqa: BLE001 - a printing hiccup must never stop the loop
                self._complain(name, err)

    def _complain(self, what: str, err: Exception) -> None:
        """Writes down that something of the hub's own printing work failed: the first time, and then once a
        minute for as long as it goes on failing."""
        now = self._now()
        how = (what, type(err).__name__)  # a step that fails in another way is news, and written at once
        with self._lock:
            last = self._complained.get(how)
            if last is not None and 0 <= now - last < 60_000:
                return
            self._complained[how] = now
        log.warning("printing: %s failed (%s: %s)", what, type(err).__name__, err)

    def stop(self, timeout: float = 2.0, *, lines: float = LINES_END) -> None:
        """Ends the loop `start_retrying` began, and waits `timeout` seconds at the most for the turn it is
        in. The hub is stopping: no line is started any more, and a paper that is being handed to a printer
        is waited for, `lines` seconds at the most for them all (`Lines.stop`), so that it is written down
        as printed before the hub lets go of its database. One that takes longer still comes out, and once
        more after the next start. A paper that waits prints after the next start (`PgJobStore` has it;
        with the jobs in memory, only if its order asks for it again)."""
        with self._starting:
            self._stopping.set()
            retrying, self._retrying = self._retrying, None
        if retrying is not None and retrying is not threading.current_thread():
            retrying.join(timeout)  # with nothing held: the loop may be started again meanwhile
        if not self.lines.stop(lines):
            log.warning("printing: a printer was still taking its paper when the hub stopped")

    def _sweep_written_unlocked(self, now: int) -> None:
        """Lets go of what was last written of the jobs that no longer wait (printed, or forgotten by the
        store), once a minute at the most. A job's entry goes when it prints; this is for whatever was
        written of one after that."""
        if 0 <= now - self._swept < 60_000:
            return
        self._swept = now
        for job_id in list(self._written):
            job = self.store.get(job_id)
            if job is None or job.status == "done":
                del self._written[job_id]

    def wake_lines(self) -> None:
        """The hub's second chance for jobs its first write could not deliver: their printers' lines are
        worked again, each on its own thread."""
        if self.direct:
            self.lines.wake_all()

    def retry_pending(self) -> int:
        """One go at every job that waits, here and now, a printer at a time (`Lines.sweep`): what the
        lines do by themselves on a hub, for a caller that wants it done before it goes on. Returns how
        many printed.

        Nothing on a hub calls this. It is for the tests, which hold the wires and say when the papers
        print; a hub's lines work on threads of their own (`wake_lines`)."""
        if not self.direct:
            return 0
        return self.lines.sweep()
