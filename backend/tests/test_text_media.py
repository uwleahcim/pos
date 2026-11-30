"""What a text carries besides its words (`pos.text_media`, docs/text-inbox.md): each file is sorted by what
it is, a sound and a video are made into what every device plays, a contact card, a place, an invitation and
a PDF are read, and a file made to break the programs that read it is not handed to them as anything but
what it is. The files are made up here (`tests/textfiles.py`); the programs are the real ones."""

from __future__ import annotations

import io
import os
import subprocess
import threading
from datetime import UTC, datetime
from typing import Any
from zoneinfo import ZoneInfo

import pytest
from PIL import Image

from pos.text_links import place_of
from pos.text_media import (
    PAGES_MOST,
    Busy,
    NoTool,
    Tools,
    Turns,
    describe,
    form_of,
    kind_of,
    read_card,
    read_invite,
    read_place,
    read_words,
)

from .textfiles import CONTACT, INVITE, OLD_CONTACT, PLACE, TOOLS, amr, clip, needs_tools, pdf, wav


def test_in_ci_the_programs_are_there():
    """A test that is skipped in CI for a program the workflow left out would test nothing."""
    if os.environ.get("CI"):
        assert TOOLS, "ffmpeg and poppler-utils must be installed in CI (.github/workflows/ci.yml)"


@pytest.mark.parametrize(
    ("said", "kind"),
    [
        ("image/jpeg", "picture"),
        ("IMAGE/HEIC", "picture"),
        ("image/tiff", "file"),  # no screen shows it: named, not opened
        ("audio/amr", "sound"),
        ("audio/mp4; codecs=mp4a", "sound"),
        ("application/ogg", "sound"),
        ("video/3gpp", "video"),
        ("video/quicktime", "video"),
        ("text/x-vcard", "card"),
        ("text/vcard", "card"),
        ("text/calendar", "invite"),
        ("application/pdf", "pages"),
        ("text/plain", "words"),
        ("application/zip", "file"),
        ("", "file"),
        (None, "file"),
    ],
)
def test_a_file_is_sorted_by_what_twilio_says_it_is(said, kind):
    assert kind_of(said) == kind


@pytest.mark.parametrize(
    ("head", "form"),
    [
        (b"#!AMR\n\x04", "amr"),
        (b"#!AMR-WB\n\x04", "amr"),
        (b"\x00\x00\x00\x18ftyp3gp4", "mov"),
        (b"\x00\x00\x00\x20ftypM4A ", "mov"),
        (b"OggS\x00\x02", "ogg"),
        (b"RIFF\x24\x00\x00\x00WAVEfmt ", "wav"),
        (b"RIFF\x24\x00\x00\x00AVI LIST", "avi"),
        (b"\x1a\x45\xdf\xa3\x01", "matroska"),
        (b"ID3\x04\x00", "mp3"),
        (b"\xff\xfb\x90\x00", "mp3"),
        (b"\xff\xf1\x50\x80", "aac"),
        (b"fLaC\x00", "flac"),
        (b"caff\x00\x01", "caf"),
        (b"#EXTM3U\n#EXTINF:10,\nfile:///etc/passwd\n", None),  # a list of other files to open
        (b"ffconcat version 1.0\nfile /etc/passwd\n", None),
        (b"<svg xmlns='http://www.w3.org/2000/svg'/>", None),
        (b"", None),
    ],
)
def test_which_kind_of_file_it_is_goes_by_how_it_begins(head, form):
    assert form_of(head) == form


# --- the real programs ---------------------------------------------------------------------------------------


@pytest.fixture(scope="module")
def made(tmp_path_factory) -> dict[str, bytes]:
    """Sounds and videos as phones send them, made once for this file."""
    folder = tmp_path_factory.mktemp("clips")
    return {
        "ogg": clip(folder, "a.ogg", "-c:a", "libvorbis"),
        "m4a": clip(folder, "a.m4a", "-c:a", "aac"),
        "mp3": clip(folder, "a.mp3", "-c:a", "libmp3lame"),
        "voice.3gp": clip(folder, "voice.3gp", "-c:a", "aac", "-ar", "8000"),
        "3gp": clip(folder, "v.3gp", "-c:v", "h263", "-c:a", "aac", "-ar", "8000"),
        "mov": clip(folder, "wide.mov", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac"),
    }


def is_mp3(data: bytes | None) -> bool:
    return data is not None and (data[:3] == b"ID3" or (data[0] == 0xFF and data[1] & 0xE0 == 0xE0))


def probe(data: bytes, tmp_path) -> list[tuple[str, ...]]:
    """The streams of a file the hub made, as ffprobe reads them: (kind, codec, width)."""
    path = tmp_path / "made"
    path.write_bytes(data)
    asked = ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,codec_name,width", "-of", "csv=p=0"]
    out = subprocess.run([*asked, str(path)], capture_output=True, text=True, check=True, timeout=30).stdout
    return sorted(tuple(line.split(",")) for line in out.split())


@needs_tools
def test_a_voice_clip_from_an_android_phone_becomes_an_mp3():
    tools = Tools()
    clip_ = amr()
    assert tools.look(clip_) == {"video": False, "sound": True, "seconds": 1.0}
    assert is_mp3(tools.sound(clip_))
    assert tools.video(clip_) is None and tools.still(clip_) is None, "a sound has no moving pictures"


@needs_tools
@pytest.mark.parametrize("name", ["ogg", "m4a", "mp3", "wav"])
def test_every_sound_a_phone_sends_becomes_an_mp3(made, name, tmp_path):
    data = wav() if name == "wav" else made[name]
    out = Tools().sound(data)
    assert is_mp3(out)
    assert out != data, "an MP3 is made anew too: what a screen is handed is the hub's own making"
    assert [stream[:2] for stream in probe(out, tmp_path)] == [("mp3", "audio")]


@needs_tools
def test_a_voice_clip_that_comes_called_a_video_is_a_sound(made):
    tools = Tools()
    assert tools.look(made["voice.3gp"]) == {"video": False, "sound": True, "seconds": 1.0}
    assert describe("video", made["voice.3gp"], tools) == {"is": "sound", "seconds": 1.0}
    assert is_mp3(tools.sound(made["voice.3gp"]))
    assert tools.video(made["voice.3gp"]) is None


@needs_tools
def test_a_video_becomes_an_mp4_every_device_plays_with_a_still_of_it(made, tmp_path):
    tools = Tools()
    assert tools.look(made["3gp"]) == {"video": True, "sound": True, "seconds": 1.0}
    assert describe("video", made["3gp"], tools) == {"is": "video", "seconds": 1.0}
    out = tools.video(made["3gp"])
    assert out is not None and out[4:8] == b"ftyp"
    assert probe(out, tmp_path) == [("aac", "audio"), ("h264", "video", "176")]
    still = tools.still(made["3gp"])
    assert still is not None and still[:3] == b"\xff\xd8\xff"
    assert Image.open(io.BytesIO(still)).size == (176, 144)
    assert is_mp3(tools.sound(made["3gp"])), "the sound of a video can be had alone"


@needs_tools
def test_a_wide_video_is_made_no_wider_than_a_counter_screen_needs(made, tmp_path):
    tools = Tools()
    out = tools.video(made["mov"])
    assert out is not None
    assert ("h264", "video", "960") in probe(out, tmp_path)
    still = tools.still(made["mov"])
    assert still is not None and Image.open(io.BytesIO(still)).size == (640, 360)


@needs_tools
def test_a_file_that_is_not_what_it_is_called_is_not_read():
    tools = Tools()
    playlist = b"#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:0\n#EXTINF:10.0,\nfile:///etc/passwd\n#EXT-X-ENDLIST\n"
    broken = b"\x00\x00\x00\x18ftypmp42" + b"\x00" * 200
    for data in (playlist, broken, b"", b"BEGIN:VCARD"):
        assert tools.sound(data) is None
        assert tools.video(data) is None
        assert tools.still(data) is None
        assert tools.look(data) is None
        assert describe("video", data, tools) == {"is": "file"}


@needs_tools
def test_a_pdf_is_shown_as_its_pages():
    tools = Tools()
    data = pdf(2)
    assert tools.pages(data) == 2
    assert describe("pages", data, tools) == {"is": "pages", "pages": 2, "more": 0}
    first, second = tools.page(data, 1), tools.page(data, 2)
    assert first is not None and second is not None and first != second
    shown = Image.open(io.BytesIO(second))
    assert shown.format == "JPEG" and max(shown.size) == 1500
    assert tools.page(data, 3) is None, "there is no third page"
    assert tools.page(data, 0) is None and tools.page(data, PAGES_MOST + 1) is None
    assert tools.pages(b"not a pdf") is None and tools.page(b"not a pdf", 1) is None
    assert describe("pages", b"%PDF-1.4 and nothing more", tools) == {"is": "file"}


@needs_tools
def test_a_long_pdf_shows_its_first_pages_and_says_how_many_more():
    assert describe("pages", pdf(PAGES_MOST + 2), Tools()) == {"is": "pages", "pages": PAGES_MOST, "more": 2}


# --- how a stranger's file is handed to a program ----------------------------------------------------------------


class Ran:
    """Stands in for the machine: which programs it has, and what running one does."""

    def __init__(self, *programs: str, does: Any = None) -> None:
        self.programs = set(programs)
        self.does = does
        self.commands: list[list[str]] = []
        self.folders: list[str] = []
        self.kept: list[dict[str, Any]] = []

    def which(self, program: str) -> str | None:
        return f"/usr/bin/{program}" if program in self.programs else None

    def run(self, command: list[str], **how: Any) -> Any:
        self.commands.append(list(command))
        self.folders.append(how["cwd"])
        self.kept.append(how)
        assert os.path.isfile(os.path.join(how["cwd"], "in")), "the file is in the program's own folder"
        if self.does is not None:
            return self.does(command, how)
        return subprocess.CompletedProcess(command, 0, b"", b"")


def test_a_program_reads_a_stranger_s_file_as_one_kind_and_opens_nothing_else():
    def writes(command: list[str], how: dict[str, Any]) -> Any:
        with open(os.path.join(how["cwd"], "out"), "wb") as file:
            file.write(b"ID3 made")
        return subprocess.CompletedProcess(command, 0, b"", b"")

    machine = Ran("ffmpeg", "prlimit", does=writes)
    tools = Tools(which=machine.which, run=machine.run)
    assert tools.sound(amr()) == b"ID3 made"
    (command,) = machine.commands
    assert command[0] == "/usr/bin/prlimit" and command[command.index("--") + 1] == "/usr/bin/ffmpeg"
    assert any(arg.startswith("--as=") for arg in command) and any(arg.startswith("--fsize=") for arg in command)
    at = command.index("-i")
    assert command[at + 1] == "in", "it reads the file in its folder, by no name of the stranger's"
    assert command[at - 2 : at] == ["-f", "amr"], "read as the one kind the file begins as"
    assert command[command.index("-protocol_whitelist") + 1] == "file", "it may open files, never an address"
    assert command.index("-protocol_whitelist") < at and "-nostdin" in command
    how = machine.kept[0]
    assert how["timeout"] > 0 and how["stdin"] == subprocess.DEVNULL
    assert set(how["env"]) == {"PATH", "HOME", "LANG"}, "nothing of the hub's own surroundings goes with it"
    assert not os.path.exists(machine.folders[0]), "the folder is gone afterwards"


def test_without_the_limits_program_the_file_is_read_all_the_same():
    machine = Ran("ffmpeg")
    Tools(which=machine.which, run=machine.run).sound(amr())
    assert machine.commands[0][0] == "/usr/bin/ffmpeg"


def test_a_file_that_takes_too_long_or_makes_nothing_gives_nothing():
    def late(command: list[str], how: dict[str, Any]) -> Any:
        raise subprocess.TimeoutExpired(command, how["timeout"])

    machine = Ran("ffmpeg", does=late)
    assert Tools(which=machine.which, run=machine.run).sound(amr()) is None
    assert not os.path.exists(machine.folders[0])
    nothing = Ran("ffmpeg")  # runs and writes no file
    assert Tools(which=nothing.which, run=nothing.run).sound(amr()) is None


def test_a_file_that_is_no_sound_is_handed_to_no_program():
    machine = Ran("ffmpeg", "ffprobe", "pdftoppm", "pdfinfo")
    tools = Tools(which=machine.which, run=machine.run)
    playlist = b"#EXTM3U\nfile:///etc/passwd\n"
    assert tools.sound(playlist) is None and tools.video(playlist) is None and tools.look(playlist) is None
    assert tools.pages(playlist) is None and tools.page(playlist, 1) is None
    assert tools.video(amr()) is None, "a voice clip is not read as a video"
    assert machine.commands == []


def test_a_machine_without_the_programs_says_so():
    tools = Tools(which=lambda _program: None)
    assert tools.about() == {"sound": False, "video": False, "pages": False}
    with pytest.raises(NoTool):
        tools.sound(amr())
    with pytest.raises(NoTool):
        tools.pages(pdf(1))
    with pytest.raises(NoTool):
        describe("sound", amr(), tools)


def test_a_file_waits_its_turn_and_not_for_ever():
    tools: Tools

    def again(command: list[str], how: dict[str, Any]) -> Any:
        with pytest.raises(Busy):
            tools.sound(amr())  # a second file while the only turn is taken
        return subprocess.CompletedProcess(command, 0, b"", b"")

    machine = Ran("ffmpeg", does=again)
    tools = Tools(which=machine.which, run=machine.run, at_once=1, wait=0.0)
    tools.sound(amr())
    assert len(machine.commands) == 1
    tools.sound(amr())  # the turn was given back
    assert len(machine.commands) == 2


def test_two_screens_that_open_the_same_file_have_it_made_once():
    turns = Turns()
    inside = threading.Event()
    go_on = threading.Event()
    order: list[str] = []

    def first() -> None:
        with turns.of("clip"):
            order.append("first in")
            inside.set()
            go_on.wait(10)
            order.append("first out")

    def second() -> None:
        inside.wait(10)
        with turns.of("clip"):
            order.append("second in")

    def other() -> None:
        inside.wait(10)
        with turns.of("another clip"):
            order.append("other")
        go_on.set()

    threads = [threading.Thread(target=target) for target in (first, second, other)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(20)
    assert order.index("other") < order.index("first out"), "another file does not wait for this one"
    assert order.index("first out") < order.index("second in")
    assert turns._held == {}, "nothing is kept of a name nobody waits under"


# --- what the hub reads itself --------------------------------------------------------------------------------


def test_a_contact_card_is_read():
    assert read_card(CONTACT) == {
        "is": "contact",
        "name": "Dana Lee",
        "org": "Lee Catering Events",
        "phones": [{"number": "+1 (781) 555-0177", "label": "mobile"}, {"number": "781-555-0188", "label": "work"}],
        "emails": ["dana@example.com"],
        "address": "12 Main St, Suite 4, Winchester, MA 01890, United States",
        "url": "",
        "note": "Call before 3 pm",
        "more": 0,
    }


def test_an_older_phone_s_card_with_a_packed_name_is_read():
    card = read_card(OLD_CONTACT)
    assert card is not None
    assert (card["name"], card["phones"]) == ("李小龙", [{"number": "7815550142", "label": "mobile"}])


def test_a_place_an_iphone_shares_is_a_card_with_a_map_link_and_nobody_s_number():
    assert read_card(PLACE, place_of=place_of) == {
        "is": "place",
        "name": "Current Location",
        "address": "",
        "lat": 42.4525,
        "lng": -71.137,
        "url": "https://maps.apple.com/?ll=42.452500,-71.137000&q=42.452500,-71.137000",
        "more": 0,
    }
    assert read_place(PLACE, place_of=place_of) == (42.4525, -71.137)
    assert read_place(CONTACT, place_of=place_of) is None
    geo = b"BEGIN:VCARD\nFN:The dock\nGEO:geo:42.36,-71.05\nEND:VCARD\n"
    assert read_place(geo) == (42.36, -71.05), "a card can say where it is without a link"
    # without anybody to read the link, the card is still a card and says nothing of a place
    assert read_card(PLACE) == {
        "is": "contact",
        "name": "Current Location",
        "org": "",
        "phones": [],
        "emails": [],
        "address": "",
        "url": "https://maps.apple.com/?ll=42.452500,-71.137000&q=42.452500,-71.137000",
        "note": "",
        "more": 0,
    }


def test_what_is_no_card_is_none_and_a_file_of_several_says_how_many_more():
    assert read_card(b"") is None
    assert read_card(b"hello") is None
    assert read_card(b"BEGIN:VCARD\nVERSION:3.0\nEND:VCARD\n") is None, "a card that names nobody"
    two = CONTACT + OLD_CONTACT
    card = read_card(two)
    assert card is not None and (card["name"], card["more"]) == ("Dana Lee", 1)
    script = b"BEGIN:VCARD\nFN:Pat\x00\x07 <b>bold</b>\nTEL:javascript:alert(1)\nURL:javascript:alert(1)\nEND:VCARD\n"
    card = read_card(script)
    assert card is not None
    assert card["name"] == "Pat <b>bold</b>", "words are words: nothing in a card is anything else"
    assert card["url"] == "" and card["phones"] == [{"number": "javascript:alert(1)", "label": ""}]


def test_an_invitation_is_read_with_its_time_in_the_zone_it_names():
    boston = ZoneInfo("America/New_York")
    assert read_invite(INVITE, here=boston) == {
        "is": "invite",
        "title": "Rehearsal dinner, 40 guests",
        "starts_ms": int(datetime(2027, 6, 12, 23, 0, tzinfo=UTC).timestamp() * 1000),  # six in Chicago
        "ends_ms": int(datetime(2027, 6, 13, 2, 0, tzinfo=UTC).timestamp() * 1000),
        "all_day": False,
        "where": "China Sky, Winchester",
        "about": "Private room. Two vegetarians.",
    }


def test_an_invitation_s_time_without_a_zone_is_the_restaurant_s_own():
    boston = ZoneInfo("America/New_York")

    def event(*lines: str) -> bytes:
        return ("BEGIN:VCALENDAR\nBEGIN:VEVENT\n" + "\n".join(lines) + "\nEND:VEVENT\nEND:VCALENDAR\n").encode()

    noon = int(datetime(2027, 6, 12, 12, 0, tzinfo=boston).timestamp() * 1000)
    assert read_invite(event("SUMMARY:Lunch", "DTSTART:20270612T120000"), here=boston)["starts_ms"] == noon
    assert read_invite(event("DTSTART:20270612T160000Z"), here=boston)["starts_ms"] == noon
    day = read_invite(event("SUMMARY:Banquet", "DTSTART;VALUE=DATE:20270612"), here=boston)
    assert day["all_day"] is True
    assert day["starts_ms"] == int(datetime(2027, 6, 12, tzinfo=boston).timestamp() * 1000)
    unknown = read_invite(event("DTSTART;TZID=Mars/Olympus:20270612T120000"), here=boston)
    assert unknown["starts_ms"] == noon, "a zone nobody knows is read as the restaurant's"
    assert read_invite(event("DTSTART:whenever"), here=boston)["starts_ms"] is None
    assert read_invite(b"BEGIN:VCALENDAR\nEND:VCALENDAR\n") is None, "an invitation to nothing"


def test_a_text_file_s_words_are_shown_and_no_more_than_a_screenful():
    assert read_words(b"\xef\xbb\xbfTwo trays of lo mein\r\n\r\n\r\n\r\nand rice\x07\n") == {
        "is": "words",
        "words": "Two trays of lo mein\n\nand rice",
        "more": False,
    }
    long = read_words(b"a" * 9000)
    assert len(long["words"]) == 4000 and long["more"] is True
    assert read_words("déjà vu".encode("latin-1"))["words"] == "déjà vu"
    assert read_words("点心".encode("utf-16"))["words"] == "点心"


def test_each_kind_is_read_by_its_own_reader():
    tools = Tools(which=lambda _program: None)  # none of these needs a program
    assert describe("card", CONTACT, tools)["is"] == "contact"
    assert describe("card", PLACE, tools, place_of=place_of)["is"] == "place"
    assert describe("card", b"nothing", tools) == {"is": "file"}
    assert describe("invite", INVITE, tools)["is"] == "invite"
    assert describe("invite", b"nothing", tools) == {"is": "file"}
    assert describe("words", b"hello", tools) == {"is": "words", "words": "hello", "more": False}
    assert describe("file", b"PK\x03\x04", tools) == {"is": "file"}
    assert describe("picture", b"\xff\xd8\xff", tools) == {"is": "file"}, "a picture is shown as it is"
