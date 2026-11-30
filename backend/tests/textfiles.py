"""Files as a phone attaches them to a text, made up for the tests of `pos.text_media`: small enough to be
made in a moment, real enough that the programs which read them (ffmpeg, pdftoppm) do. Nothing here is
anybody's recording."""

from __future__ import annotations

import io
import math
import shutil
import struct
import subprocess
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
    """A PDF of blank pages, each a different grey."""
    sheets = [Image.new("RGB", (425, 550), (255 - 40 * n,) * 3) for n in range(pages)]
    out = io.BytesIO()
    sheets[0].save(out, "PDF", save_all=True, append_images=sheets[1:])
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
