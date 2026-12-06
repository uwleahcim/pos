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

Where each part lives, all of it to be had from here as before:

- `catalog`: what a paper can carry (the fields, the placeholders, the words and limits), and `catalog_json`.
- `defaults`: the standard layout of each document type and the profiles a location starts with.
- `clean`: a saved layout checked, and brought to today's fields.
- `context`: what a paper knows of its order and the restaurant, for the placeholders.
- `matching`: which profile a paper is printed with.
- `render`: the layout renderer, and `render_paper_with_profile`, the way in.
- `samples`: sample papers for the editor's preview and test prints.

A part imports only from the parts above it in this list (tests/printing/test_layouts_parts.py).
"""

from __future__ import annotations

from ..script import BOX_STYLES, GRID_BORDERS, GRID_VALIGNS
from .catalog import (
    ALIGNS,
    DEFAULT_GRID_GROUPS,
    DOC_TYPES,
    ELEMENT_KINDS,
    FIELD_CATALOG,
    GRAPHIC_SIZES,
    MAX_BOX_ELEMENTS,
    MAX_CELL_ELEMENTS,
    MAX_CELLS_PER_ROW,
    MAX_ELEMENTS,
    MAX_LOGO_B64,
    MAX_LOGOS,
    MAX_PROFILES,
    MAX_TEXT_LEN,
    ORDER_TYPES,
    PAPER_WIDTHS,
    PAYMENT_STATES,
    PLACEHOLDERS,
    RULE_STYLES,
    TEXT_SIZES,
    TICKET_KINDS,
    catalog_json,
)
from .clean import (
    RESTAURANT_DETAILS,
    SPLIT_SINCE,
    clean_element,
    clean_logo_entry,
    clean_print_layouts,
    clean_profile,
    upgraded_layouts,
)
from .context import context_of, interpolate, place_of
from .defaults import (
    default_print_layouts,
    default_profiles,
    is_standard_profile,
    standard_elements,
    standard_field_elements,
)
from .matching import match_profile
from .render import (
    render_bill_layout,
    render_labels_layout,
    render_pack_layout,
    render_paper_with_profile,
    render_ticket_layout,
)
from .samples import sample_for_profile

__all__ = [
    "ALIGNS",
    "BOX_STYLES",
    "DEFAULT_GRID_GROUPS",
    "DOC_TYPES",
    "ELEMENT_KINDS",
    "FIELD_CATALOG",
    "GRAPHIC_SIZES",
    "GRID_BORDERS",
    "GRID_VALIGNS",
    "MAX_BOX_ELEMENTS",
    "MAX_CELLS_PER_ROW",
    "MAX_CELL_ELEMENTS",
    "MAX_ELEMENTS",
    "MAX_LOGOS",
    "MAX_LOGO_B64",
    "MAX_PROFILES",
    "MAX_TEXT_LEN",
    "ORDER_TYPES",
    "PAPER_WIDTHS",
    "PAYMENT_STATES",
    "PLACEHOLDERS",
    "RESTAURANT_DETAILS",
    "RULE_STYLES",
    "SPLIT_SINCE",
    "TEXT_SIZES",
    "TICKET_KINDS",
    "catalog_json",
    "clean_element",
    "clean_logo_entry",
    "clean_print_layouts",
    "clean_profile",
    "context_of",
    "default_print_layouts",
    "default_profiles",
    "interpolate",
    "is_standard_profile",
    "match_profile",
    "place_of",
    "render_bill_layout",
    "render_labels_layout",
    "render_pack_layout",
    "render_paper_with_profile",
    "render_ticket_layout",
    "sample_for_profile",
    "standard_elements",
    "standard_field_elements",
    "upgraded_layouts",
]
