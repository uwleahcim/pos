"""How the machine under the hub is, for a manager (docs/hub-operations.md, "What a manager sees of it in the
app").

The hub's program is held in: it sees neither the machine's disk nor its backups, and it cannot say that it was
away, because it was. The hub's watch sees all of it (`hubctl watch run`, every minute) and leaves a note in a
folder this program may only read (`POS_MACHINE_DIR`). This is that note, read and judged:

- `GET /hub/machine` (the sign-in of a manager or an owner): `known`, whether this backend runs where such a
  note is written at all; `watched`, whether one was written in the last quarter of an hour. Then how full the
  disk is, when the newest backup was made, how many other computers take a copy of the whole hub and when one of
  them last got it (docs/hub-copies.md), when the hub was started again in the last seven days, and `trouble`: what
  somebody should do something about, by name. A hub that was started again once or twice came back by itself and is
  no trouble; three times in a week is (`often`). A hub that was away because the computer its virtual machine runs
  on slept is, the first time (`asleep`): that computer sleeps again tomorrow, and one setting of it ends that. That
  no computer takes a copy is no trouble either, for the owner may keep the hub's backups in a way of their own: the
  app says it, and marks nothing.

What is full and what is old is the watch's to say (`DISK_FULL`, `BACKUP_OLD` in `hubctl`, `COPY_OLD` beside it),
so the app, `hubctl status` and the watch's own log never disagree. A note that is not there, is older than that, or
cannot be read is the same to a manager: nobody watches this hub.
"""

from __future__ import annotations

import json
import os
import time
from pathlib import Path
from typing import Any, Protocol

from fastapi import FastAPI, HTTPException

from ..identity.powers import SETTINGS
from .answers import gives
from .answers.machine import MachineNow, StartedAgain
from .auth import MANAGERS, Signing, signed_in, signed_out

NOTE = "state.json"
STALE = 15 * 60
"""Seconds after which a note says nothing any more. It is written every minute; an update or a restore, while
the watch keeps its hands off, takes a few."""
WEEK = 7 * 24 * 60 * 60
OFTEN = 3
"""How many starts in a week are trouble."""
AWAKE = 2 * 24 * 60 * 60
"""Seconds without a sleep of the computer under the hub after which it is no trouble any more."""
MOST = 64 * 1024
"""The most of a note that is read: a whole one is under two thousand characters."""


def _number(value: object) -> int | None:
    """A count or a moment as the watch writes one, or None: a whole number, not below zero, that a clock can
    hold."""
    return value if type(value) is int and 0 <= value < 10**11 else None


def _part(note: dict[str, Any], name: str) -> dict[str, Any]:
    part = note.get(name)
    return part if isinstance(part, dict) else {}


def _note(folder: str, now: float) -> dict[str, Any] | None:
    """The note as the watch wrote it, if it wrote one lately."""
    try:
        with (Path(folder) / NOTE).open("rb") as file:
            note = json.loads(file.read(MOST))
    except (OSError, ValueError, RecursionError):
        return None
    at = _number(note.get("at")) if isinstance(note, dict) else None
    # (a clock that was set back leaves a note from later than now: it is as good as one from this minute)
    return note if at is not None and now - at <= STALE else None


def machine_now(folder: str | None, now: float) -> MachineNow:
    """What a manager is told, from the note in `folder` (None where this backend has none) at `now`."""
    note = _note(folder, now) if folder else None
    if note is None:
        return {
            "known": bool(folder),
            "watched": False,
            "disk_used": None,
            "nightly": False,
            "backup_ms": None,
            "copies": None,
            "copy_ms": None,
            "again": [],
            "trouble": [],
        }
    disk, backup, copy = _part(note, "disk"), _part(note, "backup"), _part(note, "copy")
    made, away_since = _number(backup.get("at")), _number(copy.get("at"))
    again: list[StartedAgain] = []
    starts = note.get("again")
    for start in starts if isinstance(starts, list) else []:
        if not isinstance(start, dict):
            continue
        at, away, why = _number(start.get("at")), _number(start.get("away")), start.get("why")
        if at is not None and away is not None and isinstance(why, str) and now - at <= WEEK:
            again.append({"at_ms": at * 1000, "away_min": away, "why": why})
    trouble = []
    if backup.get("old") is True:
        trouble.append("no_backup" if made is None else "backup_old")
    if backup.get("read_back") is False:
        trouble.append("backup_unreadable")
    if copy.get("old") is True:
        trouble.append("copy_old")
    if disk.get("full") is True:
        trouble.append("disk_full")
    sleeps = [start for start in again if start["why"] == "asleep"]
    if len(again) - len(sleeps) >= OFTEN:
        trouble.append("often")
    if any(now - start["at_ms"] / 1000 <= AWAKE for start in sleeps):
        trouble.append("asleep")
    return {
        "known": True,
        "watched": True,
        "disk_used": _number(disk.get("used")),
        "nightly": backup.get("nightly") is True,
        "backup_ms": None if made is None else made * 1000,
        "copies": _number(copy.get("to")),
        "copy_ms": None if away_since is None else away_since * 1000,
        "again": again,
        "trouble": trouble,
    }


class Needs(Signing, Protocol):
    """What this route reads of the hub (`app.state`), and all it reads: tests/test_route_needs.py."""


def add_machine(app: FastAPI) -> None:
    """`GET /hub/machine`."""
    hub: Needs = app.state

    @app.get("/hub/machine", responses=gives(MachineNow))
    def read_machine() -> MachineNow:
        """How full the hub's disk is, when it was backed up last, when a copy of it got to another computer
        and when it was started again, with what somebody should look at (`trouble`). For whoever is signed in
        as a manager or an owner: 401 `signed_out`, 403 `not_allowed`."""
        person = signed_in(hub)
        if person is None:
            raise signed_out()
        if person.role not in MANAGERS:
            raise HTTPException(403, {"error": "not_allowed", "role": person.role, "power": SETTINGS})
        return machine_now(os.environ.get("POS_MACHINE_DIR"), time.time())
