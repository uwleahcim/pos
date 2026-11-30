"""Audit of 2026-11-29, 4.3: the tunnel's keeper on a hub whose clock is set, whose disk has a bad moment,
and whose files are written by more than one hand.

Its waits went by the clock on the wall: a hub whose clock is set back (a mini PC that starts with an old
time and is then told the right one, or the other way round) did not start Cloudflare's program again for as
long as the clock was set back, and stopped saying it was alive. A token that could not be read for a moment
was taken for a token that is gone, and the tunnel was ended. A program that could not be started for any
reason was said to be missing. And a small file was written beside its place under one name for everybody
who writes it, and not put on the disk before it took the file's place."""

from __future__ import annotations

import json
import os

import pytest

from pos.online import tunnel as keeper
from pos.online.tunnel import BEAT_SECONDS, STATUS_FILE, TOKEN_FILE, WAITS, Tunnel, write_whole

from .test_tunnel import REFUSED, TOKEN, Stood

HOUR = 3600.0


class Kept:
    """A keeper, the clock on the wall and the one that only counts, each moved by hand."""

    def __init__(self, tmp_path, *, ready: bool | None = True, spawn=None) -> None:
        self.folder = tmp_path
        self.wall = 1_800_000_000.0
        self.ticks = 500.0
        self.ready = ready
        self.started: list[Stood] = []
        self.out: list[str] = []
        self.tunnel = Tunnel(
            tmp_path,
            spawn=spawn or self._spawn,
            is_ready=lambda: self.ready,
            clock=lambda: self.wall,
            ticks=lambda: self.ticks,
            version="2026.3.0",
            out=self.out.append,
        )
        (tmp_path / TOKEN_FILE).write_text(TOKEN)

    def _spawn(self, token: str) -> Stood:
        self.started.append(Stood(token))
        return self.started[-1]

    def turn(self, after: float = 2.0, *, wall: float | None = None) -> dict:
        """A look `after` seconds later; the clock on the wall moves the same, or by `wall`."""
        self.ticks += after
        self.wall += after if wall is None else wall
        self.tunnel.turn()
        return json.loads((self.folder / STATUS_FILE).read_text())


# --- a clock that is set ----------------------------------------------------------------------------------------


def test_with_the_clock_set_back_an_hour_a_program_that_ended_is_started_again_after_its_wait(tmp_path):
    kept = Kept(tmp_path)
    kept.turn()
    kept.started[0].ends(1, REFUSED)
    kept.turn()  # it ended: again in five seconds
    kept.turn(WAITS[0] + 1, wall=-HOUR)  # the hub is told the right time, an hour earlier
    assert len(kept.started) == 2, "five seconds are five seconds, whatever the clock on the wall says"


def test_with_the_clock_set_back_the_keeper_goes_on_saying_that_it_is_alive(tmp_path):
    kept = Kept(tmp_path)
    first = kept.turn()
    later = kept.turn(BEAT_SECONDS + 1, wall=-HOUR)
    assert later["beat_ms"] == int(kept.wall * 1000) != first["beat_ms"], "said again, with the time as it is now"
    assert later["state"] == "connected"


def test_with_the_clock_set_ahead_a_program_is_not_called_slow_before_it_had_its_time(tmp_path):
    kept = Kept(tmp_path, ready=False)
    kept.turn()
    said = kept.turn(2.0, wall=HOUR)
    assert said["state"] == "starting", "two seconds without a line, not an hour"


# --- a token that cannot be read just now -----------------------------------------------------------------------


def test_a_token_that_cannot_be_read_for_a_moment_ends_nothing_and_is_said_once(tmp_path):
    kept = Kept(tmp_path)
    kept.turn()
    token = tmp_path / TOKEN_FILE
    token.unlink()
    token.mkdir()  # there, and not to be read: what a disk's bad moment looks like to the keeper
    for _ in range(3):
        assert kept.turn()["state"] == "connected"
    assert not kept.started[0].stopped and len(kept.started) == 1
    assert len([line for line in kept.out if "cannot be read" in line]) == 1
    token.rmdir()
    token.write_text(TOKEN)
    kept.turn()
    assert len(kept.started) == 1, "the same token as before: nothing is started anew"
    token.unlink()
    assert kept.turn()["state"] == "off" and kept.started[0].stopped, "a token that is gone still ends it"


# --- a program that cannot be started ---------------------------------------------------------------------------


def test_a_program_that_is_there_and_could_not_be_started_is_not_said_to_be_missing_and_is_tried_again_soon(tmp_path):
    fails = [True]
    started: list[Stood] = []

    def spawn(token: str) -> Stood:
        if fails[0]:
            raise OSError(24, "Too many open files")
        started.append(Stood(token))
        return started[-1]

    kept = Kept(tmp_path, spawn=spawn, ready=None)
    said = kept.turn()
    assert (said["state"], said["reason"], said["said"]) == ("failing", "trouble", "OSError")
    fails[0] = False
    kept.turn(WAITS[0] + 1)
    assert len(started) == 1, "tried again after the first wait, not after the five minutes of a hub without it"
    started[0].registered = True
    assert kept.turn()["state"] == "connected"


# --- a small file written whole ---------------------------------------------------------------------------------


def test_two_who_write_one_file_at_the_same_time_each_write_all_of_theirs(tmp_path, monkeypatch):
    path = tmp_path / "token"
    replace = os.replace
    meanwhile = [True]

    def replaced(beside, place):
        if meanwhile.pop() if meanwhile else False:  # the first is about to put its file in place: another writes
            write_whole(path, "the-second")
        replace(beside, place)

    monkeypatch.setattr(keeper.os, "replace", replaced)
    write_whole(path, "the-first")
    assert path.read_text() == "the-first", "the last to finish, whole"
    assert os.listdir(tmp_path) == ["token"], "and nothing is left beside it"


def test_what_is_written_is_on_the_disk_before_it_takes_the_file_s_place(tmp_path, monkeypatch):
    done: list[str] = []
    fsync, replace = os.fsync, os.replace
    monkeypatch.setattr(keeper.os, "fsync", lambda fd: (done.append("on the disk"), fsync(fd))[1])
    monkeypatch.setattr(keeper.os, "replace", lambda a, b: (done.append("in its place"), replace(a, b))[1])
    write_whole(tmp_path / "token", "a-token")
    assert done[:2] == ["on the disk", "in its place"]
    assert (os.stat(tmp_path / "token").st_mode & 0o777) == 0o600


def test_a_writing_that_fails_leaves_the_file_as_it_was_and_nothing_beside_it(tmp_path, monkeypatch):
    path = tmp_path / "token"
    write_whole(path, "the-old-one")

    def no_room(beside, place):
        raise OSError(28, "No space left on device")

    monkeypatch.setattr(keeper.os, "replace", no_room)
    with pytest.raises(OSError):
        write_whole(path, "the-new-one")
    assert path.read_text() == "the-old-one" and os.listdir(tmp_path) == ["token"]
