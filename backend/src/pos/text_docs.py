"""Office files in a text, read by the hub itself (docs/text-inbox.md, "Office files").

A customer who caters sends the order as a spreadsheet, and a letter comes as a Word file. No screen of the
POS opens either, and the programs that do are large and were made for a desk, not for a file a stranger
sent. So the hub reads what such a file says and hands a screen that: the cells of a spreadsheet's first
sheets (`read_sheet`, `read_table` for a CSV), the words of a Word file (`read_document`), of a
presentation's slides (`read_slides`) and of an RTF file (`read_rtf`). How a file looked (its type, its
colours, its pictures) is not read; what it says is.

The three Office kinds since 2007 (`.xlsx`, `.docx`, `.pptx`) are each a ZIP of XML parts, and that is all
this module opens. The older kinds (`.xls`, `.doc`, `.ppt`) are another thing altogether, and so is a file
with a password on it: `form_of` knows them (`OLD`) so that a screen can say what the file is, and the hub
does not read them.

**What comes in is a stranger's**, as in `pos.text_media`, and a ZIP and an XML part are the two best known
ways to make a small file into a very large one. So:

- a ZIP with more parts than an Office file has (`PARTS_MOST`) is not opened; a part is read only by the name
  the file's own list of parts gives it, never past `PART_MOST` bytes unpacked, and all the parts read of
  one file never past `UNPACKED_MOST`; a part that is locked is not read;
- an XML part that declares anything of its own (a `<!DOCTYPE`, with which a part is made to stand for a
  thousand copies of itself, or to name a file or an address to fetch) is refused: no Office part has one;
- reading stops as soon as a screen has all it shows (`ROWS_MOST` rows, `LETTERS_MOST` letters), wherever
  in the part that is;
- nothing is run, nothing is fetched and nothing is written: a formula is shown by the answer the file
  already holds for it, a link by its words.

Whatever cannot be read is `None`, and the file is then named on the screen and not opened.
"""

from __future__ import annotations

import csv
import io
import posixpath
import re
import zipfile
import zlib
from collections.abc import Callable, Iterator, Mapping
from datetime import datetime, timedelta
from typing import Any
from xml.parsers import expat

from .localtime import clock_words
from .words import one_line

SHEET, WORDS = "sheet", "words"
"""What a screen is handed: cells in rows, or words."""

XLSX, DOCX, PPTX, RTF, OLD = "xlsx", "docx", "pptx", "rtf", "old"
"""The kinds of file `form_of` knows. `OLD` is an Office file from before 2007, or one with a password on
it: named, never read."""

PARTS_MOST = 3000
"""The most parts a ZIP may list and still be opened: a long presentation has some hundreds."""
PART_MOST = 24 * 1024 * 1024
"""The most of one part that is read, unpacked, in bytes."""
UNPACKED_MOST = 48 * 1024 * 1024
"""The most that is read of all the parts of one file together, unpacked."""
SHEETS_MOST = 3
"""The most sheets of a workbook that are shown."""
ROWS_MOST = 200
COLUMNS_MOST = 26
CELL_MOST = 160
"""The most rows of a sheet, cells of a row and letters of a cell that are shown."""
LETTERS_MOST = 12_000
"""The most letters of a document's or a presentation's words that are shown: three or four pages."""
SLIDES_MOST = 60
RTF_MOST = 8 * 1024 * 1024
"""The most of an RTF file that is looked through: the pictures in one are written out as letters."""
TABLE_MOST = 2 * 1024 * 1024
"""The most of a CSV file that is looked through."""

_ZIP = b"PK\x03\x04"
_OLE = b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1"
_MAINS = {"xl/workbook.xml": XLSX, "word/document.xml": DOCX, "ppt/presentation.xml": PPTX}
"""The part each Office kind cannot be without, and which kind has it."""


_BROKEN = (zipfile.BadZipFile, zlib.error, EOFError, OSError, ValueError, NotImplementedError, RuntimeError)
"""What reading a ZIP that is not whole, or not one, comes to."""


class _Unread(Exception):
    """The file is not what it says, or holds what the hub does not read: it is named and not opened."""


class _Enough(Exception):
    """A screen has all it shows of this part: the rest of it is not read."""


# --- the ZIP ----------------------------------------------------------------------------------------------------


class _Parts:
    """The parts of an Office file, read by name and no further than the bounds above."""

    def __init__(self, data: bytes) -> None:
        try:
            self._zip = zipfile.ZipFile(io.BytesIO(data))
            listed = self._zip.infolist()
        except _BROKEN as err:
            raise _Unread("no zip") from err
        if len(listed) > PARTS_MOST:
            raise _Unread("too many parts")
        self._by_name: dict[str, zipfile.ZipInfo] = {}
        for info in listed:
            self._by_name.setdefault(info.filename, info)  # a name twice: the first, as Office reads it
        self._left = UNPACKED_MOST

    def names(self) -> list[str]:
        return list(self._by_name)

    def has(self, name: str) -> bool:
        return name in self._by_name

    def read(self, name: str) -> bytes:
        """One part, unpacked. `_Unread` for one that is not there, is locked, says it is bigger than a
        part may be or turns out to be, or cannot be unpacked."""
        info = self._by_name.get(name)
        if info is None or info.flag_bits & 0x1 or info.file_size > min(PART_MOST, self._left):
            raise _Unread(name)
        most = min(PART_MOST, self._left)
        try:
            with self._zip.open(info) as part:
                data = part.read(most + 1)  # whatever the list says it weighs: what comes is what counts
        except _BROKEN as err:
            raise _Unread(name) from err
        if len(data) > most:
            raise _Unread(name)
        self._left -= len(data)
        return data


def form_of(data: bytes) -> str | None:
    """Which kind of Office file this is, by how it begins and what it holds, whatever it is called:
    `XLSX`, `DOCX`, `PPTX`, `RTF`, or `OLD` for one the hub names and does not read. None for anything
    else."""
    head = data[:8]
    if head.startswith(b"{\\rtf"):
        return RTF
    if head == _OLE:
        return OLD
    if not head.startswith(_ZIP):
        return None
    try:
        parts = _Parts(data)
    except _Unread:
        return None
    return next((kind for main, kind in _MAINS.items() if parts.has(main)), None)


# --- XML --------------------------------------------------------------------------------------------------------


def _local(name: str) -> str:
    """A name without where it is from: `t` of `w:t`, however the file spells the first half."""
    return name.rsplit(" ", 1)[-1]


def _part_id(attrs: Mapping[str, str]) -> str:
    """Which part an element points at: its `r:id`, however the file spells the first half. An `id` with
    no first half is the element's own number and no part's."""
    return next((value for key, value in attrs.items() if " " in key and _local(key) == "id"), "")


def _walk(
    data: bytes,
    start: Callable[[str, Mapping[str, str]], None],
    end: Callable[[str], None],
    text: Callable[[str], None],
) -> None:
    """Reads one XML part from its beginning, telling `start`, `end` and `text` of what it meets, each
    name without its first half. It stops where one of them raises `_Enough`. `_Unread` for a part that
    is no XML, and for one that declares anything of its own."""
    parser = expat.ParserCreate(namespace_separator=" ")
    parser.buffer_text = True

    def refuse(*_told: Any) -> Any:
        raise _Unread("a part that declares something of its own")

    parser.StartDoctypeDeclHandler = refuse
    parser.EntityDeclHandler = refuse
    parser.UnparsedEntityDeclHandler = refuse
    parser.ExternalEntityRefHandler = refuse
    parser.SetParamEntityParsing(expat.XML_PARAM_ENTITY_PARSING_NEVER)
    parser.StartElementHandler = lambda name, attrs: start(_local(name), attrs)
    parser.EndElementHandler = lambda name: end(_local(name))
    parser.CharacterDataHandler = text
    try:
        parser.Parse(data, True)
    except _Enough:
        return
    except expat.ExpatError as err:
        raise _Unread("not XML") from err


def _targets(parts: _Parts, rels: str, folder: str) -> dict[str, str]:
    """What a part's list of the parts it uses says: for each id, the name of the part in the ZIP."""
    found: dict[str, str] = {}
    if not parts.has(rels):
        return found

    def start(name: str, attrs: Mapping[str, str]) -> None:
        if name != "Relationship" or attrs.get("TargetMode", "").lower() == "external":
            return
        target = attrs.get("Target", "")
        path = target.lstrip("/") if target.startswith("/") else posixpath.join(folder, target)
        path = posixpath.normpath(path)
        if attrs.get("Id") and not path.startswith(("../", "/")) and len(found) < PARTS_MOST:
            found[attrs["Id"]] = path

    _walk(parts.read(rels), start, lambda _name: None, lambda _text: None)
    return found


def _tidy(value: str, most: int) -> str:
    """A cell's words on one line: nothing that cannot be printed, no run of blanks, no more than `most`."""
    return one_line(value)[:most]


# --- a spreadsheet ----------------------------------------------------------------------------------------------

_DATES = frozenset({14, 15, 16, 17, 18, 19, 20, 21, 22, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 45, 46, 47, 50, 57})
"""Excel's own ways of showing a number that are dates or times, by their numbers."""
_OWN = {1: "0", 2: "0.00", 3: "#,##0", 4: "#,##0.00", 9: "0%", 10: "0.00%", 37: "#,##0", 38: "#,##0"}
_OWN |= {39: "#,##0.00", 40: "#,##0.00", 5: "$#,##0", 6: "$#,##0", 7: "$#,##0.00", 8: "$#,##0.00"}
_OWN |= {41: "#,##0", 42: "$#,##0", 43: "#,##0.00", 44: "$#,##0.00"}
"""Its own ways of showing a number that say how many places and whether in money."""
_QUOTED = re.compile(r'"[^"]*"|\[[^\]]*\]|\\.|_.|\*.')
_EPOCH = datetime(1899, 12, 30)


def _column(ref: str) -> int | None:
    """Which column a cell's name says (`B` of `B7` is 1). None for a name that says none."""
    at = 0
    for n, letter in enumerate(ref):
        if not ("A" <= letter <= "Z"):
            return at - 1 if n else None
        at = at * 26 + (ord(letter) - 64)
        if at > 16_384:
            return None
    return at - 1 if ref else None


def _shape(code: str) -> tuple[str, int, bool, bool]:
    """What a way of showing a number means for the POS: `date`, `time`, `both`, `percent` or `number`;
    how many places after the point; whether thousands are set apart; whether it is money in dollars."""
    money = "$" in code
    bare = _QUOTED.sub("", code.split(";", 1)[0]).lower()
    if bare in ("", "general", "@"):
        return "plain", 0, False, False
    day, clock = bool(re.search(r"[dy]", bare)), bool(re.search(r"[hs]", bare))
    if day or clock or "m" in bare:
        return ("both" if day and clock else "time" if clock and not day else "date"), 0, False, False
    after = re.search(r"\.([0#?]+)", bare)
    places = len(after.group(1)) if after else 0
    return ("percent" if "%" in bare else "number"), min(places, 8), "," in bare, money


def _number(raw: str, shape: tuple[str, int, bool, bool], early: bool) -> str:
    """A number of a cell as its sheet shows it, as near as the POS goes: a date as a date, money as money,
    a percentage as one. `early` is a workbook that counts its days from 1904."""
    try:
        value = float(raw)
    except ValueError:
        return raw
    kind, places, apart, money = shape
    if kind in ("date", "time", "both"):
        if not -700_000 < value < 3_000_000:
            return raw
        at = _EPOCH + timedelta(days=value + (1462 if early else 0))
        at += timedelta(microseconds=500_000)  # to the nearest second, not the one before
        if kind == "time" or (kind == "both" and value < 1):
            return clock_words(at)
        day = f"{at:%b} {at.day}, {at.year}"
        return f"{day}, {clock_words(at)}" if kind == "both" and value % 1 else day
    if kind == "percent":
        return f"{value * 100:.{places}f}%"
    if kind == "number":
        said = f"{value:,.{places}f}" if apart else f"{value:.{places}f}"
        return f"-${said[1:]}" if money and said.startswith("-") else f"${said}" if money else said
    if value == int(value) and abs(value) < 1e15:
        return str(int(value))
    return f"{value:.10g}"


def _styles(parts: _Parts) -> list[tuple[str, int, bool, bool]]:
    """How each of the workbook's styles shows a number, in the order the cells name them."""
    if not parts.has("xl/styles.xml"):
        return []
    own: dict[int, str] = {}
    shapes: list[tuple[str, int, bool, bool]] = []
    inside = False

    def start(name: str, attrs: Mapping[str, str]) -> None:
        nonlocal inside
        if name == "numFmt" and attrs.get("numFmtId", "").isdigit() and len(own) < 2000:
            own[int(attrs["numFmtId"])] = attrs.get("formatCode", "")[:200]
        elif name == "cellXfs":
            inside = True
        elif name == "xf" and inside and len(shapes) < 70_000:
            said = attrs.get("numFmtId", "0")
            n = int(said) if said.isdigit() else 0
            if n in own:
                shapes.append(_shape(own[n]))
            elif n in _DATES:
                kind = "time" if n in (18, 19, 20, 21, 45, 46, 47) else "both" if n == 22 else "date"
                shapes.append((kind, 0, False, False))
            else:
                shapes.append(_shape(_OWN.get(n, "")))

    def end(name: str) -> None:
        nonlocal inside
        if name == "cellXfs":
            inside = False
            raise _Enough

    _walk(parts.read("xl/styles.xml"), start, end, lambda _text: None)
    return shapes


def _cells(data: bytes) -> tuple[list[list[tuple[str, str, int]]], bool, int | None]:
    """The first rows of one sheet: each cell as what kind of value it holds (`t`), the value as written,
    and its style. Whether there are more rows than these, and how many rows the sheet says it has, where
    it says."""
    rows: list[list[tuple[str, str, int]]] = []
    more = False
    said: int | None = None
    row: list[tuple[str, str, int]] | None = None
    last_row = 0
    cell: list[Any] | None = None  # column, kind, style, the letters of its value
    taking = False

    def start(name: str, attrs: Mapping[str, str]) -> None:
        nonlocal row, cell, taking, more, said, last_row
        if name == "dimension":
            ends = re.fullmatch(r"(?:[A-Z]+\d+:)?[A-Z]+(\d{1,7})", attrs.get("ref", ""))
            said = int(ends.group(1)) if ends else None
        elif name == "row":
            if len(rows) >= ROWS_MOST:
                more = True
                raise _Enough
            at = int(attrs["r"]) if attrs.get("r", "").isdigit() else last_row + 1
            if rows and at > last_row + 1 and len(rows) < ROWS_MOST:
                rows.append([])  # rows left empty between two: one empty row stands for them
            last_row = at
            row = []
        elif name == "c" and row is not None:
            named = _column(attrs.get("r", ""))
            column = len(row) if named is None else named
            style = int(attrs["s"]) if attrs.get("s", "").isdigit() else 0
            cell = [column, attrs.get("t", "n"), style, []] if column < COLUMNS_MOST else None
        elif name in ("v", "t") and cell is not None:
            taking = name == "v" or cell[1] == "inlineStr"
        elif name == "rPh":
            taking = False  # how a name is said aloud is not what the cell says

    def end(name: str) -> None:
        nonlocal row, cell, taking
        if name in ("v", "t"):
            taking = False
        elif name == "c" and cell is not None and row is not None:
            value = "".join(cell[3])
            if value:
                while len(row) < cell[0]:
                    row.append(("", "", 0))
                if len(row) == cell[0]:
                    row.append((cell[1], value[:2000], cell[2]))
            cell = None
        elif name == "row" and row is not None:
            rows.append(row)
            row = None
        elif name == "sheetData":
            raise _Enough

    def text(letters: str) -> None:
        if taking and cell is not None and sum(map(len, cell[3])) < 2000:
            cell[3].append(letters)

    _walk(data, start, end, text)
    while rows and not rows[-1]:
        rows.pop()
    return rows, more, said


def _shared(parts: _Parts, wanted: set[int]) -> dict[int, str]:
    """The words the cells name by number: only the ones the shown cells name are kept."""
    found: dict[int, str] = {}
    if not wanted or not parts.has("xl/sharedStrings.xml"):
        return found
    last = max(wanted)
    at = -1
    said: list[str] = []
    taking = False
    spoken = 0  # inside how a name is said aloud

    def start(name: str, _attrs: Mapping[str, str]) -> None:
        nonlocal at, taking, spoken
        if name == "si":
            at += 1
            said.clear()
        elif name == "rPh":
            spoken += 1
        elif name == "t":
            taking = spoken == 0 and at in wanted

    def end(name: str) -> None:
        nonlocal taking, spoken
        if name == "t":
            taking = False
        elif name == "rPh":
            spoken -= 1
        elif name == "si":
            if at in wanted:
                found[at] = "".join(said)
            if at >= last:
                raise _Enough

    def text(letters: str) -> None:
        if taking and sum(map(len, said)) < 2000:
            said.append(letters)

    _walk(parts.read("xl/sharedStrings.xml"), start, end, text)
    return found


def read_sheet(data: bytes) -> dict[str, Any] | None:
    """A workbook (`.xlsx`) as a screen shows it: `{"is": "sheet", "of": "excel", "sheets": [{name, rows,
    more, all}], "more": how many sheets are not shown}`. Of each of its first `SHEETS_MOST` sheets that
    are not hidden: the first `ROWS_MOST` rows, each a list of its cells as words (`COLUMNS_MOST` at the
    most, none after its last that holds anything); `more` where the sheet goes on; `all`: how many rows
    it says it has, where it says. A date is shown as a date and money as money; a formula by the answer
    the file holds for it. None for what is no workbook the hub reads."""
    try:
        parts = _Parts(data)
        if not parts.has("xl/workbook.xml"):
            return None
        early = False
        listed: list[tuple[str, str]] = []  # each sheet's name and the id of its part

        def start(name: str, attrs: Mapping[str, str]) -> None:
            nonlocal early
            if name == "workbookPr":
                early = attrs.get("date1904", "") in ("1", "true")
            elif name == "sheet" and attrs.get("state", "visible") == "visible" and len(listed) < 500:
                listed.append((_tidy(attrs.get("name", ""), 60), _part_id(attrs)))

        _walk(parts.read("xl/workbook.xml"), start, lambda _name: None, lambda _text: None)
        targets = _targets(parts, "xl/_rels/workbook.xml.rels", "xl")
        found = [(name, targets[rel]) for name, rel in listed if rel in targets and parts.has(targets[rel])]
        if not found:
            return None
        raw = [(name, *_cells(parts.read(path))) for name, path in found[:SHEETS_MOST]]
        wanted = {int(v) for _, rows, _, _ in raw for row in rows for t, v, _ in row if t == "s" and v.isdigit()}
        shared = _shared(parts, wanted)
        shapes = _styles(parts)
    except _Unread:
        return None

    def shown(cell: tuple[str, str, int]) -> str:
        kind, value, style = cell
        if kind == "s":
            value = shared.get(int(value), "") if value.isdigit() else ""
        elif kind == "b":
            value = "TRUE" if value == "1" else "FALSE"
        elif kind == "n" and value:
            value = _number(value, shapes[style] if style < len(shapes) else ("plain", 0, False, False), early)
        return _tidy(value, CELL_MOST)

    sheets = []
    for name, rows, more, said in raw:
        lines = [[shown(cell) for cell in row] for row in rows]
        for line in lines:
            while line and not line[-1]:
                line.pop()
        while lines and not lines[-1]:
            lines.pop()
        sheets.append({"name": name, "rows": lines, "more": more, "all": said if more and said else None})
    return {"is": SHEET, "of": "excel", "sheets": sheets, "more": max(0, len(found) - SHEETS_MOST)}


def _letters(data: bytes) -> str:
    """A text file's letters, whichever way a computer wrote them."""
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16", "replace")
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        return data.decode("latin-1")


def read_table(data: bytes) -> dict[str, Any] | None:
    """A CSV file as a screen shows it: one sheet, as `read_sheet` gives them (`"of": "csv"`). What stands
    between its cells (a comma, a semicolon or a tab) is read off its first lines. None for what is no
    text."""
    wide = data.startswith((b"\xff\xfe", b"\xfe\xff"))  # two bytes a letter, as Excel saves "Unicode text"
    if not wide and any(byte < 9 or 13 < byte < 32 for byte in data[:4000]):
        return None  # something a text file never holds: a ZIP that was cut short, a picture, a program
    text = _letters(data[:TABLE_MOST])
    head = text[:8000]
    between = max(",;\t", key=head.count) if any(mark in head for mark in ",;\t") else ","
    rows: list[list[str]] = []
    more = len(data) > TABLE_MOST
    try:
        for row in csv.reader(io.StringIO(text, newline=""), delimiter=between):
            if len(rows) >= ROWS_MOST:
                more = True
                break
            line = [_tidy(cell, CELL_MOST) for cell in row[:COLUMNS_MOST]]
            while line and not line[-1]:
                line.pop()
            rows.append(line)
    except csv.Error:
        return None
    while rows and not rows[-1]:
        rows.pop()
    if not rows:
        return None
    return {"is": SHEET, "of": "csv", "sheets": [{"name": "", "rows": rows, "more": more, "all": None}], "more": 0}


# --- words ------------------------------------------------------------------------------------------------------


class _Lines:
    """The words of a document as lines, no more than `LETTERS_MOST` letters of them."""

    def __init__(self) -> None:
        self.lines: list[str] = []
        self.more = False
        self._taken = 0

    def add(self, line: str) -> None:
        line = "".join(ch if ch.isprintable() or ch == "\t" else " " for ch in line).rstrip()
        if not line and (not self.lines or not self.lines[-1]):
            return  # one empty line between two paragraphs, never two
        room = LETTERS_MOST - self._taken
        if len(line) > room:
            self.lines.append(line[:room])
            self.more = True
            raise _Enough
        self.lines.append(line)
        self._taken += len(line) + 1

    def words(self) -> str:
        return "\n".join(self.lines).strip()


def _document(data: bytes, lines: _Lines) -> None:
    """The paragraphs of one part of a Word file or of one slide, added to `lines`. A table's row is one
    line, its cells with ` | ` between them."""
    said: list[str] = []
    taking = False
    tables = 0
    cells: list[str] = []
    cell: list[str] = []

    def start(name: str, _attrs: Mapping[str, str]) -> None:
        nonlocal taking, tables
        if name == "t":
            taking = True
        elif name == "tab":
            said.append("\t")
        elif name in ("br", "cr"):
            said.append(" " if tables else "\n")
        elif name == "noBreakHyphen":
            said.append("-")
        elif name == "tbl":
            tables += 1

    def end(name: str) -> None:
        nonlocal taking, tables
        if name == "t":
            taking = False
        elif name == "p":
            line = "".join(said)
            said.clear()
            if tables:
                if line.strip():
                    cell.append(line.strip())
            else:
                for one in line.split("\n"):
                    lines.add(one)
        elif name == "tc" and tables == 1:
            cells.append(" ".join(cell))
            cell.clear()
        elif name == "tr" and tables == 1:
            lines.add(" | ".join(cells))
            cells.clear()
        elif name == "tbl":
            tables -= 1

    def text(letters: str) -> None:
        if taking and sum(map(len, said)) < LETTERS_MOST:
            said.append(letters)

    _walk(data, start, end, text)


def read_document(data: bytes) -> dict[str, Any] | None:
    """A Word file (`.docx`) as a screen shows it: `{"is": "words", "of": "word", words, more}`: the words
    of its paragraphs and tables, the first `LETTERS_MOST` letters of them. What stands in its margins, its
    notes and its pictures is not read. None for what is no Word file the hub reads."""
    lines = _Lines()
    try:
        parts = _Parts(data)
        if not parts.has("word/document.xml"):
            return None
        _document(parts.read("word/document.xml"), lines)
    except _Enough:
        pass
    except _Unread:
        return None
    return {"is": WORDS, "of": "word", "words": lines.words(), "more": lines.more}


def read_slides(data: bytes) -> dict[str, Any] | None:
    """A presentation (`.pptx`) as a screen shows it: `{"is": "words", "of": "powerpoint", words, more,
    slides}`: the words on each slide under "Slide 1", "Slide 2", in the order they are shown, the first
    `LETTERS_MOST` letters of them. None for what is no presentation the hub reads."""
    lines = _Lines()
    try:
        parts = _Parts(data)
        if not parts.has("ppt/presentation.xml"):
            return None
        order: list[str] = []

        def start(name: str, attrs: Mapping[str, str]) -> None:
            if name == "sldId" and len(order) < 2000:
                order.append(_part_id(attrs))  # its own `id` is a number; the part's has a first half

        _walk(parts.read("ppt/presentation.xml"), start, lambda _name: None, lambda _text: None)
        targets = _targets(parts, "ppt/_rels/presentation.xml.rels", "ppt")
        slides = [targets[rel] for rel in order if rel in targets and parts.has(targets[rel])]
        if not slides:  # a file that does not say: by the numbers in the slides' names
            named = [name for name in parts.names() if re.fullmatch(r"ppt/slides/slide\d{1,5}\.xml", name)]
            slides = sorted(named, key=lambda name: int(re.findall(r"\d+", name)[-1]))
        if not slides:
            return None
        try:
            for n, path in enumerate(slides[:SLIDES_MOST], start=1):
                if n > 1:
                    lines.add("")
                lines.add(f"Slide {n}")
                _document(parts.read(path), lines)
            lines.more = lines.more or len(slides) > SLIDES_MOST
        except _Enough:
            pass
    except _Unread:
        return None
    return {"is": WORDS, "of": "powerpoint", "words": lines.words(), "more": lines.more, "slides": len(slides)}


_SKIPPED = frozenset(
    "fonttbl colortbl stylesheet info pict object datastore themedata colorschememapping latentstyles "
    "generator listtable listoverridetable rsidtbl xmlnstbl mmathPr header footer headerl headerr headerf "
    "footerl footerr footerf footnote annotation fldinst bkmkstart bkmkend shppict nonshppict revtbl "
    "filetbl operator author title subject company creatim revtim printim buptim comment doccomm "
    "keywords category manager hlinkbase wgrffmtfilter pgdsctbl".split()
)
"""The parts of an RTF file that are about it and not of what it says: none of their letters are words."""
_BREAKS = {"par": "\n", "line": "\n", "sect": "\n", "page": "\n", "row": "\n", "tab": "\t", "cell": " | "}
_BREAKS |= {"emdash": "\u2014", "endash": "\u2013", "lquote": "\u2018", "rquote": "\u2019", "ldblquote": "\u201c"}
_BREAKS |= {"rdblquote": "\u201d", "bullet": "\u2022", "emspace": " ", "enspace": " ", "~": "\u00a0", "_": "-"}
_RTF = re.compile(rb"\\([a-zA-Z]{1,32})(-?\d{1,10})? ?|\\'([0-9a-fA-F]{2})|\\([^a-zA-Z])|([{}])|[\r\n]+|([^\\{}\r\n]+)")


def _rtf_parts(data: bytes) -> Iterator[tuple[str, str, int | None]]:
    """An RTF file piece by piece: a word of its own with its number, `{`, `}`, or letters as written."""
    for found in _RTF.finditer(data):
        word, number, hexed, mark, brace, plain = found.groups()
        if word:
            yield "word", word.decode("ascii"), int(number) if number else None
        elif hexed:
            yield "byte", hexed.decode("ascii"), None
        elif mark:
            yield "word", mark.decode("latin-1"), None
        elif brace:
            yield brace.decode("ascii"), "", None
        elif plain:
            yield "plain", plain.decode("latin-1"), None


def read_rtf(data: bytes) -> dict[str, Any] | None:
    """An RTF file as a screen shows it: `{"is": "words", "of": "rtf", words, more}`: its words, without
    what it says of itself (its types, its colours, its pictures). None for what is no RTF file."""
    if not data.startswith(b"{\\rtf"):
        return None
    out: list[str] = []
    taken = 0
    more = len(data) > RTF_MOST
    stack: list[tuple[bool, int]] = []  # for each `{` that is open: whether its letters are skipped, and `\uc`
    skipped, after = False, 1
    skip = 0  # how many of the next letters stand in for a letter that was already written
    codec = "cp1252"
    for kind, said, number in _rtf_parts(data[:RTF_MOST]):
        if kind == "{":
            stack.append((skipped, after))
        elif kind == "}":
            skipped, after = stack.pop() if stack else (False, 1)
        elif kind == "word":
            if said == "*" or said in _SKIPPED:
                skipped = True
            elif said == "uc" and number is not None:
                after = max(0, min(number, 4))
            elif said == "ansicpg" and number is not None:
                try:
                    "".encode(f"cp{number}")
                    codec = f"cp{number}"
                except LookupError:
                    pass
            elif said == "u" and number is not None and not skipped:
                out.append(chr(number % 65_536) if not 0xD800 <= number % 65_536 <= 0xDFFF else " ")
                skip = after
            elif said in _BREAKS and not skipped:
                out.append(_BREAKS[said])
            elif said in ("\\", "{", "}") and not skipped:
                out.append(said)
        elif kind == "byte":
            if skip:
                skip -= 1
            elif not skipped:
                out.append(bytes.fromhex(said).decode(codec, "replace"))
        elif kind == "plain" and not skipped:
            if skip:
                said, skip = said[skip:], max(0, skip - len(said))
            out.append(said)
        if out:
            taken += len(out[-1]) if kind in ("plain", "byte", "word") else 0
        if taken > LETTERS_MOST * 2:
            more = True
            break
    lines = _Lines()
    try:
        for line in "".join(out).split("\n"):
            lines.add(line.strip(" "))
    except _Enough:
        pass
    return {"is": WORDS, "of": "rtf", "words": lines.words(), "more": lines.more or more}


def read(data: bytes) -> dict[str, Any] | None:
    """An Office file read as what it is, by how it begins and what it holds: a workbook's cells, or the
    words of a Word file, a presentation or an RTF file. `{"is": "file", "of": "old"}` for an Office file
    from before 2007 or one with a password, which a screen names and does not open. None for anything
    else, and for a file that is not what it looks like."""
    form = form_of(data)
    if form == OLD:
        return {"is": "file", "of": OLD}
    readers = {XLSX: read_sheet, DOCX: read_document, PPTX: read_slides, RTF: read_rtf}
    return readers[form](data) if form in readers else None


__all__ = [
    "COLUMNS_MOST",
    "DOCX",
    "LETTERS_MOST",
    "OLD",
    "PPTX",
    "ROWS_MOST",
    "RTF",
    "SHEET",
    "SHEETS_MOST",
    "WORDS",
    "XLSX",
    "form_of",
    "read",
    "read_document",
    "read_rtf",
    "read_sheet",
    "read_slides",
    "read_table",
]
