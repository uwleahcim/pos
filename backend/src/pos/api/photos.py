"""The pictures a screen takes on a major event, on the wire (`pos.identity.photos`).

- `POST /events/photos` `{photo_id, device, event, jpeg_b64, op_id, staff_id, taken_at}`: a screen hands in a
  picture. It is measured by its letters before it is decoded: 413 `too_large`. 422 for what is no JPEG,
  503 `read_only` on a standby hub, 409 `photos_unavailable` when the hub's folder cannot be written.
- `GET /events/photos?limit=` (whoever holds `history`): the pictures, newest first, without the pictures.
- `GET /events/photos/{photo_id}` (the same): the picture itself.
"""

from __future__ import annotations

import base64
import time
from typing import Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query, Response
from pydantic import BaseModel, Field

from ..identity.photos import MAX_BYTES as PHOTO_BYTES
from ..identity.photos import EventPhoto, PhotoStore
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.photos import PhotosKept, PhotoTaken
from .auth import holder

PHOTO_LETTERS = -(-PHOTO_BYTES // 3) * 4
"""The most letters a screen's picture has as it comes (base64 of the most it may weigh)."""


class PhotoIn(BaseModel):
    photo_id: str = Field(max_length=200)
    device: str = Field(max_length=200)
    event: str = Field(max_length=200)
    jpeg_b64: str
    op_id: str | None = Field(None, max_length=200)
    staff_id: str | None = Field(None, max_length=200)
    taken_at: float | None = None


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    photos: PhotoStore


def add_photos(app: FastAPI) -> None:
    """`POST` and `GET /events/photos`, and `GET /events/photos/{photo_id}`."""
    hub: Needs = app.state

    @app.post("/events/photos", status_code=202, responses=gives(PhotoTaken, 202))
    def put_photo(body: PhotoIn) -> dict[str, Any]:
        if len(body.jpeg_b64) > PHOTO_LETTERS:
            # by its letters, before it is decoded: more than a picture of a screen's may weigh
            raise HTTPException(413, {"error": "too_large"})
        try:
            jpeg = base64.b64decode(body.jpeg_b64, validate=True)
        except ValueError as err:  # what is no base64 (`binascii.Error`), and a letter outside ASCII
            raise HTTPException(422, {"error": "bad_base64"}) from err
        if not jpeg.startswith(b"\xff\xd8"):
            raise HTTPException(422, {"error": "not_jpeg"})
        photo = EventPhoto(
            photo_id=body.photo_id,
            device=body.device,
            op_id=body.op_id,
            event=body.event,
            staff_id=body.staff_id,
            taken_at=body.taken_at or time.time(),
            jpeg=jpeg,
        )
        try:
            hub.photos.put(photo)
        except ValueError as err:
            raise HTTPException(413, {"error": "too_large"}) from err
        except ReadOnlyError as err:
            # a standby hub keeps no photo: the screen sends it to the hub in charge, as it does an order
            raise HTTPException(503, {"error": "read_only"}) from err
        except OSError as err:
            # The hub's photos folder cannot be written (full, or not the API's own: said in the hub's log
            # when it started, and by `hubctl status`). The hub itself is there and takes everything else,
            # so this is not a 5xx: to a screen that is a hub that failed, and it would leave for the next
            # one (or say that nothing answers) with every photo. 409, as for anything the hub cannot do as
            # it stands: the screen stays, keeps the picture and offers it again, less and less often, so
            # it arrives once the folder is put right.
            raise HTTPException(409, {"error": "photos_unavailable"}) from err
        return {"photo_id": photo.photo_id, "bytes": len(jpeg)}

    @app.get("/events/photos", dependencies=[Depends(holder("history"))], responses=gives(PhotosKept))
    def list_photos(limit: int = Query(50, ge=1, le=500)) -> dict[str, Any]:
        """The pictures the screens took, newest first, without the pictures themselves. They are part of a
        check's history: the session of whoever holds `history` reads them."""
        photos = hub.photos
        return {
            "photos": [
                {
                    "photo_id": p.photo_id,
                    "device": p.device,
                    "event": p.event,
                    "op_id": p.op_id,
                    "staff_id": p.staff_id,
                    "taken_at": p.taken_at,
                    "bytes": p.bytes,
                }
                for p in photos.recent(limit)
            ]
        }

    @app.get("/events/photos/{photo_id}", dependencies=[Depends(holder("history"))])
    def get_photo(photo_id: str) -> Response:
        """The picture itself, for whoever holds `history` (a manager and an owner always)."""
        photo = hub.photos.get(photo_id)
        if photo is None:
            raise HTTPException(404, "no such photo")
        return Response(photo.jpeg, media_type="image/jpeg")
