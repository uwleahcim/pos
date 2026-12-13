"""Spreadsheet round-trip for the sell layer: items, variants and menu entries.

Export the catalog to a workbook, edit it, import with a dry run that reports the diff. Recipes
and modifiers join in phase 1; this is enough for the initial load from the current item list and
for a seasonal price change.

**A cell is read by what its column holds, not by what the spreadsheet program made of it.** A program
turns a typed `88` into a number and an emptied cell into no cell at all. So a column of words takes a
number as its digits, an empty menu number is no number, and a price, a menu's own price and a recipe's
scale are numbers the menu can be sold with: finite, a price to the cent between nothing and
`pos.money.MOST`, a scale above zero. Every row the workbook adds or changes is then read once more the
way the editor's own door reads it (`admin.decode`): the workbook saves nothing that door would refuse.
"""

from __future__ import annotations

import copy
from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field, replace
from decimal import Decimal
from pathlib import Path
from typing import Any

from openpyxl import Workbook, load_workbook

from ..money import ZERO, number
from ..money import money as amount
from . import admin, kitchen_names
from .defs import Definitions, Entry, Item, Variant, money

ITEM_COLUMNS = (
    "code",
    "category",
    "name_en",
    "name_zh",
    "kitchen",
    "aliases",
    "tax_class",
    "station",
    "tags",
    "active",
)
ITEM_LATER = ("kitchen_zh",)
"""Columns the Items sheet gained since, after the rest so that a sheet written before them is still read:
the dish's Chinese name for its ticket (`kitchen` is the English one, `kitchen_names`). A sheet without the
column is one from when `kitchen` held both, and is read that way."""
VARIANT_COLUMNS = ("id", "item", "code", "name_en", "kitchen", "base_price", "recipe_scale", "plu", "active")
ENTRY_COLUMNS = ("id", "menu", "number", "section", "item", "variants", "price_overrides", "visible", "featured")


@dataclass
class ImportReport:
    changes: list[str] = field(default_factory=list)
    errors: list[str] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return not self.errors

    def summary(self) -> str:
        prices = sum(1 for c in self.changes if c.startswith("price"))
        new = sum(1 for c in self.changes if c.startswith("new"))
        other = len(self.changes) - prices - new
        return f"{prices} prices changed, {new} new items, {other} other changes, {len(self.errors)} errors"


def _join(values: Iterable[str] | None) -> str:
    return ";".join(values or ())


def _text(value: object) -> str:
    """A cell of a column that holds words, as words. An empty cell is none. A number is its digits: a
    spreadsheet program makes a number of a typed `88`, and a dish may be named that."""
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value).strip()


def _split(text: object) -> tuple[str, ...]:
    return tuple(s.strip() for s in _text(text).split(";") if s.strip())


def _price(value: object) -> Decimal | None:
    """A cell that holds a price, to the cent (a formula's result has more places, and is rounded as it
    always was). None for what is no number. It may still be below zero or above the most: `amount` says."""
    got = number(value)
    return None if got is None else money(got)


def _scale(value: object) -> Decimal | None:
    """A cell that holds a recipe's scale: 1 where it is empty, None for what is no number above zero."""
    if value is None or _text(value) == "":
        return Decimal(1)
    got = number(value)
    return got if got is not None and got > ZERO else None


def _refused(row: Any) -> str | None:
    """Why the editor's own door would refuse a definition, or None where it would take it."""
    try:
        admin.decode(type(row), admin.encode(row))
    except admin.ChangeError as err:
        return str(err)
    return None


def export_workbook(defs: Definitions, path: Path | str) -> Path:
    wb = Workbook()
    items = wb.active
    items.title = "Items"
    items.append(ITEM_COLUMNS + ITEM_LATER)
    for item in sorted(defs.items.values(), key=lambda i: (i.sort, i.code)):
        items.append(
            [
                item.code,
                item.category,
                item.names.get("en", ""),
                item.names.get("zh", ""),
                item.names.get("kitchen", ""),
                _join(item.aliases),
                item.tax_class or "",
                item.station or "",
                _join(item.tags),
                "yes" if item.active else "no",
                item.names.get("kitchen_zh", ""),
            ]
        )
    variants = wb.create_sheet("Variants")
    variants.append(VARIANT_COLUMNS)
    for v in sorted(defs.variants.values(), key=lambda v: (v.item, v.sort, v.code)):
        variants.append(
            [
                v.id,
                v.item,
                v.code,
                v.names.get("en", ""),
                v.names.get("kitchen", ""),
                str(money(v.base_price)),
                str(v.recipe_scale),
                v.plu or "",
                "yes" if v.active else "no",
            ]
        )
    entries = wb.create_sheet("Menu entries")
    entries.append(ENTRY_COLUMNS)
    for e in sorted(defs.entries, key=lambda e: (e.menu, e.sort, e.number or "")):
        overrides = ";".join(f"{vid}={money(price)}" for vid, price in sorted(e.price_overrides.items()))
        entries.append(
            [
                e.id,
                e.menu,
                e.number or "",
                e.section,
                e.item,
                _join(e.variants or ()),
                overrides,
                "yes" if e.visible else "no",
                "yes" if e.featured else "no",
            ]
        )
    path = Path(path)
    wb.save(path)
    return path


def _rows(sheet: Any, columns: tuple[str, ...], later: tuple[str, ...] = ()) -> Iterator[dict[str, Any]]:
    """A sheet's rows under its heading, each by its column's name. `later` are columns the sheet gained
    since, which follow the rest: a row has those its sheet is headed with, and a sheet from before them has
    none. openpyxl ships no types: a sheet is read as anything."""
    header = [str(c.value).strip() if c.value is not None else "" for c in sheet[1]]
    if tuple(header[: len(columns)]) != columns:
        raise ValueError(f"{sheet.title}: expected columns {columns}, found {tuple(header)}")
    there = tuple(header[len(columns) : len(columns) + len(later)])
    names = columns + (later if there == later else ())
    for row in sheet.iter_rows(min_row=2, values_only=True):
        if row is None or all(v in (None, "") for v in row):
            continue
        yield dict(zip(names, row, strict=False))


def _yes(value: object) -> bool:
    return str(value).strip().lower() in ("yes", "y", "true", "1")


def import_workbook(defs: Definitions, path: Path | str, dry_run: bool = True) -> tuple[ImportReport, Definitions]:
    """Compare a workbook with the definitions; apply it when dry_run is False. Returns the report and
    the definitions to use afterwards (the originals on a dry run or on any error)."""
    report = ImportReport()
    wb = load_workbook(Path(path), read_only=True, data_only=True)
    new = copy.copy(defs)
    new.items, new.variants, new.entries = dict(defs.items), dict(defs.variants), list(defs.entries)
    try:
        item_rows = list(_rows(wb["Items"], ITEM_COLUMNS, ITEM_LATER))
        variant_rows = list(_rows(wb["Variants"], VARIANT_COLUMNS))
        entry_rows = list(_rows(wb["Menu entries"], ENTRY_COLUMNS))
    except (KeyError, ValueError) as err:
        report.errors.append(str(err))
        return report, defs

    for row in item_rows:
        code, category = _text(row["code"]), _text(row["category"])
        cells = (
            ("en", row["name_en"]),
            ("zh", row["name_zh"]),
            ("kitchen", row["kitchen"]),
            ("kitchen_zh", row.get("kitchen_zh")),
        )
        # (a sheet from before the Chinese ticket name had a column holds both in `kitchen`: read as the two)
        names = dict(kitchen_names.apart({k: said for k, v in cells if (said := _text(v))}))
        if not code:
            report.errors.append(f"an item of {category or 'no category'} has no code")
            continue
        if category not in defs.categories:
            report.errors.append(f"item {code}: unknown category {category}")
            continue
        current = defs.items.get(code)
        if current is None:
            added = Item(
                code,
                category,
                names,
                aliases=_split(row["aliases"]),
                tax_class=_text(row["tax_class"]) or None,
                station=_text(row["station"]) or None,
                tags=_split(row["tags"]),
                active=_yes(row["active"]),
            )
            if why := _refused(added):
                report.errors.append(f"item {code}: {why}")
                continue
            report.changes.append(f"new item {code}")
            new.items[code] = added
            continue
        updated = replace(
            current,
            names=names,
            aliases=_split(row["aliases"]),
            category=category,
            tax_class=_text(row["tax_class"]) or None,
            station=_text(row["station"]) or None,
            tags=_split(row["tags"]),
            active=_yes(row["active"]),
        )
        if updated != current:
            if why := _refused(updated):
                report.errors.append(f"item {code}: {why}")
                continue
            for attr in ("names", "aliases", "category", "tax_class", "station", "tags", "active"):
                if getattr(updated, attr) != getattr(current, attr):
                    report.changes.append(
                        f"item {code}: {attr} {getattr(current, attr)!r} -> {getattr(updated, attr)!r}"
                    )
            new.items[code] = updated

    for row in variant_rows:
        vid = _text(row["id"])
        price, scale = _price(row["base_price"]), _scale(row["recipe_scale"])
        if price is None or scale is None:
            report.errors.append(f"variant {vid}: bad price or scale")
            continue
        if price < 0:
            report.errors.append(f"variant {vid}: negative price")
            continue
        if amount(price) is None:
            report.errors.append(f"variant {vid}: a price of {price} is more than a price may be")
            continue
        names = {k: said for k, v in (("en", row["name_en"]), ("kitchen", row["kitchen"])) if (said := _text(v))}
        size = defs.variants.get(vid)
        if size is None:
            item = _text(row["item"])
            if item not in new.items:
                report.errors.append(f"variant {vid}: unknown item {item}")
                continue
            added_size = Variant(
                vid,
                item,
                _text(row["code"]),
                names,
                price,
                scale,
                plu=_text(row["plu"]) or None,
                active=_yes(row["active"]),
            )
            if why := _refused(added_size):
                report.errors.append(f"variant {vid}: {why}")
                continue
            report.changes.append(f"new variant {vid} at {price}")
            new.variants[vid] = added_size
            continue
        if money(size.base_price) != price:
            report.changes.append(f"price {vid}: {money(size.base_price)} -> {price}")
        sized = replace(
            size,
            names=names,
            base_price=price,
            recipe_scale=scale,
            plu=_text(row["plu"]) or None,
            active=_yes(row["active"]),
        )
        if sized != size and (why := _refused(sized)):
            report.errors.append(f"variant {vid}: {why}")
            continue
        if sized != size:
            for attr in ("names", "recipe_scale", "plu", "active"):
                if getattr(sized, attr) != getattr(size, attr):
                    report.changes.append(f"variant {vid}: {attr} {getattr(size, attr)!r} -> {getattr(sized, attr)!r}")
            new.variants[vid] = sized

    seen_numbers: set[tuple[str, str]] = set()
    entries: list[Entry] = []
    for row in entry_rows:
        eid, menu, section, item = _text(row["id"]), _text(row["menu"]), _text(row["section"]), _text(row["item"])
        numbered = _text(row["number"]) or None  # an emptied cell is no number, not the word "None"
        if numbered and (menu, numbered) in seen_numbers:
            report.errors.append(f"entry {eid}: duplicate number {numbered} on {menu}")
            continue
        if numbered:
            seen_numbers.add((menu, numbered))
        overrides = {}
        for pair in _split(row["price_overrides"]):
            vid, _, said = pair.partition("=")
            own = _price(said)
            if own is None or amount(own) is None:  # no number, below zero, or more than a price may be
                report.errors.append(f"entry {eid}: bad override {pair!r}")
                continue
            overrides[vid.strip()] = own
        if item not in new.items or menu not in defs.menus or section not in defs.sections:
            report.errors.append(f"entry {eid}: unknown item, menu or section")
            continue
        variants = _split(row["variants"]) or None
        entry = defs.entry(eid)
        # an entry that is there keeps what the workbook has no column for: when it is sold, how it is shown
        listed = Entry(
            eid,
            menu,
            section,
            item,
            numbered,
            variants,
            overrides,
            availability=entry.availability if entry else {},
            visible=_yes(row["visible"]),
            featured=_yes(row["featured"]),
            display=entry.display if entry else {},
            sort=entry.sort if entry else 0,
        )
        if listed != entry and (why := _refused(listed)):
            report.errors.append(f"entry {eid}: {why}")
            continue
        if entry is None:
            report.changes.append(f"new entry {eid}")
        else:
            for attr in ("number", "section", "item", "variants", "visible", "featured"):
                if getattr(listed, attr) != getattr(entry, attr):
                    report.changes.append(f"entry {eid}: {attr} {getattr(entry, attr)!r} -> {getattr(listed, attr)!r}")
            for vid in set(entry.price_overrides) | set(overrides):
                before, after = entry.price_overrides.get(vid), overrides.get(vid)
                if (before is None) != (after is None) or (before is not None and money(before) != after):
                    report.changes.append(f"price {eid} {vid}: {before} -> {after}")
        entries.append(listed)
    for was in defs.entries:
        if not any(e.id == was.id for e in entries):
            report.changes.append(f"removed entry {was.id}")
    new.entries = entries
    if dry_run or report.errors:
        return report, defs
    return report, new
