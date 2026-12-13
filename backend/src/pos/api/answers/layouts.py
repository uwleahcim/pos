"""The layouts of the papers as the hub says them (`pos.api.print_layouts`, docs/printing.md): the profiles a
manager laid out, with what the editor needs to draw them.

A profile is a list of elements, and an element is one of nine kinds told apart by its `kind`
(`pos.printing.layouts.clean.clean_element`, which writes every one of them). Each kind is declared with
its own keys, so a new kind, or a new key on one, is written down here before a test reads it.

A row of columns and a box hold elements themselves, one inside the other at most: a row in no row, a box
in no box. The four shapes that can come of that are declared apart (`LayoutRow`, `LayoutBox`, and the two
that stand inside the other), since each holds a different list."""

from __future__ import annotations

from typing import Annotated, Literal, NotRequired, TypedDict

from pydantic import Field

from .printing import PrinterNamed


class LayoutFieldOptions(TypedDict, total=False):
    """What a field can be told beyond its look. A field has the ones its line of the catalog names
    (`pos.printing.layouts.catalog.FIELD_CATALOG`), and no other."""

    highlight_unpaid: bool
    show_label: bool
    style: str  # of a rule: dashed | double | solid | stars
    show_english: bool  # a field that lists dishes: print each dish's English ticket name
    show_chinese: bool  # and its Chinese one
    names_stacked: bool  # both names: one above the other (not: side by side on a line)
    english_first: bool  # both names: the English before the Chinese (not: the Chinese first)
    show_seats: bool
    show_modifiers: bool
    show_notes: bool
    mod_size: str
    top_divider: bool
    all_orders: bool
    show_discounts: bool


class _Element(TypedDict):
    id: str
    enabled: bool


class LayoutField(_Element):
    kind: Literal["field"]
    field: str
    size: str
    bold: bool
    invert: bool
    align: str
    options: NotRequired[LayoutFieldOptions]


class LayoutLogo(_Element):
    kind: Literal["logo"]
    logo_id: str
    size: str
    align: str


class LayoutBarcode(_Element):
    kind: Literal["barcode_2d"]
    symbology: str
    data: str
    caption: str
    size: str
    align: str


class LayoutText(_Element):
    kind: Literal["custom_text"]
    text: str
    size: str
    bold: bool
    invert: bool
    align: str


class LayoutTipGuide(_Element):
    kind: Literal["tip_guide"]
    percents: list[int]
    round_ups: list[int]  # 1, 5, 10: a tip that rounds the total up to the next whole dollar, $5, $10
    tip_base: str  # before_tax | after_tax
    tip_line: bool
    signature_line: bool
    size: str
    align: str


class LayoutDivider(_Element):
    kind: Literal["divider"]
    style: str


class LayoutSpacer(_Element):
    kind: Literal["spacer"]
    lines: int


_Plain = LayoutField | LayoutLogo | LayoutBarcode | LayoutText | LayoutTipGuide | LayoutDivider | LayoutSpacer
"""An element that holds no other."""


class _Box(_Element):
    kind: Literal["box"]
    style: str
    margin: int
    padding: int
    invert: bool
    collapse_empty: bool


class _Row(_Element):
    kind: Literal["grid_row"]
    border: str
    valign: str
    gap: int
    padding: int
    collapse_empty: bool


class _Cell(TypedDict):
    id: str
    flex: int
    invert: bool


class LayoutBoxInRow(_Box):
    """A box in a column of a row: it holds no row and no box."""

    elements: list[Annotated[_Plain, Field(discriminator="kind")]]


class LayoutCell(_Cell):
    elements: list[Annotated[_Plain | LayoutBoxInRow, Field(discriminator="kind")]]


class LayoutRow(_Row):
    """A row of columns, each with its own elements."""

    cells: list[LayoutCell]


class LayoutCellInBox(_Cell):
    elements: list[Annotated[_Plain, Field(discriminator="kind")]]


class LayoutRowInBox(_Row):
    """A row of columns in a box: its columns hold no box."""

    cells: list[LayoutCellInBox]


class LayoutBox(_Box):
    elements: list[Annotated[_Plain | LayoutRowInBox, Field(discriminator="kind")]]


LayoutElement = Annotated[_Plain | LayoutRow | LayoutBox, Field(discriminator="kind")]


class LayoutMatch(TypedDict):
    """Which papers a profile is for; all empty on the one that is for every paper of its kind."""

    order_types: list[str]
    stations: list[str]
    ticket_kinds: list[str]
    bag_copy: bool | None
    payment_state: str  # any | paid | unpaid


class LayoutProfile(TypedDict):
    id: str
    name: str
    doc_type: str  # ticket | bill | pack | labels
    enabled: bool
    is_default: bool
    paper_width: str  # 80mm | 58mm
    match: LayoutMatch
    elements: list[LayoutElement]


class LayoutLogoKept(TypedDict):
    id: str
    name: str
    width: int
    height: int
    bits_b64: str


class LayoutSampled(TypedDict):
    """What a sample says of the restaurant, each detail as `GET /settings/restaurant` gives it. `made_up`:
    nothing was saved yet, and the sample shows a restaurant that is not this one."""

    name: str
    address: list[str]
    phone: str
    fax: str
    email: str
    website: str
    hours: list[str]
    made_up: bool


class LayoutStation(TypedDict):
    code: str
    name: str


class LayoutTicket(TypedDict):
    """A check of the last days a layout can be tried on, said in words."""

    order_id: str
    title: str
    subtitle: str
    order_type: str
    status: str
    stations: list[str]


class LayoutCatalogField(TypedDict):
    """A field a paper of one kind can carry, with the look it has until a manager changes it."""

    field: str
    label: str
    about: str
    size: str
    bold: bool
    align: str
    invert: NotRequired[bool]
    default_enabled: NotRequired[bool]
    options: NotRequired[LayoutFieldOptions]


class LayoutCatalogFields(TypedDict):
    ticket: list[LayoutCatalogField]
    bill: list[LayoutCatalogField]
    pack: list[LayoutCatalogField]
    labels: list[LayoutCatalogField]


class LayoutPlaceholder(TypedDict):
    token: str
    label: str
    about: str


class LayoutCatalog(TypedDict):
    """What the editor may offer, so the app and the hub stay in step
    (`pos.printing.layouts.catalog.catalog_json`)."""

    fields: LayoutCatalogFields
    text_sizes: list[str]
    text_scale: list[str]
    text_stretches: list[str]
    graphic_sizes: list[str]
    aligns: list[str]
    rule_styles: list[str]
    box_styles: list[str]
    grid_borders: list[str]
    grid_valigns: list[str]
    symbologies: list[str]
    paper_widths: list[str]
    placeholders: list[LayoutPlaceholder]


class PrintLayoutsKept(TypedDict):
    """`GET` and `PUT /settings/print_layouts`."""

    profiles: list[LayoutProfile]
    logos: list[LayoutLogoKept]
    restaurant: LayoutSampled
    printers: list[PrinterNamed]
    stations: list[LayoutStation]
    existing_tickets: list[LayoutTicket]
    catalog: LayoutCatalog
    defaults: list[LayoutProfile]


__all__ = ["LayoutElement", "LayoutProfile", "PrintLayoutsKept"]
