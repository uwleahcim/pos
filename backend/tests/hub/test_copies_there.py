"""`pos-copies` (infra/hub/copies): the program that takes a hub's copies in on a Mac in the office. sshd runs it for
the hub's key, whatever that key asks for, so it is run here as sshd runs it: `for` and the hub's name after it, the
request in SSH_ORIGINAL_COMMAND. A person runs it with the request after it. It is plain sh, for a Mac has other
programs than Linux: it is run in every sh there is here."""

from __future__ import annotations

import datetime
import hashlib
import os
import shutil
import signal
import subprocess
import time
from pathlib import Path

import pytest

from .rig import HUB, mode

PROGRAM = HUB / "copies" / "pos-copies"
SHELLS = {os.path.realpath(found): found for sh in ("sh", "dash", "bash") if (found := shutil.which(sh))}
"""Every sh of this machine, each once: `sh` is a program of its own on a Mac, and another name of dash on Ubuntu."""
USES = ("awk", "cat", "df", "find", "grep", "head", "mkdir", "mktemp", "mv", "rm", "sed", "sort", "tr")
"""The programs it needs, beside `date`, `wc` and what makes a SHA-256. A Mac has every one of them."""
LOCKED = b"age-encryption.org/v1\n" + bytes(range(256)) * 40


class Mac:
    """A Mac on which it is the evening of 27 December 2026."""

    def __init__(self, home: Path, sh: str) -> None:
        self.home, self.sh = home, sh
        self.programs = home / "bin"
        self.programs.mkdir(parents=True)
        self.path = f"{self.programs}{os.pathsep}{os.environ['PATH']}"
        self.answers("date", "20261227")

    def has(self, program: str, script: str) -> None:
        (self.programs / program).write_text(f"#!/bin/sh\n{script}\n")
        (self.programs / program).chmod(0o755)

    def answers(self, program: str, words: str) -> None:
        self.has(program, f"cat << 'WORDS'\n{words}\nWORDS")

    @property
    def folder(self) -> Path:
        return self.home / "POS copies"

    def ask(
        self, request: str, given: bytes = b"", *, hub: str = "pos-hub-mac", **env: str
    ) -> subprocess.CompletedProcess:
        """What the hub's key gets for that."""
        return self.run("for", hub, given=given, SSH_ORIGINAL_COMMAND=request, **env)

    def run(self, *words: str, given: bytes = b"", **env: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [self.sh, str(PROGRAM), *words], env={"HOME": str(self.home), "PATH": self.path, **env},
            cwd=self.home, input=given, capture_output=True, timeout=60, check=False,
        )  # fmt: skip

    def put(self, name: str, given: bytes = LOCKED, **more: str) -> subprocess.CompletedProcess:
        return self.ask(f"put {name} {len(given)} {hashlib.sha256(given).hexdigest()}", given, **more)

    def copies(self) -> list[str]:
        return sorted(file.name for file in self.folder.iterdir() if file.suffix == ".age")


@pytest.fixture(params=SHELLS.values(), ids=lambda sh: Path(sh).name)
def mac(request, tmp_path) -> Mac:
    return Mac(tmp_path / "home", request.param)


def test_a_copy_is_kept_and_given_back(mac):
    name = "pos-hub-mac-20261227-034012.age"
    done = mac.put(name)
    said = f"{name} {len(LOCKED)} {hashlib.sha256(LOCKED).hexdigest()}\n"
    assert done.returncode == 0 and done.stdout.decode() == f"kept {name} {said.split()[2]}\n"
    assert (mac.folder / name).read_bytes() == LOCKED and mode(mac.folder / name) == "0o600"
    assert mode(mac.folder) == "0o700"
    words = (mac.folder / "What is in this folder.txt").read_text()
    assert "They are locked." in words and "the last one of each day" in words
    assert mac.ask("list").stdout.decode() == mac.run("list").stdout.decode() == f"{name} {len(LOCKED)}\n"
    for request in (["get", name], ["get", "newest"], ["get", "newest", "pos-hub-mac"]):
        assert mac.run(*request).stdout == said.encode() + LOCKED


def test_the_hub_s_key_brings_copies_and_takes_none_away(mac):
    """Whoever has the hub has its key: what is on this Mac of the months before is nothing they get by it."""
    name = "pos-hub-mac-20261227-034012.age"
    mac.put(name)
    for request in ("get newest", f"get {name}"):
        done = mac.ask(request)
        assert done.returncode == 2 and done.stdout == b"" and b"refused" in done.stderr
    # and with the program run by hand nobody brings one
    assert mac.run("put", name, "1", "0" * 64, given=b"x").returncode == 2
    assert (mac.folder / name).read_bytes() == LOCKED


def test_what_is_there_is_not_pushed_out_by_what_says_it_is_older(mac):
    """A hub somebody broke into could send rubbish as the last copy of each day there was."""
    for day in ("20261224", "20261225", "20261226"):
        assert mac.put(f"pos-hub-mac-{day}-221500.age").returncode == 0
    for older in ("20261225-235900", "20261226-221459", "20250101-120000"):
        done = mac.put(f"pos-hub-mac-{older}.age", b"rubbish")
        assert done.returncode == 5 and b"there is a newer one here already" in done.stderr
    assert mac.copies() == [f"pos-hub-mac-{day}-221500.age" for day in ("20261224", "20261225", "20261226")]
    # the computer that took the hub's place has a row of its own, however old the copy it was made from
    assert mac.put("pos-hub-mac_2-20261226-101500.age").returncode == 0


@pytest.mark.parametrize(
    ("today", "far", "near"),
    [
        ("20261227", "20261229", "20261228"),
        ("20261231", "20270102", "20270101"),
        ("20270228", "20270302", "20270301"),
        ("20280228", "20280301", "20280229"),
        ("20270807", "20270809", "20270808"),
    ],
)
def test_one_of_a_day_that_is_not_here_yet_is_refused(mac, today, far, near):
    """Kept, it would stand in the way of every copy until that day. (Tomorrow is let in: a hub may keep another
    time zone than the Mac.)"""
    mac.answers("date", today)
    done = mac.put(f"pos-hub-mac-{far}-034012.age")
    assert done.returncode == 5 and b"a day that is not here yet" in done.stderr
    assert not mac.folder.exists() or mac.copies() == []
    assert mac.put(f"pos-hub-mac-{near}-034012.age").returncode == 0


def test_what_did_not_get_there_whole_is_not_kept(mac):
    name, whole = "pos-hub-mac-20261227-034012.age", hashlib.sha256(LOCKED).hexdigest()
    for given in (LOCKED[:-1], LOCKED + b"x", b"", LOCKED[:-1] + b"x"):
        done = mac.ask(f"put {name} {len(LOCKED)} {whole}", given)
        assert done.returncode == 7 and b"did not get here whole" in done.stderr
    assert mac.copies() == [] and not list(mac.folder.glob(".coming*"))


def test_a_sending_that_is_cut_off_leaves_nothing_behind(mac):
    """The hub was switched off, or the Mac went to sleep, in the middle of it."""
    size, whole = len(LOCKED), hashlib.sha256(LOCKED).hexdigest()
    asked = f"put pos-hub-mac-20261227-034012.age {size} {whole}"
    env = {"HOME": str(mac.home), "PATH": mac.path, "SSH_ORIGINAL_COMMAND": asked}
    with subprocess.Popen([mac.sh, str(PROGRAM), "for", "pos-hub-mac"], env=env, stdin=subprocess.PIPE) as sending:
        while not list(mac.folder.glob(".coming.*")):
            time.sleep(0.02)
        sending.send_signal(signal.SIGHUP)  # as sshd does when the connection is gone
    assert sending.returncode == 1 and not list(mac.folder.glob(".coming.*")) and mac.copies() == []


def test_nor_does_one_that_is_cut_off_in_its_first_moment(mac):
    """While the file that it goes into is being made, before the program has its name."""
    mktemp = shutil.which("mktemp")
    mac.has("mktemp", f'{mktemp} "$@"\nwhile [ ! -e "$HOME/gone" ]; do sleep 0.02; done')
    asked = f"put pos-hub-mac-20261227-034012.age {len(LOCKED)} {hashlib.sha256(LOCKED).hexdigest()}"
    env = {"HOME": str(mac.home), "PATH": mac.path, "SSH_ORIGINAL_COMMAND": asked}
    with subprocess.Popen([mac.sh, str(PROGRAM), "for", "pos-hub-mac"], env=env, stdin=subprocess.PIPE) as sending:
        while not list(mac.folder.glob(".coming.*")):
            time.sleep(0.02)
        sending.send_signal(signal.SIGHUP)
        (mac.home / "gone").touch()
    assert sending.returncode == 1 and not list(mac.folder.glob(".coming.*")) and mac.copies() == []


@pytest.mark.parametrize("sums", ["shasum", "sha256sum"])
def test_it_uses_no_program_that_a_mac_has_not(mac, sums):
    """A Mac makes a SHA-256 with `shasum`, and only a new one has `sha256sum`; its `wc` puts blanks before a number."""

    def own(program: str) -> str | None:  # the system's own, and not another one that somebody put before it
        return shutil.which(program, path=os.defpath)

    if not own(sums):
        pytest.skip(f"there is no {sums} here")
    for program in (*USES, sums):
        (mac.programs / program).symlink_to(str(own(program)))
    mac.has("wc", f"""printf '%8s\\n' "$({own("wc")} "$@" | {own("tr")} -d ' ')\"""")
    mac.path = str(mac.programs)
    for day in range(10, 28):
        name = f"pos-hub-mac-202612{day}-034012.age"
        done = mac.put(name)
        assert done.returncode == 0 and done.stderr == b"", done
    assert len(mac.copies()) == 14
    about, listed = mac.ask("about"), mac.ask("list")
    assert about.stdout.decode().splitlines()[-1] == "copies 14" and about.stderr == listed.stderr == b""
    assert listed.stdout.decode().splitlines()[0] == f"{name} {len(LOCKED)}"
    said = f"{name} {len(LOCKED)} {hashlib.sha256(LOCKED).hexdigest()}\n"
    assert mac.run("get", "newest").stdout == said.encode() + LOCKED


def test_one_that_came_twice_is_there_once(mac):
    name = "pos-hub-mac-20261227-034012.age"
    assert mac.put(name).returncode == mac.put(name).returncode == 0
    assert mac.copies() == [name]


@pytest.mark.parametrize(
    "request_",
    [
        "put ../../x 5 {sum}",
        "put pos-hub-mac-20261227-034012.age/../x 5 {sum}",
        "put .ssh/authorized_keys 5 {sum}",
        "put pos-hub-2-20261227-034012.age 5 {sum}",
        "put pos-hub-mac-2-20261227-034012.age 5 {sum}",
        "put pos-hub-mac-20261227-034012.age x {sum}",
        "put pos-hub-mac-20261227-034012.age 0 {sum}",
        "put pos-hub-mac-20261227-034012.age 99999999999999999999 {sum}",
        "put pos-hub-mac-20261227-034012.age 5 {sum}; touch HERE",
        "put pos-hub-mac-20261227-034012.age 5",
        "put pos-hub-mac-20261227-034012.age 5 $(touch HERE)",
        "put * 5 {sum}",
        "put pos-hub-mac-20261399-034012.age 5 {sum}",
        "put pos-hub-mac-20261227-036012.age 5 {sum}",
        "get pos-hub-2-20261227-034012.age",
        "get ../secret",
        "get *",
        "l*t",
        "list pos-hub-mac",
        "rm pos-hub-mac-20261227-034012.age",
        "sh",
        "-c id",
        "`touch HERE`",
        "list; touch HERE",
        "about && touch HERE",
        "scp -t .",
    ],
)
def test_whatever_else_is_asked_is_refused(mac, request_):
    mac.put("pos-hub-mac-20260101-120000.age")
    (mac.home / "list").touch()  # (a file whose name is a word it knows)
    before = sorted(str(file) for file in mac.home.rglob("*"))
    done = mac.ask(request_.format(sum=hashlib.sha256(b"12345").hexdigest()), b"12345")
    assert done.returncode == 2 and done.stderr.startswith(b"pos-copies: refused: "), done
    assert sorted(str(file) for file in mac.home.rglob("*")) == before


@pytest.mark.parametrize(
    "words",
    [
        ["get", "../secret"], ["get", "*"], ["get", "newest", "../x"], ["get"], ["get", "newest", "pos-hub-mac", "x"],
        ["list", "a b"], ["about", "x"], ["x"], ["for"], ["for", ""], ["for", "../x"], ["for", "POS"], ["for", "a.b"],
    ],
)  # fmt: skip
def test_a_person_too_gets_copies_and_nothing_else(mac, words):
    mac.put("pos-hub-mac-20260101-120000.age")
    (mac.home / "secret").write_text("not a copy")
    done = mac.run(*words)
    assert done.returncode == 2 and done.stdout == b"" and b"refused" in done.stderr


def test_a_link_is_no_copy(mac, tmp_path):
    mac.put("pos-hub-mac-20261227-034012.age")
    (tmp_path / "secret").write_text("not the hub's")
    (mac.folder / "pos-hub-mac-20261228-034012.age").symlink_to(tmp_path / "secret")
    assert mac.run("get", "pos-hub-mac-20261228-034012.age").returncode == 4
    assert mac.run("get", "newest").stdout.startswith(b"pos-hub-mac-20261227-034012.age ")


def test_a_mac_with_no_room_says_so(mac):
    mac.answers("df", "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk3s5 100 90 1048580 99% /")
    done = mac.put("pos-hub-mac-20261227-034012.age")
    assert done.returncode == 6 and b"not the room" in done.stderr
    assert mac.put("pos-hub-mac-20261227-034012.age", b"small").returncode == 0


def test_a_mac_that_has_none_yet(mac):
    about = mac.ask("about").stdout.decode().splitlines()
    assert about[0].startswith("pos-copies ") and about[-1] == "copies 0"
    assert int(about[2].removeprefix("room ")) > 0
    assert not mac.folder.exists()
    assert mac.ask("list").stdout == b"" and mac.ask("list").returncode == 0
    assert mac.run("get", "newest").returncode == 4
    by_hand = mac.run().stdout.decode().splitlines()
    assert by_hand[:2] == about[:2] and by_hand[-1] == "copies 0"
    mac.folder.mkdir()
    done = mac.run("get", "newest")
    assert done.returncode == 4 and b"there are no copies" in done.stderr


def test_the_last_of_each_day_for_two_weeks_and_of_each_month_for_a_year(mac):
    mac.folder.mkdir()
    day = datetime.date(2025, 6, 1)
    while day <= datetime.date(2026, 12, 26):
        for hour in ("120000", "221500"):
            (mac.folder / f"pos-hub-mac-{day:%Y%m%d}-{hour}.age").write_bytes(b"x")
            (mac.folder / f"pos-hub-mac-2-{day:%Y%m%d}-{hour}.age").write_bytes(b"x")
        day += datetime.timedelta(days=1)
    others = [name for name in mac.copies() if name.startswith("pos-hub-mac-2-")]
    (mac.folder / "holiday.age").write_bytes(b"somebody's own")
    assert mac.put("pos-hub-mac-20261227-111500.age").returncode == 0
    left = [name.removeprefix("pos-hub-mac-").removesuffix(".age") for name in mac.copies()]
    ours = [name for name in left if name[:1] == "2" and name[1] != "-"]
    days = [f"202612{n}-221500" for n in range(14, 27)] + ["20261227-111500"]
    ends = [f"{month}-221500" for month in ("20251231", "20260131", "20260228", "20260331", "20260430", "20260531")]
    ends += [f"{month}-221500" for month in ("20260630", "20260731", "20260831", "20260930", "20261031", "20261130")]
    assert ours == ends + days
    # another hub's, and what is not a hub's at all, are none of its business
    assert [name for name in mac.copies() if name.startswith("pos-hub-mac-2-")] == others
    assert (mac.folder / "holiday.age").exists()


def test_the_computer_that_took_the_hub_s_place_thins_out_only_its_own(mac):
    """Whoever put the wrong copy back has the right one still: that day's last one, of the hub that is gone."""
    mac.put("pos-hub-mac-20261227-221500.age")
    mac.put("pos-hub-mac-2-20261227-221500.age", hub="pos-hub-mac-2")
    for name in ("pos-hub-mac_2-20261227-231500.age", "pos-hub-mac_2-20261227-234500.age"):
        assert mac.put(name).returncode == 0
    assert mac.copies() == [
        "pos-hub-mac-2-20261227-221500.age", "pos-hub-mac-20261227-221500.age", "pos-hub-mac_2-20261227-234500.age"
    ]  # fmt: skip
    assert mac.run("get", "newest", "pos-hub-mac").stdout.startswith(b"pos-hub-mac_2-20261227-234500.age ")
    assert mac.put("pos-hub-mac_x-20261227-221500.age").returncode == 2


def test_what_a_cut_off_sending_left_goes_after_a_day(mac):
    mac.put("pos-hub-mac-20261226-111500.age")
    old, new = mac.folder / ".coming.old", mac.folder / ".coming.new"
    old.write_bytes(b"half")
    new.write_bytes(b"half")
    os.utime(old, (0, 0))
    mac.put("pos-hub-mac-20261227-111500.age")
    assert not old.exists() and new.exists()


def test_somebody_at_the_mac_itself_sees_every_hub_s(mac):
    mac.put("pos-hub-mac-20261226-111500.age")
    mac.put("pos-hub-2-20261227-111500.age", b"another", hub="pos-hub-2")

    def listed(*hub: str) -> list[str]:
        return [line.split()[0] for line in mac.run("list", *hub).stdout.decode().splitlines()]

    assert listed() == ["pos-hub-2-20261227-111500.age", "pos-hub-mac-20261226-111500.age"]
    assert listed("pos-hub-mac") == ["pos-hub-mac-20261226-111500.age"]
    assert mac.run("get", "newest", "pos-hub-mac").stdout.startswith(b"pos-hub-mac-20261226-111500.age ")


@pytest.mark.parametrize("hub", ["../x", "a b", "pos.hub", "POS", "x;id", ""])
def test_a_hub_s_name_is_a_name(mac, hub):
    assert mac.ask("list", hub=hub).returncode == 2


def test_the_folder_may_be_another(mac, tmp_path):
    other = tmp_path / "Dropbox" / "the hub"
    assert mac.put("pos-hub-mac-20261226-111500.age", POS_COPIES_DIR=str(other)).returncode == 0
    assert (other / "pos-hub-mac-20261226-111500.age").exists() and not mac.folder.exists()
