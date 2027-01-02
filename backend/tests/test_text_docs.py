"""Office files in a text, read by the hub itself (`pos.text_docs`, docs/text-inbox.md, "Office files"): a
workbook's cells, a Word file's words, a presentation's slides, an RTF file, a CSV. And what a stranger's
file is not let do: grow without end, declare things of its own, or be read as what it is not."""

from __future__ import annotations

import zipfile

import pytest

from pos import text_docs
from pos.text_docs import form_of, read, read_document, read_rtf, read_sheet, read_slides, read_table

from .textfiles import OLD_OFFICE, RTF, pdf, slides, word, workbook, zipped


def rows(found: dict | None, sheet: int = 0) -> list[list[str]]:
    assert found is not None and found["is"] == "sheet"
    return found["sheets"][sheet]["rows"]


def test_a_file_is_known_by_what_it_holds_whatever_it_is_called():
    assert form_of(workbook()) == "xlsx"
    assert form_of(word()) == "docx"
    assert form_of(slides()) == "pptx"
    assert form_of(RTF) == "rtf"
    assert form_of(OLD_OFFICE) == "old"
    assert form_of(zipped({"readme.txt": "hello"})) is None, "a ZIP of something else is no Office file"
    assert form_of(pdf(1)) is None and form_of(b"") is None and form_of(b"PK\x03\x04 and nothing") is None


def test_a_workbooks_cells_are_read_as_its_sheet_shows_them():
    book = workbook(
        {
            "Order": [
                ["Dish", "How many", "Each", "When", "Share"],
                ["Crab Rangoon", 40, (6.5, "$#,##0.00"), ("2027-06-12", "@"), (0.25, "0%")],
                ["Lo Mein, pork", 12, (1234.5, "#,##0.00"), None, (0.125, "0.0%")],
                [],
                ["Total", "=B2+B3"],
            ],
            "Notes": [["Two vegetarians"], [None, None, "third column"]],
        }
    )
    found = read_sheet(book)
    assert found is not None and (found["is"], found["of"], found["more"]) == ("sheet", "excel", 0)
    assert [sheet["name"] for sheet in found["sheets"]] == ["Order", "Notes"]
    assert rows(found) == [
        ["Dish", "How many", "Each", "When", "Share"],
        ["Crab Rangoon", "40", "$6.50", "2027-06-12", "25%"],
        ["Lo Mein, pork", "12", "1,234.50", "", "12.5%"],
        [],
        ["Total"],  # a formula nobody worked out holds no answer: Excel writes the answer, this file has none
    ]
    assert rows(found, 1) == [["Two vegetarians"], ["", "", "third column"]]
    assert found["sheets"][0]["more"] is False and found["sheets"][0]["all"] is None


def test_a_date_and_a_time_in_a_workbook_are_shown_as_one():
    from datetime import date, datetime, time

    book = workbook({"When": [[date(2027, 6, 12), datetime(2027, 6, 12, 18, 30), time(18, 30), 45123]]})
    assert rows(read_sheet(book)) == [["Jun 12, 2027", "Jun 12, 2027, 6:30 PM", "6:30 PM", "45123"]]


def test_only_the_first_sheets_rows_and_columns_are_shown_and_the_rest_is_counted():
    wide = [[f"r{r}c{c}" for c in range(40)] for r in range(260)]
    book = workbook({"A": wide, "B": [["b"]], "C": [["c"]], "D": [["d"]], "Hidden": [["x"]]}, hidden=("Hidden",))
    found = read_sheet(book)
    assert found is not None and found["more"] == 1, "four sheets that show, three of them shown"
    first = found["sheets"][0]
    assert len(first["rows"]) == 200 and len(first["rows"][0]) == 26 and first["rows"][199][25] == "r199c25"
    assert first["more"] is True and first["all"] == 260
    assert [sheet["name"] for sheet in found["sheets"]] == ["A", "B", "C"], "a hidden sheet is not shown"


def test_a_word_files_paragraphs_and_tables_are_its_words():
    found = read_document(word())
    assert found == {
        "is": "words",
        "of": "word",
        "words": (
            "Catering for the Lee wedding\n40 guests, June 12\nDish | Trays\nLo Mein | 3\nTwo vegetarians\nNo peanuts"
        ),
        "more": False,
    }
    long = "".join(f"<w:p><w:r><w:t>Line {n} of a long letter</w:t></w:r></w:p>" for n in range(2000))
    cut = read_document(word(long))
    assert cut is not None and cut["more"] is True and len(cut["words"]) <= text_docs.LETTERS_MOST
    assert cut["words"].startswith("Line 0 of a long letter\nLine 1 of")


def test_a_presentations_slides_are_read_in_the_order_they_are_shown():
    found = read_slides(slides(["Banquet menu", "Spring 2027"], ["Appetizers", "Crab Rangoon"], ["Thank you"]))
    assert found is not None and (found["of"], found["slides"], found["more"]) == ("powerpoint", 3, False)
    assert found["words"] == (
        "Slide 1\nBanquet menu\nSpring 2027\n\nSlide 2\nAppetizers\nCrab Rangoon\n\nSlide 3\nThank you"
    )
    unlisted = read_slides(slides(["One"], ["Two"], listed=False))
    assert unlisted is not None and unlisted["slides"] == 2, "by the numbers in the slides' names"


def test_an_rtf_files_words_are_read_without_what_it_says_of_itself():
    found = read_rtf(RTF)
    assert found == {
        "is": "words",
        "of": "rtf",
        "words": "Catering quote\nCafé for 40, €12 each\nBraces {like these} stay\tand a tab",
        "more": False,
    }
    assert read_rtf(b"Catering quote") is None


def test_a_csv_is_a_sheet_whatever_stands_between_its_cells():
    commas = read_table(b'Dish,How many\r\n"Lo Mein, pork",12\r\n')
    assert rows(commas) == [["Dish", "How many"], ["Lo Mein, pork", "12"]] and commas["of"] == "csv"
    assert rows(read_table("Plat;Combien\nCanard laqué;2\n".encode("latin-1"))) == [
        ["Plat", "Combien"],
        ["Canard laqué", "2"],
    ]
    assert rows(read_table("﻿Dish\tHow many\n宫保鸡丁\t3\n".encode())) == [
        ["Dish", "How many"],
        ["宫保鸡丁", "3"],
    ]
    long = read_table(b"\n".join(b"a,b" for _ in range(500)))
    assert long is not None and len(rows(long)) == 200 and long["sheets"][0]["more"] is True
    assert read_table(b"\x00\x01\x02 no text at all") is None


def test_reading_goes_by_what_the_file_is_and_an_old_one_is_only_named():
    assert read(workbook())["is"] == "sheet"
    assert read(word())["of"] == "word" and read(slides())["of"] == "powerpoint" and read(RTF)["of"] == "rtf"
    assert read(OLD_OFFICE) == {"is": "file", "of": "old"}
    assert read(pdf(1)) is None and read(zipped({"a.txt": "x"})) is None and read(b"") is None


# --- what a stranger's file is not let do --------------------------------------------------------------------

_BOMB = (
    '<?xml version="1.0"?><!DOCTYPE lolz [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;">]>'
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
    "<w:p><w:r><w:t>&b;</w:t></w:r></w:p></w:body></w:document>"
)
_FETCH = (
    '<?xml version="1.0"?><!DOCTYPE d [<!ENTITY x SYSTEM "file:///etc/passwd">]>'
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
    "<w:p><w:r><w:t>&x;</w:t></w:r></w:p></w:body></w:document>"
)


@pytest.mark.parametrize("main", [_BOMB, _FETCH, "<w:document>not closed", "no XML at all", ""])
def test_a_part_that_declares_anything_of_its_own_or_is_no_xml_is_not_read(main: str):
    assert read_document(zipped({"word/document.xml": main})) is None


def test_a_part_bigger_than_a_part_may_be_is_not_unpacked(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(text_docs, "PART_MOST", 50_000)
    w = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
    big = f"<w:document {w}><w:body><w:p><w:r><w:t>{'A' * 200_000}</w:t></w:r></w:p></w:body></w:document>"
    packed = zipped({"word/document.xml": big})
    assert len(packed) < 2_000, "two hundred thousand letters that pack into a few hundred bytes"
    assert read_document(packed) is None


def test_a_part_that_says_it_is_small_and_is_not_is_read_no_further(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(text_docs, "PART_MOST", 50_000)
    w = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
    big = f"<w:document {w}><w:body><w:p><w:r><w:t>{'A' * 200_000}</w:t></w:r></w:p></w:body></w:document>"
    packed = bytearray(zipped({"word/document.xml": big}))
    # the list at the ZIP's end says 100 bytes; what is packed is two hundred thousand
    at = packed.rfind(b"PK\x01\x02")
    packed[at + 24 : at + 28] = (100).to_bytes(4, "little")
    assert read_document(bytes(packed)) is None


def test_all_the_parts_of_one_file_together_have_a_most(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(text_docs, "UNPACKED_MOST", 3_000)
    book = workbook({"A": [[f"cell {n}" for n in range(20)] for _ in range(60)]})
    assert read_sheet(book) is None, "the workbook, its sheet and its words are more than three thousand bytes"


def test_a_zip_with_more_parts_than_an_office_file_has_is_not_opened(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(text_docs, "PARTS_MOST", 20)
    many = {f"junk/{n}.xml": "<a/>" for n in range(30)} | {"word/document.xml": "<a/>"}
    assert form_of(zipped(many)) is None and read_document(zipped(many)) is None


def test_a_locked_part_and_a_part_outside_the_file_are_not_read():
    out_of_it = workbook()
    with zipfile.ZipFile(__import__("io").BytesIO(out_of_it)) as book:
        parts = {name: book.read(name) for name in book.namelist()}
    parts["xl/_rels/workbook.xml.rels"] = (
        parts["xl/_rels/workbook.xml.rels"]
        .replace(b"/xl/worksheets/sheet1.xml", b"../../../etc/passwd")
        .replace(b"worksheets/sheet1.xml", b"../../../etc/passwd")
    )
    assert read_sheet(zipped(parts)) is None, "the sheet it names is not in the file"


def test_a_cell_is_one_line_of_what_can_be_printed_and_no_longer_than_a_cell():
    book = workbook({"A": [["one\ntwo\tthree  four", "x" * 500]]})
    (row,) = rows(read_sheet(book))
    assert row[0] == "one two three four" and len(row[1]) == text_docs.CELL_MOST
