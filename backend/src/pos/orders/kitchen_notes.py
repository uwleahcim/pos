"""The one-tap notes to the kitchen: a setting of the location (`kitchen_notes`).

What a server would otherwise type on a dish again and again, such as "Rush" or "Split for 2": a list of
short words in the order the buttons show. A tap puts the words in the dish's note, so an order carries the
words themselves and a note can be reworded or dropped later. `pos.settings` keeps the list; this checks
what a manager may set it to.
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

STANDARD_KITCHEN_NOTES = ["Rush", "Split for 2", "Well done", "Less oil", "Less salt", "See server"]
KITCHEN_NOTE_MAX = 24
"""A chip on a phone, and words a cook reads at a glance under the dish."""
KITCHEN_NOTES_MAX = 12
"""Two or three rows of chips on a phone: more than that and typing the note is as quick."""
DEFAULT_KITCHEN_NOTES: dict[str, Any] = {"notes": STANDARD_KITCHEN_NOTES}
"""The `kitchen_notes` setting to start with: a short list, which the location makes its own."""


def clean_kitchen_notes(data: Mapping[str, Any]) -> dict[str, Any]:
    """The one-tap notes to the kitchen as the app may set them, checked: `notes`, a list of short words in
    the order the buttons show (the standard ones when left out; an empty list offers none). A note holds no
    comma: several notes on one dish are joined with commas, and the screen tells them apart by those. Raises
    ValueError on a bad value."""
    raw = data.get("notes")
    if raw is None:
        raw = DEFAULT_KITCHEN_NOTES["notes"]  # left out: the standard ones
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, str) for entry in raw):
        raise ValueError("notes must be a list of words")
    if len(raw) > KITCHEN_NOTES_MAX:
        raise ValueError(f"at most {KITCHEN_NOTES_MAX} notes, so they stay one tap away")
    notes: list[str] = []
    seen: set[str] = set()
    for entry in raw:
        note = " ".join(entry.split())
        if not note:
            raise ValueError("every note needs its words")
        if len(note) > KITCHEN_NOTE_MAX:
            raise ValueError(f"a note is at most {KITCHEN_NOTE_MAX} characters")
        if "," in note:
            raise ValueError(f"a note holds no comma: {note!r}")
        if note.casefold() in seen:
            raise ValueError(f"the note {note!r} is listed twice")
        seen.add(note.casefold())
        notes.append(note)
    return {"notes": notes}
