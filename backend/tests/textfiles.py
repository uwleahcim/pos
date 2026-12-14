"""Files as a phone attaches them to a text, made up for the tests of `pos.text_media`: small enough to be
made in a moment, real enough that the programs which read them (ffmpeg, pdftoppm) do. Nothing here is
anybody's recording."""

from __future__ import annotations

import io
import math
import shutil
import struct
import subprocess
import time
import wave
from pathlib import Path

import pytest
from PIL import Image


def amr(seconds: float = 1.0) -> bytes:
    """A voice clip as an Android phone records one (AMR, 4.75 kbit/s): fifty frames a second of noise."""
    frames = b"".join(b"\x04" + bytes((i * 37 + j * 11) % 256 for j in range(12)) for i in range(int(seconds * 50)))
    return b"#!AMR\n" + frames


def wav(seconds: float = 1.0) -> bytes:
    """A tone as a WAV file."""
    out = io.BytesIO()
    with wave.open(out, "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(8000)
        count = int(seconds * 8000)
        file.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(i * 0.35))) for i in range(count)))
    return out.getvalue()


def pdf(pages: int = 2) -> bytes:
    """A PDF of blank pages, each a different grey. The same pages are the same file whenever it is made:
    left to itself the PDF would say the second it was made in, and two made a second apart would differ."""
    sheets = [Image.new("RGB", (425, 550), (255 - 40 * n,) * 3) for n in range(pages)]
    out = io.BytesIO()
    made = time.gmtime(0)
    sheets[0].save(out, "PDF", save_all=True, append_images=sheets[1:], creationDate=made, modDate=made)
    return out.getvalue()


def picture(
    kind: str = "JPEG", size: tuple[int, int] = (800, 600), colour: tuple[int, int, int] = (200, 30, 30)
) -> bytes:
    out = io.BytesIO()
    Image.new("RGB", size, colour).save(out, kind)
    return out.getvalue()


TOOLS = all(shutil.which(program) for program in ("ffmpeg", "ffprobe", "pdftoppm", "pdfinfo"))
"""Whether this machine has the programs the hub's image has."""
needs_tools = pytest.mark.skipif(not TOOLS, reason="needs ffmpeg and poppler-utils, as the hub's image has them")
"""For a test that runs the real programs. CI is never the machine that skips them
(`test_text_media.test_in_ci_the_programs_are_there`)."""


def clip(folder: Path, name: str, *made: str) -> bytes:
    """A sound or a video made by ffmpeg from a tone and a test picture: `made` is what follows the
    inputs (`-c:a`, `aac`, ...), `name` its file name."""
    path = folder / name
    sources = ["-f", "lavfi", "-i", "sine=frequency=440:duration=1"]
    if any(arg in ("-c:v", "-vcodec") for arg in made):
        size = "1280x720" if "wide" in name else "176x144"
        sources = ["-f", "lavfi", "-i", f"testsrc=duration=1:size={size}:rate=10", *sources]
    command = ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-y", *sources, *made, str(path)]
    subprocess.run(command, check=True, timeout=60)
    return path.read_bytes()


CONTACT = (
    b"BEGIN:VCARD\r\n"
    b"VERSION:3.0\r\n"
    b"N:Lee;Dana;;;\r\n"
    b"FN:Dana Lee\r\n"
    b"ORG:Lee Catering;Events\r\n"
    b"TEL;type=CELL;type=VOICE;type=pref:+1 (781) 555-0177\r\n"
    b"TEL;TYPE=WORK:781-555-0188\r\n"
    b"EMAIL;type=INTERNET:dana@example.com\r\n"
    b"item1.ADR;type=WORK:;;12 Main St\\, Suite 4;Winchester;MA;01890;United States\r\n"
    b"NOTE:Call before\\n 3 pm\r\n"
    b"END:VCARD\r\n"
)
"""A contact as an iPhone shares one."""

OLD_CONTACT = (
    b"BEGIN:VCARD\r\n"
    b"VERSION:2.1\r\n"
    b"N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=E6=9D=8E;=E5=B0=8F=E9=BE=99;;;\r\n"
    b"FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=E6=9D=8E=E5=B0=8F=\r\n"
    b"=E9=BE=99\r\n"
    b"TEL;CELL:7815550142\r\n"
    b"END:VCARD\r\n"
)
"""A contact as an older Android phone writes one: the name packed, and broken over two lines."""

PLACE = (
    b"BEGIN:VCARD\r\n"
    b"VERSION:3.0\r\n"
    b"PRODID:-//Apple Inc.//iPhone OS 18.1//EN\r\n"
    b"N:;Current Location;;;\r\n"
    b"FN:Current Location\r\n"
    b"item1.URL;type=pref:https://maps.apple.com/?ll=42.452500\\,-71.137000&q=42.452500\\,-71.137000\r\n"
    b"item1.X-ABLabel:map url\r\n"
    b"END:VCARD\r\n"
)
"""A place as an iPhone shares its own: a card with a map link and nobody's number."""

INVITE = (
    b"BEGIN:VCALENDAR\r\n"
    b"VERSION:2.0\r\n"
    b"BEGIN:VEVENT\r\n"
    b"SUMMARY:Rehearsal dinner\\, 40 guests\r\n"
    b"DTSTART;TZID=America/Chicago:20270612T180000\r\n"
    b"DTEND;TZID=America/Chicago:20270612T210000\r\n"
    b"LOCATION:China Sky\\, Winchester\r\n"
    b"DESCRIPTION:Private room.\\nTwo vegetarian\r\n"
    b" s.\r\n"
    b"END:VEVENT\r\n"
    b"END:VCALENDAR\r\n"
)


# --- Office files, as a computer writes them (`pos.text_docs`) ---------------------------------------------------


def zipped(parts: dict[str, bytes | str], *, packed: bool = True) -> bytes:
    """A ZIP of these parts, in this order."""
    import zipfile

    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED if packed else zipfile.ZIP_STORED) as file:
        for name, data in parts.items():
            file.writestr(name, data)
    return out.getvalue()


def workbook(sheets: dict[str, list[list[object]]] | None = None, *, hidden: tuple[str, ...] = ()) -> bytes:
    """A workbook as Excel writes one (`.xlsx`), made by the program the menu's export is made with. A cell
    that is a pair is a value and the way Excel is to show it: `(12.5, "$#,##0.00")`."""
    from openpyxl import Workbook

    book = Workbook()
    book.remove(book.active)
    filled = sheets or {"Order": [["Dish", "How many"], ["Crab Rangoon", 40], ["Lo Mein, pork", 12]]}
    for name, rows in filled.items():
        sheet = book.create_sheet(name)
        for row in rows:
            sheet.append([cell[0] if isinstance(cell, tuple) else cell for cell in row])
            for at, cell in enumerate(row, start=1):
                if isinstance(cell, tuple):
                    sheet.cell(row=sheet.max_row, column=at).number_format = cell[1]
        if name in hidden:
            sheet.sheet_state = "hidden"
    out = io.BytesIO()
    book.save(out)
    return out.getvalue()


_W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
_TYPES = '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'


def word(body: str | None = None) -> bytes:
    """A Word file (`.docx`) whose main part holds `body`: two paragraphs and a table where none is given."""
    body = body or (
        "<w:p><w:r><w:t>Catering for the Lee wedding</w:t></w:r></w:p>"
        '<w:p><w:r><w:t xml:space="preserve">40 guests, </w:t></w:r><w:r><w:t>June 12</w:t></w:r></w:p>'
        "<w:tbl>"
        "<w:tr><w:tc><w:p><w:r><w:t>Dish</w:t></w:r></w:p></w:tc>"
        "<w:tc><w:p><w:r><w:t>Trays</w:t></w:r></w:p></w:tc></w:tr>"
        "<w:tr><w:tc><w:p><w:r><w:t>Lo Mein</w:t></w:r></w:p></w:tc>"
        "<w:tc><w:p><w:r><w:t>3</w:t></w:r></w:p></w:tc></w:tr>"
        "</w:tbl>"
        "<w:p><w:r><w:t>Two vegetarians</w:t><w:br/><w:t>No peanuts</w:t></w:r></w:p>"
    )
    main = f'<?xml version="1.0" encoding="UTF-8"?><w:document {_W}><w:body>{body}</w:body></w:document>'
    return zipped({"[Content_Types].xml": _TYPES, "word/document.xml": main})


_P = (
    'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
)


def slides(*said: list[str], listed: bool = True) -> bytes:
    """A presentation (`.pptx`): each slide the lines it says. They are kept in the file back to front and
    shown in the order given, as the file's own list says (`listed`; without it there is no such list)."""
    said = said or (["Banquet menu", "Spring 2027"], ["Appetizers", "Crab Rangoon"])
    parts: dict[str, bytes | str] = {"[Content_Types].xml": _TYPES}
    ids, rels = "", ""
    for n, lines in enumerate(said, start=1):
        kept = len(said) + 1 - n  # the first slide shown is the last one in the file
        ids += f'<p:sldId id="{255 + n}" r:id="rId{n}"/>'
        rels += f'<Relationship Id="rId{n}" Type="slide" Target="slides/slide{kept}.xml"/>'
        body = "".join(f"<a:p><a:r><a:t>{line}</a:t></a:r></a:p>" for line in lines)
        parts[f"ppt/slides/slide{kept}.xml"] = f'<?xml version="1.0"?><p:sld {_P}><p:cSld>{body}</p:cSld></p:sld>'
    listing = f"<p:sldIdLst>{ids}</p:sldIdLst>" if listed else ""
    parts["ppt/presentation.xml"] = f'<?xml version="1.0"?><p:presentation {_P}>{listing}</p:presentation>'
    if listed:
        parts["ppt/_rels/presentation.xml.rels"] = (
            '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            f"{rels}</Relationships>"
        )
    return zipped(parts)


RTF = (
    rb"{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0\fswiss Helvetica;}}{\colortbl;\red255\green0\blue0;}"
    rb"{\info{\title Secret title}{\author Somebody}}{\*\generator Riched20 10.0;}"
    rb"\pard\f0\fs24 Catering quote\par Caf\'e9 for 40, \u8364?12 each\par "
    rb"{\pict\wmetafile8 0100090000035c00}Braces \{like these\} stay\tab and a tab\par }"
)
"""A letter as a word processor writes RTF: what it says of itself first, then three lines."""

OLD_OFFICE = b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1" + bytes(504)
"""How an Excel or a Word file from before 2007 begins, and one with a password on it."""
