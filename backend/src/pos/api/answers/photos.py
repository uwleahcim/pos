"""The pictures the screens take of what happens at them (`pos.api.photos`): a picture taken in, and the
list of them without the pictures themselves."""

from __future__ import annotations

from typing import TypedDict


class PhotoTaken(TypedDict):
    """`POST /events/photos`: the picture the hub kept, and how big it was."""

    photo_id: str
    bytes: int


class PhotoKept(TypedDict):
    photo_id: str
    device: str
    event: str  # what was done when it was taken: create_order | fire | close | void_line | sign_in | ...
    op_id: str | None  # the order's operation it belongs to, when there is one
    staff_id: str | None
    taken_at: float  # seconds
    bytes: int


class PhotosKept(TypedDict):
    """`GET /events/photos`: the newest first."""

    photos: list[PhotoKept]
