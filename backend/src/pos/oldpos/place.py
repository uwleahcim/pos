"""An order as the old DOS POS holds it, turned into what this POS writes for an order of its own.

The old POS stays the order-entry terminals for now. Its shared database file is read (never written:
`pos.oldpos.reader`), each open order is turned into an `OldOrder`, and `ops_for` sets it against what the
hub holds of that order already and gives the operations that make the two agree. So the same file read
twice gives nothing the second time, and a dish rung on the old POS after the first read is one new dish
here, sent to the kitchen by itself. Whether the hub prints its tickets is the hub's to say (docs/old-pos-orders.md).

**One order.** The old POS numbers its checks, and its numbers start again (each day, or at its end of day),
so an order here is the old POS's number on the business day it was read: `order_id_for`. The old number is
kept on the order (`old_pos.number`), for the screens and the tickets to say.

**The dishes.** The menu here kept the old POS's numbers as its dish codes (docs/original-pos.md), so a dish is
found by its code, never by its name. Its modifiers are found by the kitchen label the old POS printed for
them, among the groups the dish offers (the old POS's own lettered groups are on the menu with those labels);
a NO, EXTRA, SIDE or LIGHT in front is the one-tap prefix. A modifier that is no choice of the dish's is on
the dish all the same, as the old POS printed it and on a line of its own like any choice, so the cook still
reads it and the check lists it as the old POS's ticket does. A dish the menu does not have goes on **as
written**: under the old POS's name and code, with its modifiers as words. Nothing is ever left off.

**The prices are the old POS's.** The guest is charged there. A dish carries the price the old POS rang it
at; the menu's own is kept beside it when it differs (`priced.old_pos.menu_price`).

**After the first read.** A dish that is no longer on the old POS's order (its row is blanked) is voided here
(if the kitchen had it, the void ticket prints, as any void does). A new dish is added and sent. A changed
table, guest count or name is set. An order the old POS voided is voided. How many of a dish changing on the
old POS is a change of `qty` here.

**A dish the old POS has not sent** (`OldLine.sent` False: an order saved and not sent, one held for a later
time) goes on the check as a dish that was not sent. When other dishes of the order are sent it is put on
hold first, so the fire leaves it behind (docs/hold.md); when the old POS sends it, it is sent here.

**A row that says something else than it did** (another dish typed into a blanked row, a modifier added to a
dish, another price) is the old dish coming off and the new one going on: a line here cannot become another
dish. What a row was rung as is kept on its line (`priced.old_pos.rang`); the line that replaces it has the
row's number and a turn (`...-13.1`). The same goes for a row whose line here was voided while the old POS
still has the dish.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field
from datetime import date, datetime, time
from decimal import Decimal
from typing import Any

from .. import localtime
from ..menu.defs import Definitions, Item, Option
from ..menu.service import MenuService
from ..sync.hlc import HLC
from ..sync.oplog import OPTION_COSTS, Op, OrderState, e164

DEVICE = "oldpos"
"""The device the old POS's operations are written by, and the node of the clock that stamps them."""
BY = "Old POS"
VOIDED = "Voided on the old POS"
KINDS = ("table", "togo", "delivery")
PREFIXES = {
    "NO": "no",
    "XTRA": "extra",
    "EXTRA": "extra",
    "EXT": "extra",
    "SIDE": "side",
    "LIGHT": "light",
    "LITE": "light",
}
"""The words in front of a modifier on the old POS's ticket, and the one-tap prefix each one is here."""
SAME = {
    "WHT RICE": "White Rice",
    "BRN RICE": "Brown Rice",
    "VEG RICE": "Veg Fried Rice",
    "NO RICE": "No Rice",
    "MISO SOUP": "Miso Soup",
    "WONTON SP": "Wonton Soup",
    "HOT/SR SP": "Hot & Sour Soup",
    "H&S SOUP": "Hot & Sour Soup",
    "EGGDROP SP": "Egg Drop Soup",
    "NO SOUP": "No Soup",
}
"""The old POS's rice and soup choices, and the names the website's menu gave the same choices: those groups
came from the website's export and print under its names, not the old POS's labels."""
OTHER_CODES = {"K51": "J51", "K52": "J52", "K53": "J53", "K54": "J54", "K55": "J55"}
"""Dishes the old POS has under two codes, where the menu here kept one (docs/original-pos.md)."""
NAME_MAX = 80
NOTE_MAX = 300
ADDRESS_MAX = 200
ZERO = Decimal(0)
CENT = Decimal("0.01")


@dataclass(frozen=True)
class OldLine:
    """One dish on an old POS order. `seq` is its place on the old order and does not change while the
    order is open: it is what tells a dish read again from a new one."""

    seq: int
    code: str
    qty: int = 1
    price: Decimal | None = None  # what the old POS charged for one; None: the menu's price
    mods: tuple[str, ...] = ()  # each as the old POS printed it: "NO MSG", "XXXhot", "EXTRA CASHEW"
    note: str = ""
    name: str = ""  # the old POS's own name for it, for a dish the menu does not have
    station: str | None = None  # where the old POS printed it, for a dish the menu does not have
    void: bool = False
    sent: bool = True  # the old POS has sent it to the kitchen; False: saved on the order and not sent yet


@dataclass(frozen=True)
class OldOrder:
    """An order as the old POS holds it."""

    number: str
    kind: str = "table"  # table | togo | delivery
    table: str = ""
    guests: int | None = None
    server: str = ""
    name: str = ""
    phone: str = ""
    address: str = ""
    message: str = ""  # what the cashier typed about the whole order, for the kitchen and whoever hands it over
    remarks: tuple[str, ...] = ()  # the customer's remark lines on the old POS, kept there by phone number
    arrival: str = ""  # the time of the day a to-go order is wanted for (`17:30`); "" for as soon as it is made
    paid: bool = False  # on the old POS, where the guest pays: the check here closes then (pos.api.oldpos)
    lines: tuple[OldLine, ...] = ()
    void: bool = False


@dataclass(frozen=True)
class Changed:
    order_id: str
    ops: tuple[Op, ...]
    as_written: tuple[str, ...] = ()
    notes: tuple[str, ...] = field(default=())


def order_id_for(number: str, day: str) -> str:
    """The order here for the old POS's check `number` read on business day `day` (YYYY-MM-DD)."""
    return f"oldpos-{day}-{_slug(number)}"


def line_id_for(order_id: str, seq: int, turn: int = 0) -> str:
    """The line here for row `seq` of the old POS's order. `turn` counts the times the row went on anew: its
    dish changed on the old POS, or it came back after a void here."""
    return f"{order_id}-{seq}.{turn}" if turn else f"{order_id}-{seq}"


def ops_for(
    old: OldOrder,
    held: OrderState | None,
    menu: MenuService,
    *,
    day: str,
    stamp: Callable[[], HLC],
) -> Changed:
    """The operations that make the hub's order (`held`, None when there is none yet) say what the old POS's
    does now. Nothing when they agree already."""
    if old.kind not in KINDS:
        raise ValueError(f"old POS order {old.number}: unknown kind {old.kind!r}")
    order_id = order_id_for(old.number, day)
    seen = len(held.applied) if held is not None else 0
    made: list[Op] = []
    notes: list[str] = []
    as_written: list[str] = []

    def write(name: str, kind: str, data: dict[str, Any]) -> None:
        made.append(Op(f"{order_id}:{name}", order_id, stamp(), DEVICE, kind, data))

    if held is not None and held.status == "void":
        return Changed(order_id, ())

    fields = _fields(old, day)
    if held is None:
        if old.void or not any(not line.void for line in old.lines):
            return Changed(order_id, ())  # nothing to cook: it goes on when it has a dish
        create = {**fields, "old_pos": {"number": old.number, "day": day}}
        if old.kind != "table":
            # The number called at the shelf is the old POS's: it is the one on the cashier's screen. The
            # hub does not give it one of its own (`pos.api.ops.number_orders` is not asked).
            create["stage"] = "new"
            if old.number.isascii() and old.number.isdigit():
                create["order_no"] = int(old.number)
        write("create", "create", {name: value for name, value in create.items() if not _nothing(value)})
    else:
        # What the old POS no longer says is left as it stands here, but for the note and the time the order
        # is wanted for: the note is the old POS's message and its customer's remarks and nothing else, and
        # an order is for later only while the old POS names a time. What is taken away there is taken
        # away here.
        moved = {
            name: value
            for name, value in fields.items()
            if held.fields.get(name) != value and (not _nothing(value) or (name in FOLLOWED and held.fields.get(name)))
        }
        if moved:
            write(f"fields-{seen}", "set_field", moved)

    if old.void:
        write("void", "void_order", {"reason": VOIDED})
        return Changed(order_id, tuple(made))

    matcher = _Matcher(menu)
    have = held.lines if held is not None else {}
    latest = _latest(order_id, have)
    kept: set[str] = set()
    sending: list[int] = []  # the rows the old POS has sent and the kitchen here has not
    waiting: list[tuple[str, bool]] = []  # the dishes it has not sent, and whether each is on hold here already
    for line in sorted(old.lines, key=lambda one: one.seq):
        turn, line_id = latest.get(line.seq, (-1, line_id_for(order_id, line.seq)))
        mine = have.get(line_id) if turn >= 0 else None
        if line.void:
            if mine is not None and mine.status == "active":
                write(f"void-{_tail(order_id, line_id)}", "void_line", {"line_id": line_id, "reason": VOIDED, "by": BY})
            kept.add(line_id)
            continue
        rang = _rang(line)
        if mine is not None and mine.status == "active" and _rang_of(mine.priced) not in (None, rang):
            # another dish in this row, or the same with other modifiers or another price: the one here
            # comes off, and the row goes on anew
            write(f"changed-{_tail(order_id, line_id)}", "void_line", {"line_id": line_id, "reason": VOIDED, "by": BY})
            mine = None
        elif mine is not None and mine.status != "active":
            mine = None  # voided here, and on the old POS's order (again): a void stays a void, so it goes on anew
        if mine is None:
            if turn >= 0:
                line_id = line_id_for(order_id, line.seq, turn + 1)
            tail = _tail(order_id, line_id)
            priced, request, _ = matcher.priced(line)
            if priced is None:
                priced = matcher.as_written(line)
                as_written.append(priced["name"])
            priced["old_pos"] = {**(priced.get("old_pos") or {}), "rang": rang}
            data: dict[str, Any] = {
                "line_id": line_id,
                "item": priced["name"],
                "qty": max(1, line.qty),
                "priced": priced,
                "rank": float(line.seq),
                "by": BY,
            }
            if request is not None:
                data["request"] = request
            if said := _line(line.note, NOTE_MAX):
                data["note"] = said
            write(f"line-{tail}", "add_line", data)
            if line.sent:
                sending.append(line.seq)
            else:
                waiting.append((line_id, False))
        else:
            if mine.qty != max(1, line.qty):
                write(f"qty-{line.seq}-{seen}", "set_line", {"line_id": line_id, "qty": max(1, line.qty), "by": BY})
            if mine.fired_at is None:
                if line.sent:
                    sending.append(line.seq)
                else:
                    waiting.append((line_id, mine.on_hold))
        kept.add(line_id)
    for line_id, mine in have.items():
        if line_id not in kept and mine.status == "active" and line_id.startswith(f"{order_id}-"):
            write(f"gone-{_tail(order_id, line_id)}", "void_line", {"line_id": line_id, "reason": VOIDED, "by": BY})
    if sending:
        # What the old POS has not sent stays behind: it is put on hold, and the fire sends the rest. A fire
        # that sent a dish ends the holds (docs/hold.md), so they are put on again before each one.
        for line_id, on_hold in waiting:
            if not on_hold:
                write(f"hold-{_tail(order_id, line_id)}-{seen}", "set_line", {"line_id": line_id, "on_hold": True})
        write(
            f"fire-{max(sending)}" if held is None else f"fire-{max(sending)}-{seen}", "fire", {"course": "*", "by": BY}
        )
    return Changed(order_id, tuple(made), tuple(as_written), tuple(notes))


def _tail(order_id: str, line_id: str) -> str:
    """What a line's id says after the order's: its row, and which turn of that row it is (`13`, `13.1`)."""
    return line_id[len(order_id) + 1 :]


def _latest(order_id: str, have: Mapping[str, Any]) -> dict[int, tuple[int, str]]:
    """The line here for each row of the old POS's order: the last one that went on for it (its turn and its
    id). A row has more than one when the dish in it changed, or came back after a void here."""
    found: dict[int, tuple[int, str]] = {}
    for line_id in have:
        if not line_id.startswith(f"{order_id}-"):
            continue
        row, _, turn = _tail(order_id, line_id).partition(".")
        if not row.isdigit() or (turn and not turn.isdigit()):
            continue
        at = (int(turn) if turn else 0, line_id)
        if int(row) not in found or found[int(row)][0] < at[0]:
            found[int(row)] = at
    return found


def _rang(line: OldLine) -> str:
    """What the old POS has in a row, in one line: the dish's code, its price and its modifiers. Kept on the
    line here (`priced.old_pos.rang`), so that a row that says something else at a later read is seen."""
    price = "" if line.price is None else str(line.price.quantize(CENT))
    return "|".join([line.code.strip().upper(), price, *(_plain(mod) for mod in line.mods), _plain(line.note)])


def _rang_of(priced: Any) -> str | None:
    """What a line here was rung as on the old POS, or None for one that does not say (put on before 14
    December 2026): that one is left as it is."""
    old = priced.get("old_pos") if isinstance(priced, Mapping) else None
    rang = old.get("rang") if isinstance(old, Mapping) else None
    return rang if isinstance(rang, str) else None


def _nothing(value: Any) -> bool:
    """Whether a field of the old POS's order says nothing: no words, no value, or not so."""
    return value is None or value is False or value == ""


FOLLOWED = frozenset({"note", "for_later"})
"""The fields that are taken away here when the old POS takes away what they say."""


def arrival_ms(arrival: str, day: str) -> int | None:
    """The moment (wall-clock ms) a clock at the restaurant reads `arrival` (`17:30`) on the business day
    `day`; None for no time."""
    try:
        at = datetime.combine(date.fromisoformat(day), time.fromisoformat(arrival), localtime.zone())
    except ValueError:
        return None
    return int(at.timestamp() * 1000)


def _fields(old: OldOrder, day: str) -> dict[str, Any]:
    if old.kind == "table":
        fields: dict[str, Any] = {"order_type": "dine_in", "table": _line(old.table, 20), "guests": old.guests}
    else:
        fields = {"order_type": "takeout", "channel": "phone" if old.kind == "delivery" else "counter"}
    fields["server"] = _line(old.server, 40)
    fields["customer_name"] = _line(old.name, NAME_MAX)
    # as every order here carries a number (+17815550142): a screen starts a text or a call from it as it
    # is. What is no whole number (a test's 000..., an extension) stays as the old POS has it.
    fields["phone"] = e164(old.phone) or _line(old.phone, 40)
    # the message, then what the old POS keeps about the customer: one note, as the order form shows them
    fields["note"] = _line(" · ".join(part for part in (old.message, *old.remarks) if part.strip()), NOTE_MAX)
    if old.kind == "delivery":
        # brought to the customer (docs/delivery.md): where to is the address, never the note
        fields["handover"] = "delivery"
        fields["address"] = _line(old.address, ADDRESS_MAX)
    if old.kind != "table":
        # The old POS's arrival time is the time the customer named: the order is one for later here, on
        # the list of orders ahead and marked on the list of checks. A table's order has no such time.
        wanted = arrival_ms(old.arrival, day)
        fields["for_later"] = wanted is not None
        fields["promised_at"] = wanted
    return fields


def _written(label: str) -> dict[str, Any]:
    """A modifier as the old POS wrote it, as a check lists a choice: no choice of the menu's, and free."""
    return {
        "group_id": None,
        "option_id": None,
        "qty": 1,
        "label": label,
        "kitchen_label": label,
        "prefix": None,
        "price": "0.00",
        "defaulted": False,
        "depth": 0,
    }


def _own_lines(priced: dict[str, Any], labels: Sequence[str]) -> None:
    """The old POS's modifiers that are no choice of the dish here, each on a line of its own under the dish,
    after the dish's own choices: on the check and the screens (`modifiers`), and on every ticket and kitchen
    screen the dish goes to (`kitchen`). They were one line of words in the dish's note before, which read as
    one modifier. What the snapshot keeps in step with those lists stays in step."""
    if not labels:
        return
    priced["modifiers"] = [*priced.get("modifiers", ()), *(_written(label) for label in labels)]
    if isinstance(costs := priced.get(OPTION_COSTS), list):
        priced[OPTION_COSTS] = [*costs, *(None for _ in labels)]
    for part in priced.get("kitchen", ()):
        count = len(part.get("labels", ()))
        part["labels"] = [*part.get("labels", ()), *labels]
        part["depths"] = [*part.get("depths", ()), *(0 for _ in labels)]
        part["text"] = " · ".join([part["text"], *labels])
        if isinstance(hidden := part.get("hidden"), list):
            # nowhere left off: what the old POS's cashier typed for the kitchen
            part["hidden"] = [*hidden, *([] for _ in range(count - len(hidden))), *([] for _ in labels)]
        for told in (part.get("alone") or {}).values():
            if isinstance(theirs := told.get("labels"), list) and len(theirs) == count:
                told["labels"] = [*theirs, *labels]  # the same words in either language


def _line(value: Any, most: int) -> str:
    return " ".join(str(value or "").split())[:most]


def _slug(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9]+", "_", value.strip()).strip("_") or "0"


def _plain(value: Any) -> str:
    return " ".join(str(value or "").upper().split())


class _Matcher:
    """Finds the menu's dish for an old POS dish by its code, and its modifiers by their kitchen labels."""

    def __init__(self, menu: MenuService) -> None:
        self._menu = menu
        self._defs: Definitions = menu.defs
        self._items = {code.upper(): item for code, item in self._defs.items.items()}

    def item(self, line: OldLine) -> Item | None:
        code = line.code.strip().upper()
        return self._items.get(code) or self._items.get(OTHER_CODES.get(code, ""))

    def option(self, item: Item, mod: str) -> tuple[Option, str | None] | None:
        """The modifier the old POS printed as `mod`, and its prefix. Its label as a whole first (the old POS
        has options that start with NO, like NO MSG), then without the word in front."""
        offered = [
            opt for group, _ in self._defs.attachments_for(item.code) for opt in self._defs.options_of(group.code)
        ]
        said = _plain(mod)

        def labelled(text: str) -> Option | None:
            found = [opt for opt in offered if _plain(opt.kitchen_label) == text]
            return found[0] if len(found) == 1 else None

        def named(text: str) -> Option | None:
            found = [o for o in offered if _plain(self._defs.localizer.text(self._defs.option_names(o), "en")) == text]
            return found[0] if len(found) == 1 else None

        whole = labelled(said)
        if whole is None and (same := SAME.get(said)) is not None:
            whole = named(_plain(same))
        if whole is not None:
            return whole, None
        head, _, rest = said.partition(" ")
        if head in PREFIXES and rest and (bare := labelled(rest)) is not None:
            return bare, PREFIXES[head]
        return None

    def priced(self, line: OldLine) -> tuple[dict[str, Any] | None, dict[str, Any] | None, list[str]]:
        """The dish as the menu makes it at the old POS's price, the request a screen can reopen it from, and
        the modifiers that are no choice of this dish's: each is on the dish all the same, as the old POS
        wrote it, on a line of its own (`_own_lines`). `(None, None, [])` when the menu has no such dish, or
        will not make it."""
        item = self.item(line)
        if item is None or item.asks_name:
            return None, None, []
        variants = self._defs.variants_of(item.code)
        variant = variants[0] if len(variants) == 1 else next((v for v in variants if v.code == "regular"), None)
        if variant is None:
            return None, None, []
        selections: list[dict[str, Any]] = []
        unmatched: list[str] = []
        for mod in line.mods:
            found = self.option(item, mod)
            if found is None:
                unmatched.append(_line(mod, NAME_MAX))
                continue
            option, prefix = found
            chosen: dict[str, Any] = {"group_id": option.group, "option_id": option.id, "qty": 1}
            if prefix is not None:
                chosen["prefix"] = prefix
            selections.append(chosen)
        request: dict[str, Any] = {"variant_id": variant.id, "selections": selections}
        if item.asks_price and line.price is not None:
            request["price"] = str(line.price)
        try:
            priced = self._menu.priced(request)
        except (KeyError, ValueError, TypeError):
            return None, None, []
        if priced["problems"]:
            # sold already on the old POS: a dish that ran out here, or a rule of the menu's, does not stop it
            priced["problems"] = []
        if line.price is not None:
            menu_price = priced["unit_price"]
            priced["unit_price"] = str(line.price.quantize(CENT))
            if Decimal(menu_price) != line.price:
                priced["old_pos"] = {"menu_price": menu_price}
        _own_lines(priced, unmatched)
        return priced, request, unmatched

    def as_written(self, line: OldLine) -> dict[str, Any]:
        """A dish the menu cannot make, as the old POS named it. It prints where tickets with no station print
        (the menu's own station when the code is a dish here), taxed as prepared food."""
        item = self.item(line)
        name = _line(line.name, NAME_MAX)
        if not name and item is not None:
            name = self._defs.localizer.text(item.names, "en")  # an open dish: the old POS keeps no name for it
        name = name or f"Old POS {line.code}"
        labels = [_line(mod, NAME_MAX) for mod in line.mods if _line(mod, NAME_MAX)]
        station = self._defs.inherited(item, "station") if item is not None else None
        if station is None and line.station in self._defs.stations:
            station = line.station
        tax_class = self._defs.inherited(item, "tax_class") if item is not None else None
        unit = line.price if line.price is not None else ZERO
        return {
            "item": item.code if item is not None else None,
            "variant_id": None,
            "entry_id": None,
            "names": {"en": name},
            "variant_names": {},
            "name": name,
            "unit_price": str(unit.quantize(CENT)),
            "tax_class": tax_class or "prepared_food",
            "modifiers": [
                {
                    "group_id": None,
                    "option_id": None,
                    "qty": 1,
                    "label": label,
                    "kitchen_label": label,
                    "prefix": None,
                    "price": "0.00",
                    "defaulted": False,
                    "depth": 0,
                }
                for label in labels
            ],
            "kitchen": [
                {
                    "station": station,
                    "qty": 1,
                    "text": " · ".join([f"1 {name}", *labels]),
                    "label": name,
                    "labels": labels,
                    "depths": [0] * len(labels),
                    "header": None,
                    "note": None,
                }
            ],
            "contains": [],
            "problems": [],
            "old_pos": {"as_written": True, "code": line.code},
        }


__all__ = ["BY", "DEVICE", "VOIDED", "Changed", "OldLine", "OldOrder", "line_id_for", "ops_for", "order_id_for"]
