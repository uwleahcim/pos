"""What a paper knows of its order and of the restaurant, for a layout to print (part of
`pos.printing.layouts`).

`context_of` is what each placeholder (`{order_no}`, `{restaurant_phone}`) stands for on a paper, and
`interpolate` puts them into a text. The `_bill_...` helpers are the lines of a bill that several fields
are made of (who it is delivered to, the channel and the server, the sums), and `place_of` is what the
restaurant says of itself on a bill.
"""

from __future__ import annotations

import re
from collections.abc import Mapping
from decimal import Decimal, InvalidOperation
from urllib.parse import quote_plus

from ...localtime import clock_words
from ...restaurant import Restaurant, carried_over
from ..bill import ZERO, Bill
from ..labels import BagLabels
from ..pack import PackSheet
from ..ticket import Ticket

# Bill & template helpers -----------------------------------------------------------------------------------


def decimal_of(text: str | None) -> Decimal:
    if not text:
        return ZERO
    try:
        return Decimal(text.replace(",", "").replace("$", "").strip())
    except InvalidOperation:
        return ZERO


def bill_delivery_parts(bill: Bill) -> tuple[bool, str, str, str]:
    is_dlv = bill.order_type == "delivery" or bool(bill.deliver)
    addr = bill.address.strip()
    phone = bill.phone.strip()
    dnote = bill.delivery_note.strip()
    if bill.deliver:
        other_lines: list[str] = []
        for text in bill.deliver:
            if text.startswith("Phone "):
                if not phone:
                    phone = text[6:].strip()
            else:
                other_lines.append(text)
        if not addr and other_lines:
            addr = other_lines[0]
        if not dnote and len(other_lines) > 1:
            dnote = " · ".join(other_lines[1:])
    if is_dlv and not addr:
        addr = "No address was given"
    return is_dlv, addr, phone, dnote


def bill_channel_and_server(bill: Bill) -> tuple[str, str]:
    ch = bill.channel.strip()
    srv = f"Server {bill.server.strip()}" if bill.server.strip() else ""
    who = bill.who.strip()
    if who:
        if "Server " in who:
            before, after = who.split("Server ", 1)
            if not ch and before.strip():
                ch = before.strip()
            if not srv and after.strip():
                srv = f"Server {after.strip()}"
        elif not ch and not srv:
            ch = who
    return ch, srv


def bill_sums_parts(
    bill: Bill,
) -> tuple[
    list[tuple[str, str]],
    list[tuple[str, str]],
    list[tuple[str, str]],
    list[tuple[str, str]],
]:
    sub_rows = [(lbl, amt) for lbl, amt in bill.sums if lbl == "Subtotal"]
    if not sub_rows and bill.subtotal:
        sub_rows = [("Subtotal", bill.subtotal)]
    if bill.discounts or bill.charges or bill.taxes:
        return sub_rows, list(bill.discounts), list(bill.charges), list(bill.taxes)
    disc_rows: list[tuple[str, str]] = []
    charge_rows: list[tuple[str, str]] = []
    tax_rows: list[tuple[str, str]] = []
    in_tax_exempt = False
    for lbl, amt in bill.sums:
        if lbl == "Subtotal":
            in_tax_exempt = False
            continue
        if lbl.startswith("Sales tax") or lbl == "Tax exempt":
            tax_rows.append((lbl, amt))
            in_tax_exempt = lbl == "Tax exempt"
        elif in_tax_exempt and not amt and lbl.startswith("  "):
            tax_rows.append((lbl, amt))
        elif amt.startswith("-"):
            in_tax_exempt = False
            disc_rows.append((lbl, amt))
        else:
            in_tax_exempt = False
            charge_rows.append((lbl, amt))
    return sub_rows, disc_rows, charge_rows, tax_rows


def place_of(bill: Bill, place: Restaurant | None = None) -> Restaurant:
    """What the restaurant says of itself on `bill`: what the bill was made with, else what the printing was
    handed (`place`). A bill made with its top lines alone (`head`) says them as it always did: the first is
    the name, the rest stand where the address does."""
    if bill.place is not None:
        return bill.place
    if bill.head:
        return carried_over(bill.head)
    return place or Restaurant()


def context_of(
    paper: Ticket | Bill | PackSheet | BagLabels, *, location: str = "", place: Restaurant | None = None
) -> dict[str, str]:
    """What each placeholder (`{order_no}`, `{restaurant_phone}`) stands for on `paper`. `location` is the
    restaurant's name and `place` the rest it says of itself; a bill knows its own (`place_of`)."""
    at = paper.at
    order_id = paper.order_id
    address = ""
    base = {
        "order_id": order_id,
        "short_id": order_id[-8:],
        "date": f"{at:%Y-%m-%d}",
        "time": clock_words(at),
        "location": location if location and location != "the restaurant" else "",
        "order_no": "",
        "ticket_no": "",
        "table": "",
        "guests": "",
        "customer": "",
        "channel": "",
        "server": "",
        "station": "",
        "total": "",
        "subtotal": "",
        "cent_rule": "",  # a bill's: how its check rounds to the cent, for the tips it suggests
        "due": "",
        "address": "",
        "address_url": "",
        "maps_url": "",
        "phone": "",
        "delivery_note": "",
        **(place_of(paper, place) if isinstance(paper, Bill) else place or Restaurant()).words(),
    }
    if isinstance(paper, Ticket):
        due = ""
        if paper.money and paper.money.owing:
            due = paper.money.words.replace("NOT PAID", "").strip().lstrip("$")
        address = paper.address.strip()
        tot = paper.total or due
        base.update(
            {
                "order_no": str(paper.order_no) if paper.order_no is not None else "",
                "ticket_no": str(paper.ticket_no),
                "table": paper.table,
                "guests": str(paper.guests) if paper.guests else "",
                "customer": paper.customer,
                "channel": paper.channel.replace("_", " ").capitalize() if paper.channel else "",
                "server": paper.server,
                "station": paper.station,
                "total": tot,
                "subtotal": paper.subtotal or tot,
                "due": due,
                "phone": paper.phone.strip(),
                "delivery_note": paper.delivery_note.strip(),
            }
        )
    elif isinstance(paper, Bill):
        _, dlv_addr, phone, dnote = bill_delivery_parts(paper)
        ch, _ = bill_channel_and_server(paper)
        address = "" if dlv_addr == "No address was given" else dlv_addr
        base.update(
            {
                "order_no": str(paper.order_no) if paper.order_no is not None else "",
                "table": paper.table,
                "guests": str(paper.guests) if paper.guests else "",
                "customer": paper.customer,
                "channel": ch,
                "server": paper.server,
                "total": paper.total,
                "subtotal": paper.subtotal or paper.total,
                "cent_rule": paper.cent_rule,
                "due": paper.due if paper.due is not None else paper.total,
                "phone": phone,
                "delivery_note": dnote,
            }
        )
    elif isinstance(paper, PackSheet):
        due = ""
        if paper.money and paper.money.owing:
            due = paper.money.words.replace("NOT PAID", "").strip().lstrip("$")
        address = paper.address.strip()
        tot = paper.total or due
        base.update(
            {
                "order_no": str(paper.order_no) if paper.order_no is not None else "",
                "guests": str(paper.guests) if paper.guests else "",
                "customer": paper.customer,
                "channel": paper.channel.replace("_", " ").capitalize() if paper.channel else "",
                "total": tot,
                "subtotal": paper.subtotal or tot,
                "due": due,
                "phone": paper.phone.strip(),
                "delivery_note": paper.note.strip(),
            }
        )
    elif isinstance(paper, BagLabels):
        address = paper.address.strip()
        base.update(
            {
                "order_no": str(paper.order_no) if paper.order_no is not None else "",
                "customer": paper.customer,
                "total": paper.total,
                "subtotal": paper.subtotal or paper.total,
                "phone": paper.phone.strip(),
            }
        )
    if address:
        encoded = quote_plus(address)
        base["address"] = address
        base["address_url"] = encoded
        base["maps_url"] = f"https://maps.google.com/?q={encoded}"
    return base


def interpolate(template: str, ctx: Mapping[str, str]) -> str:
    def sub(match: re.Match[str]) -> str:
        key = match.group(1)
        return ctx[key] if key in ctx else match.group(0)

    return re.sub(r"\{([a-z0-9_]+)\}", sub, template)
