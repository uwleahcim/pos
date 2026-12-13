"""What a text carries besides its words, and how a screen is shown it (docs/text-inbox.md, "What a text
can carry").

A phone attaches whatever its owner picks: a photo, a voice clip, a video, a contact, a place, a PDF, an
invitation. Twilio hands each over as the phone sent it, and half of those no screen of the POS can open as
they are: an iPhone does not play the AMR an Android records, a Mac does not play a 3GP video, and nothing
shows a contact card. So the hub makes each into something every screen shows:

- **A sound** (`SOUND`) becomes an MP3, **a video** (`VIDEO`) an MP4 with a still of it, by `ffmpeg`.
- **A PDF** (`PAGES`) becomes its pages as pictures, by `pdftoppm`.
- **A contact card** (`CARD`) is read here: a person's name and numbers, or the place an iPhone shares as a
  card (`pos.text_links.place_of` reads its map link). **An invitation** (`INVITE`) and **plain words**
  (`WORDS`) are read here too.
- **A spreadsheet** (`SHEET`), **a document** (`DOC`) and **a presentation** (`SLIDES`) are read here as
  well, by `pos.text_docs`: the cells of a workbook or a CSV, the words of a Word file, an RTF file or a
  presentation's slides.
- **A picture** (`PICTURE`) goes as it is; anything else is `FILE`. A phone company often says nothing of
  what a file is ("some bytes"), so a `FILE` is looked at before it is given up on: one that begins as a
  PDF, a contact card or an Office file is read as that. What is left is named and not opened.

**What comes in is a stranger's.** Whatever a text carries was made by whoever has the restaurant's number,
and the programs that read sound, video and PDFs have had their share of files made to break them. So:
the hub says which kind of file it is, by how the file begins (`form_of`), and the program is told to read
it as exactly that and nothing else (a "video" that is really a list of other files to open is never read
as a list); the program may open files only, never an address (`-protocol_whitelist file`); it runs in a
folder of its own that is gone afterwards, for a bounded time, with a bounded memory, and what it writes is
bounded too. None of it runs before somebody opens the conversation and the file.
"""

from __future__ import annotations

import json
import logging
import os
import quopri
import re
import shutil
import subprocess
import tempfile
import threading
from collections.abc import Callable, Iterator, Mapping, Sequence
from contextlib import contextmanager
from datetime import UTC, datetime, tzinfo
from typing import Any
from zoneinfo import ZoneInfo

from . import text_docs
from .words import one_line

log = logging.getLogger(__name__)

PICTURE, SOUND, VIDEO, CARD, INVITE, PAGES, WORDS, FILE = (
    "picture",
    "sound",
    "video",
    "card",
    "invite",
    "pages",
    "words",
    "file",
)
"""What a file in a text is, to a screen."""
SHEET, DOC, SLIDES = "sheet", "doc", "slides"
"""The three more that came with the Office files: a spreadsheet, a document, a presentation."""

PICTURES = frozenset(
    {"image/jpeg", "image/png", "image/gif", "image/webp", "image/heic", "image/heif", "image/bmp", "image/x-ms-bmp"}
)
"""The pictures a screen is handed as they are."""
_CARDS = frozenset({"text/vcard", "text/x-vcard", "text/directory", "application/vcard"})
_INVITES = frozenset({"text/calendar", "application/ics"})
_WORDS = frozenset({"text/plain"})
_SOUNDS = frozenset({"application/ogg"})
_OFFICE = "application/vnd.openxmlformats-officedocument."
_SHEETS = frozenset(
    {
        "text/csv",
        "application/csv",
        "application/vnd.ms-excel",
        "application/vnd.ms-excel.sheet.macroenabled.12",
        _OFFICE + "spreadsheetml.sheet",
    }
)
_DOCS = frozenset(
    {
        "application/msword",
        "application/vnd.ms-word.document.macroenabled.12",
        _OFFICE + "wordprocessingml.document",
        "application/rtf",
        "text/rtf",
        "text/richtext",
    }
)
_DECKS = frozenset(
    {
        "application/vnd.ms-powerpoint",
        "application/vnd.ms-powerpoint.presentation.macroenabled.12",
        _OFFICE + "presentationml.presentation",
        _OFFICE + "presentationml.slideshow",
    }
)

SOUND_SECONDS = 900
"""The most of a sound that is made playable: a quarter of an hour."""
VIDEO_SECONDS = 300
"""The most of a video that is made playable: a phone company carries seconds, not minutes."""
VIDEO_WIDE = 960
"""How wide a video is made at the most, in dots: plenty for a screen at a counter."""
STILL_WIDE = 640
MADE_MOST = 32 * 1024 * 1024
"""The most a program may write for one file, in bytes."""
PAGES_MOST = 10
"""The most pages of a PDF that are shown: an order form, a certificate, a menu."""
PAGE_LONG = 1500
"""The long side of a page as a picture, in dots."""
WORDS_MOST = 4000
"""The most letters of a text file that are shown."""
RUN_SECONDS = 90.0
"""How long a program may take over one file."""
RUN_MEMORY = 3 * 1024 * 1024 * 1024
RUN_CPU = 120
AT_ONCE = 2
"""How many files are worked on at once: the rest wait their turn, and the hub goes on taking orders."""
WAIT_SECONDS = 20.0
"""How long a file waits for its turn before the screen is told to ask again."""


def kind_of(type_: object) -> str:
    """What a file is to a screen, from what Twilio says it is (`audio/amr`, `text/x-vcard`)."""
    said = str(type_ or "").split(";", 1)[0].strip().lower()
    if said in PICTURES:
        return PICTURE
    if said.startswith("audio/") or said in _SOUNDS:
        return SOUND
    if said.startswith("video/"):
        return VIDEO
    if said in _CARDS:
        return CARD
    if said in _INVITES:
        return INVITE
    if said == "application/pdf":
        return PAGES
    if said in _WORDS:
        return WORDS
    if said in _SHEETS:
        return SHEET
    if said in _DOCS:
        return DOC
    if said in _DECKS:
        return SLIDES
    return FILE


def form_of(data: bytes) -> str | None:
    """Which kind of sound or video file this is, by how it begins, as `ffmpeg` names the reader for it.
    None for anything else, whatever it is called: it is then not read at all."""
    head = data[:16]
    if head.startswith((b"#!AMR\n", b"#!AMR-WB\n")):
        return "amr"
    if head[4:8] == b"ftyp":
        return "mov"  # MP4, M4A, 3GP, QuickTime: one family, one reader
    if head.startswith(b"OggS"):
        return "ogg"
    if head.startswith(b"RIFF") and head[8:12] == b"WAVE":
        return "wav"
    if head.startswith(b"RIFF") and head[8:12] == b"AVI ":
        return "avi"
    if head.startswith(b"RIFF") and head[8:12] == b"QLCM":
        return "qcp"
    if head.startswith(b"\x1a\x45\xdf\xa3"):
        return "matroska"  # WebM is one
    if head.startswith(b"caff"):
        return "caf"
    if head.startswith(b"fLaC"):
        return "flac"
    if head.startswith(b"FORM") and head[8:12] in (b"AIFF", b"AIFC"):
        return "aiff"
    if head.startswith(b"ID3"):
        return "mp3"
    if len(head) > 2 and head[0] == 0xFF and head[1] & 0xE0 == 0xE0:
        return "aac" if head[1] & 0x06 == 0 else "mp3"
    return None


_MOVING = frozenset({"mov", "matroska", "avi"})
"""The kinds of file that can hold moving pictures."""


class NoTool(Exception):
    """This machine has not got the program that reads such a file: a hub from before them, or a laptop."""


class Busy(Exception):
    """Too many files are being worked on just now: this one is asked for again in a moment."""


class Tools:
    """The programs that make a sound, a video and a PDF into what a screen shows. `which` finds a program
    and `run` runs one, so a test can stand in for them."""

    def __init__(
        self,
        *,
        which: Callable[[str], str | None] = shutil.which,
        run: Callable[..., Any] = subprocess.run,
        at_once: int = AT_ONCE,
        wait: float = WAIT_SECONDS,
    ) -> None:
        self._which = which
        self._run = run
        self._turns = threading.BoundedSemaphore(at_once)
        self._wait = wait

    def has(self, program: str) -> bool:
        return self._which(program) is not None

    def about(self) -> dict[str, bool]:
        """What this hub can make playable: for the page that says how the hub stands."""
        plays = self.has("ffmpeg") and self.has("ffprobe")
        return {"sound": plays, "video": plays, "pages": self.has("pdftoppm") and self.has("pdfinfo")}

    def _work(self, program: str, args: Sequence[str], data: bytes, made: str) -> bytes | None:
        """Runs one program over one file, in a folder of its own, and gives what it made (`made`, a file
        name in that folder). None when it made nothing: a file it cannot read, or one that took too long."""
        found = self._which(program)
        if found is None:
            raise NoTool(program)
        if not self._turns.acquire(timeout=self._wait):
            raise Busy(program)
        try:
            return self._run_one(found, args, data, made)
        finally:
            self._turns.release()

    def _run_one(self, found: str, args: Sequence[str], data: bytes, made: str) -> bytes | None:
        program = os.path.basename(found)
        with tempfile.TemporaryDirectory(prefix="pos-text-") as folder:
            with open(os.path.join(folder, "in"), "wb") as file:
                file.write(data)
            command = [found, *args]
            limits = self._which("prlimit")
            if limits is not None:
                bounds = [f"--as={RUN_MEMORY}", f"--cpu={RUN_CPU}", f"--fsize={MADE_MOST}"]
                command = [limits, *bounds, "--", *command]
            try:
                done = self._run(
                    command,
                    cwd=folder,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    timeout=RUN_SECONDS,
                    env={"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": folder, "LANG": "C"},
                    check=False,
                )
            except (subprocess.TimeoutExpired, OSError):
                log.warning("texts: %s gave up on a file of %d bytes", program, len(data))
                return None
            path = os.path.join(folder, made)
            if not made:
                out = done.stdout if isinstance(done.stdout, bytes) else b""
                return out if done.returncode == 0 else None
            try:
                if os.path.getsize(path) > MADE_MOST:
                    return None
                with open(path, "rb") as file:
                    out = file.read()
            except OSError:
                return None
            return out or None

    @staticmethod
    def _reads(form: str) -> list[str]:
        """What `ffmpeg` is told about a stranger's file before it opens it: read it as this one kind,
        open files only, ask nothing, say only what went wrong."""
        return [
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-protocol_whitelist",
            "file",
            "-f",
            form,
            "-i",
            "in",
        ]

    def look(self, data: bytes) -> dict[str, Any] | None:
        """What a sound or a video really holds, whatever it was called: `{"video": whether it has moving
        pictures, "sound": whether it has sound, "seconds": how long it is, or None where it does not
        say}`. A phone's voice clip often comes called a video. None for what is neither, or cannot be
        read."""
        form = form_of(data)
        if form is None:
            return None
        asked = [
            "-v",
            "error",
            "-protocol_whitelist",
            "file",
            "-f",
            form,
            "-show_entries",
            "stream=codec_type:stream_disposition=attached_pic:format=duration",
            "-of",
            "json",
            "in",
        ]
        said = self._work("ffprobe", asked, data, "")
        try:
            found = json.loads(said or b"")
        except ValueError:
            return None
        streams = found.get("streams") if isinstance(found, dict) else None
        if not isinstance(streams, list):
            return None
        kinds = {
            str(one.get("codec_type"))
            for one in streams
            if isinstance(one, dict) and not (one.get("disposition") or {}).get("attached_pic")
        }
        if not kinds & {"audio", "video"}:
            return None
        try:
            seconds: float | None = round(float(found["format"]["duration"]), 1)
        except (KeyError, TypeError, ValueError):
            seconds = None
        if seconds is not None and not 0 < seconds < 86_400:
            seconds = None
        return {"video": "video" in kinds and form in _MOVING, "sound": "audio" in kinds, "seconds": seconds}

    def sound(self, data: bytes) -> bytes | None:
        """A sound as an MP3, which every device plays (one that is an MP3 already is made anew all the
        same: what a screen is handed is the hub's own making). The sound of a video where it is handed
        one. None for what is no sound the hub knows, or one it could not read."""
        form = form_of(data)
        if form is None:
            return None
        made = [
            "-map",
            "0:a:0",
            "-vn",
            "-sn",
            "-dn",
            "-t",
            str(SOUND_SECONDS),
            "-ac",
            "1",
            "-ar",
            "44100",
            "-c:a",
            "libmp3lame",
            "-b:a",
            "64k",
            "-map_metadata",
            "-1",
            "-fs",
            str(MADE_MOST),
            "-f",
            "mp3",
            "out",
        ]
        return self._work("ffmpeg", [*self._reads(form), *made], data, "out")

    def video(self, data: bytes) -> bytes | None:
        """A video as an MP4 every device plays (H.264 and AAC, no wider than `VIDEO_WIDE`). None for what
        is no video the hub knows, or one it could not read."""
        form = form_of(data)
        if form not in _MOVING:
            return None
        made = [
            "-map",
            "0:v:0",
            "-map",
            "0:a:0?",
            "-sn",
            "-dn",
            "-t",
            str(VIDEO_SECONDS),
            "-vf",
            f"scale=w='trunc(min({VIDEO_WIDE},iw)/2)*2':h=-2",
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            "27",
            "-pix_fmt",
            "yuv420p",
            "-profile:v",
            "main",
            "-c:a",
            "aac",
            "-b:a",
            "96k",
            "-ac",
            "2",
            "-movflags",
            "+faststart",
            "-map_metadata",
            "-1",
            "-threads",
            "2",
            "-fs",
            str(MADE_MOST),
            "-f",
            "mp4",
            "out",
        ]
        return self._work("ffmpeg", [*self._reads(form), *made], data, "out")

    def still(self, data: bytes) -> bytes | None:
        """One picture of a video, for the conversation: a JPEG no wider than `STILL_WIDE`."""
        form = form_of(data)
        if form not in _MOVING:
            return None
        made = [
            "-map",
            "0:v:0",
            "-frames:v",
            "1",
            "-vf",
            f"thumbnail=24,scale=w='trunc(min({STILL_WIDE},iw)/2)*2':h=-2",
            "-c:v",
            "mjpeg",
            "-q:v",
            "5",
            "-update",
            "1",
            "-f",
            "image2",
            "out",
        ]
        return self._work("ffmpeg", [*self._reads(form), *made], data, "out")

    def pages(self, data: bytes) -> int | None:
        """How many pages a PDF has. None for what is no PDF, or one that cannot be read."""
        if not data.startswith(b"%PDF-"):
            return None
        if not self.has("pdftoppm"):
            raise NoTool("pdftoppm")  # a hub that cannot show a page does not count them either
        said = self._work("pdfinfo", ["in"], data, "")
        found = re.search(rb"^Pages:\s+(\d+)", said or b"", re.MULTILINE)
        return int(found.group(1)) if found else None

    def page(self, data: bytes, n: int) -> bytes | None:
        """Page `n` of a PDF (the first is 1) as a JPEG, its long side `PAGE_LONG` dots."""
        if not data.startswith(b"%PDF-") or not 1 <= n <= PAGES_MOST:
            return None
        made = ["-jpeg", "-r", "110", "-scale-to", str(PAGE_LONG), "-f", str(n), "-l", str(n), "-singlefile"]
        return self._work("pdftoppm", [*made, "in", "out"], data, "out.jpg")


# --- what the hub reads itself: cards, invitations, words ---------------------------------------------------


def _letters(data: bytes) -> str:
    """A text file's letters, whichever way a phone wrote them."""
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16", "replace")
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        return data.decode("latin-1")


def _tidy(value: str, most: int) -> str:
    """One line of what a card says: nothing that cannot be printed, no run of blanks, no more than `most`."""
    return one_line(value)[:most]


def _lines(text: str) -> list[tuple[str, dict[str, str], str]]:
    """The lines of a card or an invitation: each one's name (without its group), what is said about it
    (`TYPE=CELL`), and its value. A line that goes on over the next (a blank first) is one line; so is one
    in the old way of writing that ends in `=`."""
    whole: list[str] = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw[:1] in (" ", "\t") and whole:
            whole[-1] += raw[1:]
        elif whole and whole[-1].endswith("=") and "QUOTED-PRINTABLE" in whole[-1].split(":", 1)[0].upper():
            whole[-1] = whole[-1][:-1] + raw
        else:
            whole.append(raw)
    out: list[tuple[str, dict[str, str], str]] = []
    for line in whole:
        head, colon, value = line.partition(":")
        if not colon:
            continue
        parts = head.split(";")
        name = parts[0].rsplit(".", 1)[-1].strip().upper()
        about: dict[str, str] = {}
        for part in parts[1:]:
            key, eq, said = part.partition("=")
            if eq:
                about[key.strip().upper()] = (about.get(key.strip().upper(), "") + "," + said.strip('"')).strip(",")
            else:
                about["TYPE"] = (about.get("TYPE", "") + "," + key).strip(",")  # the old way: `TEL;CELL:`
        if "QUOTED-PRINTABLE" in about.get("ENCODING", "").upper():
            try:
                value = quopri.decodestring(value.encode("latin-1", "replace")).decode(
                    about.get("CHARSET", "utf-8"), "replace"
                )
            except (LookupError, ValueError):
                pass
        out.append((name, about, value))
    return out


def _plain(value: str) -> str:
    """A value as it reads: `\\,` is a comma, `\\n` a new line."""
    return re.sub(r"\\([\\,;:nN])", lambda m: "\n" if m.group(1) in "nN" else m.group(1), value)


def _parts(value: str) -> list[str]:
    """A value of several parts (`;` between them, `\\;` inside one)."""
    return [_plain(part) for part in re.split(r"(?<!\\);", value)]


_LABELS = {"cell": "mobile", "iphone": "mobile", "mobile": "mobile", "home": "home", "work": "work", "main": "main"}


def _label(about: Mapping[str, str]) -> str:
    for word in about.get("TYPE", "").lower().split(","):
        if word.strip() in _LABELS:
            return _LABELS[word.strip()]
    return ""


def _point(lat: object, lng: object) -> tuple[float, float] | None:
    """A place on the earth, where the two numbers are one."""
    try:
        at = (round(float(str(lat)), 6), round(float(str(lng)), 6))
    except ValueError:
        return None
    if not (-90 <= at[0] <= 90 and -180 <= at[1] <= 180) or at == (0.0, 0.0):
        return None
    return at


def read_card(
    data: bytes, *, place_of: Callable[[str], Mapping[str, Any] | None] | None = None
) -> dict[str, Any] | None:
    """A contact card (vCard), as a screen shows it. A person: `{"is": "contact", name, org, phones
    [{number, label}], emails, address, url, note}`. A place, which an iPhone shares as a card that holds
    a map link and no number: `{"is": "place", name, address, lat, lng, url}`; `place_of` reads the map
    link. `more` counts the other cards in the same file. None for what is no card."""
    text = _letters(data[:200_000])
    if "BEGIN:VCARD" not in text.upper():
        return None
    cards: list[list[tuple[str, dict[str, str], str]]] = []
    for line in _lines(text):
        if line[0] == "BEGIN" and line[2].strip().upper() == "VCARD":
            cards.append([])
        elif cards:
            cards[-1].append(line)
    if not cards:
        return None
    name = org = address = url = note = ""
    phones: list[dict[str, str]] = []
    emails: list[str] = []
    point: tuple[float, float] | None = None
    for key, about, value in cards[0]:
        if key == "FN":
            name = _tidy(_plain(value), 120) or name
        elif key == "N" and not name:
            family, given, *_ = [*_parts(value), "", ""]
            name = _tidy(f"{given} {family}", 120)
        elif key == "ORG" and not org:
            org = _tidy(" ".join(part for part in _parts(value) if part), 120)
        elif key == "TEL" and len(phones) < 6:
            number = _tidy(_plain(value).removeprefix("tel:"), 40)
            if re.search(r"\d", number):
                phones.append({"number": number, "label": _label(about)})
        elif key == "EMAIL" and len(emails) < 4:
            email = _tidy(_plain(value), 120)
            if "@" in email:
                emails.append(email)
        elif key == "ADR" and not address:
            street, city, region, code, country = ([*_parts(value), "", "", "", "", "", "", ""])[2:7]
            town = ", ".join(part for part in (city.strip(), " ".join((region.strip(), code.strip())).strip()) if part)
            lines = [street.strip().replace("\n", ", "), town, country.strip()]
            address = _tidy(", ".join(part for part in lines if part), 240)
        elif key == "URL" and not url:
            url = _tidy(_plain(value), 600)
        elif key == "GEO" and point is None:
            lat, _, lng = _plain(value).removeprefix("geo:").replace(";", ",").partition(",")
            point = _point(lat, lng.split(",")[0])
        elif key == "NOTE" and not note:
            note = _tidy(_plain(value), 500)
    more = len(cards) - 1
    place = place_of(url) if url and place_of is not None else None
    if place is not None and place.get("lat") is not None:
        point = point or (float(place["lat"]), float(place["lng"]))
    if not phones and not emails and (point is not None or place is not None):
        found = dict(place or {})
        return {
            "is": "place",
            "name": name or str(found.get("name") or ""),
            "address": address or str(found.get("address") or ""),
            "lat": None if point is None else point[0],
            "lng": None if point is None else point[1],
            "url": url,
            "more": more,
        }
    if not (name or org or phones or emails):
        return None
    return {
        "is": "contact",
        "name": name or org,
        "org": org if name else "",
        "phones": phones,
        "emails": emails,
        "address": address,
        "url": url if url.lower().startswith(("https://", "http://")) else "",
        "note": note,
        "more": more,
    }


def read_place(
    data: bytes, *, place_of: Callable[[str], Mapping[str, Any] | None] | None = None
) -> tuple[float, float] | None:
    """Where the place a card names is on the earth, where the card is a place and says so."""
    card = read_card(data, place_of=place_of)
    if card is None or card.get("is") != "place" or card.get("lat") is None:
        return None
    return float(card["lat"]), float(card["lng"])


def _when(value: str, about: Mapping[str, str], here: tzinfo) -> tuple[int, bool] | None:
    """When an invitation says: the moment in ms, and whether it names a day alone. A time with no zone is
    the restaurant's own."""
    stamp = value.strip()
    try:
        if re.fullmatch(r"\d{8}", stamp):
            day = datetime.strptime(stamp, "%Y%m%d").replace(tzinfo=here)
            return int(day.timestamp() * 1000), True
        zulu = stamp.endswith("Z")
        at = datetime.strptime(stamp.removesuffix("Z"), "%Y%m%dT%H%M%S")
    except ValueError:
        return None
    zone: tzinfo = UTC if zulu else here
    named = about.get("TZID", "")
    if named and not zulu:
        try:
            zone = ZoneInfo(named)
        except (KeyError, ValueError, OSError):
            zone = here
    return int(at.replace(tzinfo=zone).timestamp() * 1000), False


def read_invite(data: bytes, *, here: tzinfo = UTC) -> dict[str, Any] | None:
    """An invitation (iCalendar), as a screen shows it: `{"is": "invite", title, starts_ms, ends_ms,
    all_day, where, about}`, from the first event in it. `here` is the restaurant's zone, for a time that
    names none. None for what holds no event."""
    text = _letters(data[:200_000])
    inside = False
    seen: dict[str, tuple[dict[str, str], str]] = {}
    for key, about, value in _lines(text):
        if key == "BEGIN" and value.strip().upper() == "VEVENT":
            inside = True
        elif key == "END" and value.strip().upper() == "VEVENT":
            break
        elif inside and key not in seen:
            seen[key] = (about, value)
    if not inside:
        return None
    starts = _when(seen["DTSTART"][1], seen["DTSTART"][0], here) if "DTSTART" in seen else None
    ends = _when(seen["DTEND"][1], seen["DTEND"][0], here) if "DTEND" in seen else None

    def said(key: str, most: int) -> str:
        return _tidy(_plain(seen[key][1]), most) if key in seen else ""

    return {
        "is": "invite",
        "title": said("SUMMARY", 200),
        "starts_ms": None if starts is None else starts[0],
        "ends_ms": None if ends is None else ends[0],
        "all_day": bool(starts and starts[1]),
        "where": said("LOCATION", 240),
        "about": said("DESCRIPTION", 500),
    }


def read_words(data: bytes) -> dict[str, Any]:
    """A text file's words, the first `WORDS_MOST` letters of them: `{"is": "words", words, more}`."""
    text = _letters(data[: WORDS_MOST * 4 + 4])
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    tidy = "\n".join("".join(ch if ch.isprintable() or ch == "\t" else " " for ch in line).rstrip() for line in lines)
    tidy = re.sub(r"\n{3,}", "\n\n", tidy).strip()
    return {"is": "words", "words": tidy[:WORDS_MOST], "more": len(tidy) > WORDS_MOST or len(data) > WORDS_MOST * 4 + 4}


class Turns:
    """One at a time under each name: two screens that open the same voice clip in the same moment make it
    playable once, and the second is handed what the first made."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._held: dict[str, list[Any]] = {}

    @contextmanager
    def of(self, name: str) -> Iterator[None]:
        with self._lock:
            held = self._held.setdefault(name, [threading.Lock(), 0])
            held[1] += 1
        try:
            with held[0]:
                yield
        finally:
            with self._lock:
                held[1] -= 1
                if held[1] == 0:
                    self._held.pop(name, None)


def describe(
    kind: str,
    data: bytes,
    tools: Tools,
    *,
    place_of: Callable[[str], Mapping[str, Any] | None] | None = None,
    here: tzinfo = UTC,
) -> dict[str, Any]:
    """What one file of a text is, read: what a screen needs to show it. `{"is": "sound" | "video",
    seconds}`, a contact or a place (`read_card`), an invitation (`read_invite`), words (`read_words`),
    `{"is": "pages", pages, more}` for a PDF, a spreadsheet's cells (`{"is": "sheet", sheets}`) and a
    document's or a presentation's words (`pos.text_docs`), and `{"is": "file"}` for whatever the hub cannot
    read: that is named on the screen and not opened (`"of": "old"` says it is an Office file from before
    2007, or one with a password on it). `NoTool` on a machine without the program for it."""
    nothing = {"is": FILE}
    if kind in (SHEET, DOC, SLIDES, FILE):
        # Read by what the file is, not by what it was called: a phone company calls half of what it
        # carries "some bytes". A PDF or a card that came under another name is read as what it is.
        if data.startswith(b"%PDF-"):
            kind = PAGES
        elif data[:200].lstrip(b"\xef\xbb\xbf \r\n\t").upper().startswith(b"BEGIN:VCARD"):
            kind = CARD
        else:
            found = text_docs.read(data)
            if found is None and kind == SHEET:
                found = text_docs.read_table(data)  # called a spreadsheet and no workbook: a CSV
            return found or nothing
    if kind in (SOUND, VIDEO):
        seen = tools.look(data)
        if seen is None:
            return nothing
        return {"is": VIDEO if seen["video"] else SOUND, "seconds": seen["seconds"]}
    if kind == CARD:
        return read_card(data, place_of=place_of) or nothing
    if kind == INVITE:
        return read_invite(data, here=here) or nothing
    if kind == WORDS:
        return read_words(data)
    if kind == PAGES:
        count = tools.pages(data)
        if not count:
            return nothing
        return {"is": PAGES, "pages": min(count, PAGES_MOST), "more": max(0, count - PAGES_MOST)}
    return nothing


__all__ = [
    "CARD",
    "DOC",
    "FILE",
    "Busy",
    "INVITE",
    "PAGES",
    "PAGES_MOST",
    "PICTURE",
    "PICTURES",
    "SHEET",
    "SLIDES",
    "SOUND",
    "VIDEO",
    "WORDS",
    "NoTool",
    "Tools",
    "Turns",
    "describe",
    "form_of",
    "kind_of",
    "read_card",
    "read_invite",
    "read_place",
    "read_words",
]
