"""How the hub's machine is, for a manager (`pos.api.machine`, docs/hub-operations.md)."""

from __future__ import annotations

from typing import TypedDict


class StartedAgain(TypedDict):
    """A time the hub was away and came back by itself."""

    at_ms: int  # when it answered again
    away_min: int  # for how many minutes it had not
    why: str  # stopped | mute | trouble | machine (started again whole) | asleep (what it runs on slept)


class MachineNow(TypedDict):
    known: bool  # false in the cloud and on a bench: nothing there writes the note
    watched: bool  # false: nobody wrote it lately, and nothing below is known
    disk_used: int | None  # percent
    nightly: bool  # the hub makes a backup every night by itself
    backup_ms: int | None  # when the newest backup was made; null: there is none
    copies: int | None  # how many other computers take a copy of the whole hub; null: this hub cannot say
    copy_ms: int | None  # when one of them last got it; null: none did yet
    again: list[StartedAgain]  # the last seven days, the newest first
    trouble: list[str]  # no_backup | backup_old | backup_unreadable | copy_old | disk_full | often | asleep


__all__ = ["MachineNow", "StartedAgain"]
