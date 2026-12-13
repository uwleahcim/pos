"""What the staff put in a text besides words and pictures (docs/text-inbox.md, "Files the staff send").

A text is carried by the phone companies, and they carry little. Twilio's list of what a text (an MMS) may
hold, as its pages said in December 2026: pictures; sound and video; a contact card, an invitation; a PDF,
a CSV, an RTF file. No Excel file, no Word file, no presentation, no plain text file: those it takes on
WhatsApp alone. And of everything that is not a JPEG, a PNG or a GIF it asks that a text hold no more than
600 KB: Twilio shrinks a picture to what the customer's phone company takes and shrinks nothing else, and
the phone companies take from 600 KB to a megabyte and a half and throw the text away past that.

So each file the staff choose goes one of two ways, and this module says which (`carried_as`):

- **in the text**, as an attachment, where it is of a kind Twilio's list names and the text's files that
  are no pictures stay under `CARRIED_BYTES` together;
- **as a link** (`pos.online.file_links`) otherwise: the file stays on the hub, and the text holds an
  address the customer's phone fetches it from.

What a file is, is read off how it begins and never off its name alone: Twilio turns away a file that is
not what it is called. A name counts only where the beginning says nothing (a CSV is letters, like any
text).
"""

from __future__ import annotations

import re
import unicodedata

from . import text_docs
from .text_media import form_of
from .words import one_line

CARRIED_BYTES = 600_000
"""The most a text's files that are no pictures may weigh together and still go in the text, in bytes:
what Twilio asks for. Past it a file goes as a link."""
NAME_MOST = 80
"""The most letters of a file's name that are kept."""
TWILIO_NAME_MOST = 20
"""The most letters of the name a file is handed to Twilio under: its pages ask for no more, of ASCII
letters, digits, `-`, `_` and `.` alone."""
LINK_NAME_MOST = 40
"""The most letters of a file's name in the link to it."""

_OFFICE = "application/vnd.openxmlformats-officedocument."
_BY_FORM = {
    text_docs.XLSX: _OFFICE + "spreadsheetml.sheet",
    text_docs.DOCX: _OFFICE + "wordprocessingml.document",
    text_docs.PPTX: _OFFICE + "presentationml.presentation",
}
_OLD = {"xls": "application/vnd.ms-excel", "doc": "application/msword", "ppt": "application/vnd.ms-powerpoint"}
_SOUND = {"amr": "audio/amr", "ogg": "audio/ogg", "wav": "audio/vnd.wave", "mp3": "audio/mpeg"}
_BRANDS = {b"M4A ": "audio/mp4", b"M4B ": "audio/mp4", b"qt  ": "video/quicktime"}
"""What the first word of an MP4-like file says it is; `3g..` is a phone's own video, anything else an MP4."""

CARRIED = (
    "pdf",
    "csv",
    "vcf",
    "ics",
    "rtf",
    "mp3",
    "m4a",
    "amr",
    "ogg",
    "wav",
    "mp4",
    "mov",
    "3gp",
)
"""The endings of the names of the files a text carries, for a screen to say beforehand which way a file
will go. The hub itself goes by how a file begins (`carried_as`)."""


def ending(name: str) -> str:
    """What a file's name ends in, small: `xlsx` of `Order.XLSX`. Nothing for a name without one."""
    stem, dot, end = name.rpartition(".")
    return end.lower() if dot and stem and re.fullmatch(r"[A-Za-z0-9]{1,8}", end) else ""


def _text(data: bytes) -> bool:
    """Whether a file is letters: nothing in its beginning that a text file never holds."""
    head = data[:4000]
    if head.startswith((b"\xff\xfe", b"\xfe\xff")):
        return True
    return not any(byte < 9 or 13 < byte < 32 for byte in head)


def carried_as(name: str, data: bytes) -> str | None:
    """What a text carries this file as (the type Twilio is told), by how the file begins. None for a file
    no text carries: it goes as a link. Pictures are not asked about here (`pos.texts.picture_kind`)."""
    if data.startswith(b"%PDF-"):
        return "application/pdf"
    head = data[:200].lstrip(b"\xef\xbb\xbf \r\n\t").upper()
    if head.startswith(b"BEGIN:VCARD"):
        return "text/vcard"
    if head.startswith(b"BEGIN:VCALENDAR"):
        return "text/calendar"
    if data.startswith(b"{\\rtf"):
        return "text/rtf"
    form = form_of(data)
    if form == "mov":
        brand = data[8:12]
        return _BRANDS.get(brand) or ("video/3gpp" if brand[:2] == b"3g" else "video/mp4")
    if form in _SOUND:
        return _SOUND[form]
    if ending(name) == "csv" and data and _text(data):
        return "text/csv"
    return None


def type_of(name: str, data: bytes) -> str:
    """What a file the staff sent is, as the hub keeps it and tells a screen: what a text carries it as,
    or what kind of Office file it is, or `text/plain` for a text file, or "some bytes"."""
    carried = carried_as(name, data)
    if carried is not None:
        return carried
    form = text_docs.form_of(data)
    if form in _BY_FORM:
        return _BY_FORM[form]
    end = ending(name)
    if form == text_docs.OLD:
        return _OLD.get(end, "application/octet-stream")
    if end in ("txt", "text", "md", "log") and _text(data):
        return "text/plain"
    return "application/octet-stream"


def clean_name(name: object) -> str:
    """A file's name as it is kept and shown: the name alone (no folder before it), on one line, nothing
    that cannot be printed, no more than `NAME_MOST` letters and its ending kept."""
    said = str(name or "").replace("\\", "/").rsplit("/", 1)[-1]
    said = one_line(said).strip(". ")
    if len(said) <= NAME_MOST:
        return said
    end = ending(said)
    return f"{said[: NAME_MOST - len(end) - 1].rstrip('. ')}.{end}" if end else said[:NAME_MOST]


def plain_name(name: str, most: int, type_: str = "") -> str:
    """A file's name in the letters an address and a phone company take (ASCII letters, digits, `-`, `_`
    and one `.` before its ending), no longer than `most`: `Catering-menu.pdf` of `Catering menu.pdf`.
    A name of other letters altogether becomes `file`, with the ending `type_` has where the name has
    none."""
    end = ending(name) or _ENDS.get(type_, "")
    stem = name[: -len(ending(name)) - 1] if ending(name) else name
    flat = unicodedata.normalize("NFKD", stem).encode("ascii", "ignore").decode("ascii")
    flat = re.sub(r"[^A-Za-z0-9_-]+", "-", flat).strip("-_") or "file"
    room = most - (len(end) + 1 if end else 0)
    flat = flat[: max(1, room)].rstrip("-_") or "file"
    return f"{flat}.{end}" if end else flat


_ENDS = {
    "application/pdf": "pdf",
    "text/csv": "csv",
    "text/vcard": "vcf",
    "text/calendar": "ics",
    "text/rtf": "rtf",
    "audio/mpeg": "mp3",
    "audio/mp4": "m4a",
    "audio/amr": "amr",
    "audio/ogg": "ogg",
    "audio/vnd.wave": "wav",
    "video/mp4": "mp4",
    "video/quicktime": "mov",
    "video/3gpp": "3gp",
    "image/jpeg": "jpg",
    "image/png": "png",
    "image/gif": "gif",
    "text/plain": "txt",
    **{kind: end for end, kind in _OLD.items()},
    **{kind: form for form, kind in _BY_FORM.items()},
}
"""The ending a file's name gets where it has none, by what the file is."""

TYPES = frozenset(
    {"application/pdf", "text/csv", "text/vcard", "text/calendar", "text/rtf"}
    | set(_SOUND.values())
    | {"audio/mp4", "video/mp4", "video/quicktime", "video/3gpp"}
)
"""Everything `carried_as` answers: what a file that is no picture may be handed to Twilio as. The push
door hands out nothing else for Twilio to fetch (`pos.online.twilio_way.SENT_KINDS`)."""

__all__ = [
    "CARRIED",
    "CARRIED_BYTES",
    "LINK_NAME_MOST",
    "NAME_MOST",
    "TWILIO_NAME_MOST",
    "TYPES",
    "carried_as",
    "clean_name",
    "ending",
    "plain_name",
    "type_of",
]
