"""Customizable paper layouts and profiles for kitchen tickets, guest bills, receipts, pack sheets and bag labels.

A location's `print_layouts` setting holds:

- `profiles`: named profiles for `ticket`, `bill`, `pack` and `labels`. Each `doc_type` keeps one default
  fallback profile (`is_default: true`), and a manager can customize built-in profiles or add conditional ones
  (for example a Paid Receipt when `payment_state == "paid"`, a Delivery Bill, a Bar Ticket on the bar station,
  or a To-Go Bag Ticket).
- `logos`: 1-bit monochrome images uploaded or made in the editor, referenced by `logo` elements across
  profiles so an image is stored once.

What the restaurant says of itself (`pos.restaurant`: its name, address, phone, fax, email, website and
hours) is a field each on a bill, and a placeholder each (`{restaurant_phone}`) for a custom text or a 2D
barcode on any paper.

When a profile has not been changed from the standard layout of its document type (`is_standard_profile`),
the paper is rendered by the standard renderer (`render`, `render_bill`, `render_pack`, `render_labels`),
byte for byte as before. Once a manager turns a field off, reorders fields, places fields side by side in 2D
columns, changes sizes or paper width, or adds a 2D barcode, logo, custom text, tip guide, rule or spacer,
the unified layout renderer walks `elements` in the manager's order.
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
from ..restaurant import MADE_UP, Restaurant, carried_over
from . import barcodes, sizes
from .bill import SAMPLE, ZERO, Bill, _clock, _day, render_bill
from .escpos import Builder
from .labels import BagLabels, render_labels
from .pack import HANDOVER_WORDS, PackSheet, _many, render_pack
from .script import BOX_STYLES, GRID_BORDERS, GRID_VALIGNS, ScriptBuilder
from .ticket import _SAME, DEMO, NOTED, TEST_WORDS, Money, Ticket, TicketLine, _in_order, builder, render

DOC_TYPES = ("ticket", "bill", "pack", "labels")
TEXT_SIZES = ("small", "normal", "medium", "tall", "large", "xlarge")
GRAPHIC_SIZES = ("small", "medium", "large", "full")
ALIGNS = ("left", "center", "right")
RULE_STYLES = ("dashed", "double", "solid", "stars")
ELEMENT_KINDS = ("field", "logo", "barcode_2d", "custom_text", "tip_guide", "divider", "spacer", "grid_row", "box")
PAPER_WIDTHS = ("80mm", "58mm")
ORDER_TYPES = ("dine_in", "takeout", "delivery", "catering", "tab")
TICKET_KINDS = ("new", "modify", "void", "allergy", "moved", "bag", "bags")
PAYMENT_STATES = ("any", "unpaid", "paid")

MAX_PROFILES = 32
MAX_ELEMENTS = 96
MAX_CELLS_PER_ROW = 4
MAX_CELL_ELEMENTS = 16
MAX_BOX_ELEMENTS = 32
MAX_LOGOS = 16
MAX_LOGO_B64 = 32_000
MAX_TEXT_LEN = 512

PLACEHOLDERS: tuple[dict[str, str], ...] = (
    {"token": "{address}", "label": "Delivery address", "about": "Customer street address on a delivery order"},
    {"token": "{maps_url}", "label": "Delivery Maps link", "about": "Maps URL opening the delivery address"},
    {"token": "{address_url}", "label": "URL-encoded address", "about": "Delivery address encoded for map links"},
    {"token": "{phone}", "label": "Customer phone", "about": "Customer phone number"},
    {"token": "{delivery_note}", "label": "Delivery / driver note", "about": "Delivery or event instructions"},
    {"token": "{order_no}", "label": "Order #", "about": "Shelf number on a to-go order (42)"},
    {"token": "{table}", "label": "Table", "about": "Table name on a dine-in check (12)"},
    {"token": "{guests}", "label": "Guests", "about": "Party size or catering guest count"},
    {"token": "{customer}", "label": "Customer", "about": "Customer or bar tab name"},
    {"token": "{channel}", "label": "Channel", "about": "Order channel (Online, Phone, Catering)"},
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
    {"token": "{location}", "label": "Restaurant name", "about": "The restaurant's name (Restaurant details)"},
    {"token": "{restaurant_address}", "label": "Restaurant address", "about": "Its address, on one line"},
    {"token": "{restaurant_phone}", "label": "Restaurant phone", "about": "Its phone number"},
    {"token": "{restaurant_fax}", "label": "Restaurant fax", "about": "Its fax number"},
    {"token": "{restaurant_email}", "label": "Restaurant email", "about": "Its email address"},
    {"token": "{restaurant_website}", "label": "Restaurant website", "about": "Its website"},
    {"token": "{restaurant_hours}", "label": "Restaurant hours", "about": "When it is open, a line each"},
)

# Atomic built-in fields per document type, in their standard order ----------------------------------------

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
            "field": "ticket_number",
            "label": "Ticket #",
            "about": "Sequential kitchen ticket number (#3412)",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "order_type",
            "label": "Order type",
            "about": "dine in, takeout or delivery",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "ticket_time",
            "label": "Sent time",
            "about": "24-hour clock when the ticket printed (18:42)",
            "size": "normal",
            "bold": False,
            "align": "right",
        },
        {
            "field": "order_number",
            "label": "Order #",
            "about": "Shelf or delivery order number (#42)",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "customer_name",
            "label": "Customer / tab name",
            "about": "LINDA P. on to-go orders, or TAB SAM RIVERA at the bar",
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
            "field": "table_name",
            "label": "Table",
            "about": "Table 12 on dine-in checks (or No table)",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "guest_count",
            "label": "Guest count",
            "about": "Party size at the table (4 guests)",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "channel",
            "label": "Order channel",
            "about": "Online, Phone, Catering or DELIVERY source",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "delivery_address",
            "label": "Delivery address",
            "about": "Customer street address on delivery tickets",
            "size": "normal",
            "bold": True,
            "align": "left",
            "default_enabled": False,
        },
        {
            "field": "customer_phone",
            "label": "Customer phone",
            "about": "Customer callback number on to-go and delivery tickets",
            "size": "normal",
            "bold": True,
            "align": "left",
            "default_enabled": False,
            "options": {"show_label": True},
        },
        {
            "field": "delivery_note",
            "label": "Delivery / driver note",
            "about": "Buzzer, floor or drop-off note on delivery tickets",
            "size": "normal",
            "bold": True,
            "align": "left",
            "default_enabled": False,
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
            "field": "order_id_stamp",
            "label": "Short order ID",
            "about": "8-character order identifier at the bottom",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "print_timestamp",
            "label": "Print timestamp",
            "about": "Exact date and time printed (2026-12-02 18:42:00)",
            "size": "normal",
            "bold": False,
            "align": "right",
        },
    ),
    "bill": (
        {
            "field": "restaurant_name",
            "label": "Restaurant name",
            "about": "The restaurant's name, from Location settings › Restaurant details",
            "size": "large",
            "bold": True,
            "align": "center",
        },
        {
            "field": "restaurant_address",
            "label": "Restaurant address",
            "about": "Its address, a line each, from Restaurant details",
            "size": "normal",
            "bold": False,
            "align": "center",
        },
        {
            "field": "restaurant_phone",
            "label": "Restaurant phone",
            "about": "Its phone number, from Restaurant details",
            "size": "normal",
            "bold": False,
            "align": "center",
            "options": {"show_label": False},
        },
        {
            "field": "restaurant_fax",
            "label": "Restaurant fax",
            "about": "Its fax number, from Restaurant details",
            "size": "normal",
            "bold": False,
            "align": "center",
            "default_enabled": False,
            "options": {"show_label": True},
        },
        {
            "field": "restaurant_email",
            "label": "Restaurant email",
            "about": "Its email address, from Restaurant details",
            "size": "normal",
            "bold": False,
            "align": "center",
            "default_enabled": False,
        },
        {
            "field": "restaurant_website",
            "label": "Restaurant website",
            "about": "Its website, from Restaurant details",
            "size": "normal",
            "bold": False,
            "align": "center",
            "default_enabled": False,
        },
        {
            "field": "restaurant_hours",
            "label": "Restaurant hours",
            "about": "When it is open, a line each, from Restaurant details",
            "size": "normal",
            "bold": False,
            "align": "center",
            "default_enabled": False,
        },
        {
            "field": "header_rule",
            "label": "Header divider",
            "about": "Rule below the restaurant heading",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "table_order",
            "label": "Table / order #",
            "about": "Table 12, Bar tab, or Order #88",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "guests_customer",
            "label": "Guests / customer",
            "about": "4 guests on table checks, or customer / bag name on to-go orders",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "check_time",
            "label": "Check time",
            "about": "Clock time on the bill (6:42 PM)",
            "size": "normal",
            "bold": True,
            "align": "right",
        },
        {
            "field": "channel",
            "label": "Order channel",
            "about": "Phone, Online or Catering on to-go checks",
            "size": "normal",
            "bold": False,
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
            "field": "check_date",
            "label": "Check date",
            "about": "Calendar date on the bill (Dec 2, 2026)",
            "size": "normal",
            "bold": False,
            "align": "right",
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
            "field": "delivery_banner",
            "label": "Delivery heading",
            "about": "DELIVERY banner on delivery checks",
            "size": "large",
            "bold": True,
            "align": "left",
            "options": {"top_divider": True},
        },
        {
            "field": "delivery_address",
            "label": "Delivery address",
            "about": "Customer street address on delivery checks",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "customer_phone",
            "label": "Customer phone",
            "about": "Customer phone number (delivery only by default, or all orders)",
            "size": "normal",
            "bold": True,
            "align": "left",
            "options": {"show_label": True, "all_orders": False},
        },
        {
            "field": "delivery_note",
            "label": "Delivery / driver note",
            "about": "Buzzer, gate code or drop-off note for the driver",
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
            "field": "subtotal",
            "label": "Subtotal",
            "about": "Food and drink subtotal before discounts and tax",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "discounts",
            "label": "Discounts & comps",
            "about": "Item comps and check discounts (-48.00)",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "service_charges",
            "label": "Service & delivery charges",
            "about": "Auto-gratuity, service charges and delivery fees",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "tax",
            "label": "Sales tax",
            "about": "Sales tax line or tax-exempt certificate details",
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
            "field": "payments",
            "label": "Payments & change",
            "about": "Paid cash/card tenders and cash change lines",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "amount_due",
            "label": "Balance due / paid status",
            "about": "DUE $16.22 on partial checks, or PAID IN FULL on receipts",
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
            "field": "order_id_stamp",
            "label": "Short order ID",
            "about": "8-character order identifier at the foot",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "print_timestamp",
            "label": "Print timestamp",
            "about": "Exact date and time printed at the foot",
            "size": "normal",
            "bold": False,
            "align": "right",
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
            "field": "order_number",
            "label": "Order #",
            "about": "Order number (#54)",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "customer_name",
            "label": "Customer name",
            "about": "HARBOR TECH OFFICE",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "promised_time",
            "label": "Promised event time",
            "about": "FOR 12:00  SAT DEC 5",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "handover_mode",
            "label": "Pickup / delivery mode",
            "about": "PICKUP or DELIVERY",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "delivery_address",
            "label": "Delivery address",
            "about": "Street address when delivered",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "channel",
            "label": "Order channel",
            "about": "Catering, Online or Phone",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "guest_count",
            "label": "Guest count",
            "about": "Headcount for catering or events (18 guests)",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "customer_phone",
            "label": "Customer phone",
            "about": "Contact phone number ((781) 555-0177)",
            "size": "normal",
            "bold": True,
            "align": "right",
            "options": {"show_label": False},
        },
        {
            "field": "event_note",
            "label": "Event / delivery note",
            "about": "Setup, delivery or event instructions",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "customer_note",
            "label": "Customer's order note",
            "about": "Online customer instructions",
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
            "field": "top_rule",
            "label": "Header divider",
            "about": "Rule above the checklist",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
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
            "field": "dishes_rule",
            "label": "Checklist divider",
            "about": "Rule below the dish checklist",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "dish_count",
            "label": "Dish & bag count",
            "about": "12 dishes to pack (and bag count)",
            "size": "normal",
            "bold": True,
            "align": "left",
        },
        {
            "field": "bag_items",
            "label": "Also in the bag",
            "about": "Utensils, plates, napkins and servingware",
            "size": "large",
            "bold": False,
            "align": "left",
        },
        {
            "field": "summary_rule",
            "label": "Summary divider",
            "about": "Rule above the sign-off lines",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "packed_by",
            "label": "Packed by line",
            "about": "Packed by ________________ sign-off line",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "checked_by",
            "label": "Checked by line",
            "about": "Checked by ________________ sign-off line",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "bottom_rule",
            "label": "Footer divider",
            "about": "Rule above the bottom stamp",
            "size": "normal",
            "bold": False,
            "align": "left",
            "options": {"style": "dashed"},
        },
        {
            "field": "order_id_stamp",
            "label": "Short order ID",
            "about": "8-character order identifier",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "print_timestamp",
            "label": "Print timestamp",
            "about": "Exact date and time printed",
            "size": "normal",
            "bold": False,
            "align": "right",
        },
    ),
    "labels": (
        {
            "field": "order_number",
            "label": "Order #",
            "about": "Order number (#42)",
            "size": "large",
            "bold": True,
            "align": "left",
        },
        {
            "field": "customer_name",
            "label": "Customer name",
            "about": "LINDA P.",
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
            "field": "delivery_address",
            "label": "Delivery address",
            "about": "Customer street address on delivery bag labels",
            "size": "normal",
            "bold": True,
            "align": "left",
            "default_enabled": False,
        },
        {
            "field": "customer_phone",
            "label": "Customer phone",
            "about": "Customer phone number on bag labels",
            "size": "normal",
            "bold": True,
            "align": "left",
            "default_enabled": False,
            "options": {"show_label": True},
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
            "field": "order_id_stamp",
            "label": "Short order ID",
            "about": "8-character order identifier",
            "size": "normal",
            "bold": False,
            "align": "left",
        },
        {
            "field": "print_timestamp",
            "label": "Print timestamp",
            "about": "Exact date and time printed",
            "size": "normal",
            "bold": False,
            "align": "right",
        },
    ),
}

# Default horizontal 2D grid rows grouping side-by-side atomic fields in `standard_elements(doc_type)`.
DEFAULT_GRID_GROUPS: dict[str, dict[str, tuple[str, tuple[tuple[str, int], ...]]]] = {
    "ticket": {
        "ticket_number": ("grid:ticket_meta", (("ticket_number", 3), ("order_type", 5), ("ticket_time", 4))),
        "order_number": ("grid:order_banner", (("order_number", 4), ("customer_name", 8))),
        "table_name": ("grid:table_channel", (("table_name", 4), ("guest_count", 4), ("channel", 4))),
        "order_id_stamp": ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7))),
    },
    "bill": {
        "table_order": ("grid:order_info", (("table_order", 4), ("guests_customer", 5), ("check_time", 3))),
        "channel": ("grid:server_date", (("channel", 3), ("server", 5), ("check_date", 4))),
        "order_id_stamp": ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7))),
    },
    "pack": {
        "order_number": ("grid:customer_banner", (("order_number", 4), ("customer_name", 8))),
        "channel": ("grid:contact_guests", (("channel", 4), ("guest_count", 4), ("customer_phone", 4))),
        "order_id_stamp": ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7))),
    },
    "labels": {
        "order_number": ("grid:order_customer", (("order_number", 4), ("customer_name", 8))),
        "order_id_stamp": ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7))),
    },
}


def standard_field_elements(doc_type: str) -> list[dict[str, Any]]:
    """Flat list of all atomic built-in `field` elements of `doc_type`, with their default settings."""
    out: list[dict[str, Any]] = []
    for spec in FIELD_CATALOG[doc_type]:
        el: dict[str, Any] = {
            "id": f"field:{spec['field']}",
            "kind": "field",
            "field": spec["field"],
            "enabled": bool(spec.get("default_enabled", True)),
            "size": spec["size"],
            "bold": spec["bold"],
            "invert": bool(spec.get("invert", False)),
            "align": spec["align"],
        }
        if "options" in spec:
            el["options"] = copy.deepcopy(spec["options"])
        out.append(el)
    return out


def _make_grid_group(
    grid_id: str,
    cols: Sequence[tuple[str, int]],
    by_field: Mapping[str, dict[str, Any]],
    *,
    enabled: bool = True,
) -> dict[str, Any]:
    return {
        "id": grid_id,
        "kind": "grid_row",
        "enabled": enabled,
        "border": "none",
        "valign": "top",
        "gap": 16,
        "padding": 6,
        "collapse_empty": True,
        "cells": [
            {
                "id": f"{grid_id}-c{idx + 1}",
                "flex": flex,
                "invert": False,
                "elements": [copy.deepcopy(by_field[col_field])],
            }
            for idx, (col_field, flex) in enumerate(cols)
        ],
    }


def standard_elements(doc_type: str) -> list[dict[str, Any]]:
    """The built-in elements of `doc_type` in standard layout order, placing horizontal metadata and stamp
    lines into default 2D `grid_row`s so every atomic field can be styled, toggled or dragged independently."""
    flat = standard_field_elements(doc_type)
    by_field = {el["field"]: el for el in flat}
    groups = DEFAULT_GRID_GROUPS.get(doc_type, {})
    grouped_members = {fname for _, cols in groups.values() for fname, _ in cols}
    out: list[dict[str, Any]] = []
    for el in flat:
        fname = el["field"]
        if fname in groups:
            grid_id, cols = groups[fname]
            out.append(_make_grid_group(grid_id, cols, by_field))
        elif fname not in grouped_members:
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


# Legacy composite field migration & validation (`clean_print_layouts`) -------------------------------------

_SLUG = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,63}$")

RESTAURANT_DETAILS = (
    "restaurant_address",
    "restaurant_phone",
    "restaurant_fax",
    "restaurant_email",
    "restaurant_website",
    "restaurant_hours",
)
"""The fields that took the place of a bill's one "Restaurant address & phone" field (`restaurant_details`),
in the order they stand under the name."""

SPLIT_SINCE: dict[str, frozenset[str]] = {"bill": frozenset({"restaurant_details"})}
"""Fields a saved profile may still name although each has since become several: by document type, what
`upgraded_layouts` looks for."""

_LEGACY_HORIZONTAL_GROUPS: dict[tuple[str, str], tuple[str, tuple[tuple[str, int], ...], str, bool]] = {
    ("ticket", "ticket_meta"): (
        "grid:ticket_meta",
        (("ticket_number", 3), ("order_type", 5), ("ticket_time", 4)),
        "normal",
        False,
    ),
    ("ticket", "order_banner"): ("grid:order_banner", (("order_number", 4), ("customer_name", 8)), "large", True),
    ("ticket", "table_channel"): (
        "grid:table_channel",
        (("table_name", 4), ("guest_count", 4), ("channel", 4)),
        "normal",
        True,
    ),
    ("ticket", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
    ("bill", "order_info"): (
        "grid:order_info",
        (("table_order", 4), ("guests_customer", 5), ("check_time", 3)),
        "normal",
        True,
    ),
    ("bill", "server_date"): ("grid:server_date", (("channel", 3), ("server", 5), ("check_date", 4)), "normal", False),
    ("bill", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
    ("pack", "customer_banner"): ("grid:customer_banner", (("order_number", 4), ("customer_name", 8)), "large", True),
    ("pack", "contact_guests"): (
        "grid:contact_guests",
        (("channel", 4), ("guest_count", 4), ("customer_phone", 4)),
        "normal",
        True,
    ),
    ("pack", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
    ("labels", "order_customer"): ("grid:order_customer", (("order_number", 4), ("customer_name", 8)), "large", True),
    ("labels", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
}


def _collect_raw_field_names(items: Sequence[Any]) -> set[str]:
    found: set[str] = set()
    for item in items:
        if not isinstance(item, Mapping):
            continue
        if item.get("kind") == "field" and isinstance(item.get("field"), str):
            found.add(item["field"])
        elif item.get("kind") == "grid_row" and isinstance(item.get("cells"), Sequence):
            for c in item["cells"]:
                if isinstance(c, Mapping) and isinstance(c.get("elements"), Sequence):
                    found |= _collect_raw_field_names(c["elements"])
        elif item.get("kind") == "box" and isinstance(item.get("elements"), Sequence):
            found |= _collect_raw_field_names(item["elements"])
    return found


def _expand_legacy_elements(
    raw_elements: Sequence[Any],
    doc_type: str,
    *,
    allow_grid: bool = True,
    present_fields: set[str] | None = None,
) -> list[Any]:
    """Upgrades older composite built-in field names (`delivery_info`, `header`, `order_info`, `ticket_meta`,
    `subtotal_tax`, `payments_due`, etc.) into their split atomic fields so saved profiles migrate seamlessly."""
    by_field = {el["field"]: el for el in standard_field_elements(doc_type)}
    all_present = present_fields if present_fields is not None else _collect_raw_field_names(raw_elements)
    has_legacy_pack = doc_type == "pack" and bool(
        all_present & {"customer_banner", "promised_handover", "contact_guests", "notes", "bag_summary", "signatures"}
    )
    has_legacy_labels = doc_type == "labels" and bool(all_present & {"order_customer", "footer_stamp"})

    def child_copy(
        fname: str,
        raw: Mapping[str, Any],
        *,
        en: bool,
        leg_sz: str | None = None,
        leg_bold: bool | None = None,
        leg_al: str | None = None,
        copy_align: bool = True,
    ) -> dict[str, Any]:
        c = copy.deepcopy(by_field[fname])
        c["enabled"] = en
        if "invert" in raw and isinstance(raw.get("invert"), bool):
            c["invert"] = raw["invert"]
        raw_sz = raw.get("size")
        said = sizes.clean(raw_sz)
        if said is not None and (leg_sz is None or said != leg_sz):
            c["size"] = said
        raw_bold = raw.get("bold")
        if isinstance(raw_bold, bool) and (leg_bold is None or raw_bold != leg_bold):
            c["bold"] = raw_bold
        raw_al = raw.get("align")
        if copy_align and isinstance(raw_al, str) and raw_al in ALIGNS and (leg_al is None or raw_al != leg_al):
            c["align"] = raw_al
        return c

    out: list[Any] = []
    for item in raw_elements:
        if not isinstance(item, Mapping):
            out.append(item)
            continue
        kind = item.get("kind")
        if kind == "grid_row" and isinstance(item.get("cells"), list | tuple):
            new_cells = []
            for cell in item["cells"]:
                if isinstance(cell, Mapping) and isinstance(cell.get("elements"), list | tuple):
                    new_cells.append(
                        {
                            **cell,
                            "elements": _expand_legacy_elements(
                                cell["elements"], doc_type, allow_grid=False, present_fields=all_present
                            ),
                        }
                    )
                else:
                    new_cells.append(cell)
            out.append({**item, "cells": new_cells})
            continue
        if kind == "box" and isinstance(item.get("elements"), list | tuple):
            out.append(
                {
                    **item,
                    "elements": _expand_legacy_elements(
                        item["elements"], doc_type, allow_grid=allow_grid, present_fields=all_present
                    ),
                }
            )
            continue
        if kind != "field":
            out.append(item)
            continue

        fname = str(item.get("field") or "").strip()
        raw_en = item.get("enabled", True)
        en = raw_en if isinstance(raw_en, bool) else True

        h_group = _LEGACY_HORIZONTAL_GROUPS.get((doc_type, fname))
        if h_group is not None:
            grid_id, cols, leg_sz, leg_bold = h_group
            custom_fields = {
                cf: child_copy(cf, item, en=True, leg_sz=leg_sz, leg_bold=leg_bold, copy_align=False)
                for cf, _ in cols
                if cf not in all_present
            }
            kept_cols = [(cf, fl) for cf, fl in cols if cf in custom_fields]
            if kept_cols:
                if allow_grid:
                    out.append(_make_grid_group(grid_id, kept_cols, custom_fields, enabled=en))
                else:
                    for cf, _ in kept_cols:
                        out.append({**custom_fields[cf], "enabled": en})
            if doc_type == "ticket" and fname == "table_channel":
                for opt_f in ("delivery_address", "customer_phone", "delivery_note"):
                    if opt_f not in all_present:
                        out.append(copy.deepcopy(by_field[opt_f]))
            continue

        if doc_type == "bill" and fname == "header":
            if "restaurant_name" not in all_present:
                out.append(child_copy("restaurant_name", item, en=en, leg_sz="large", leg_bold=True, leg_al="center"))
            if "restaurant_details" not in all_present:
                for rf in RESTAURANT_DETAILS:
                    if rf not in all_present:
                        on = en and bool(by_field[rf]["enabled"])
                        out.append(child_copy(rf, item, en=on, leg_sz="large", leg_bold=True, leg_al="center"))
            if "header_rule" not in all_present:
                out.append({**copy.deepcopy(by_field["header_rule"]), "enabled": en})
        elif doc_type == "bill" and fname == "restaurant_details":
            # One field once held every line under the name. Its place and its look go to the address and
            # the phone number, and to the details a bill may print besides, which stay off until asked for.
            for rf in RESTAURANT_DETAILS:
                if rf not in all_present:
                    out.append(child_copy(rf, item, en=en and bool(by_field[rf]["enabled"])))
        elif doc_type == "bill" and fname == "delivery_info":
            if "delivery_banner" not in all_present:
                out.append(child_copy("delivery_banner", item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
            for df in ("delivery_address", "customer_phone", "delivery_note"):
                if df not in all_present:
                    out.append(child_copy(df, item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
        elif doc_type == "bill" and fname == "subtotal_tax":
            for sf in ("subtotal", "discounts", "service_charges", "tax"):
                if sf not in all_present:
                    out.append(child_copy(sf, item, en=en, leg_sz="normal", leg_bold=False, leg_al="left"))
        elif doc_type == "bill" and fname == "payments_due":
            if "payments" not in all_present:
                out.append(child_copy("payments", item, en=en, leg_sz="large", leg_bold=True, leg_al="center"))
            if "amount_due" not in all_present:
                out.append(child_copy("amount_due", item, en=en, leg_sz="large", leg_bold=True, leg_al="center"))
        elif doc_type == "pack" and fname == "promised_handover":
            for pf in ("promised_time", "handover_mode", "delivery_address"):
                if pf not in all_present:
                    out.append(child_copy(pf, item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
        elif doc_type == "pack" and fname == "notes":
            for nf in ("event_note", "customer_note"):
                if nf not in all_present:
                    out.append(child_copy(nf, item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
        elif doc_type == "pack" and fname == "bag_summary":
            if "dish_count" not in all_present:
                out.append(child_copy("dish_count", item, en=en, leg_sz="large", leg_bold=False, leg_al="left"))
            if "bag_items" not in all_present:
                out.append(child_copy("bag_items", item, en=en, leg_sz="large", leg_bold=False, leg_al="left"))
            if "summary_rule" not in all_present:
                out.append({**copy.deepcopy(by_field["summary_rule"]), "enabled": en})
        elif doc_type == "pack" and fname == "signatures":
            for sgf in ("packed_by", "checked_by"):
                if sgf not in all_present:
                    out.append(child_copy(sgf, item, en=en, leg_sz="normal", leg_bold=False, leg_al="left"))
            if "bottom_rule" not in all_present:
                out.append({**copy.deepcopy(by_field["bottom_rule"]), "enabled": en})
        elif doc_type == "pack" and fname == "allergies" and has_legacy_pack and "top_rule" not in all_present:
            out.append(copy.deepcopy(by_field["top_rule"]))
            out.append(item)
        elif doc_type == "pack" and fname == "dishes" and has_legacy_pack and "dishes_rule" not in all_present:
            out.append(item)
            out.append(copy.deepcopy(by_field["dishes_rule"]))
        elif doc_type == "labels" and fname == "delivery_badge" and has_legacy_labels:
            out.append(item)
            for lf in ("delivery_address", "customer_phone"):
                if lf not in all_present:
                    out.append(copy.deepcopy(by_field[lf]))
        else:
            out.append(item)
    return out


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


def _text_size(raw: Any, whose: str) -> str:
    """A text size as it is kept: a step of `sizes.SCALE`, tall or wide or both where it says so, in one
    word (`sizes.clean`). The six words there were before the scale grew are kept as they are."""
    said = sizes.clean(str(raw))
    if said is None:
        raise ValueError(f"{whose}: invalid size {str(raw)!r}")
    return said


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
            out[k] = sizes.clean(str(given.get(k) or dv)) or dv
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
    allow_box: bool = True,
) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each layout element must be an object")
    kind = str(raw.get("kind") or "").strip()
    if kind not in ELEMENT_KINDS:
        raise ValueError(f"unknown layout element kind: {kind!r}")
    if kind == "grid_row" and not allow_grid:
        raise ValueError("grid rows cannot be nested inside another grid row")
    if kind == "box" and not allow_box:
        raise ValueError("bounding boxes cannot be nested inside another bounding box")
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
                    clean_element(sub, doc_type, seen_ids, seen_fields, allow_grid=False, allow_box=allow_box)
                    for sub in raw_sub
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

    if kind == "box":
        style = str(raw.get("style") or "solid")
        if style not in BOX_STYLES:
            raise ValueError(f"bounding box {eid}: style must be one of {', '.join(BOX_STYLES)}")
        margin = raw.get("margin", 12)
        if isinstance(margin, bool) or not isinstance(margin, int) or not (0 <= margin <= 96):
            raise ValueError(f"bounding box {eid}: margin must be between 0 and 96 dots")
        padding = raw.get("padding", 12)
        if isinstance(padding, bool) or not isinstance(padding, int) or not (0 <= padding <= 36):
            raise ValueError(f"bounding box {eid}: padding must be between 0 and 36 dots")
        b_inv = bool(raw.get("invert") is True)
        collapse_empty = raw.get("collapse_empty", True)
        if not isinstance(collapse_empty, bool):
            collapse_empty = True
        raw_sub = raw.get("elements") or ()
        if not isinstance(raw_sub, list | tuple):
            raise ValueError(f"bounding box {eid}: elements must be a list")
        if len(raw_sub) > MAX_BOX_ELEMENTS:
            raise ValueError(f"bounding box {eid}: at most {MAX_BOX_ELEMENTS} elements per box")
        sub_els = [
            clean_element(sub, doc_type, seen_ids, seen_fields, allow_grid=allow_grid, allow_box=False)
            for sub in raw_sub
        ]
        return {
            "id": eid,
            "kind": "box",
            "enabled": enabled,
            "style": style,
            "margin": margin,
            "padding": padding,
            "invert": b_inv,
            "collapse_empty": collapse_empty,
            "elements": sub_els,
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
        size = _text_size(raw.get("size") or spec["size"], f"field {fname}")
        bold = raw.get("bold")
        eff_bold = bold if isinstance(bold, bool) else bool(spec["bold"])
        eff_enabled = enabled if "enabled" in raw else bool(spec.get("default_enabled", True))
        out: dict[str, Any] = {
            "id": f"field:{fname}",
            "kind": "field",
            "field": fname,
            "enabled": eff_enabled,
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
        tsize = _text_size(raw.get("size") or "normal", "custom text")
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
        tsize = _text_size(raw.get("size") or "normal", "tip guide")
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
        expanded = _expand_legacy_elements(raw_elements, doc_type)
        if len(expanded) > MAX_ELEMENTS:
            raise ValueError(f"{name}: at most {MAX_ELEMENTS} elements per profile")
        seen_ids: set[str] = set()
        seen_fields: set[str] = set()
        elements = [clean_element(item, doc_type, seen_ids, seen_fields) for item in expanded]
        # Keep any omitted built-in field at the end as disabled so it can always be turned back on.
        for std in standard_field_elements(doc_type):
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


def upgraded_layouts(layouts: Mapping[str, Any]) -> Mapping[str, Any]:
    """The saved `print_layouts` as today's fields name them. A profile is checked as it is saved
    (`clean_print_layouts`) and kept as it was then, so one saved before a field became several still names
    the old one (`SPLIT_SINCE`): here that field becomes the ones that took its place, where it stood and
    with its look, so the paper prints what it printed and the editor shows what prints. A profile that
    names none of them is handed back as it is, and nothing is written: the next save keeps the new names."""
    profiles = layouts.get("profiles")
    if not isinstance(profiles, list | tuple):
        return layouts
    out: list[Any] = []
    changed = False
    for profile in profiles:
        elements = profile.get("elements") if isinstance(profile, Mapping) else None
        doc_type = str(profile.get("doc_type") or "") if isinstance(profile, Mapping) else ""
        old = SPLIT_SINCE.get(doc_type)
        if old and isinstance(elements, list | tuple) and _collect_raw_field_names(elements) & old:
            out.append({**profile, "elements": _expand_legacy_elements(elements, doc_type)})
            changed = True
        else:
            out.append(profile)
    return {**layouts, "profiles": out} if changed else layouts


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


# Bill & template helpers -----------------------------------------------------------------------------------


def _dec(text: str | None) -> Decimal:
    if not text:
        return ZERO
    try:
        return Decimal(text.replace(",", "").replace("$", "").strip())
    except InvalidOperation:
        return ZERO


def _bill_delivery_parts(bill: Bill) -> tuple[bool, str, str, str]:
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


def _bill_channel_and_server(bill: Bill) -> tuple[str, str]:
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


def _bill_sums_parts(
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
        "time": f"{at:%H:%M}",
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
        _, dlv_addr, phone, dnote = _bill_delivery_parts(paper)
        ch, _ = _bill_channel_and_server(paper)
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


_ADDRESS_TOKENS = ("{address}", "{address_url}", "{maps_url}")


def _one_line(text: str) -> str:
    """What a placeholder of several lines (`{restaurant_hours}`) put into a 2D barcode or its caption, on
    one line."""
    return ", ".join(part.strip() for part in text.split("\n") if part.strip())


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
        data = _one_line(interpolate(raw_data, ctx)) or ctx.get("order_id") or "POS"
        sym = str(el.get("symbology") or "qr")
        size = str(el.get("size") or "medium")
        align = str(el.get("align") or "center")
        b.barcode_2d(data, symbology=sym, size=size, align=align)
        caption = _one_line(interpolate(str(el.get("caption") or ""), ctx))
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


def _profile_has_enabled_field(elements: Iterable[Any], field_name: str) -> bool:
    for el in elements:
        if not isinstance(el, Mapping) or not el.get("enabled", True):
            continue
        if el.get("kind") == "field" and el.get("field") == field_name:
            return True
        if el.get("kind") == "grid_row" and _profile_has_enabled_field(
            (sub for c in (el.get("cells") or ()) if isinstance(c, Mapping) for sub in (c.get("elements") or ())),
            field_name,
        ):
            return True
        if el.get("kind") == "box" and _profile_has_enabled_field(el.get("elements") or (), field_name):
            return True
    return False


def _box_inner_dots(eff_dots: int, style: str, margin: int, padding: int, *, invert: bool = False) -> int:
    bw = {"none": 0, "solid": 2, "dashed": 2, "double": 6, "stars": 10}.get(style, 2)
    inv_rim = 3 if (invert and style != "none") else 0
    min_inner = min(64, max(24, eff_dots - 2 * (bw + inv_rim) - 8))
    eff_margin = min(max(0, min(96, margin)), max(0, (eff_dots - min_inner - 2 * (bw + inv_rim)) // 2))
    box_w = max(24, eff_dots - 2 * eff_margin)
    req_pad = max(4 if invert else 0, min(36, padding))
    eff_pad = min(req_pad, max(0, (box_w - min_inner - 2 * (bw + inv_rim)) // 2))
    return max(24, box_w - 2 * (bw + inv_rim + eff_pad))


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
        _emit_profile_elements(cell_sb, cell.get("elements") or (), approx_dots, emit_one)
        if not cell_sb.steps and collapse:
            continue
        rendered_cells.append({"flex": flex, "invert": bool(cell.get("invert")), "steps": cell_sb.steps})

    if not rendered_cells or not any(c["steps"] for c in rendered_cells):
        return
    b.grid(rendered_cells, border=border, valign=valign, gap=gap, padding=padding)


def _render_box(
    b: Builder,
    el: Mapping[str, Any],
    eff_dots: int,
    emit_one: Callable[[Builder, Mapping[str, Any]], None],
) -> None:
    raw_sub = el.get("elements")
    if not isinstance(raw_sub, Sequence) or not raw_sub:
        return
    style = str(el.get("style") or "solid")
    raw_margin = el.get("margin")
    raw_pad = el.get("padding")
    margin = int(raw_margin) if isinstance(raw_margin, int) and not isinstance(raw_margin, bool) else 12
    padding = int(raw_pad) if isinstance(raw_pad, int) and not isinstance(raw_pad, bool) else 12
    invert = bool(el.get("invert"))
    collapse = el.get("collapse_empty", True) is not False

    inner_dots = _box_inner_dots(eff_dots, style, margin, padding, invert=invert)
    box_sb = ScriptBuilder(dots=inner_dots, chars_per_line=max(6, inner_dots // 12), record_paper=False)
    _emit_profile_elements(box_sb, raw_sub, inner_dots, emit_one)
    if not box_sb.steps:
        if collapse:
            return
        box_sb.line("")
    b.box(box_sb.steps, style=style, margin=margin, padding=padding, invert=invert)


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
        elif el.get("kind") == "box":
            _render_box(b, el, eff_dots, emit_one)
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
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if beep:
        loud = ("modify", "void", "allergy", "moved", "bag", "bags", "notice")
        page_b.beep(3 if ticket.kind in loud or ticket.late else 1)

    if ticket.kind == "notice":
        return render(ticket, dots=eff_dots, font=font, beep=beep, dialect=dialect)

    elements = profile.get("elements") or ()
    if ticket.reprinted_from and not _profile_has_enabled_field(elements, "station_header"):
        page_b.line(
            f"{ticket.reprinted_from} printer down, printed here".upper(),
            center=True,
            bold=True,
            invert=True,
        )
    if ticket.test:
        for said in TEST_WORDS:
            page_b.line(said, big=True, bold=True, center=True, invert=True)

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
    ctx = context_of(ticket, location=location, place=place)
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
        elif fname == "ticket_number":
            b.line(f"#{ticket.ticket_no}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_type":
            if ticket.order_type:
                b.line(ticket.order_type, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "ticket_time":
            b.line(ticket.at.strftime("%H:%M"), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_number":
            if not ticket.tab and ticket.order_no is not None:
                b.line(f"#{ticket.order_no}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_name":
            if ticket.tab:
                b.line(f"TAB {ticket.customer}".strip().upper(), bold=bold, invert=inv, size=sz, align=al)
            elif ticket.customer and (ticket.order_no is not None or not ticket.table):
                b.line(ticket.customer.strip().upper(), bold=bold, invert=inv, size=sz, align=al)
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
        elif fname == "table_name":
            if ticket.table:
                b.line(f"Table {ticket.table}", bold=bold, invert=inv, size=sz, align=al)
            elif not ticket.channel and not ticket.tab:
                b.line("No table", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "guest_count":
            if ticket.guests:
                b.line(_many(ticket.guests, "guest"), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "channel":
            if not ticket.table and ticket.channel:
                how = "  DELIVERY" if ticket.order_type == "delivery" else ""
                store = f": {ticket.store}" if ticket.store else ""
                b.line(
                    f"{ticket.channel.replace('_', ' ').capitalize()}{store}{how}",
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )
        elif fname == "delivery_address":
            if ticket.address.strip():
                b.line(ticket.address.strip(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_phone":
            ph = ticket.phone.strip()
            if ph:
                label = f"Phone {ph}" if opts.get("show_label", True) is not False else ph
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_note":
            if ticket.delivery_note.strip():
                b.line(ticket.delivery_note.strip(), bold=bold, invert=inv, size=sz, align=al)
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
        elif fname == "order_id_stamp":
            b.line(ticket.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
        elif fname == "print_timestamp":
            b.line(ticket.at.strftime("%Y-%m-%d %H:%M:%S"), bold=bold, invert=inv, size=sz, align=al)

    _emit_profile_elements(page_b, elements, eff_dots, emit_one)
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
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if bill.reprinted_from:
        page_b.line(f"{bill.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
        page_b.feed(1)

    ctx = context_of(bill, location=location, place=place)
    said = place_of(bill, place)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}
    is_dlv, dlv_addr, dlv_phone, dlv_note = _bill_delivery_parts(bill)
    bill_ch, bill_srv = _bill_channel_and_server(bill)
    sub_rows, disc_rows, charge_rows, tax_rows = _bill_sums_parts(bill)

    def emit_sum_rows(
        b: Builder, rows: Sequence[tuple[str, str]], *, sz: str, bold: bool, inv: bool, al: str
    ) -> None:
        for label, amount in rows:
            if amount:
                b.columns(label, amount, bold=bold, invert=inv, size=sz)
            else:
                b.line(label, bold=bold, invert=inv, size=sz, align=al)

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

        if fname == "restaurant_name":
            if said.name:
                b.line(said.name, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("restaurant_address", "restaurant_hours"):
            for text in said.address if fname == "restaurant_address" else said.hours:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("restaurant_phone", "restaurant_fax"):
            number, word = (said.phone, "Phone") if fname == "restaurant_phone" else (said.fax, "Fax")
            if number:
                label = f"{word} {number}" if opts.get("show_label") is True else number
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("restaurant_email", "restaurant_website"):
            text = said.email if fname == "restaurant_email" else said.website
            if text:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "header_rule":
            if bill.head or said:
                b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "table_order":
            if bill.where:
                b.line(bill.where, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "guests_customer":
            if bill.detail:
                b.line(bill.detail, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "check_time":
            b.line(_clock(bill.at), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "channel":
            if bill_ch:
                b.line(bill_ch, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "server":
            if bill_srv:
                b.line(bill_srv, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "check_date":
            b.line(_day(bill.at), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "split_note":
            if bill.note:
                b.line(bill.note, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_banner":
            if is_dlv:
                if opts.get("top_divider", True) is not False and getattr(b, "record_paper", True):
                    b.rule()
                b.line("DELIVERY", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_address":
            if is_dlv and dlv_addr:
                b.line(dlv_addr, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_phone":
            if dlv_phone and (is_dlv or opts.get("all_orders") is True):
                label = f"Phone {dlv_phone}" if opts.get("show_label", True) is not False else dlv_phone
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_note":
            if is_dlv and dlv_note:
                b.line(dlv_note, bold=bold, invert=inv, size=sz, align=al)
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
        elif fname == "subtotal":
            emit_sum_rows(b, sub_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "discounts":
            emit_sum_rows(b, disc_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "service_charges":
            emit_sum_rows(b, charge_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "tax":
            emit_sum_rows(b, tax_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "total":
            if bill.share is None:
                b.columns("TOTAL", f"${bill.total}", bold=bold, invert=inv, size=sz)
            else:
                b.columns("TOTAL", f"${bill.total}", bold=True, invert=inv)
                b.columns(bill.share[0].upper(), f"${bill.share[1]}", bold=bold, invert=inv, size=sz)
        elif fname == "payments":
            emit_sum_rows(b, bill.paid, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "amount_due":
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
        elif fname == "order_id_stamp":
            if bill.order_id:
                b.line(bill.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
        elif fname == "print_timestamp":
            b.line(f"{bill.at:%Y-%m-%d %H:%M:%S}", bold=bold, invert=inv, size=sz, align=al)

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
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if sheet.reprinted_from:
        page_b.line(f"{sheet.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
    if sheet.test:
        for said in TEST_WORDS:
            page_b.line(said, big=True, bold=True, center=True, invert=True)

    ctx = context_of(sheet, location=location, place=place)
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
        elif fname == "order_number":
            if sheet.order_no is not None:
                b.line(f"#{sheet.order_no}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_name":
            if sheet.customer.strip():
                b.line(sheet.customer.strip().upper(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "promised_time":
            if sheet.promised is not None:
                b.line(
                    f"FOR {sheet.promised:%H:%M}  {sheet.promised:%a %b} {sheet.promised.day}".upper(),
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )
        elif fname == "handover_mode":
            how = HANDOVER_WORDS.get(sheet.handover, "")
            if how:
                b.line(how, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_address":
            if sheet.address.strip():
                b.line(sheet.address.strip(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "channel":
            if sheet.channel:
                ch_txt = sheet.channel.replace("_", " ").capitalize() + (f": {sheet.store}" if sheet.store else "")
                b.line(ch_txt, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "guest_count":
            if sheet.guests:
                b.line(_many(sheet.guests, "guest"), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_phone":
            if sheet.phone.strip():
                ph = sheet.phone.strip()
                label = f"Phone {ph}" if opts.get("show_label") is True else ph
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "event_note":
            if sheet.note.strip():
                b.line(f"** {sheet.note.strip()} **", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_note":
            if sheet.said.strip():
                b.line("CUSTOMER'S NOTE", bold=True, center=True, invert=True)
                b.line(sheet.said.strip(), bold=bold, invert=inv, size=sz, align=al)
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
        elif fname in ("top_rule", "dishes_rule", "summary_rule", "bottom_rule"):
            b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "allergies":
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
        elif fname == "dish_count":
            bags = {ln.seat for ln in (*sheet.lines, *sheet.unsent) if ln.seat} if sheet.bags is not None else set()
            into = f" in {_many(len(bags), 'bag')}" if bags else ""
            count_words = f"{_many(sheet.count, 'dish', 'dishes')} to pack{into}"
            b.line(count_words, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "bag_items":
            if sheet.bag is not None:
                b.line("ALSO IN THE BAG", bold=True, align=al)
                for words in sheet.bag or ("NOTHING",):
                    b.line(words, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "packed_by":
            if getattr(b, "record_paper", True):
                b.feed(1)
            line_len = max(6, min(30, getattr(b, "chars_per_line", 48) - 12))
            b.line(f"Packed by  {'_' * line_len}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "checked_by":
            if getattr(b, "record_paper", True):
                b.feed(1)
            line_len = max(6, min(30, getattr(b, "chars_per_line", 48) - 12))
            b.line(f"Checked by {'_' * line_len}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_id_stamp":
            b.line(sheet.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
        elif fname == "print_timestamp":
            b.line(sheet.at.strftime("%Y-%m-%d %H:%M:%S"), bold=bold, invert=inv, size=sz, align=al)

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
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    names = dict(labels.names)
    ctx = context_of(labels, location=location, place=place)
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
            opts = el.get("options") if isinstance(el.get("options"), Mapping) else {}

            if fname == "order_number":
                if labels.order_no is not None:
                    b.line(f"#{labels.order_no}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "customer_name":
                if labels.customer.strip():
                    b.line(labels.customer.strip().upper(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "bag_index":
                b.line(f"BAG {bag} OF {labels.bags}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "bag_name":
                if names.get(bag):
                    b.line(names[bag].upper(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "delivery_badge":
                if labels.delivery:
                    b.line("DELIVERY", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "delivery_address":
                if labels.address.strip():
                    b.line(labels.address.strip(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "customer_phone":
                ph = labels.phone.strip()
                if ph:
                    label = f"Phone {ph}" if opts.get("show_label", True) is not False else ph
                    b.line(label, bold=bold, invert=inv, size=sz, align=al)
            elif fname == "promised_time":
                if labels.promised is not None:
                    p = labels.promised
                    day = "" if p.date() == labels.at.date() else f"  {p:%a %b} {p.day}".upper()
                    b.line(f"READY BY {p:%H:%M}{day}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "order_id_stamp":
                b.line(labels.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
            elif fname == "print_timestamp":
                b.line(labels.at.strftime("%Y-%m-%d %H:%M:%S"), bold=bold, invert=inv, size=sz, align=al)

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
    place: Restaurant | None = None,
) -> bytes:
    """Renders `paper` using `profile` when customized, or the standard renderer when untouched. `location`
    is the restaurant's name and `place` the rest it says of itself, for the placeholders of a customized
    paper."""
    if is_standard_profile(profile):
        if isinstance(paper, Bill):
            return render_bill(paper, dots=dots, font=font, dialect=dialect)
        if isinstance(paper, PackSheet):
            return render_pack(paper, dots=dots, font=font, dialect=dialect)
        if isinstance(paper, BagLabels):
            return render_labels(paper, dots=dots, font=font, dialect=dialect)
        return render(paper, dots=dots, font=font, dialect=dialect)

    assert profile is not None
    how: dict[str, Any] = {
        "logos": logos,
        "dots": dots,
        "font": font,
        "dialect": dialect,
        "location": location,
        "place": place,
    }
    if isinstance(paper, Bill):
        return render_bill_layout(paper, profile, **how)
    if isinstance(paper, PackSheet):
        return render_pack_layout(paper, profile, **how)
    if isinstance(paper, BagLabels):
        return render_labels_layout(paper, profile, **how)
    return render_ticket_layout(paper, profile, **how)


# Sample papers for editor preview and test prints ----------------------------------------------------------


def sample_for_profile(
    profile: Mapping[str, Any],
    *,
    scenario: str | None = None,
    head: tuple[str, ...] = (),
    foot: tuple[str, ...] = ("Thank you!",),
    points: tuple[str, ...] = (),
    at: datetime | None = None,
    place: Restaurant | None = None,
) -> Ticket | Bill | PackSheet | BagLabels:
    """Builds a realistic sample paper matching `profile` (or `scenario` when the manager switches scenarios
    in the preview pane). A sample bill is headed with what the restaurant says of itself (`place`), or
    with the lines given (`head`); with neither, a made-up restaurant stands in (`MADE_UP`)."""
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
                phone="(781) 555-0122",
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
                phone="(781) 555-0148",
                delivery_note="Ring side buzzer",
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
            phone="(781) 555-0148",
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
        eff_place = place or (carried_over(head) if head else MADE_UP)
        eff_head = eff_place.head()
        eff_foot = foot or ("Thank you!",)
        eff_points = points or ("You earned 36 points today · Balance: 240 pts",)
        if bill_choice == "paid":
            return replace(
                SAMPLE,
                head=eff_head,
                place=eff_place,
                foot=eff_foot,
                note="Check 1 of 2",
                points=eff_points,
                paid=(("Paid card", "-36.22"),),
                due="0.00",
                is_paid=True,
                phone="(781) 555-0148",
                guests=4,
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
                sums=(
                    ("Subtotal", "81.85"),
                    ("Manager comp, Peking Duck", "-48.00"),
                    ("Delivery fee", "4.00"),
                    ("Sales tax 7%", "2.37"),
                ),
                total="40.22",
                paid=(("Paid online", "-40.22"),),
                due="0.00",
                head=eff_head,
                place=eff_place,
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
                phone="(781) 555-0148",
                delivery_note="Ring side buzzer",
                channel="Phone",
                discounts=(("Manager comp, Peking Duck", "-48.00"),),
                charges=(("Delivery fee", "4.00"),),
                taxes=(("Sales tax 7%", "2.37"),),
            )
        return replace(
            SAMPLE,
            head=eff_head,
            place=eff_place,
            foot=eff_foot,
            note="Check 1 of 2",
            points=eff_points,
            phone="(781) 555-0148",
            guests=4,
            at=now,
        )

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
        phone="(781) 555-0148",
        total="38.45",
        subtotal="35.93",
        at=now,
    )


def catalog_json() -> dict[str, Any]:
    """Static metadata the editor reads from `GET /settings/print_layouts` so app and hub stay in step."""
    return {
        "fields": {dtype: list(items) for dtype, items in FIELD_CATALOG.items()},
        "text_sizes": list(TEXT_SIZES),
        "text_scale": list(sizes.SCALE),
        "text_stretches": list(sizes.STRETCHES),
        "graphic_sizes": list(GRAPHIC_SIZES),
        "aligns": list(ALIGNS),
        "rule_styles": list(RULE_STYLES),
        "box_styles": list(BOX_STYLES),
        "grid_borders": list(GRID_BORDERS),
        "grid_valigns": list(GRID_VALIGNS),
        "symbologies": list(barcodes.SYMBOLOGIES),
        "paper_widths": list(PAPER_WIDTHS),
        "placeholders": list(PLACEHOLDERS),
    }
