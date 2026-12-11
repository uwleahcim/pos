"""The spreadsheet round-trip for the sell layer."""

from __future__ import annotations

from dataclasses import replace
from decimal import Decimal as D

import pytest
from openpyxl import load_workbook

from pos.menu import LineRequest, MenuEngine
from pos.menu import sheet as sheet_module
from pos.menu.service import load_definitions
from pos.menu.sheet import export_workbook, import_workbook


def test_export_then_import_reports_no_changes(defs, tmp_path):
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    report, same = import_workbook(defs, path)
    assert report.ok and report.changes == [], report.changes
    assert same is defs


def test_a_price_change_is_reported_then_applied(defs, tmp_path):
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    wb = load_workbook(path)
    sheet = wb["Variants"]
    for row in sheet.iter_rows(min_row=2):
        if row[0].value == "GTC:quart":
            row[5].value = "25.95"
    entries = wb["Menu entries"]
    for row in entries.iter_rows(min_row=2):
        if row[0].value == "lunch:L12":
            row[6].value = "GTC:lunch=11.50"
    wb.save(path)

    dry, unchanged = import_workbook(defs, path)
    assert dry.ok and sorted(dry.changes) == [
        "price GTC:quart: 24.95 -> 25.95",
        "price lunch:L12 GTC:lunch: 10.95 -> 11.50",
    ]
    assert unchanged is defs and dry.summary().startswith("2 prices changed, 0 new items")

    applied, new = import_workbook(defs, path, dry_run=False)
    assert applied.ok and new is not defs
    engine = MenuEngine(new)
    assert engine.resolve(LineRequest("GTC:quart", 1, "dinner:87")).unit_price == D("25.95")
    assert engine.resolve(LineRequest("GTC:lunch", 1, "lunch:L12")).unit_price == D("11.50")
    assert MenuEngine(defs).resolve(LineRequest("GTC:quart", 1, "dinner:87")).unit_price == D("24.95"), (
        "the originals are untouched"
    )


def test_errors_block_the_import(defs, tmp_path):
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    wb = load_workbook(path)
    wb["Variants"].append(["NEW:x", "NOPE", "x", "Nothing", "", "-1", "1", "", "yes"])
    wb["Menu entries"].append(["dinner:dup", "dinner", "87", "dinner/chefs", "BB", "", "", "yes", "no"])
    wb.save(path)
    report, same = import_workbook(defs, path, dry_run=False)
    assert not report.ok and same is defs
    assert any("negative price" in e for e in report.errors) and any("duplicate number" in e for e in report.errors)


# A cell is read by what its column holds --------------------------------------------------------------------


def edited(defs, tmp_path, edit, *, dry_run=False):
    """The menu's own workbook with one thing changed in it, brought back."""
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    wb = load_workbook(path)
    edit(wb)
    wb.save(path)
    return import_workbook(defs, path, dry_run=dry_run)


def put(wb, sheet, key, column, value):
    """Writes one cell: the row whose first cell is `key`, under the heading `column`."""
    at = [c.value for c in wb[sheet][1]].index(column)
    row = next(r for r in wb[sheet].iter_rows(min_row=2) if r[0].value == key)
    row[at].value = value


def test_a_number_in_a_cell_of_words_is_read_as_its_digits(defs, tmp_path):
    """A spreadsheet program makes a number of a typed `88`. The number used to be saved as the dish's name,
    and every search of the menu failed on it from then on."""

    def edit(wb):
        put(wb, "Items", "BB", "name_en", 88)
        put(wb, "Items", "BB", "kitchen", 7.0)
        put(wb, "Items", "BB", "aliases", 12)
        put(wb, "Items", "GTC", "tax_class", 5)
        put(wb, "Variants", "BB:regular", "name_en", 12)
        put(wb, "Variants", "BB:regular", "plu", 4011)

    report, new = edited(defs, tmp_path, edit)
    assert report.ok, report.errors
    assert new.items["BB"].names["en"] == "88" and new.items["BB"].names["kitchen"] == "7"
    assert new.items["BB"].aliases == ("12",) and new.items["GTC"].tax_class == "5"
    assert new.variants["BB:regular"].names == {"en": "12"} and new.variants["BB:regular"].plu == "4011"
    engine = MenuEngine(new)
    assert [hit.item for hit in engine.search("88")][:1] == ["BB"] and engine.search("chicken")
    assert engine.check() == MenuEngine(defs).check()


def test_an_emptied_number_is_no_number(defs, tmp_path):
    """An emptied cell comes back as nothing, and `str(None)` is a word. One dish was numbered "None", and
    the second on the same menu refused the whole workbook as a duplicate."""

    def edit(wb):
        put(wb, "Menu entries", "dinner:87", "number", None)
        put(wb, "Menu entries", "dinner:88", "number", None)

    report, new = edited(defs, tmp_path, edit)
    assert report.ok, report.errors
    assert sorted(report.changes) == ["entry dinner:87: number '87' -> None", "entry dinner:88: number '88' -> None"]
    assert new.entry("dinner:87").number is None and new.entry("dinner:88").number is None


@pytest.mark.parametrize(
    ("sheet", "key", "column", "value"),
    [
        ("Variants", "BB:regular", "recipe_scale", "NaN"),
        ("Variants", "BB:regular", "recipe_scale", "Infinity"),
        ("Variants", "BB:regular", "recipe_scale", "1e400"),
        ("Variants", "BB:regular", "recipe_scale", -1),
        ("Variants", "BB:regular", "recipe_scale", 0),
        ("Variants", "BB:regular", "recipe_scale", "a half"),
        ("Variants", "BB:regular", "base_price", "NaN"),
        ("Variants", "BB:regular", "base_price", "1e30"),
        ("Variants", "BB:regular", "base_price", "99999999.99"),
        ("Variants", "BB:regular", "base_price", 1e11),
        ("Variants", "BB:regular", "base_price", -0.01),
        ("Variants", "BB:regular", "base_price", "=1+1"),
        ("Variants", "BB:regular", "base_price", None),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular=-5"),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular=NaN"),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular=Infinity"),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular=1e30"),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular=1000000.01"),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular="),
        ("Menu entries", "dinner:88", "price_overrides", "BB:regular"),
        ("Items", "BB", "code", None),
    ],
)
def test_a_number_the_menu_cannot_be_sold_with_is_an_error(defs, tmp_path, sheet, key, column, value):
    """A scale that is no number above zero made a dish that could not be priced, and every order with it
    on it failed. A menu's own price below zero sold the dish for less than nothing, and one that is no
    number sold it for nothing. Each is said on the workbook's report now, and nothing is saved."""
    report, same = edited(defs, tmp_path, lambda wb: put(wb, sheet, key, column, value))
    assert not report.ok and same is defs
    assert len(report.errors) == 1, report.errors


def test_a_price_is_rounded_to_the_cent_and_a_scale_may_be_empty(defs, tmp_path):
    def edit(wb):
        put(wb, "Variants", "GTC:quart", "base_price", 24.95 * 1.05)  # a formula's result: 26.1975
        put(wb, "Variants", "GTC:quart", "recipe_scale", None)
        put(wb, "Variants", "BB:regular", "base_price", 1_000_000)
        put(wb, "Menu entries", "lunch:L12", "price_overrides", "GTC:lunch=0")

    report, new = edited(defs, tmp_path, edit)
    assert report.ok, report.errors
    assert new.variants["GTC:quart"].base_price == D("26.20") and new.variants["GTC:quart"].recipe_scale == D(1)
    assert new.variants["BB:regular"].base_price == D("1000000.00")
    assert new.entry("lunch:L12").price_overrides == {"GTC:lunch": D("0.00")}


def test_an_entry_keeps_what_the_workbook_has_no_column_for(defs, tmp_path):
    """An entry used to be built anew from its row, so every save emptied when it is sold and how it is
    shown, which have no column."""
    kept = replace(defs.entry("dinner:88"), availability={"days": [5, 6]}, display={"badge": "new"}, sort=7)
    defs.entries = [kept if e.id == kept.id else e for e in defs.entries]
    report, new = edited(defs, tmp_path, lambda wb: put(wb, "Menu entries", "dinner:88", "featured", "yes"))
    assert report.ok and report.changes == ["entry dinner:88: featured False -> True"]
    assert new.entry("dinner:88") == replace(kept, featured=True)


@pytest.mark.parametrize("source", ["example", "restaurant", "gloriafood"])
def test_the_editor_would_take_every_row_of_the_menus_that_ship(source):
    """What the workbook's reader asks of a row it adds or changes (`_refused`) is what the editor's own door
    asks. No row of a menu that ships is refused by it, so a workbook that changes one cell is not refused
    for a cell it left alone."""
    held = load_definitions(source)
    for row in [*held.items.values(), *held.variants.values(), *held.entries]:
        assert sheet_module._refused(row) is None, row


def test_what_the_editor_would_refuse_is_an_error_on_the_report(defs):
    item = defs.items["BB"]
    assert "expected text" in (sheet_module._refused(replace(item, names={"en": 88})) or "")
    assert "not a number" in (sheet_module._refused(replace(defs.variants["BB:regular"], recipe_scale=D("NaN"))) or "")
    priced = replace(defs.entry("dinner:88"), price_overrides={"BB:regular": D("-5")})
    assert "not an amount" in (sheet_module._refused(priced) or "")
