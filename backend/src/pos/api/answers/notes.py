"""The shift notes a manager puts up for everybody to see once, and the manager's log (`pos.api.notes`,
`pos.notes`, docs/shift-notes.md). Words beside the orders: neither reads one."""

from __future__ import annotations

from typing import TypedDict


class Note(TypedDict):
    """A note as `pos.notes.Note` writes it: what `POST /notes` and `PUT /notes/{note_id}` answer."""

    id: str
    text: str
    by: str
    at_ms: int
    until_ms: int | None  # when it comes down by itself; null stays until it is taken down
    lasts: str  # tonight | stays
    edited_ms: int | None


class NoteTakenDown(Note):
    """`DELETE /notes/{note_id}`. A note that had come down by itself is answered as it was, with nobody
    having taken it down."""

    removed_ms: int | None
    removed_by: str


class NoteShown(Note):
    seen: bool  # by the person who asked


class NotesUp(TypedDict):
    """`GET /notes` and `POST /notes/seen`: the notes that are up, the newest first, for one person."""

    notes: list[NoteShown]
    unseen: int
    now_ms: int


class NoteSeenBy(TypedDict):
    staff_id: str
    name: str
    at_ms: int


class NoteOnBoard(Note):
    seen: list[NoteSeenBy]  # who saw it, the first first
    waiting: list[str]  # the names of those who have not yet


class NoteEarlier(Note):
    """A note that came down in the last days."""

    ended_ms: int
    removed_by: str  # empty for one that came down by itself
    seen_count: int


class NotesBoard(TypedDict):
    """`GET /notes/board`: a manager's list of the notes."""

    notes: list[NoteOnBoard]
    earlier: list[NoteEarlier]
    staff: int
    most: int
    text_max: int
    earlier_days: int
    now_ms: int


class LogEntry(TypedDict):
    """An entry of the manager's log: what `POST /logbook` and `POST /logbook/{entry_id}/strike` answer."""

    id: str
    subject: str
    subject_name: str
    text: str
    by: str
    at_ms: int
    day: str  # the day of service it was written on
    struck_ms: int | None
    struck_by: str


class LogSubject(TypedDict):
    id: str
    name: str
    count: int  # the entries under it that match the search, the struck ones left out


class Logbook(TypedDict):
    """`GET /logbook`: the log, the newest entry first."""

    subjects: list[LogSubject]
    count: int
    entries: list[LogEntry]
    more: bool
    text_max: int


__all__ = ["LogEntry", "Logbook", "Note", "NoteTakenDown", "NotesBoard", "NotesUp"]
