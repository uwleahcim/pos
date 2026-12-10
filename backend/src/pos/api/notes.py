"""Notes for the shift and the manager's log on the wire. The rules live in `pos.notes`; these are the calls.

Notes for the shift:

- `GET /notes?staff_id=s1`: the notes that are up, the newest first, each with `id`, `text`, `by`, `at_ms`,
  `until_ms` (null: until taken down), `lasts` (`tonight` or `stays`), `edited_ms` and whether this person
  has `seen` it; `unseen` counts the ones they have not. This person is whoever signed in at the screen,
  by the token of their sign-in and not by `staff_id` (`pos.api.auth.acting`): 401 `signed_out` with nobody
  signed in.
- `POST /notes/seen` `{staff_id, note_ids}`: this person has seen these; the answer is `GET /notes` again.
- `GET /notes/board` (manager token): the notes that are up, each with who has `seen` it (`staff_id`,
  `name`, `at_ms`) and who is `waiting`, and the `earlier` ones that came down in the last two weeks.
- `POST /notes` `{text, lasts, id}` (manager token): puts a note up. 409 `too_many` past twelve at once.
  `id` is what the screen calls the note (`pos.api.once`): sent twice, it is put up once.
- `PUT /notes/{id}` `{text, lasts}` (manager token): changes one that is up; new words show it to everybody
  again. 409 `ended` for one that has come down.
- `DELETE /notes/{id}` (manager token): takes one down. It is kept.

The manager's log (all with a manager token):

- `GET /logbook?subject=&q=&before=&limit=`: the entries, the newest first, with the `subjects` and how
  many entries each has. `subject` narrows to one, `q` to the entries holding every word of it, `before`
  (an entry's id) reads the page before; `more` says there is one.
- `POST /logbook` `{subject, text, device, id}`: writes an entry. `id` is what the screen calls it
  (`pos.api.once`): sent twice, it is written once.
- `POST /logbook/{id}/strike`: strikes one out. Nothing in the log is changed or deleted.

A change to the notes tells the screens on the change feed (`notes`), so a note written in the middle of
service reaches the people already signed in.
"""

from __future__ import annotations

from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from ..identity.tokens import Grant
from ..notes import ReadOnlyError, Refused, ShiftNotes
from .answers import gives
from .answers.notes import Logbook, LogEntry, Note, NotesBoard, NotesUp, NoteTakenDown
from .auth import Signing, acting, holder
from .feed import ChangeFeed
from .once import named


class NoteIn(BaseModel):
    text: str
    lasts: str = "tonight"


class NewNoteIn(NoteIn):
    id: str | None = named("the note")


class SeenIn(BaseModel):
    staff_id: str
    note_ids: list[str] = Field(default_factory=list, max_length=100)


class EntryIn(BaseModel):
    subject: str
    text: str
    device: str = ""
    id: str | None = named("the entry")


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    notes: ShiftNotes
    feed: ChangeFeed


def add_shift_notes(app: FastAPI) -> None:
    hub: Needs = app.state

    def notes() -> ShiftNotes:
        return hub.notes

    def refused(err: Refused) -> HTTPException:
        status = 404 if err.code.startswith("unknown_") else 409 if err.code in ("too_many", "ended") else 422
        return HTTPException(status, {"error": err.code, "message": err.message})

    def known(staff_id: str) -> str:
        return acting(hub, staff_id).staff_id  # whoever signed in at the screen

    def staff() -> list[tuple[str, str]]:
        return [(s.staff_id, s.name) for s in hub.staff.all()]

    def told() -> None:
        hub.feed.changed("notes")

    @app.get("/notes", responses=gives(NotesUp))
    def read_notes(staff_id: str = Query(..., max_length=120)) -> dict[str, Any]:
        """The notes that are up, each with whether this person has seen it."""
        return notes().for_staff(known(staff_id))

    @app.post("/notes/seen", responses=gives(NotesUp))
    def see_notes(body: SeenIn) -> dict[str, Any]:
        """This person has seen these notes: they are not shown them again."""
        try:
            return notes().saw(known(body.staff_id), body.note_ids)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err

    @app.get("/notes/board", dependencies=[Depends(holder("notes"))], responses=gives(NotesBoard))
    def read_board() -> dict[str, Any]:
        """A manager's list of the notes: who has seen each one that is up, and the ones that came down."""
        return notes().board(staff())

    @app.post("/notes", responses=gives(Note))
    def write_note(grant: Annotated[Grant, Depends(holder("notes"))], body: NewNoteIn) -> dict[str, Any]:
        """A manager puts a note up for everybody to see once. Sent twice under the same `id`, it is put up
        once."""
        try:
            note = notes().write(body.text, body.lasts, by_id=grant.staff_id, by=grant.name, note_id=body.id)
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        told()
        return note.as_json()

    @app.put("/notes/{note_id}", responses=gives(Note))
    def change_note(grant: Annotated[Grant, Depends(holder("notes"))], note_id: str, body: NoteIn) -> dict[str, Any]:
        """A manager changes a note that is up. New words show it to everybody again."""
        try:
            note = notes().change(note_id, body.text, body.lasts, by_id=grant.staff_id, by=grant.name)
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        told()
        return note.as_json()

    @app.delete("/notes/{note_id}", responses=gives(NoteTakenDown))
    def take_note_down(grant: Annotated[Grant, Depends(holder("notes"))], note_id: str) -> dict[str, Any]:
        """A manager takes a note down. It is kept, and nobody is shown it any more."""
        try:
            note = notes().take_down(note_id, by=grant.name)
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        told()
        return {**note.as_json(), "removed_ms": note.removed_ms, "removed_by": note.removed_by}

    @app.get("/logbook", dependencies=[Depends(holder("logbook"))], responses=gives(Logbook))
    def read_log(
        subject: str | None = Query(None, max_length=40),
        q: str = Query("", max_length=120),
        before: str | None = Query(None, max_length=64),
        limit: int = Query(50, ge=1, le=200),
    ) -> dict[str, Any]:
        """The manager's log, the newest entry first, by subject, with a search."""
        try:
            return notes().log_read(subject=subject or None, q=q, before=before or None, limit=limit)
        except Refused as err:
            raise refused(err) from err

    @app.post("/logbook", responses=gives(LogEntry))
    def write_entry(grant: Annotated[Grant, Depends(holder("logbook"))], body: EntryIn) -> dict[str, Any]:
        """A manager writes an entry in the log. Sent twice under the same `id`, it is written once."""
        try:
            entry = notes().log_write(
                body.subject, body.text, by_id=grant.staff_id, by=grant.name, device=body.device, entry_id=body.id
            )
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return entry.as_json()

    @app.post("/logbook/{entry_id}/strike", responses=gives(LogEntry))
    def strike_entry(grant: Annotated[Grant, Depends(holder("logbook"))], entry_id: str) -> dict[str, Any]:
        """A manager strikes an entry out. It stays in the log, readable."""
        try:
            entry = notes().log_strike(entry_id, by=grant.name)
        except Refused as err:
            raise refused(err) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return entry.as_json()
