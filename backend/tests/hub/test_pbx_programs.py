"""The two programs the hub puts on the PBX (infra/hub/pbx), run here as the PBX runs them, with programs of
the test's own in the place of sox, lame, ffmpeg and logger: what they are asked, and what they leave behind."""

from __future__ import annotations

import os
import shutil
import subprocess
import time
from pathlib import Path

import pytest

from .rig import HUB, mode

PBX = HUB / "pbx"
SH = shutil.which("sh") or "/bin/sh"
BASICS = ("cat", "wc", "rm", "mv", "mktemp", "find", "date", "id", "realpath", "stat", "dirname", "tail", "tr", "cut")
DAY = 86400


def the_real(name: str) -> str:
    """The system's own program of that name (a wrapper earlier on PATH would look for it on a PATH of ours)."""
    for folder in ("/usr/bin", "/bin"):
        if os.access(f"{folder}/{name}", os.X_OK):
            return f"{folder}/{name}"
    return shutil.which(name) or name


class Box:
    """A PBX as far as the two programs see one: the recordings folder, a /tmp, and a PATH of its own."""

    def __init__(self, tmp: Path) -> None:
        self.folder = tmp / "monitor"
        self.tmp = tmp / "tmp"
        self.bin = tmp / "bin"
        self.said = tmp / "said"
        for folder in (self.folder, self.tmp, self.bin):
            folder.mkdir()
        self.tmp.chmod(0o1777)  # as /tmp is: everybody's
        for name in BASICS:
            (self.bin / name).symlink_to(the_real(name))
        self.tool("logger", f'echo "$*" >> "{self.said}"')

    def tool(self, name: str, body: str) -> None:
        """A program of the test's own under that name: a line or two of shell."""
        path = self.bin / name
        path.write_text(f"#!{SH}\n{body}\n")
        path.chmod(0o755)

    def env(self) -> dict[str, str]:
        return {
            "PATH": str(self.bin),
            "TMPDIR": str(self.tmp),
            "POS_RECORDINGS_DIR": str(self.folder),
            "POS_RECORDINGS_KEEP_ROOT": "1",
        }

    def ask(self, request: str, **env: str) -> subprocess.CompletedProcess:
        """pos-recordings, as sshd runs it for the hub's key."""
        return subprocess.run(
            [SH, str(PBX / "pos-recordings")],
            env={**self.env(), "SSH_ORIGINAL_COMMAND": request, **env},
            capture_output=True,
            timeout=60,
            check=False,
        )

    def stereo(self, legs: str) -> subprocess.CompletedProcess:
        """pos-stereo, as Asterisk runs it when a recording ends."""
        return subprocess.run(
            [SH, str(PBX / "pos-stereo"), legs],
            env=self.env(),
            capture_output=True,
            timeout=60,
            check=False,
            start_new_session=True,  # a group of its own, as under Asterisk: one test stops the whole of it
        )

    def put(self, path: str, content: bytes = b"RIFF", *, days_old: float = 0) -> Path:
        file = self.folder / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(content)
        when = time.time() - days_old * DAY
        os.utime(file, (when, when))
        return file

    def logged(self) -> list[str]:
        return self.said.read_text().splitlines() if self.said.exists() else []


@pytest.fixture
def box(tmp_path) -> Box:
    return Box(tmp_path)


# --- pos-recordings: one recording as an MP3 ------------------------------------------------------------------


def with_sox(box: Box, *, sox: str = ': > "$last"') -> Path:
    """sox and lame of the test's own. sox writes down where it was told to put the sound, and how open the
    folder around it is to the PBX's other users."""
    seen = box.bin.parent / "seen"
    box.tool("sox", f'for last; do :; done\necho "$(stat -c %a "$(dirname "$last")") $last" > "{seen}"\n{sox}')
    box.tool("soxi", "echo 1")
    box.tool("lame", "echo an-mp3")
    return seen


def test_a_recording_on_its_way_out_is_never_where_the_pbxs_other_users_can_read_it(box):
    """Before, the call was unpacked into /tmp/pos-recording.XXXXXX.wav, a file beside the private one mktemp
    had made: written by sox as anybody's to read, in everybody's folder, for as long as the MP3 took."""
    seen = with_sox(box)
    box.put("2026/11/26/a.WAV")
    done = box.ask("get 2026/11/26/a.WAV")
    assert done.returncode == 0 and done.stdout == b"an-mp3\n", done.stderr
    around, where = seen.read_text().split()
    assert around == "700"  # a folder of the program's own, closed to everybody else
    assert Path(where).parent.parent == box.tmp and Path(where).parent != box.tmp


def test_nothing_is_left_in_tmp_when_the_mp3_is_out(box):
    with_sox(box)
    box.put("a.WAV")
    assert box.ask("get a.WAV").returncode == 0
    assert list(box.tmp.iterdir()) == []


def test_nothing_is_left_in_tmp_when_the_recording_could_not_be_read(box):
    with_sox(box, sox=': > "$last"; exit 1')
    box.put("a.WAV")
    assert box.ask("get a.WAV").returncode == 5  # no ffmpeg on this PBX either
    assert list(box.tmp.iterdir()) == []


def test_the_program_is_the_second_version(box):
    """The hub's status compares this with what the PBX answers, and says to link again when the PBX's is older."""
    assert box.ask("about").stdout.splitlines()[0] == b"pos-recordings 2"


# --- pos-recordings: the list ----------------------------------------------------------------------------------


def listed(box: Box, request: str = "list 0", **env: str) -> set[str]:
    done = box.ask(request, **env)
    assert done.returncode == 0, done.stderr
    return {line.split(" ", 2)[2] for line in done.stdout.decode().splitlines()}


def test_the_list_goes_no_deeper_than_freepbx_puts_a_recording(box):
    """A year, a month, a day, the file. Before, the whole tree under the folder was walked, however deep
    somebody (or a link farm) had made it."""
    box.put("flat.WAV")
    box.put("2026/11/26/a.WAV")
    box.put("2026/11/26/deeper/b.WAV")
    box.put("a/b/c/d/e/f.WAV")
    assert listed(box) == {"flat.WAV", "2026/11/26/a.WAV"}


def test_the_list_goes_no_further_back_than_the_hub_ever_asks(box):
    """The hub's first look asks for 90 days. Before, `list 0` (or a key that was taken) got every call the
    PBX ever recorded, by name: who called, and when."""
    box.put("2026/new.WAV", days_old=50)
    box.put("2025/old.WAV", days_old=200)
    assert listed(box) == {"2026/new.WAV"}
    assert listed(box, POS_RECORDINGS_DAYS="365") == {"2026/new.WAV", "2025/old.WAV"}
    assert listed(box, POS_RECORDINGS_DAYS="many") == {"2026/new.WAV"}  # what is no number is the 100 days


def test_days_written_with_a_zero_in_front_are_the_days_they_say(box):
    """In a sum, sh reads a number that starts with 0 as an octal one: 0100 was 64 days, and at 090, which is
    no octal number at all, the program stopped: the list came back empty, with an error only sshd saw."""
    box.put("2026/new.WAV", days_old=50)
    box.put("2026/older.WAV", days_old=80)
    box.put("2025/old.WAV", days_old=200)
    assert listed(box, POS_RECORDINGS_DAYS="0100") == {"2026/new.WAV", "2026/older.WAV"}
    assert listed(box, POS_RECORDINGS_DAYS="090") == {"2026/new.WAV", "2026/older.WAV"}
    assert listed(box, POS_RECORDINGS_DAYS="008") == set()
    assert listed(box, POS_RECORDINGS_DAYS="0") == listed(box, POS_RECORDINGS_DAYS="000") == set()


def test_what_the_hub_asks_since_still_holds_inside_that(box):
    box.put("a.WAV", days_old=10)
    box.put("b.WAV", days_old=2)
    assert listed(box, f"list {int(time.time()) - 5 * DAY}") == {"b.WAV"}


def test_a_time_no_clock_ever_shows_is_refused(box):
    done = box.ask("list 99999999999999999999")
    assert done.returncode == 2 and b"refused" in done.stderr


# --- pos-stereo ------------------------------------------------------------------------------------------------

LEGS = "2026/11/26/pos-1795735800.101"


def two_sides(box: Box) -> None:
    box.put(f"{LEGS}-in.wav", bytes(32000))
    box.put(f"{LEGS}-out.wav", bytes(16000))


def left(box: Box) -> set[str]:
    return {file.name for file in (box.folder / LEGS).parent.iterdir()}


def test_a_stereo_step_that_is_stopped_leaves_no_half_made_file(box):
    """Asterisk going down, or the PBX, stops the step in the middle. Before, the unpacked sound (ten times an
    MP3's size) and the half-written MP3 stayed in the recordings folder for good."""
    two_sides(box)
    box.tool("sox", 'for last; do :; done\necho sound > "$last"\necho half > "${last%.wav}"\nkill -TERM 0')
    box.tool("lame", "exit 0")
    box.stereo(LEGS)
    assert left(box) == {"pos-1795735800.101-in.wav", "pos-1795735800.101-out.wav"}  # both sides, nothing else


def test_two_sides_that_cannot_be_put_together_are_kept_and_the_log_says_why(box):
    """Before, the step said nothing to anybody, whatever went wrong: a call simply had no stereo file."""
    two_sides(box)
    box.tool("sox", 'echo "sox FAIL formats: can\'t open input" >&2; exit 2')
    box.tool("lame", "exit 0")
    box.tool("ffmpeg", "echo 'Invalid data found when processing input' >&2; exit 1")
    assert box.stereo(LEGS).returncode == 0  # a call's recording never fails because of this step
    assert left(box) == {"pos-1795735800.101-in.wav", "pos-1795735800.101-out.wav"}
    said = "\n".join(box.logged())
    assert "-t pos-stereo" in said and LEGS in said
    assert "can't open input" in said and "Invalid data found" in said


def test_a_pbx_with_nothing_to_put_them_together_with_says_so(box):
    two_sides(box)
    assert box.stereo(LEGS).returncode == 0
    assert "neither sox with lame nor ffmpeg" in "\n".join(box.logged())


def test_a_path_that_is_no_calls_is_logged_and_not_touched(box):
    for bad in ("../x", "/etc/x", "-x", "a b"):
        assert box.stereo(bad).returncode == 0
    assert len(box.logged()) == 4 and all("not a call" in line for line in box.logged())


def test_a_call_put_together_says_nothing(box):
    two_sides(box)
    box.tool("sox", 'for last; do :; done\necho sound > "$last"')
    box.tool("lame", 'for last; do :; done\necho an-mp3 > "$last"')
    assert box.stereo(LEGS).returncode == 0
    assert left(box) == {"pos-1795735800.101.mp3"}
    assert box.logged() == []


def test_the_programs_are_the_pbxs_to_run(box):
    assert mode(PBX / "pos-recordings") == "0o755" and mode(PBX / "pos-stereo") == "0o755"
