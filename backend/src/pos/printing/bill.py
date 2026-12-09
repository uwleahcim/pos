"""The guest's bill on paper: the check as the hub reckons it (`pos.orders.check.check_for`), so the paper
says what the screen says, to the cent.

A `Bill` is data, like a kitchen `Ticket`: `bill_for` makes one from an order's check and its fields, and
`render_bill` turns it into the bytes for a printer in its own language. From the top: the restaurant's own
lines (its name, big, its address and its phone number: `pos.restaurant`), the table or the order's number
with the time, for
an order that is delivered where it goes (the address, the customer's number, what was said for the driver),
each dish with what it costs and its choices under it, the subtotal, every discount and charge by name, sales
tax as ONE line (the split by jurisdiction is for the back office), the total, what was paid and what is
still due, what the guest has in points where the location turned that on (`points`, the words of
`pos.orders.points.bill_words`), and the location's closing lines.

Only the right-hand column adds up: a choice's own price ("+1.00") and a comp on a dish ("-48.00") stand in
the words under the dish, since the dish's amount already holds its choices and the comp is taken off below
the subtotal, where the screen takes it off too.

A table that pays on several checks (`pos.orders.split`) gets a bill for each: the check's own dishes (a
shared dish with this check's part of it, "1/3 of 18.00"), its part of every discount, charge and the tax,
and its own total. A table that splits evenly gets the whole bill once for each part, with the part under
the total.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass, field
from datetime import datetime
from decimal import Decimal
from typing import Any

from .. import localtime
from ..money import read
from ..orders.bags import bag_names, bag_words
from ..restaurant import Restaurant
from ..sync.oplog import in_words, is_delivery, is_tab, is_to_go, table_in_words, whole_number
from .printers import PRINTER_ID
from .ticket import builder

ZERO = Decimal(0)
PAID_AS = {"cash": "Paid cash", "card": "Paid card"}
"""How a payment reads on the bill by its method; one taken outside the POS (`elsewhere`) is just "Paid"."""


@dataclass(frozen=True)
class BillLine:
    qty: int
    name: str
    amount: str  # what the dish comes to with its choices, for its quantity: "33.90"
    notes: tuple[tuple[str, int], ...] = ()  # under the dish, (words, how far in): its choices, then a comp


@dataclass(frozen=True)
class Bill:
    order_id: str
    where: str  # "Table 12", "Order #7", "Bar tab"
    lines: tuple[BillLine, ...]
    total: str
    detail: str = ""  # beside `where`: "4 guests", the name on a to-go order or on a tab
    who: str = ""  # under it: "Server Amy", "Phone"
    note: str = ""  # under that, on one of a split table's bills: "One of 3 checks at this table"
    # For an order that is delivered (docs/delivery.md), what the driver reads off the paper that goes with
    # the bag: where it goes, the number to call from the door, and what was said about getting in.
    deliver: tuple[str, ...] = ()
    # the restaurant's own lines at the top of a bill nobody laid out by hand: the first prints big
    head: tuple[str, ...] = ()
    # between the dishes and the total: subtotal, discounts, charges, tax; a row with no amount is words only
    sums: tuple[tuple[str, str], ...] = ()
    paid: tuple[tuple[str, str], ...] = ()  # under the total: each payment; a row with no amount is words only
    # One part of a check split evenly: ("Part 2 of 4", "23.46"). It prints big under the total, and what
    # was paid and is due is then this part's.
    share: tuple[str, str] | None = None
    due: str | None = None  # what is still owed once something was paid; None while nothing was
    # under what is due, where the location's bills say the guest's points: words only, in the middle
    points: tuple[str, ...] = ()
    foot: tuple[str, ...] = ()
    at: datetime = field(default_factory=localtime.now)
    reprinted_from: str | None = None  # the printer this bill was for, on the copy a fallback printer gets
    order_type: str = ""  # dine_in | takeout | delivery | catering | tab
    is_paid: bool = False  # settled in full (a paid receipt)
    subtotal: str = ""  # food and drink before discounts/tax, for suggested tips
    # the rule its check rounds to the cent by (`pos.money.ROUNDINGS`), for the tips it suggests; none: the standard
    cent_rule: str = field(default="", compare=False)
    table: str = ""
    server: str = ""
    order_no: int | None = None
    customer: str = ""
    address: str = field(default="", compare=False)
    phone: str = field(default="", compare=False)
    delivery_note: str = field(default="", compare=False)
    channel: str = field(default="", compare=False)
    guests: int | None = field(default=None, compare=False)
    discounts: tuple[tuple[str, str], ...] = field(default=(), compare=False)
    charges: tuple[tuple[str, str], ...] = field(default=(), compare=False)
    taxes: tuple[tuple[str, str], ...] = field(default=(), compare=False)
    # What the restaurant says of itself, each detail by itself, for a bill laid out by hand
    # (`pos.printing.layouts`): its name, address, phone, fax, email, website and hours. `head` is its name,
    # address and phone. None on a bill that was made with `head` alone: the first of those lines is then
    # the name and the rest the address.
    place: Restaurant | None = field(default=None, compare=False)


def _amount(value: Any) -> str:
    return f"{read(value):,.2f}"


def _rate(pct: Any) -> str:
    """7.00 -> 7, 6.25 -> 6.25: the rate as the check on screen says it."""
    value = read(pct)
    return str(value.quantize(Decimal(1))) if value == value.to_integral_value() else str(value.normalize())


def clock_words(at: datetime) -> str:
    return f"{at.hour % 12 or 12}:{at:%M} {'AM' if at.hour < 12 else 'PM'}"


def day_words(at: datetime) -> str:
    return f"{at:%b} {at.day}, {at.year}"


def bill_for(
    check: Mapping[str, Any],
    fields: Mapping[str, Any],
    *,
    head: tuple[str, ...] = (),
    foot: tuple[str, ...] = (),
    at: datetime | None = None,
    number: int | None = None,
    points: tuple[str, ...] = (),
    place: Restaurant | None = None,
) -> Bill:
    """The bill for an order: `check` is its check as the hub reckons it, `fields` what the order says of
    itself (table, guests, server, the number and name of a to-go order). `number` asks for one of a split
    table's checks (`check["checks"]`) instead of the whole table's; a number the table has no check for
    gives the whole. `points` are the lines about the guest's points, for a location whose bills say them.
    `place` is what the restaurant says of itself; it heads the bill where no `head` is given."""
    if place is not None and not head:
        head = place.head()
    parts = list(check.get("checks") or ())
    part = next((p for p in parts if p.get("check") == number), None) if number is not None else None
    even = (check.get("split") or {}).get("by") == "even"
    own = check if part is None or even else part  # whose dishes and sums the paper lists
    owed = check if part is None else part  # whose payments and what is due

    discounts = [d for d in own.get("discounts") or () if read(d.get("amount")) > ZERO]
    names = {row["line_id"]: str(row["name"]) for row in check.get("lines") or ()}
    lines = []
    for row in own.get("lines") or ():
        notes = []
        shared = len(row.get("shared") or ())
        if shared:  # this check's part of a dish: the choices' own prices are the whole dish's, so not said
            notes.append((f"1/{shared + 1} of {_amount(row.get('of'))}", 0))
        for m in row.get("modifiers") or ():
            price = ZERO if shared else read(m.get("amount"))
            change = f" {'+' if price > ZERO else '-'}{_amount(abs(price))}" if price != ZERO else ""
            notes.append((f"{m['label']}{change}", int(m.get("depth") or 0)))
        # a comp or a discount on this dish: said here so the guest sees which dish, taken off below
        for d in discounts:
            if d.get("line_id") == row["line_id"]:
                notes.append((f"{d['name']} -{_amount(d['amount'])}", 0))
        lines.append(BillLine(int(row.get("qty") or 1), str(row["name"]), _amount(row.get("total")), tuple(notes)))

    discount_rows: list[tuple[str, str]] = []
    for d in discounts:
        on = names.get(d.get("line_id"))
        discount_rows.append((f"{d['name']}, {on}" if on else str(d["name"]), f"-{_amount(d['amount'])}"))
    charge_rows = [(str(c["name"]), _amount(c.get("amount"))) for c in own.get("charges") or ()]
    tax_rows: list[tuple[str, str]] = []
    exempt = check.get("tax_exempt")
    if isinstance(exempt, Mapping):
        # a check a manager marked exempt: no tax, and for whom, under which certificate
        tax_rows.append(("Tax exempt", _amount(own.get("tax"))))
        tax_rows.append((f"  {exempt.get('organisation') or ''}", ""))
        tax_rows.append((f"  Certificate {exempt.get('certificate') or ''}", ""))
    else:
        tax_rows.append((f"Sales tax {_rate(check.get('tax_rate_pct'))}%", _amount(own.get("tax"))))
    sums = [("Subtotal", _amount(own.get("subtotal"))), *discount_rows, *charge_rows, *tax_rows]

    total, paid_so_far = read(owed.get("total")), read(owed.get("paid"))
    paid = []
    for p in owed.get("payments") or ():
        paid.append((PAID_AS.get(str(p.get("method")), "Paid"), f"-{_amount(p.get('amount'))}"))
        handed, took = read(p.get("tendered")), read(p.get("amount"))
        if p.get("tendered") not in (None, "") and handed > took:
            paid.append((f"   {_amount(handed)} handed over, {_amount(handed - took)} change", ""))
    if paid_so_far > total:  # a dish taken off after the check was paid
        paid.append((f"Paid {_amount(paid_so_far - total)} more than the total", ""))

    # each as words or a whole number, or not said: a name a screen cleared with null is no name, and a log
    # from before the door may hold anything there (`pos.sync.oplog.in_words`)
    table = table_in_words(fields)
    guests, number_of_day = whole_number(fields, "guests"), whole_number(fields, "order_no")
    clean_guests = guests if guests is not None and guests > 0 else None
    channel = in_words(fields, "channel").replace("_", " ").capitalize()
    served_by, customer = in_words(fields, "server"), in_words(fields, "customer_name")
    server = f"Server {served_by}" if served_by else ""
    if table:
        where = f"Table {table}"
        detail = f"{clean_guests} guest{'' if clean_guests == 1 else 's'}" if clean_guests else ""
        who = server
    elif is_tab(fields):  # a bar tab that has not sat down: called by the name on it
        where = "Bar tab"
        detail = customer
        who = server
    else:
        where = f"Order #{number_of_day}" if number_of_day is not None else (f"{channel} order" if channel else "Order")
        detail = customer
        who = "  ".join(part for part in (channel if number_of_day is not None else "", server) if part)
    note, share = "", None
    if part is not None and even:
        share = (f"Part {part['check']} of {len(parts)}", _amount(part.get("total")))
    elif part is not None and _bags_check(check, fields, part["check"]):
        # A to-go order paid a check a bag (`pos.orders.bags`: its dish's seat is its bag, so a check "by
        # seat" is a bag's): the bill is called by its bag, with what the bag is called.
        words = bag_words(part["check"], bag_names(fields))
        detail = f"B{words[1:]}"
        note = f"One of {len(parts)} checks, one for each bag"
    elif part is not None:
        detail = f"Check {part['check']}"
        on = "at this table" if table else "on this tab" if is_tab(fields) else "on this order"
        note = f"One of {len(parts)} checks {on}"
    customer_phone = " ".join(in_words(fields, "phone").split())
    deliver: list[str] = []
    delivery_address = ""
    delivery_note = ""
    if is_delivery(fields):
        said = [" ".join(in_words(fields, name).split()) for name in ("address", "phone", "event_note")]
        delivery_address = said[0]
        delivery_note = said[2]
        deliver = [said[0] or "No address was given", *([f"Phone {said[1]}"] if said[1] else []), *said[2:3]]
        deliver = [text for text in deliver if text]
    if is_delivery(fields):
        order_kind = "delivery"
    elif is_tab(fields):
        order_kind = "tab"
    elif table:
        order_kind = "dine_in"
    elif str(fields.get("channel") or fields.get("order_type") or "") == "catering":
        order_kind = "catering"
    else:
        order_kind = "takeout"
    due_money = read(owed.get("due"))
    settled = due_money <= ZERO and (bool(paid) or total <= ZERO)
    return Bill(
        order_id=str(check.get("order_id") or ""),
        where=where,
        detail=detail,
        who=who,
        note=note,
        deliver=tuple(deliver),
        lines=tuple(lines),
        total=_amount(check.get("total") if even else total),
        head=tuple(head),
        sums=tuple(sums),
        paid=tuple(paid),
        share=share,
        due=_amount(owed.get("due")) if paid else None,
        points=tuple(points),
        foot=tuple(foot),
        at=at or localtime.now(),
        order_type=order_kind,
        is_paid=settled,
        subtotal=_amount(own.get("subtotal")),
        cent_rule=str(check.get("cent_rule") or ""),
        table=table,
        server=served_by,
        order_no=number_of_day,
        customer=customer,
        address=delivery_address,
        phone=customer_phone,
        delivery_note=delivery_note,
        channel=channel,
        guests=clean_guests,
        discounts=tuple(discount_rows),
        charges=tuple(charge_rows),
        taxes=tuple(tax_rows),
        place=place,
    )


def _bags_check(check: Mapping[str, Any], fields: Mapping[str, Any], number: Any) -> bool:
    """Whether check `number` of this order is a bag's: a to-go order split "by seat", where a dish's seat is
    the bag it leaves in, and a bag by that number (one a dish is in, or one that was given a name). A check
    somebody made by hand beside the bags' is a number like any other."""
    if (check.get("split") or {}).get("by") != "seat" or not is_to_go(fields):
        return False
    return number in bag_names(fields) or any(row.get("seat") == number for row in check.get("lines") or ())


def render_bill(bill: Bill, *, dots: int = 576, font: str | None = None, dialect: str = "escpos") -> bytes:
    """The print job for one bill (`dialect` escpos or star). Deterministic for the same inputs. No buzzer:
    a bill comes out where a person is standing waiting for it."""
    b = builder(dialect, dots=dots, font=font)
    if bill.reprinted_from:
        # A fallback printer's copy: whoever stands there carries it out front, and tears this strip off.
        b.line(f"{bill.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
        b.feed(1)
    named = bill.place is None or bool(bill.place.name)  # a restaurant with no name has no line to print big
    for i, text in enumerate(bill.head):
        b.line(text, big=named and i == 0, bold=named and i == 0, center=True)
    if bill.head:
        b.rule()
    b.columns("  ".join(part for part in (bill.where, bill.detail) if part), clock_words(bill.at), bold=True)
    b.columns(bill.who, day_words(bill.at))
    if bill.note:
        b.line(bill.note)
    if bill.deliver:
        b.rule()
        b.line("DELIVERY", big=True, bold=True)
        for text in bill.deliver:
            b.line(text, bold=True)
    b.rule()
    for line in bill.lines:
        b.columns(f"{line.qty} ".ljust(3) + line.name, line.amount, hang="   ")
        for words, depth in line.notes:
            b.line(f"{'   ' + '  ' * depth}{words}")
    b.rule()
    for label, amount in bill.sums:
        b.columns(label, amount) if amount else b.line(label)
    b.rule()
    if bill.share is None:
        b.columns("TOTAL", f"${bill.total}", bold=True, big=True)
    else:  # the table's total, then this guest's part of it, which is the figure to pay
        b.columns("TOTAL", f"${bill.total}", bold=True)
        b.columns(bill.share[0].upper(), f"${bill.share[1]}", bold=True, big=True)
    for label, amount in bill.paid:
        b.columns(label, amount) if amount else b.line(label)
    if bill.due is not None:
        if Decimal(bill.due.replace(",", "")) > ZERO:
            b.columns("DUE", f"${bill.due}", bold=True, big=True)
        else:
            b.line("PAID IN FULL", bold=True, center=True)
    if bill.points:
        b.rule()
    for text in bill.points:
        b.line(text, center=True)
    if bill.foot:
        b.rule()
    for text in bill.foot:
        b.line(text, center=True)
    b.feed(1)
    b.line(f"{bill.order_id[-8:]}  {bill.at:%Y-%m-%d %H:%M:%S}".strip(), center=True)
    b.feed(2).cut()
    return bytes(b)


SAMPLE = Bill(
    order_id="0193f2a7-sample-bill",
    where="Table 12",
    detail="4 guests",
    who="Server Amy",
    lines=(
        BillLine(1, "General Gao's Chicken (Qt)", "25.95", (("Brown rice +1.00", 0), ("Extra Add shrimp +8.00", 0))),
        BillLine(2, "Hot & Sour Soup", "7.90"),
        BillLine(1, "Peking Duck", "48.00", (("Manager comp -48.00", 0),)),
    ),
    sums=(
        ("Subtotal", "81.85"),
        ("Manager comp, Peking Duck", "-48.00"),
        ("Sales tax 7%", "2.37"),
    ),
    total="36.22",
    paid=(("Paid cash", "-20.00"),),
    due="16.22",
    order_type="dine_in",
    is_paid=False,
    subtotal="81.85",
    table="12",
    server="Amy",
)
"""What the bill settings' sample prints, under the texts being tried: every kind of row a real bill can have."""


# --- its setting, as a manager may set it -------------------------------------------------------------------------

BILL_LINES_MAX = 8
"""The most lines the top or the foot of a bill may have: a name, an address, a phone, hours, a thank-you."""
BILL_LINE_MAX = 64
"""The longest such line; one longer than the paper is wide goes on over the next."""
DEFAULT_BILL: dict[str, Any] = {"printer": None, "header": [], "footer": ["Thank you!"]}
"""The `bill` setting to start with."""


def _bill_lines(value: Any, what: str) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list | tuple) or not all(isinstance(text, str) for text in value):
        raise ValueError(f"the {what} of the bill is a list of lines")
    # a line is one line: whatever a paste brought along (tabs, line ends) becomes a space
    lines = [" ".join(text.split()) for text in value]
    while lines and not lines[0]:
        lines.pop(0)
    while lines and not lines[-1]:
        lines.pop()
    if len(lines) > BILL_LINES_MAX:
        raise ValueError(f"the {what} of the bill is at most {BILL_LINES_MAX} lines")
    for text in lines:
        if len(text) > BILL_LINE_MAX:
            raise ValueError(f"a line at the {what} of the bill is at most {BILL_LINE_MAX} characters")
    return lines


def clean_bill(data: Mapping[str, Any]) -> dict[str, Any]:
    """The guest's bill as the app may set it, checked: `printer`, the id of the printer bills print at (null
    or empty for the location's usual one), and `header` and `footer`, each a list of lines (an empty line
    between two others is a gap; the ones at either end are dropped). Raises ValueError on a bad value."""
    printer = data.get("printer")
    if printer in ("", None):
        printer = None
    elif not isinstance(printer, str) or not PRINTER_ID.match(printer):
        raise ValueError(f"the bill's printer is a printer's id, not {printer!r}")
    return {
        "printer": printer,
        "header": _bill_lines(data.get("header"), "top"),
        "footer": _bill_lines(data.get("footer"), "foot"),
    }
