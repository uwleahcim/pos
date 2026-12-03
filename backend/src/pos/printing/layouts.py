"""Customizable paper layouts and profiles for kitchen tickets, guest bills, receipts, pack sheets and bag labels.

A location's `print_layouts` setting holds:

- `profiles`: named profiles for `ticket`, `bill`, `pack` and `labels`. Each `doc_type` keeps one default
  fallback profile (`is_default: true`), and a manager can customize built-in profiles or add conditional ones
  (for example a Paid Receipt when `payment_state == "paid"`, a Delivery Bill, a Bar Ticket on the bar station,
  or a To-Go Bag Ticket).
- `logos`: 1-bit monochrome images uploaded or made in the editor, referenced by `logo` elements across
  profiles so an image is stored once.

When a profile has not been changed from the standard layout of its document type (`is_standard_profile`),
the paper is rendered by the standard renderer (`render`, `render_bill`, `render_pack`, `render_labels`),
byte for byte as before. Once a manager turns a field off, reorders fields, changes sizes or paper width, or
adds a 2D barcode, logo, custom text, tip guide, rule or spacer, the layout renderer walks `elements` in the
manager's order.
"""

from __future__ import annotations

import base64
import copy
import re
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import replace
from datetime import datetime, timedelta
from decimal import Decimal, InvalidOperation
from typing import Any
from urllib.parse import quote_plus

from .. import localtime
from ..orders.bags import bag_title, by_bag
from . import barcodes
from .bill import SAMPLE, ZERO, Bill, _clock, _day, render_bill
from .escpos import Builder
from .labels import BagLabels, render_labels
from .pack import HANDOVER_WORDS, PackSheet, _many, render_pack
from .script import GRID_BORDERS, GRID_VALIGNS, ScriptBuilder
from .ticket import _SAME, DEMO, NOTED, TEST_WORDS, Money, Ticket, TicketLine, _in_order, builder, render

DOC_TYPES = ("ticket", "bill", "pack", "labels")
TEXT_SIZES = ("small", "normal", "tall", "large", "xlarge")
GRAPHIC_SIZES = ("small", "medium", "large", "full")
ALIGNS = ("left", "center", "right")
RULE_STYLES = ("dashed", "double", "solid", "stars")
ELEMENT_KINDS = ("field", "logo", "barcode_2d", "custom_text", "tip_guide", "divider", "spacer", "grid_row")
PAPER_WIDTHS = ("80mm", "58mm")
ORDER_TYPES = ("dine_in", "takeout", "delivery", "catering", "tab")
TICKET_KINDS = ("new", "modify", "void", "allergy", "moved", "bag", "bags")
PAYMENT_STATES = ("any", "unpaid", "paid")

MAX_PROFILES = 32
MAX_ELEMENTS = 64
MAX_CELLS_PER_ROW = 4
MAX_CELL_ELEMENTS = 16
MAX_LOGOS = 16
MAX_LOGO_B64 = 32_000
MAX_TEXT_LEN = 512

PLACEHOLDERS: tuple[dict[str, str], ...] = (
    {"token": "{address}", "label": "Delivery address", "about": "Customer street address on a delivery order"},
    {"token": "{maps_url}", "label": "Delivery Maps link", "about": "Maps URL opening the delivery address"},
    {"token": "{address_url}", "label": "URL-encoded address", "about": "Delivery address encoded for map links"},
    {"token": "{order_no}", "label": "Order #", "about": "Shelf number on a to-go order (42)"},
    {"token": "{table}", "label": "Table", "about": "Table name on a dine-in check (12)"},
    {"token": "{customer}", "label": "Customer", "about": "Customer or bar tab name"},
    {"token": "{server}", "label": "Server", "about": "Server who took the order"},
    {"token": "{station}", "label": "Station", "about": "Station heading on a kitchen ticket"},
    {"token": "{total}", "label": "Total", "about": "Check total in dollars (36.22)"},
    {"token": "{subtotal}", "label": "Subtotal", "about": "Subtotal before tax and discounts"},
    {"token": "{due}", "label": "Amount due", "about": "Remaining balance to pay"},
    {"token": "{order_id}", "label": "Order ID", "about": "Full order identifier"},
    {"token": "{short_id}", "label": "Short ID", "about": "Last 8 characters of the order ID"},
    {"token": "{ticket_no}", "label": "Ticket #", "about": "Sequential kitchen ticket number"},
    {"token": "{date}", "label": "Date", "about": "Date on the restaurant's clock"},
    {"token": "{time}", "label": "Time", "about": "Time on the restaurant's clock"},
    {"token": "{location}", "label": "Location", "about": "Restaurant name"},
)

# Built-in fields per document type, in their standard order -----------------------------------------------

FIELD_CATALOG: dict[str, tuple[dict[str, Any], ...]] = {
    "ticket": (
        {
            "field": "station_header",
            "label": "Station & ticket type",
            "about": "WOK 1, *** MODIFY ***, *** VOID *** and late/fallback banners",
            "size": "large",
            "bold": True,
            "align": "center",
        },
        {
            "field": "ticket_meta",
            "label": "Ticket number, type & time",
            "about": "#3412  dine in  18:42",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "order_banner",
            "label": "Order # / customer / tab name",
            "about": "#42  LINDA P. on to-go orders, or TAB SAM at the bar",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "promised_time",
            "label": "Promised ready time",
            "about": "READY BY 18:30 (with the day when sent ahead)",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "payment_status",
            "label": "Payment status (PAID / NOT PAID)",
            "about": "On the takeout bag copy: PAID, or NOT PAID with what is owed",
            "size": "large",
            "bold": True,
            "align": "left",
            "options": {"highlight_unpaid": True},
        },
        {
            "field": "table_channel",
            "label": "Table & guests / channel",
            "about": "Table 12  4 guests, or Online  DELIVERY",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "server",
            "label": "Server name",
            "about": "Server Amy",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "course",
            "label": "Course",
            "about": "Course: Entrees on coursed table sends",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "ticket_part",
            "label": "Ticket count in send",
            "about": "Ticket 1 of 3 when several stations cook",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "also_at",
            "label": "Other stations cooking",
            "about": "Also at: Fryer, Sushi Bar",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "top_rule",
            "label": "Header divider",
            "about": "Rule above the dishes",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "allergies",
            "label": "Allergy alert block",
            "about": "ALLERGY banner and table/seat allergens",
            "size": "large",
            "bold": True,
            "invert": True,
            "align": "center",
        },
        {
            "field": "customer_note",
            "label": "Customer's order note",
            "about": "Online or whole-order instructions",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "dishes",
            "label": "Dishes, choices & notes",
            "about": "Each dish with quantity, seat/bag, modifiers and kitchen notes",
            "size": "large",
            "bold": False,
            "align": "left",
            "options": {"show_seats": True, "show_modifiers": True, "show_notes": True, "mod_size": "normal"},
        },
        {
            "field": "bag_items",
            "label": "Also in the bag",
            "about": "Chopsticks, forks, napkins on the takeout bag copy",
            "size": "large",
            "bold": False,
            "align": "left",
        },
        {
            "field": "bottom_rule",
            "label": "Footer divider",
            "about": "Rule below the dishes",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "footer_stamp",
            "label": "Order ID & timestamp",
            "about": "Short order ID and exact print time at the bottom",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
    ),
    "bill": (
        {
            "field": "header",
            "label": "Restaurant heading",
            "about": "Restaurant name, address and phone from The bill settings",
            "size": "large",
            "bold": True,
            "align": "center",
        },
        {
            "field": "order_info",
            "label": "Table / order # & time",
            "about": "Table 12  4 guests  6:42 PM",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "server_date",
            "label": "Server / channel & date",
            "about": "Server Amy  Dec 2, 2026",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "split_note",
            "label": "Split check note",
            "about": "One of 3 checks at this table",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "delivery_info",
            "label": "Delivery address & phone",
            "about": "DELIVERY, street address, phone and driver note",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "items_rule",
            "label": "Top divider",
            "about": "Rule above the itemized dishes",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "items",
            "label": "Itemized dishes & prices",
            "about": "Each dish with quantity, amount, modifiers and dish discounts",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"show_modifiers": True, "show_discounts": True, "mod_size": "normal"},
        },
        {
            "field": "totals_rule",
            "label": "Subtotal divider",
            "about": "Rule between dishes and subtotal",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "subtotal_tax",
            "label": "Subtotal, discounts, charges & tax",
            "about": "Subtotal, comps, service charges and sales tax / tax-exempt",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "total_rule",
            "label": "Total divider",
            "about": "Rule above TOTAL",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "total",
            "label": "Total",
            "about": "TOTAL (and even-split guest share when split evenly)",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "payments_due",
            "label": "Payments & amount due",
            "about": "Paid cash/card, change, DUE or PAID IN FULL",
            "size": "large",
            "bold": True,
            "align": "center",
        },
        {
            "field": "loyalty_points",
            "label": "Loyalty points",
            "about": "Points earned, balance, free dishes or phone sign-up prompt",
            "size": "normal",
            "bold": False,
            "align": "center",
        },
        {
            "field": "footer",
            "label": "Closing lines",
            "about": "Thank you! and closing lines from The bill settings",
            "size": "normal",
            "bold": False,
            "align": "center",
        },
        {
            "field": "footer_stamp",
            "label": "Order ID & timestamp",
            "about": "Short order ID and exact print time at the foot",
            "size": "normal",
            "bold": False,
            "align": "center",
        },
    ),
    "pack": (
        {
            "field": "pack_header",
            "label": "PACK SHEET heading",
            "about": "Title at the top of the packing sheet",
            "size": "large",
            "bold": True,
            "align": "center",
        },
        {
            "field": "customer_banner",
            "label": "Order # & customer",
            "about": "#42  LINDA P.",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "promised_handover",
            "label": "Event time, pickup/delivery & address",
            "about": "FOR 12:00 SAT DEC 5, PICKUP/DELIVERY and street address",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "contact_guests",
            "label": "Channel, guests & phone",
            "about": "Catering  25 guests  781-555-0142",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "notes",
            "label": "Event & customer notes",
            "about": "Event setup note and online customer instructions",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "payment_status",
            "label": "Payment status",
            "about": "PAID or NOT PAID with balance due",
            "size": "large",
            "bold": True,
            "align": "left",
            "options": {"highlight_unpaid": True},
        },
        {
            "field": "allergies",
            "label": "Allergy alert block",
            "about": "ALLERGY banner and listed allergens",
            "size": "large",
            "bold": True,
            "invert": True,
            "align": "center",
        },
        {
            "field": "dishes",
            "label": "Dish checklist",
            "about": "[ ] 1 x Dish with bag groupings and unsent items warning",
            "size": "large",
            "bold": False,
            "align": "left",
            "options": {"show_seats": True, "show_modifiers": True, "show_notes": True, "mod_size": "normal"},
        },
        {
            "field": "bag_summary",
            "label": "Dish count & bag utensils",
            "about": "12 dishes to pack and ALSO IN THE BAG",
            "size": "large",
            "bold": False,
            "align": "left",
        },
        {
            "field": "signatures",
            "label": "Packed by & checked by lines",
            "about": "Sign-off lines for packing and checking",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "footer_stamp",
            "label": "Order ID & timestamp",
            "about": "Short order ID and exact print time",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
    ),
    "labels": (
        {
            "field": "order_customer",
            "label": "Order # & customer",
            "about": "#12  LINDA P.",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "bag_index",
            "label": "Bag counter",
            "about": "BAG 2 OF 3, white on black",
            "size": "large",
            "bold": True,
            "align": "center",
            "invert": True,
        },
        {
            "field": "bag_name",
            "label": "Bag name",
            "about": "OFFICE when dishes were rung into named bags",
            "size": "large",
            "bold": True,
            "align": "center",
        },
        {
            "field": "delivery_badge",
            "label": "Delivery badge",
            "about": "DELIVERY when brought by a driver",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "promised_time",
            "label": "Ready-by time",
            "about": "READY BY 18:30",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "footer_stamp",
            "label": "Order ID & timestamp",
            "about": "Short order ID and exact print time",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
    ),
}


def standard_elements(doc_type: str) -> list[dict[str, Any]]:
    """The built-in elements of `doc_type`, in standard order with their standard settings."""
    out: list[dict[str, Any]] = []
    for spec in FIELD_CATALOG[doc_type]:
        el: dict[str, Any] = {
            "id": f"field:{spec['field']}",
            "kind": "field",
            "field": spec["field"],
            "enabled": True,
            "size": spec["size"],
            "bold": spec["bold"],
            "invert": bool(spec.get("invert", False)),
            "align": spec["align"],
        }
        if "options" in spec:
            el["options"] = copy.deepcopy(spec["options"])
        out.append(el)
    return out


def _empty_match() -> dict[str, Any]:
    return {
        "order_types": [],
        "stations": [],
        "ticket_kinds": [],
        "bag_copy": None,
        "payment_state": "any",
    }


def default_profiles() -> list[dict[str, Any]]:
    """Ready-made profiles covering kitchen tickets, takeout/delivery/bar tickets, unpaid bills, paid
    receipts, delivery bills, pack sheets and bag labels. Every one starts with its document type's standard
    elements, so nothing prints differently until a manager customizes it."""
    return [
        {
            "id": "ticket-takeout",
            "name": "To-go & bag ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["takeout", "catering"], "bag_copy": True},
            "elements": standard_elements("ticket"),
        },
        {
            "id": "ticket-delivery",
            "name": "Delivery ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["delivery"]},
            "elements": standard_elements("ticket"),
        },
        {
            "id": "ticket-bar",
            "name": "Bar tab ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["tab"]},
            "elements": standard_elements("ticket"),
        },
        {
            "id": "ticket-default",
            "name": "Kitchen ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("ticket"),
        },
        {
            "id": "bill-receipt",
            "name": "Paid receipt",
            "doc_type": "bill",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "payment_state": "paid"},
            "elements": standard_elements("bill"),
        },
        {
            "id": "bill-delivery",
            "name": "Delivery bill",
            "doc_type": "bill",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["delivery"]},
            "elements": standard_elements("bill"),
        },
        {
            "id": "bill-default",
            "name": "Guest bill",
            "doc_type": "bill",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("bill"),
        },
        {
            "id": "pack-default",
            "name": "Pack sheet",
            "doc_type": "pack",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("pack"),
        },
        {
            "id": "labels-default",
            "name": "Bag labels",
            "doc_type": "labels",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("labels"),
        },
    ]


def default_print_layouts() -> dict[str, Any]:
    return {"profiles": default_profiles(), "logos": []}


def is_standard_profile(profile: Mapping[str, Any] | None) -> bool:
    """True when `profile` has not diverged from the built-in rendering of its `doc_type`."""
    if profile is None:
        return True
    doc_type = str(profile.get("doc_type") or "")
    if doc_type not in FIELD_CATALOG:
        return True
    if profile.get("paper_width", "80mm") != "80mm":
        return False
    return list(profile.get("elements") or ()) == standard_elements(doc_type)


# Validation (`clean_print_layouts`) ------------------------------------------------------------------------

_SLUG = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,63}$")


def clean_logo_entry(raw: Any) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each logo must be an object")
    lid = str(raw.get("id") or "").strip()
    if not _SLUG.match(lid):
        raise ValueError("a logo needs a valid id")
    name = " ".join(str(raw.get("name") or "Logo").split())[:64] or "Logo"
    width = raw.get("width")
    height = raw.get("height")
    if isinstance(width, bool) or not isinstance(width, int) or not (1 <= width <= 576):
        raise ValueError(f"{name}: logo width must be between 1 and 576 dots")
    if isinstance(height, bool) or not isinstance(height, int) or not (1 <= height <= 400):
        raise ValueError(f"{name}: logo height must be between 1 and 400 dots")
    bits = str(raw.get("bits_b64") or "").strip()
    if not bits or len(bits) > MAX_LOGO_B64:
        raise ValueError(f"{name}: logo bitmap data is empty or too large")
    try:
        decoded = base64.b64decode(bits, validate=True)
    except Exception as err:
        raise ValueError(f"{name}: logo bitmap is not valid base64") from err
    expected = ((width + 7) // 8) * height
    if len(decoded) < expected:
        raise ValueError(f"{name}: logo bitmap is shorter than its dimensions")
    return {"id": lid, "name": name, "width": width, "height": height, "bits_b64": bits}


def _clean_field_options(spec: Mapping[str, Any], raw: Any) -> dict[str, Any]:
    defaults = spec.get("options")
    if not isinstance(defaults, Mapping):
        return {}
    given = raw if isinstance(raw, Mapping) else {}
    out: dict[str, Any] = {}
    for k, dv in defaults.items():
        if isinstance(dv, bool):
            val = given.get(k, dv)
            out[k] = val if isinstance(val, bool) else dv
        elif k == "mod_size":
            val = str(given.get(k) or dv)
            out[k] = val if val in TEXT_SIZES else dv
        elif k == "style":
            val = str(given.get(k) or dv)
            out[k] = val if val in RULE_STYLES else dv
        else:
            out[k] = dv
    return out


def clean_element(
    raw: Any,
    doc_type: str,
    seen_ids: set[str],
    seen_fields: set[str],
    *,
    allow_grid: bool = True,
) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each layout element must be an object")
    kind = str(raw.get("kind") or "").strip()
    if kind not in ELEMENT_KINDS:
        raise ValueError(f"unknown layout element kind: {kind!r}")
    if kind == "grid_row" and not allow_grid:
        raise ValueError("grid rows cannot be nested inside another grid row")
    eid = str(raw.get("id") or "").strip()
    if not eid or len(eid) > 64:
        eid = f"{kind}:{len(seen_ids) + 1}"
    if eid in seen_ids:
        eid = f"{eid}-{len(seen_ids) + 1}"
    seen_ids.add(eid)

    enabled = raw.get("enabled", True)
    if not isinstance(enabled, bool):
        raise ValueError(f"element {eid}: enabled must be true or false")

    if kind == "grid_row":
        border = str(raw.get("border") or "none")
        if border not in GRID_BORDERS:
            raise ValueError(f"grid row {eid}: border must be one of {', '.join(GRID_BORDERS)}")
        valign = str(raw.get("valign") or "top")
        if valign not in GRID_VALIGNS:
            raise ValueError(f"grid row {eid}: valign must be one of {', '.join(GRID_VALIGNS)}")
        gap = raw.get("gap", 16)
        if isinstance(gap, bool) or not isinstance(gap, int) or not (0 <= gap <= 32):
            raise ValueError(f"grid row {eid}: gap must be between 0 and 32 dots")
        padding = raw.get("padding", 6)
        if isinstance(padding, bool) or not isinstance(padding, int) or not (0 <= padding <= 16):
            raise ValueError(f"grid row {eid}: padding must be between 0 and 16 dots")
        collapse_empty = raw.get("collapse_empty", True)
        if not isinstance(collapse_empty, bool):
            collapse_empty = True

        raw_cells = raw.get("cells")
        if raw_cells is None or (isinstance(raw_cells, list | tuple) and len(raw_cells) == 0):
            cells = [
                {"id": f"{eid}-c1", "flex": 6, "invert": False, "elements": []},
                {"id": f"{eid}-c2", "flex": 6, "invert": False, "elements": []},
            ]
        elif not isinstance(raw_cells, list | tuple):
            raise ValueError(f"grid row {eid}: cells must be a list")
        else:
            if len(raw_cells) > MAX_CELLS_PER_ROW:
                raise ValueError(f"grid row {eid}: at most {MAX_CELLS_PER_ROW} columns per row")
            cells = []
            for idx, rc in enumerate(raw_cells):
                if not isinstance(rc, Mapping):
                    raise ValueError(f"grid row {eid}: each cell must be an object")
                cid = str(rc.get("id") or f"{eid}-c{idx + 1}").strip()[:64] or f"{eid}-c{idx + 1}"
                if cid in seen_ids:
                    cid = f"{cid}-{len(seen_ids) + 1}"
                seen_ids.add(cid)
                flex = rc.get("flex", 6)
                if isinstance(flex, bool) or not isinstance(flex, int) or not (1 <= flex <= 12):
                    raise ValueError(f"grid row {eid}: column flex must be an integer between 1 and 12")
                c_inv = bool(rc.get("invert") is True)
                raw_sub = rc.get("elements") or ()
                if not isinstance(raw_sub, list | tuple):
                    raise ValueError(f"grid row {eid}: cell elements must be a list")
                if len(raw_sub) > MAX_CELL_ELEMENTS:
                    raise ValueError(f"grid row {eid}: at most {MAX_CELL_ELEMENTS} elements per column")
                sub_els = [
                    clean_element(sub, doc_type, seen_ids, seen_fields, allow_grid=False) for sub in raw_sub
                ]
                cells.append({"id": cid, "flex": flex, "invert": c_inv, "elements": sub_els})

        return {
            "id": eid,
            "kind": "grid_row",
            "enabled": enabled,
            "border": border,
            "valign": valign,
            "gap": gap,
            "padding": padding,
            "collapse_empty": collapse_empty,
            "cells": cells,
        }

    invert = bool(raw.get("invert") is True)
    align = str(raw.get("align") or "left")
    if align not in ALIGNS:
        raise ValueError(f"element {eid}: align must be left, center or right")

    if kind == "field":
        fname = str(raw.get("field") or "").strip()
        by_name = {f["field"]: f for f in FIELD_CATALOG[doc_type]}
        if fname not in by_name:
            raise ValueError(f"unknown {doc_type} field: {fname!r}")
        if fname in seen_fields:
            raise ValueError(f"field {fname!r} appears twice in one profile")
        seen_fields.add(fname)
        spec = by_name[fname]
        size = str(raw.get("size") or spec["size"])
        if size not in TEXT_SIZES:
            raise ValueError(f"field {fname}: invalid size {size!r}")
        bold = raw.get("bold")
        eff_bold = bold if isinstance(bold, bool) else bool(spec["bold"])
        out: dict[str, Any] = {
            "id": f"field:{fname}",
            "kind": "field",
            "field": fname,
            "enabled": enabled,
            "size": size,
            "bold": eff_bold,
            "invert": invert if "invert" in raw else bool(spec.get("invert", False)),
            "align": align if "align" in raw else str(spec["align"]),
        }
        if "options" in spec:
            out["options"] = _clean_field_options(spec, raw.get("options"))
        return out

    if kind == "logo":
        gsize = str(raw.get("size") or "medium")
        if gsize not in GRAPHIC_SIZES:
            raise ValueError(f"logo element: invalid size {gsize!r}")
        logo_id = str(raw.get("logo_id") or "").strip()[:64]
        return {
            "id": eid,
            "kind": "logo",
            "enabled": enabled,
            "logo_id": logo_id,
            "size": gsize,
            "align": align if "align" in raw else "center",
        }

    if kind == "barcode_2d":
        sym = str(raw.get("symbology") or "qr").lower()
        if sym not in barcodes.SYMBOLOGIES:
            raise ValueError(f"barcode element: symbology must be one of {', '.join(barcodes.SYMBOLOGIES)}")
        bsize = str(raw.get("size") or "medium")
        if bsize not in ("small", "medium", "large"):
            raise ValueError(f"barcode element: invalid size {bsize!r}")
        data = str(raw.get("data") or "{order_id}").strip()[:MAX_TEXT_LEN] or "{order_id}"
        caption = " ".join(str(raw.get("caption") or "").split())[:120]
        return {
            "id": eid,
            "kind": "barcode_2d",
            "enabled": enabled,
            "symbology": sym,
            "data": data,
            "caption": caption,
            "size": bsize,
            "align": align if "align" in raw else "center",
        }

    if kind == "custom_text":
        tsize = str(raw.get("size") or "normal")
        if tsize not in TEXT_SIZES:
            raise ValueError(f"custom text: invalid size {tsize!r}")
        raw_text = str(raw.get("text") or "")[:MAX_TEXT_LEN]
        lines = [line.rstrip() for line in raw_text.split("\n")[:12]]
        return {
            "id": eid,
            "kind": "custom_text",
            "enabled": enabled,
            "text": "\n".join(lines),
            "size": tsize,
            "bold": bool(raw.get("bold") is True),
            "invert": invert,
            "align": align if "align" in raw else "center",
        }

    if kind == "tip_guide":
        tsize = str(raw.get("size") or "normal")
        if tsize not in TEXT_SIZES:
            raise ValueError(f"tip guide: invalid size {tsize!r}")
        raw_pcts = raw.get("percents")
        if isinstance(raw_pcts, list | tuple):
            pcts = []
            for p in raw_pcts[:6]:
                if isinstance(p, bool) or not isinstance(p, int) or not (1 <= p <= 100):
                    raise ValueError("tip percentages must be whole numbers between 1 and 100")
                if p not in pcts:
                    pcts.append(p)
        else:
            pcts = [18, 20, 25]
        tip_base = str(raw.get("tip_base") or "before_tax")
        if tip_base not in ("before_tax", "after_tax"):
            tip_base = "before_tax"
        return {
            "id": eid,
            "kind": "tip_guide",
            "enabled": enabled,
            "percents": pcts,
            "tip_base": tip_base,
            "tip_line": bool(raw.get("tip_line", True)),
            "signature_line": bool(raw.get("signature_line", False)),
            "size": tsize,
            "align": align if "align" in raw else "center",
        }

    if kind == "divider":
        style = str(raw.get("style") or "dashed")
        if style not in RULE_STYLES:
            raise ValueError(f"divider: style must be one of {', '.join(RULE_STYLES)}")
        return {"id": eid, "kind": "divider", "enabled": enabled, "style": style}

    # spacer
    n_lines = raw.get("lines", 1)
    if isinstance(n_lines, bool) or not isinstance(n_lines, int) or not (1 <= n_lines <= 6):
        raise ValueError("spacer lines must be between 1 and 6")
    return {"id": eid, "kind": "spacer", "enabled": enabled, "lines": n_lines}


def _clean_match(raw: Any, *, is_default: bool) -> dict[str, Any]:
    if is_default or not isinstance(raw, Mapping):
        return _empty_match()
    otypes = [str(x) for x in (raw.get("order_types") or ()) if str(x) in ORDER_TYPES]
    stations = []
    for st in raw.get("stations") or ():
        code = str(st).strip()
        if code and len(code) <= 32 and code not in stations:
            stations.append(code)
    tkinds = [str(x) for x in (raw.get("ticket_kinds") or ()) if str(x) in TICKET_KINDS]
    bag_copy = raw.get("bag_copy")
    if not isinstance(bag_copy, bool):
        bag_copy = None
    pay = str(raw.get("payment_state") or "any")
    if pay not in PAYMENT_STATES:
        pay = "any"
    return {
        "order_types": list(dict.fromkeys(otypes)),
        "stations": stations[:16],
        "ticket_kinds": list(dict.fromkeys(tkinds)),
        "bag_copy": bag_copy,
        "payment_state": pay,
    }


def clean_profile(raw: Any, seen_profile_ids: set[str]) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each profile must be an object")
    doc_type = str(raw.get("doc_type") or "").strip()
    if doc_type not in DOC_TYPES:
        raise ValueError(f"profile doc_type must be one of {', '.join(DOC_TYPES)}")
    pid = str(raw.get("id") or "").strip()
    if not _SLUG.match(pid):
        raise ValueError("each profile needs a valid id")
    if pid in seen_profile_ids:
        raise ValueError(f"duplicate profile id: {pid}")
    seen_profile_ids.add(pid)

    name = " ".join(str(raw.get("name") or "").split())[:64]
    if not name:
        raise ValueError("every profile needs a name")
    is_default = bool(raw.get("is_default") is True)
    enabled = True if is_default else bool(raw.get("enabled", True))
    paper_width = str(raw.get("paper_width") or "80mm")
    if paper_width not in PAPER_WIDTHS:
        raise ValueError("paper_width must be 80mm or 58mm")

    raw_elements = raw.get("elements")
    if not isinstance(raw_elements, list | tuple):
        elements = standard_elements(doc_type)
    else:
        if len(raw_elements) > MAX_ELEMENTS:
            raise ValueError(f"{name}: at most {MAX_ELEMENTS} elements per profile")
        seen_ids: set[str] = set()
        seen_fields: set[str] = set()
        elements = [clean_element(item, doc_type, seen_ids, seen_fields) for item in raw_elements]
        # Keep any omitted built-in field at the end as disabled so it can always be turned back on.
        for std in standard_elements(doc_type):
            if std["field"] not in seen_fields:
                elements.append({**std, "enabled": False})

    return {
        "id": pid,
        "name": name,
        "doc_type": doc_type,
        "enabled": enabled,
        "is_default": is_default,
        "paper_width": paper_width,
        "match": _clean_match(raw.get("match"), is_default=is_default),
        "elements": elements,
    }


def clean_print_layouts(data: Mapping[str, Any]) -> dict[str, Any]:
    if not isinstance(data, Mapping):
        raise ValueError("print_layouts must be an object")
    raw_logos = data.get("logos")
    if raw_logos is None:
        logos: list[dict[str, Any]] = []
    elif not isinstance(raw_logos, list | tuple):
        raise ValueError("logos must be a list")
    else:
        if len(raw_logos) > MAX_LOGOS:
            raise ValueError(f"at most {MAX_LOGOS} logos may be stored")
        seen_lids: set[str] = set()
        logos = []
        for item in raw_logos:
            cleaned = clean_logo_entry(item)
            if cleaned["id"] in seen_lids:
                raise ValueError(f"duplicate logo id: {cleaned['id']}")
            seen_lids.add(cleaned["id"])
            logos.append(cleaned)

    raw_profiles = data.get("profiles")
    if raw_profiles is None:
        profiles = default_profiles()
    elif not isinstance(raw_profiles, list | tuple):
        raise ValueError("profiles must be a list")
    else:
        if len(raw_profiles) > MAX_PROFILES:
            raise ValueError(f"at most {MAX_PROFILES} profiles may be saved")
        seen_pids: set[str] = set()
        profiles = [clean_profile(p, seen_pids) for p in raw_profiles]

    # Ensure exactly one `is_default` profile exists per `doc_type`, standing after conditional ones of that
    # type so specific profiles match before the fallback.
    defaults_by_type = {p["doc_type"]: p for p in default_profiles() if p["is_default"]}
    ordered: list[dict[str, Any]] = []
    for dtype in DOC_TYPES:
        of_type = [p for p in profiles if p["doc_type"] == dtype]
        chosen_default: dict[str, Any] | None = None
        specifics: list[dict[str, Any]] = []
        for p in of_type:
            if p["is_default"] and chosen_default is None:
                chosen_default = {**p, "enabled": True, "match": _empty_match()}
            else:
                specifics.append({**p, "is_default": False})
        if chosen_default is None:
            fallback = copy.deepcopy(defaults_by_type[dtype])
            if any(p["id"] == fallback["id"] for p in specifics):
                fallback["id"] = f"{dtype}-default-fallback"
            chosen_default = fallback
        ordered.extend(specifics)
        ordered.append(chosen_default)

    return {"profiles": ordered, "logos": logos}


# Matching a paper to its active profile --------------------------------------------------------------------


def _norm_ticket_order_type(ticket: Ticket) -> str:
    if ticket.tab:
        return "tab"
    raw = ticket.order_type.replace(" ", "_").lower()
    if raw == "delivery":
        return "delivery"
    if raw == "catering" or ticket.channel == "catering":
        return "catering"
    if raw in ("dine_in", "dine") or (ticket.table and not ticket.order_no and not ticket.channel):
        return "dine_in"
    return "takeout"


def match_profile(
    layouts: Mapping[str, Any] | None,
    paper: Ticket | Bill | PackSheet | BagLabels,
    *,
    stations: Iterable[str | None] = (),
) -> dict[str, Any] | None:
    """Finds the first enabled profile in `layouts` that matches `paper`, or the `doc_type`'s default."""
    if not layouts:
        return None
    profiles = layouts.get("profiles")
    if not isinstance(profiles, Sequence):
        return None
    if isinstance(paper, Ticket):
        dtype = "ticket"
        otype = _norm_ticket_order_type(paper)
        st_codes = {s for s in stations if isinstance(s, str) and s}
        is_bag = paper.money is not None or paper.bag is not None or paper.by_bag
        for p in profiles:
            if p.get("doc_type") != dtype or not p.get("enabled", True):
                continue
            if p.get("is_default"):
                return p
            m = p.get("match") or {}
            if m.get("order_types") and otype not in m["order_types"]:
                continue
            if m.get("stations") and not (st_codes & set(m["stations"])):
                continue
            if m.get("ticket_kinds") and paper.kind not in m["ticket_kinds"]:
                continue
            if m.get("bag_copy") is not None and bool(m["bag_copy"]) != is_bag:
                continue
            return p
    elif isinstance(paper, Bill):
        dtype = "bill"
        otype = paper.order_type or ("delivery" if paper.deliver else "dine_in")
        pay_state = "paid" if paper.is_paid or (paper.due is not None and _dec(paper.due) <= ZERO) else "unpaid"
        for p in profiles:
            if p.get("doc_type") != dtype or not p.get("enabled", True):
                continue
            if p.get("is_default"):
                return p
            m = p.get("match") or {}
            if m.get("payment_state", "any") not in ("any", pay_state):
                continue
            if m.get("order_types") and otype not in m["order_types"]:
                continue
            return p
    elif isinstance(paper, PackSheet):
        for p in profiles:
            if p.get("doc_type") == "pack" and p.get("enabled", True):
                return p
    elif isinstance(paper, BagLabels):
        for p in profiles:
            if p.get("doc_type") == "labels" and p.get("enabled", True):
                return p
    return None


# Template variables & shared custom elements ---------------------------------------------------------------


def _dec(text: str | None) -> Decimal:
    if not text:
        return ZERO
    try:
        return Decimal(text.replace(",", "").replace("$", "").strip())
    except InvalidOperation:
        return ZERO


def context_of(paper: Ticket | Bill | PackSheet | BagLabels, *, location: str = "") -> dict[str, str]:
    at = paper.at
    order_id = paper.order_id
    address = ""
    base = {
        "order_id": order_id,
        "short_id": order_id[-8:],
        "date": f"{at:%Y-%m-%d}",
        "time": f"{at:%H:%M}",
        "location": location if location and location != "the restaurant" else "",
        "order_no": "",
        "ticket_no": "",
        "table": "",
        "customer": "",
        "server": "",
        "station": "",
        "total": "",
        "subtotal": "",
        "due": "",
        "address": "",
        "address_url": "",
        "maps_url": "",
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
                "customer": paper.customer,
                "server": paper.server,
                "station": paper.station,
                "total": tot,
                "subtotal": paper.subtotal or tot,
                "due": due,
            }
        )
    elif isinstance(paper, Bill):
        fallback_addr = (
            paper.deliver[0] if paper.deliver and paper.deliver[0] != "No address was given" else ""
        )
        address = (paper.address or fallback_addr).strip()
        base.update(
            {
                "order_no": str(paper.order_no) if paper.order_no is not None else "",
                "table": paper.table,
                "customer": paper.customer,
                "server": paper.server,
                "total": paper.total,
                "subtotal": paper.subtotal or paper.total,
                "due": paper.due if paper.due is not None else paper.total,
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
                "customer": paper.customer,
                "total": tot,
                "subtotal": paper.subtotal or tot,
                "due": due,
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


_ADDRESS_TOKENS = ("{address}", "{address_url}", "{maps_url}")


def _render_custom_element(
    b: Builder,
    el: Mapping[str, Any],
    ctx: Mapping[str, str],
    logos_by_id: Mapping[str, Mapping[str, Any]],
) -> None:
    kind = el.get("kind")
    if kind == "divider":
        b.rule(style=str(el.get("style") or "dashed"))
    elif kind == "spacer":
        b.feed(int(el.get("lines") or 1))
    elif kind == "custom_text":
        raw = str(el.get("text") or "")
        rendered = interpolate(raw, ctx)
        if not rendered.strip():
            return
        size = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        invert = bool(el.get("invert"))
        align = str(el.get("align") or "center")
        for line in rendered.split("\n"):
            b.line(line, bold=bold, invert=invert, size=size, align=align)
    elif kind == "barcode_2d":
        raw_data = str(el.get("data") or "")
        if any(tok in raw_data for tok in _ADDRESS_TOKENS) and not ctx.get("address"):
            return
        data = interpolate(raw_data, ctx).strip() or ctx.get("order_id") or "POS"
        sym = str(el.get("symbology") or "qr")
        size = str(el.get("size") or "medium")
        align = str(el.get("align") or "center")
        b.barcode_2d(data, symbology=sym, size=size, align=align)
        caption = interpolate(str(el.get("caption") or ""), ctx).strip()
        if caption:
            b.line(caption, align=align, size="small")
    elif kind == "logo":
        lid = str(el.get("logo_id") or "")
        logo = logos_by_id.get(lid) or (next(iter(logos_by_id.values())) if not lid and logos_by_id else None)
        if logo is not None:
            b.bitmap(
                int(logo["width"]),
                int(logo["height"]),
                str(logo["bits_b64"]),
                size=str(el.get("size") or "medium"),
                align=str(el.get("align") or "center"),
            )
    elif kind == "tip_guide":
        base_key = "total" if el.get("tip_base") == "after_tax" else "subtotal"
        base_amt = _dec(ctx.get(base_key) or ctx.get("total"))
        size = str(el.get("size") or "normal")
        align = str(el.get("align") or "center")
        raw_pcts = el.get("percents")
        pcts = [int(p) for p in raw_pcts] if isinstance(raw_pcts, list | tuple) else [18, 20, 25]
        if base_amt > ZERO and pcts:
            parts = [f"{p}%: ${(base_amt * Decimal(p) / Decimal(100)):,.2f}" for p in pcts]
            b.line("Suggested tip", bold=True, align=align, size=size)
            b.line("   ".join(parts), align=align, size=size)
        if el.get("tip_line", True):
            b.feed(1)
            b.columns("Tip:", "________________", size=size)
            b.columns("Total:", "________________", bold=True, size=size)
        if el.get("signature_line"):
            b.feed(1)
            b.columns("Sign:", "________________________", size=size)


# Document layout renderers ---------------------------------------------------------------------------------


def _dots_for(profile: Mapping[str, Any], default_dots: int) -> int:
    return 384 if profile.get("paper_width") == "58mm" else default_dots


def _render_grid_row(
    b: Builder,
    el: Mapping[str, Any],
    eff_dots: int,
    emit_one: Callable[[Builder, Mapping[str, Any]], None],
) -> None:
    raw_cells = el.get("cells")
    if not isinstance(raw_cells, Sequence) or not raw_cells:
        return
    collapse = el.get("collapse_empty", True) is not False
    border = str(el.get("border") or "none")
    valign = str(el.get("valign") or "top")
    raw_gap = el.get("gap")
    raw_pad = el.get("padding")
    gap = int(raw_gap) if isinstance(raw_gap, int) and not isinstance(raw_gap, bool) else 16
    padding = int(raw_pad) if isinstance(raw_pad, int) and not isinstance(raw_pad, bool) else 6

    total_flex = sum(max(1, min(12, int(c.get("flex") or 1))) for c in raw_cells if isinstance(c, Mapping)) or 1
    rendered_cells: list[dict[str, Any]] = []
    for cell in raw_cells:
        if not isinstance(cell, Mapping):
            continue
        flex = max(1, min(12, int(cell.get("flex") or 1)))
        approx_dots = max(64, (eff_dots * flex) // total_flex)
        cell_sb = ScriptBuilder(dots=approx_dots, chars_per_line=max(6, approx_dots // 12), record_paper=False)
        for sub in cell.get("elements") or ():
            if isinstance(sub, Mapping) and sub.get("enabled", True):
                emit_one(cell_sb, sub)
        if not cell_sb.steps and collapse:
            continue
        rendered_cells.append({"flex": flex, "invert": bool(cell.get("invert")), "steps": cell_sb.steps})

    if not rendered_cells or not any(c["steps"] for c in rendered_cells):
        return
    b.grid(rendered_cells, border=border, valign=valign, gap=gap, padding=padding)


def _emit_profile_elements(
    b: Builder,
    elements: Iterable[Any],
    eff_dots: int,
    emit_one: Callable[[Builder, Mapping[str, Any]], None],
) -> None:
    for el in elements:
        if not isinstance(el, Mapping) or not el.get("enabled", True):
            continue
        if el.get("kind") == "grid_row":
            _render_grid_row(b, el, eff_dots, emit_one)
        else:
            emit_one(b, el)


def render_ticket_layout(
    ticket: Ticket,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    beep: bool = True,
    dialect: str = "escpos",
    location: str = "",
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if beep:
        loud = ("modify", "void", "allergy", "moved", "bag", "bags", "notice")
        page_b.beep(3 if ticket.kind in loud or ticket.late else 1)

    if ticket.kind == "notice":
        return render(ticket, dots=eff_dots, font=font, beep=beep, dialect=dialect)

    header_map = {
        "new": ticket.station,
        "modify": f"*** MODIFY *** {ticket.station}",
        "void": f"*** VOID *** {ticket.station}",
        "reprint": f"REPRINT {ticket.station}",
        "allergy": f"*** ALLERGY *** {ticket.station}",
        "moved": f"*** MOVED *** {ticket.station}",
        "bag": f"*** BAG *** {ticket.station}",
        "bags": f"*** BAGS CHANGED *** {ticket.station}",
    }
    ctx = context_of(ticket, location=location)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}
    state = {"reprinted_drawn": False}

    def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
        if el.get("kind") != "field":
            _render_custom_element(b, el, ctx, logos_by_id)
            return

        fname = el.get("field")
        sz = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        inv = bool(el.get("invert"))
        al = str(el.get("align") or "left")
        opts = el.get("options") if isinstance(el.get("options"), Mapping) else {}

        if fname == "station_header":
            if ticket.late:
                b.line("*** LATE ***", big=True, bold=True, center=True, invert=True)
            b.line(header_map.get(ticket.kind, ticket.station).upper(), bold=bold, invert=inv, size=sz, align=al)
            if ticket.late:
                b.line(
                    f"taken {ticket.late.strftime('%H:%M')} offline, printed {ticket.at.strftime('%H:%M')}",
                    center=True,
                    bold=True,
                )
            if ticket.reprinted_from:
                b.line(
                    f"{ticket.reprinted_from} printer down, printed here".upper(),
                    center=True,
                    bold=True,
                    invert=True,
                )
                state["reprinted_drawn"] = True
        elif fname == "ticket_meta":
            if ticket.reprinted_from and not state["reprinted_drawn"]:
                b.line(
                    f"{ticket.reprinted_from} printer down, printed here".upper(),
                    center=True,
                    bold=True,
                    invert=True,
                )
                state["reprinted_drawn"] = True
            b.columns(
                f"#{ticket.ticket_no}  {ticket.order_type}",
                ticket.at.strftime("%H:%M"),
                bold=bold,
                invert=inv,
                size=sz,
            )
        elif fname == "order_banner":
            if ticket.test:
                for said in TEST_WORDS:
                    b.line(said, big=True, bold=True, center=True, invert=True)
            if ticket.tab:
                b.line(f"TAB {ticket.customer}".strip().upper(), bold=bold, invert=inv, size=sz, align=al)
            elif ticket.order_no is not None or (ticket.customer and not ticket.table):
                number = f"#{ticket.order_no}  " if ticket.order_no is not None else ""
                b.line(f"{number}{ticket.customer}".strip().upper(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "promised_time":
            if ticket.promised is not None:
                day = (
                    ""
                    if ticket.promised.date() == ticket.at.date()
                    else f"  {ticket.promised:%a %b} {ticket.promised.day}"
                )
                b.line(f"READY BY {ticket.promised:%H:%M}{day.upper()}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "payment_status":
            if ticket.money is not None:
                hi = opts.get("highlight_unpaid", True) is not False
                eff_inv = inv or (ticket.money.owing and hi)
                eff_al = "center" if (ticket.money.owing and hi and al == "left") else al
                b.line(
                    ticket.money.words,
                    bold=bold,
                    invert=eff_inv,
                    size=sz,
                    align=eff_al,
                )
                if ticket.money.detail:
                    b.line(ticket.money.detail, bold=bold, invert=inv, align=al)
        elif fname == "table_channel":
            if ticket.table:
                guests = f"  {ticket.guests} guests" if ticket.guests else ""
                b.line(f"Table {ticket.table}{guests}", bold=bold, invert=inv, size=sz, align=al)
            elif ticket.channel:
                how = "  DELIVERY" if ticket.order_type == "delivery" else ""
                store = f": {ticket.store}" if ticket.store else ""
                b.line(
                    f"{ticket.channel.replace('_', ' ').capitalize()}{store}{how}",
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )
            elif not ticket.tab:
                b.line("No table", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "server":
            if ticket.server:
                b.line(f"Server {ticket.server}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "course":
            if ticket.course:
                b.line(f"Course: {ticket.course}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "ticket_part":
            if ticket.part is not None:
                b.line(f"Ticket {ticket.part[0]} of {ticket.part[1]}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "also_at":
            if ticket.also_at:
                b.line(f"Also at: {', '.join(ticket.also_at)}", bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("top_rule", "bottom_rule"):
            b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "allergies":
            told_al = "left" if al == "center" else al
            if ticket.allergies:
                b.line("ALLERGY", bold=bold, invert=inv, size=sz, align=al)
                for told in ticket.allergies:
                    b.line(told, bold=bold, align=told_al)
            elif ticket.kind == "allergy":
                b.line("NO ALLERGY NOW", bold=bold, invert=inv, size=sz, align=al)
                b.line("The allergy told before was taken off.", bold=bold, align=told_al)
            if ticket.kind == "allergy":
                b.line("For the dishes you already have:", align=told_al)
            if ticket.allergies or ticket.kind == "allergy":
                b.rule()
        elif fname == "customer_note":
            if ticket.note and ticket.kind in NOTED:
                b.line("CUSTOMER'S NOTE", bold=True, center=True, invert=True)
                b.line(ticket.note, bold=bold, invert=inv, size=sz, align=al)
                b.rule()
        elif fname == "dishes":
            if ticket.kind == "moved":
                was = f"TAB {ticket.was_tab}".strip() if ticket.was_tab is not None else f"TABLE {ticket.was_at}"
                b.line(f"WAS {was}".upper(), big=True, bold=True, center=True)
                b.line(f"NOW TABLE {ticket.table}".upper(), big=True, bold=True, center=True, invert=True)
                b.line("These dishes go to the new table:")
                b.rule()
            if ticket.kind == "bags":
                b.line("Pack the bags by this list:")
                b.rule()
            show_seats = opts.get("show_seats", True) is not False
            show_mods = opts.get("show_modifiers", True) is not False
            show_notes = opts.get("show_notes", True) is not False
            mod_sz = str(opts.get("mod_size") or "normal")
            bagged = ticket.bags is not None
            under_bars = bagged and ticket.by_bag
            names = dict(ticket.bags or ())
            for bag, line in _in_order(ticket.lines, by_bags=under_bars):
                if bag is not _SAME:
                    b.line(bag_title(bag, names), big=True, bold=True, center=True, invert=True)
                    if ticket.one_bag is not None and ticket.one_bag[1] > 1:
                        b.line(
                            f"Ticket {ticket.one_bag[0]} of {ticket.one_bag[1]}, one for each bag",
                            bold=True,
                            center=True,
                        )
                prefix = "VOID " if line.void else ("CHG  " if line.changed else "")
                seat = (
                    ""
                    if not show_seats or not line.seat or under_bars
                    else f" [BAG {line.seat}]"
                    if bagged
                    else f" [s{line.seat}]"
                )
                line_inv = line.void or inv
                b.line(
                    f"{prefix}{line.qty} x {line.label}{seat}",
                    bold=bold or line.void or line.changed,
                    invert=line_inv,
                    size=sz,
                    align=al,
                )
                if line.header:
                    b.line(f"    with {line.header}", invert=line_inv, size=mod_sz, align=al)
                if show_mods:
                    for i, mod in enumerate(line.modifiers):
                        depth = line.depths[i] if i < len(line.depths) else 0
                        b.line(f"{'    ' * (depth + 1)}+ {mod}", invert=line_inv, size=mod_sz, align=al)
                if show_notes and line.note:
                    b.line(f"    ** {line.note} **", bold=True, invert=line_inv, size=mod_sz, align=al)
                if line.allergy:
                    b.line(f"    ** ALLERGY: {line.allergy} **", bold=True, invert=line_inv, size=mod_sz, align=al)
        elif fname == "bag_items":
            if ticket.bag is not None:
                if ticket.lines:
                    b.rule()
                b.line("NOW IN THE BAG" if ticket.kind == "bag" else "ALSO IN THE BAG", bold=True, align=al)
                for words in ticket.bag or ("NOTHING",):
                    b.line(words, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "footer_stamp":
            b.line(
                f"{ticket.order_id[-8:]}  {ticket.at.strftime('%Y-%m-%d %H:%M:%S')}",
                bold=bold,
                invert=inv,
                size=sz,
                align=al,
            )

    _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
    page_b.feed(2).cut()
    return bytes(page_b)


def render_bill_layout(
    bill: Bill,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if bill.reprinted_from:
        page_b.line(f"{bill.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
        page_b.feed(1)

    ctx = context_of(bill, location=location)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}

    def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
        if el.get("kind") != "field":
            _render_custom_element(b, el, ctx, logos_by_id)
            return

        fname = el.get("field")
        sz = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        inv = bool(el.get("invert"))
        al = str(el.get("align") or "left")
        opts = el.get("options") if isinstance(el.get("options"), Mapping) else {}

        if fname == "header":
            for i, text in enumerate(bill.head):
                b.line(
                    text,
                    bold=bold if i == 0 else False,
                    invert=inv if i == 0 else False,
                    size=sz if i == 0 else "normal",
                    align=al,
                )
            if bill.head:
                b.rule()
        elif fname == "order_info":
            b.columns(
                "  ".join(part for part in (bill.where, bill.detail) if part),
                _clock(bill.at),
                bold=bold,
                invert=inv,
                size=sz,
            )
        elif fname == "server_date":
            b.columns(bill.who, _day(bill.at), bold=bold, invert=inv, size=sz)
        elif fname == "split_note":
            if bill.note:
                b.line(bill.note, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_info":
            if bill.deliver:
                b.rule()
                b.line("DELIVERY", big=True, bold=True, invert=inv, align=al)
                for text in bill.deliver:
                    b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("items_rule", "totals_rule", "total_rule"):
            b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "items":
            show_mods = opts.get("show_modifiers", True) is not False
            show_disc = opts.get("show_discounts", True) is not False
            mod_sz = str(opts.get("mod_size") or "normal")
            for line in bill.lines:
                b.columns(
                    f"{line.qty} ".ljust(3) + line.name,
                    line.amount,
                    hang="   ",
                    bold=bold,
                    invert=inv,
                    size=sz,
                )
                for words, depth in line.notes:
                    is_comp = " -" in words and words.rsplit(" -", 1)[-1].replace(".", "").replace(",", "").isdigit()
                    if is_comp and not show_disc:
                        continue
                    if not is_comp and not show_mods:
                        continue
                    b.line(f"{'   ' + '  ' * depth}{words}", invert=inv, size=mod_sz)
        elif fname == "subtotal_tax":
            for label, amount in bill.sums:
                (
                    b.columns(label, amount, bold=bold, invert=inv, size=sz)
                    if amount
                    else b.line(label, bold=bold, invert=inv, size=sz, align=al)
                )
        elif fname == "total":
            if bill.share is None:
                b.columns("TOTAL", f"${bill.total}", bold=bold, invert=inv, size=sz)
            else:
                b.columns("TOTAL", f"${bill.total}", bold=True, invert=inv)
                b.columns(bill.share[0].upper(), f"${bill.share[1]}", bold=bold, invert=inv, size=sz)
        elif fname == "payments_due":
            paid_row_sz = "normal" if sz == "large" else sz
            for label, amount in bill.paid:
                (
                    b.columns(label, amount, invert=inv, size=paid_row_sz)
                    if amount
                    else b.line(label, invert=inv, size=paid_row_sz)
                )
            if bill.due is not None:
                if Decimal(bill.due.replace(",", "")) > ZERO:
                    b.columns("DUE", f"${bill.due}", bold=bold, invert=inv, size=sz)
                else:
                    b.line("PAID IN FULL", bold=bold, align=al, invert=inv, size=sz)
        elif fname == "loyalty_points":
            if bill.points:
                b.rule()
            for text in bill.points:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "footer":
            if bill.foot:
                b.rule()
            for text in bill.foot:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "footer_stamp":
            b.feed(1)
            b.line(
                f"{bill.order_id[-8:]}  {bill.at:%Y-%m-%d %H:%M:%S}".strip(),
                bold=bold,
                invert=inv,
                size=sz,
                align=al,
            )

    _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
    page_b.feed(2).cut()
    return bytes(page_b)


def render_pack_layout(
    sheet: PackSheet,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if sheet.reprinted_from:
        page_b.line(f"{sheet.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)

    ctx = context_of(sheet, location=location)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}

    def draw_pack_dishes(
        b: Builder,
        lines: tuple[TicketLine, ...],
        *,
        sz: str,
        bold: bool,
        inv: bool,
        al: str,
        opts: Mapping[str, Any],
    ) -> None:
        show_seats = opts.get("show_seats", True) is not False
        show_mods = opts.get("show_modifiers", True) is not False
        show_notes = opts.get("show_notes", True) is not False
        mod_sz = str(opts.get("mod_size") or "normal")

        def one(line: TicketLine, *, under_bar: bool = False) -> None:
            seat = f" [s{line.seat}]" if show_seats and line.seat and not under_bar else ""
            b.line(f"[ ] {line.qty} x {line.label}{seat}", bold=bold, invert=inv, size=sz, align=al)
            if line.header:
                b.line(f"        with {line.header}", invert=inv, size=mod_sz, align=al)
            if show_mods:
                for i, mod in enumerate(line.modifiers):
                    depth = line.depths[i] if i < len(line.depths) else 0
                    b.line(f"{'    ' * (depth + 2)}+ {mod}", invert=inv, size=mod_sz, align=al)
            if show_notes and line.note:
                b.line(f"        ** {line.note} **", bold=True, invert=inv, size=mod_sz, align=al)
            if line.allergy:
                b.line(f"        ** ALLERGY: {line.allergy} **", bold=True, invert=inv, size=mod_sz, align=al)

        if sheet.bags is None:
            for ln in lines:
                one(ln)
            return
        names = dict(sheet.bags)
        for bag, group in by_bag(lines, lambda ln: ln.seat or None):
            b.line(bag_title(bag, names), big=True, bold=True, center=True, invert=True)
            for ln in group:
                one(ln, under_bar=True)

    def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
        if el.get("kind") != "field":
            _render_custom_element(b, el, ctx, logos_by_id)
            return

        fname = el.get("field")
        sz = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        inv = bool(el.get("invert"))
        al = str(el.get("align") or "left")
        opts = el.get("options") if isinstance(el.get("options"), Mapping) else {}

        if fname == "pack_header":
            b.line("PACK SHEET", bold=bold, invert=inv, size=sz, align=al)
            if sheet.test:
                for said in TEST_WORDS:
                    b.line(said, big=True, bold=True, center=True, invert=True)
        elif fname == "customer_banner":
            number = f"#{sheet.order_no}  " if sheet.order_no is not None else ""
            if number or sheet.customer:
                b.line(f"{number}{sheet.customer}".strip().upper(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "promised_handover":
            if sheet.promised is not None:
                b.line(
                    f"FOR {sheet.promised:%H:%M}  {sheet.promised:%a %b} {sheet.promised.day}".upper(),
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )
            how = HANDOVER_WORDS.get(sheet.handover, "")
            if how:
                b.line(how, big=True, bold=bold, invert=inv, align=al)
            if sheet.address:
                b.line(sheet.address, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "contact_guests":
            said = [sheet.channel.replace("_", " ").capitalize() + (f": {sheet.store}" if sheet.store else "")]
            said = said if sheet.channel else []
            if sheet.guests:
                said.append(_many(sheet.guests, "guest"))
            if sheet.phone:
                said.append(sheet.phone)
            if said:
                b.line("  ".join(said), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "notes":
            if sheet.note:
                b.line(f"** {sheet.note} **", bold=bold, invert=inv, size=sz, align=al)
            if sheet.said:
                b.line("CUSTOMER'S NOTE", bold=True, center=True, invert=True)
                b.line(sheet.said, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "payment_status":
            if sheet.money is not None:
                hi = opts.get("highlight_unpaid", True) is not False
                eff_inv = inv or (sheet.money.owing and hi)
                eff_al = "center" if (sheet.money.owing and hi and al == "left") else al
                b.line(
                    sheet.money.words,
                    bold=bold,
                    invert=eff_inv,
                    size=sz,
                    align=eff_al,
                )
                if sheet.money.detail:
                    b.line(sheet.money.detail, bold=bold, invert=inv, align=al)
        elif fname == "allergies":
            b.rule()
            if sheet.allergies:
                told_al = "left" if al == "center" else al
                b.line("ALLERGY", bold=bold, invert=inv, size=sz, align=al)
                for told in sheet.allergies:
                    b.line(told, bold=bold, align=told_al)
                b.rule()
        elif fname == "dishes":
            draw_pack_dishes(b, sheet.lines, sz=sz, bold=bold, inv=inv, al=al, opts=opts)
            if sheet.unsent:
                if sheet.lines:
                    b.rule()
                b.line("NOT SENT TO THE KITCHEN", bold=True, center=True, invert=True)
                draw_pack_dishes(b, sheet.unsent, sz=sz, bold=bold, inv=inv, al=al, opts=opts)
            b.rule()
        elif fname == "bag_summary":
            bags = {ln.seat for ln in (*sheet.lines, *sheet.unsent) if ln.seat} if sheet.bags is not None else set()
            into = f" in {_many(len(bags), 'bag')}" if bags else ""
            count_words = f"{_many(sheet.count, 'dish', 'dishes')} to pack{into}"
            if sheet.bag is None:
                b.line(count_words, bold=bold, invert=inv, size=sz, align=al)
            else:
                b.line(count_words, bold=True, invert=inv, align=al)
                b.line("ALSO IN THE BAG", bold=True, align=al)
                for words in sheet.bag or ("NOTHING",):
                    b.line(words, bold=bold, invert=inv, size=sz, align=al)
            b.rule()
        elif fname == "signatures":
            b.feed(1)
            b.line("Packed by  ______________________________", bold=bold, invert=inv, size=sz, align=al)
            b.feed(1)
            b.line("Checked by ______________________________", bold=bold, invert=inv, size=sz, align=al)
            b.rule()
        elif fname == "footer_stamp":
            b.line(
                f"{sheet.order_id[-8:]}  {sheet.at.strftime('%Y-%m-%d %H:%M:%S')}",
                bold=bold,
                invert=inv,
                size=sz,
                align=al,
            )

    _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
    page_b.feed(2).cut()
    return bytes(page_b)


def render_labels_layout(
    labels: BagLabels,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    number = f"#{labels.order_no}" if labels.order_no is not None else ""
    whose = f"{number}  {labels.customer}".strip().upper()
    names = dict(labels.names)
    ctx = context_of(labels, location=location)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}

    def one_label(bag: int) -> bytes:
        page_b = builder(dialect, dots=eff_dots, font=font)
        if labels.reprinted_from:
            page_b.line(
                f"{labels.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True
            )

        def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
            if el.get("kind") != "field":
                _render_custom_element(b, el, ctx, logos_by_id)
                return
            fname = el.get("field")
            sz = str(el.get("size") or "normal")
            bold = bool(el.get("bold"))
            inv = bool(el.get("invert"))
            al = str(el.get("align") or "left")

            if fname == "order_customer":
                if whose:
                    b.line(whose, bold=bold, invert=inv, size=sz, align=al)
            elif fname == "bag_index":
                b.line(f"BAG {bag} OF {labels.bags}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "bag_name":
                if names.get(bag):
                    b.line(names[bag].upper(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "delivery_badge":
                if labels.delivery:
                    b.line("DELIVERY", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "promised_time":
                if labels.promised is not None:
                    p = labels.promised
                    day = "" if p.date() == labels.at.date() else f"  {p:%a %b} {p.day}".upper()
                    b.line(f"READY BY {p:%H:%M}{day}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "footer_stamp":
                b.line(
                    f"{labels.order_id[-8:]}  {labels.at.strftime('%Y-%m-%d %H:%M:%S')}",
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )

        _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
        page_b.feed(1).cut()
        return bytes(page_b)

    return b"".join(one_label(bag) for bag in range(1, labels.bags + 1))


def render_paper_with_profile(
    paper: Ticket | Bill | PackSheet | BagLabels,
    profile: Mapping[str, Any] | None,
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
) -> bytes:
    """Renders `paper` using `profile` when customized, or the standard renderer when untouched."""
    if is_standard_profile(profile):
        if isinstance(paper, Bill):
            return render_bill(paper, dots=dots, font=font, dialect=dialect)
        if isinstance(paper, PackSheet):
            return render_pack(paper, dots=dots, font=font, dialect=dialect)
        if isinstance(paper, BagLabels):
            return render_labels(paper, dots=dots, font=font, dialect=dialect)
        return render(paper, dots=dots, font=font, dialect=dialect)

    assert profile is not None
    if isinstance(paper, Bill):
        return render_bill_layout(paper, profile, logos=logos, dots=dots, font=font, dialect=dialect, location=location)
    if isinstance(paper, PackSheet):
        return render_pack_layout(paper, profile, logos=logos, dots=dots, font=font, dialect=dialect, location=location)
    if isinstance(paper, BagLabels):
        return render_labels_layout(
            paper, profile, logos=logos, dots=dots, font=font, dialect=dialect, location=location
        )
    return render_ticket_layout(paper, profile, logos=logos, dots=dots, font=font, dialect=dialect, location=location)


# Sample papers for editor preview and test prints ----------------------------------------------------------


def sample_for_profile(
    profile: Mapping[str, Any],
    *,
    scenario: str | None = None,
    head: tuple[str, ...] = (),
    foot: tuple[str, ...] = ("Thank you!",),
    points: tuple[str, ...] = (),
    at: datetime | None = None,
) -> Ticket | Bill | PackSheet | BagLabels:
    """Builds a realistic sample paper matching `profile` (or `scenario` when the manager switches scenarios
    in the preview pane)."""
    now = at or localtime.now()
    dtype = str(profile.get("doc_type") or "ticket")
    match = profile.get("match") if isinstance(profile.get("match"), Mapping) else {}
    otypes = list(match.get("order_types") or ())

    if dtype == "ticket":
        kind_choice = scenario or (
            "delivery"
            if "delivery" in otypes
            else "bar"
            if "tab" in otypes
            else "takeout"
            if ("takeout" in otypes or match.get("bag_copy") is True)
            else "dine_in"
        )
        if kind_choice == "takeout":
            return Ticket(
                station="Takeout",
                kind="new",
                order_id="0193f2a7-sample-togo",
                ticket_no=148,
                table="",
                server="Amy",
                order_type="takeout",
                order_no=42,
                customer="Linda P.",
                channel="online",
                promised=now + timedelta(minutes=20),
                part=(1, 2),
                money=Money("NOT PAID  $38.45", owing=True),
                also_at=("Wok 1", "Sushi Bar"),
                allergies=("Order: Peanuts",),
                note="Please pack extra soy sauce on the side",
                bag=("2 x Chopsticks", "Napkins"),
                bags=(),
                total="38.45",
                subtotal="35.93",
                at=now,
                lines=(
                    TicketLine(1, "General Gao's Chicken (Qt)", ("Brown rice", "Extra spicy"), seat=1),
                    TicketLine(2, "Spicy Tuna Roll", ("No sesame",), note="cut in 8", seat=2),
                ),
            )
        if kind_choice == "delivery":
            return Ticket(
                station="Wok 1",
                kind="new",
                order_id="0193f2a7-sample-dlv",
                ticket_no=149,
                table="",
                server="Amy",
                order_type="delivery",
                order_no=88,
                customer="Marcus Chen",
                channel="phone",
                promised=now + timedelta(minutes=35),
                part=(1, 2),
                also_at=("Fryer",),
                allergies=("Order: Sesame",),
                note="Ring side buzzer, leave on porch",
                money=Money("PAID"),
                bag=("3 x Chopsticks", "Forks"),
                bags=(),
                address="74 Elm Street, Apt 3B, Winchester, MA 01890",
                total="44.80",
                subtotal="41.87",
                at=now,
                lines=(
                    TicketLine(1, "Beef Lo Mein (Qt)", ("Less oil",), seat=1),
                    TicketLine(2, "Scallion Pancakes", ("Extra ginger soy",), note="extra crispy", seat=1),
                ),
            )
        if kind_choice == "bar":
            return Ticket(
                station="Bar",
                kind="new",
                order_id="0193f2a7-sample-bar",
                ticket_no=150,
                table="",
                tab=True,
                customer="Sam Rivera",
                server="Jordan",
                order_type="dine in",
                part=(1, 2),
                also_at=("Kitchen",),
                allergies=("Tab: Citrus",),
                note="Coaster on the side",
                total="34.00",
                subtotal="31.78",
                at=now,
                lines=(
                    TicketLine(2, "Lychee Martini", ("Up",), seat=1),
                    TicketLine(1, "Sapporo Draft (20oz)", note="chilled glass", seat=2),
                ),
            )
        return replace(
            DEMO,
            station="Wok 1",
            course="Entrees",
            part=(1, 2),
            also_at=("Sushi Bar",),
            allergies=("Seat 1: Peanuts",),
            note="Celebrating anniversary",
            total="62.50",
            subtotal="58.41",
            at=now,
        )

    if dtype == "bill":
        bill_choice = scenario or (
            "delivery"
            if "delivery" in otypes
            else "paid"
            if match.get("payment_state") == "paid"
            else "unpaid"
        )
        eff_head = head or ("Golden Dragon Kitchen", "142 Harbor Ave · (781) 555-0199")
        eff_foot = foot or ("Thank you!",)
        eff_points = points or ("You earned 36 points today · Balance: 240 pts",)
        if bill_choice == "paid":
            return replace(
                SAMPLE,
                head=eff_head,
                foot=eff_foot,
                note="Check 1 of 2",
                points=eff_points,
                paid=(("Paid card", "-36.22"),),
                due="0.00",
                is_paid=True,
                at=now,
            )
        if bill_choice == "delivery":
            return Bill(
                order_id="0193f2a7-sample-dlv",
                where="Order #88",
                detail="Marcus Chen",
                who="Phone  Server Amy",
                note="Check 1 of 1",
                deliver=("74 Elm Street, Apt 3B, Winchester, MA 01890", "Phone (781) 555-0148", "Ring side buzzer"),
                lines=SAMPLE.lines,
                sums=SAMPLE.sums,
                total=SAMPLE.total,
                paid=(("Paid online", "-36.22"),),
                due="0.00",
                head=eff_head,
                foot=eff_foot,
                points=eff_points,
                at=now,
                order_type="delivery",
                is_paid=True,
                subtotal="81.85",
                order_no=88,
                customer="Marcus Chen",
                server="Amy",
                address="74 Elm Street, Apt 3B, Winchester, MA 01890",
            )
        return replace(SAMPLE, head=eff_head, foot=eff_foot, note="Check 1 of 2", points=eff_points, at=now)

    if dtype == "pack":
        return PackSheet(
            order_id="0193f2a7-sample-pack",
            order_no=54,
            customer="Harbor Tech Office",
            phone="(781) 555-0177",
            channel="catering",
            promised=now + timedelta(hours=2),
            guests=18,
            handover="delivery",
            address="500 Atlantic Ave, Floor 4, Boston, MA 02210",
            note="Set up by reception before 11:45",
            said="Call upon arrival at reception",
            allergies=("Bag 2: Tree nuts",),
            money=Money("PAID"),
            bag=("20 x Chopsticks", "20 x Plates & Napkins", "Serving tongs"),
            count=3,
            total="245.00",
            subtotal="228.97",
            at=now,
            lines=(
                TicketLine(2, "House Lo Mein Tray", ("Vegetable",), seat=1),
                TicketLine(1, "General Gao's Chicken Tray", ("Sauce on side",), note="extra serving spoon", seat=1),
                TicketLine(2, "Cucumber Salad Tray", seat=2),
            ),
        )

    return BagLabels(
        order_id="0193f2a7-sample-lbl",
        bags=2,
        order_no=42,
        customer="Linda P.",
        delivery=True,
        promised=now + timedelta(minutes=25),
        names=((1, "Hot food"), (2, "Sushi & cold")),
        address="74 Elm Street, Apt 3B, Winchester, MA 01890",
        total="38.45",
        subtotal="35.93",
        at=now,
    )


def catalog_json() -> dict[str, Any]:
    """Static metadata the editor reads from `GET /settings/print_layouts` so app and hub stay in step."""
    return {
        "fields": {dtype: list(items) for dtype, items in FIELD_CATALOG.items()},
        "text_sizes": list(TEXT_SIZES),
        "graphic_sizes": list(GRAPHIC_SIZES),
        "aligns": list(ALIGNS),
        "rule_styles": list(RULE_STYLES),
        "grid_borders": list(GRID_BORDERS),
        "grid_valigns": list(GRID_VALIGNS),
        "symbologies": list(barcodes.SYMBOLOGIES),
        "paper_widths": list(PAPER_WIDTHS),
        "placeholders": list(PLACEHOLDERS),
    }
