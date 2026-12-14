"""The old DOS POS's order file, read into `OldOrder`s.

The old POS keeps a day's orders in one file of fixed records (the day's file is named by its date, `042326`
for 23 April 2026). The layout is Mike's, worked out from the bytes against the old POS's own screens, and it
was checked against that day's file: 115 records, and in every one the dishes add up to the order's subtotal.

**The file.** Records of 2,384 bytes, little-endian. Record `n` is order number `n`; record 0 is empty. A
record is a 512-byte head and 52 dishes of 36 bytes each.

The head, by offset (only what is read here; docs/old-pos-orders.md has the rest):

| at | what |
| --- | --- |
| 2 | kind (int16): 8 a table, 1 deliver, 2 carry out, 4 walk in |
| 8 | subtotal in cents (int32) |
| 48 | how many of the 52 dishes are in use (int32); what lies past them is left over from older orders |
| 136 | the order's number (int16) |
| 138 | name (29 chars) |
| 168 | street address (40 chars), typed for a delivery |
| 209 | city (30 chars): the old POS writes its own town there on every order, typed or not |
| 240 | arrival (4 digits, `1730`): the time the order is wanted for, typed as `17:30` on the order form |
| 247 | server (3 chars) |
| 258 | paid (1) |
| 259 | phone (14 chars) |
| 313 | message (18 chars): what the cashier types about the whole order (`NUT ALLERGY`, `5:30`) |
| 448 | table (3 chars: `K3`) |

A dish:

| at | what |
| --- | --- |
| 0 | price of one in cents, its modifiers in (int32) |
| 4 | how many (int16) |
| 6 | the dish's code (5 chars), the same code the menu here has |
| 12, 18 | two modifiers: a mark (`~` plain, `/` no, `+` more, `-` less, `*` only) and the modifier's code (4 chars) |
| 31 | sent to the kitchen (1) |
| 32 | 8 on a dish that went to the kitchen in an earlier round than the order's last (and on a blanked row) |

A dish with no code but a modifier carries on the dish before it: two more modifiers for that dish. A
modifier whose code starts with a NUL is nothing: the mark is left over.

**A deleted dish is a blanked row**: no code, no price, no modifier, not sent. Its row keeps its place, so
the dishes after it keep theirs. Byte 32 does **not** say deleted on a dish that has its code: on the live
file of 13 December 2026 every dish of a round sent before the order's last round carried 8 there, and the
old POS showed and charged all of them (in the backup's 355 days, 3,936 such dishes, 3,824 of them on paid
orders). Reading it as deleted left those dishes off the checks here.

**The subtotal is every row's price times how many**, blanked rows being nothing (46,632 of the backup's
46,637 orders; the other five are damaged records).

**The message ends at its first NUL.** A terminal keeps the last message it typed in memory and writes it
into the next orders with its first letter taken away (`\\0O NOT MAKE!!!`), and a shorter message typed over
a longer one leaves the longer one's end behind it (`TESTING\\0AKE!!!`). Neither is the order's message.

**The arrival time is four digits of the 24-hour clock** (`Arrival ##:##` on the order form of a to-go
order; in the backup 599 orders carry one, every hour from 11 to 22, none a morning's). The old POS holds
such an order and sends it when its time comes, and writes the same time as the order's own (`17:30:00` at
294). Fewer than four digits, or no time of day, is no arrival time.

**The remarks are the customer's, not the order's.** The old POS's order form has two remark lines (57
characters each) under the address. They are not in the order's record: the old POS keeps them with the
customer, in `CUSTOMER.DAT`, records of 512 bytes with no head: the phone number's digits at 0, the name at
15, the street at 45, the town at 86, the first remark line at 122 and the second at 344 (seen on the live
file of 13 December 2026 against the order form). An order's remarks are its phone number's customer's
(`customer_phone`, `customer_remarks`); `pos.oldpos.folder` looks them up.

**The modifiers' names** are in the old POS's `MENU.DAT`: a 200-byte head and records of 200 bytes, each a
code (6 chars) and a name (31 chars). A modifier `07` on a dish is the record `~07`, BRN RICE.

**Sent or not.** Every dish the file holds is read, and each says whether the old POS has sent it
(`OldLine.sent`). A dish saved and not sent yet (an order saved with F4, one held for a later time) goes on
the check here as a dish that was not sent, and is sent here when the old POS sends it.

**A record caught half written.** The file is copied while the terminals write to it. A record whose dishes
do not add up to its subtotal, or whose number is not its place in the file, is left out of this reading
(`Reading.torn`) and read from the next copy.
"""

from __future__ import annotations

import struct
from collections.abc import Mapping
from dataclasses import dataclass, replace
from decimal import Decimal

from .place import OldLine, OldOrder

RECORD = 2384
HEAD = 512
DISH = 36
DISHES = 52
MENU_RECORD = 200
MOST_ORDERS = 900
"""The highest number the old POS gives an order in a day: its `DEAL.EXE` takes none past it
(docs/old-pos-orders.md, "How the old POS uses its file")."""
CUSTOMERS = "CUSTOMER.DAT"
CUSTOMER_RECORD = 512
PHONE_DIGITS = 10
"""How many digits of a phone number say whose it is: the old POS keeps the area code and the number."""
REMARKS_AT = (122, 344)
REMARK = 57
TABLE = 8
DELIVER = 1
"""The kind of an order that is brought to the customer (the old POS's `DELIVER`; seen on the live file of
13 December 2026, where order 14 was rung as a delivery). Its other two ways out of the door, `CARRY OUT`
(2) and `WALK IN` (4), are to-go orders alike here."""
MARKS = {"~": "", "/": "NO ", "+": "EXTRA ", "-": "LIGHT ", "*": "ONLY "}
"""The mark in front of a modifier, and the word it prints as."""
PRINTERS = ((1, "wok1"), (4, "sushi"), (2, "fryer"), (128, "bar"), (8, "takeout"))
"""The old POS's printers by their bit (chef, sushi bar, appetizers, bar, takeout counter), each as the station
here that stands in its place (docs/original-pos.md), in the order a dish that printed at several is placed."""
CENTS = Decimal(100)

assert HEAD + DISHES * DISH == RECORD


@dataclass(frozen=True)
class Reading:
    """One reading of the order file: its orders, and the numbers of the records left out because they were
    caught half written."""

    orders: tuple[OldOrder, ...]
    torn: tuple[int, ...] = ()


def _text(raw: bytes) -> str:
    return " ".join(raw.split(b"\0")[0].decode("cp437", "replace").split())


@dataclass(frozen=True)
class OldMenu:
    """What the old POS's MENU.DAT says: its modifiers by code without the `~` (`07`: BRN RICE), and its
    dishes' own names by code (`W13`: MAI TAI), for a dish the menu here does not have."""

    modifiers: Mapping[str, str]
    dishes: Mapping[str, str]


def read_menu(menu_dat: bytes) -> OldMenu:
    modifiers: dict[str, str] = {}
    dishes: dict[str, str] = {}
    for at in range(MENU_RECORD, len(menu_dat) - MENU_RECORD + 1, MENU_RECORD):
        record = menu_dat[at : at + MENU_RECORD]
        code, name = _text(record[0:6]), _text(record[6:37])
        if not name.strip("-*"):
            continue  # no name, or a row of dashes: a line the old POS draws between its modifiers
        if code.startswith("~"):
            if len(code) > 1:
                modifiers.setdefault(code[1:], name)
        elif code[:1].isalnum():
            dishes.setdefault(code, name.lstrip("<> "))  # the bar's names begin with a mark that sorts them
    return OldMenu(modifiers, dishes)


def station_of(printers: int) -> str | None:
    """Where the old POS printed a dish, from its printers' bits: the first kitchen printer of them, and
    the takeout counter when it is the only one."""
    for bit, station in PRINTERS:
        if printers & bit:
            return station
    return None


def _modifiers(dish: bytes, names: Mapping[str, str]) -> list[str]:
    said = []
    for at in (12, 18):
        mark, code = chr(dish[at]), _text(dish[at + 1 : at + 5])
        if not code or mark not in MARKS or code not in names:
            continue
        said.append(MARKS[mark] + names[code])
    return said


def _carries_on(dish: bytes) -> bool:
    """Whether a row with no code still carries the dish before it on: it holds a modifier's code, were it
    one whose words the old POS's menu no longer has."""
    return any(dish[at] in b"~/+-*" and dish[at + 1] != 0 for at in (12, 18))


def read_order(record: bytes, place: int, menu: OldMenu, *, by_subtotal: bool = True) -> OldOrder | None:
    """The order in one record, or None for a record that is empty or was caught half written.

    `by_subtotal`: a record whose rows do not add up to its subtotal is taken for one caught half written.
    That holds for a finished day, not for an order still open: the old POS saves dishes rung later before
    it writes their subtotal (seen on 13 December 2026: an open order of seventeen rows whose subtotal was
    its first two dishes'). So a reader that knows a record is whole another way (`pos.oldpos.folder` reads
    the file twice and takes a record only when both reads agree) does not ask it."""
    if len(record) != RECORD:
        return None
    kind, subtotal, count, number = (
        struct.unpack_from("<h", record, 2)[0],
        struct.unpack_from("<i", record, 8)[0],
        struct.unpack_from("<i", record, 48)[0],
        struct.unpack_from("<h", record, 136)[0],
    )
    if number != place or not 0 <= count <= DISHES:
        return None
    lines: list[OldLine] = []
    added = 0
    carries = False  # the row before was a dish, or carried one on: a row of modifiers alone belongs to it
    for slot in range(count):
        dish = record[HEAD + slot * DISH : HEAD + (slot + 1) * DISH]
        price, qty = struct.unpack_from("<ih", dish, 0)
        code = _text(dish[6:11])
        added += price * qty
        mods = _modifiers(dish, menu.modifiers)
        if not code:
            if mods and carries:
                # two more modifiers for the dish before it
                last = lines[-1]
                lines[-1] = replace(last, mods=(*last.mods, *mods))
            elif not _carries_on(dish):
                carries = False  # a blanked row: a dish that was deleted, or a row never used
            continue
        carries = True
        lines.append(
            OldLine(
                slot + 1,
                code,
                max(1, qty),
                Decimal(price) / CENTS,
                tuple(mods),
                name=menu.dishes.get(code, ""),
                station=station_of(dish[35]),
                sent=dish[31] == 1,
            )
        )
    if by_subtotal and added != subtotal:
        return None
    phone = _text(record[259:274])
    # The city is there on every order (the old POS fills in its own town), so it says nothing by itself:
    # an address is a street somebody typed, and the city with it.
    street = _text(record[168:208])
    address = ", ".join(part for part in (street, _text(record[209:239])) if part) if street else ""
    table = kind == TABLE
    return OldOrder(
        number=str(number),
        kind="table" if table else "delivery" if kind == DELIVER else "togo",
        table=_text(record[448:451]) if table else "",
        server=_text(record[247:250]) if table else "",
        name=_text(record[138:167]),
        phone=phone if sum(c.isdigit() for c in phone) >= 7 else "",
        address=address,
        message=_text(record[313:331]),
        arrival=_arrival(record[240:244]),
        paid=record[258] == 1,
        lines=tuple(lines),
    )


def _arrival(raw: bytes) -> str:
    """The time an order is wanted for as the record has it (`1730`), as a clock says it (`17:30`); "" for
    a record that names none, or what is no time of day."""
    if len(raw) != 4 or not (raw.isascii() and raw.isdigit()):
        return ""
    hour, minute = int(raw[:2]), int(raw[2:])
    return f"{hour:02d}:{minute:02d}" if hour < 24 and minute < 60 else ""


def phone_digits(raw: bytes | str) -> str:
    """A phone number as the old POS's two files can be set against each other: its digits, the first ten
    of them. "" for what is no whole number (the area code alone, which the order form fills in)."""
    text = raw.split(b"\0")[0].decode("cp437", "replace") if isinstance(raw, bytes) else raw
    digits = "".join(char for char in text if char.isascii() and char.isdigit())[:PHONE_DIGITS]
    return digits if len(digits) == PHONE_DIGITS else ""


def order_phone(record: bytes) -> str:
    """The phone number on an order's record, as `phone_digits` says it."""
    return phone_digits(record[259:274])


def customer_phone(record: bytes) -> str:
    """The phone number a record of `CUSTOMER.DAT` is kept under, as `phone_digits` says it."""
    return phone_digits(record[0:14])


def customer_remarks(record: bytes) -> tuple[str, ...]:
    """The remark lines of one record of `CUSTOMER.DAT`, those that say anything, in their order."""
    lines = (_text(record[at : at + REMARK]) for at in REMARKS_AT)
    return tuple(line for line in lines if line)


def read_orders(data: bytes, menu: OldMenu) -> Reading:
    """Every order in a copy of the day's file. A copy cut short in its last record loses only that one."""
    orders: list[OldOrder] = []
    torn: list[int] = []
    for place in range(1, (len(data) + RECORD - 1) // RECORD):
        record = data[place * RECORD : (place + 1) * RECORD]
        if not any(record[:HEAD]):
            continue
        order = read_order(record, place, menu)
        if order is None:
            torn.append(place)
        else:
            orders.append(order)
    return Reading(tuple(orders), tuple(torn))


__all__ = [
    "CUSTOMERS",
    "CUSTOMER_RECORD",
    "MOST_ORDERS",
    "PHONE_DIGITS",
    "RECORD",
    "OldMenu",
    "Reading",
    "customer_phone",
    "customer_remarks",
    "order_phone",
    "phone_digits",
    "read_menu",
    "read_order",
    "read_orders",
    "station_of",
]
