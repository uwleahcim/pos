"""Face sign-in on the wire: the frames a sign-in screen sends, a manager's enrollment of the staff, and the
location's switch. The rules live in `pos.identity.faces`; this is the shape of the calls.

- `GET /faces/status`: whether the location has it on, whether the hub's models are loaded, how many staff
  are enrolled; `active` when all three hold, which is when a sign-in screen starts looking.
- `POST /signin/face` `{device, jpeg_b64, current}`: one frame. The answer says whether a face was in it and,
  once the match is strong on its own or two frames in a row agree, `signed_in` with the same shape
  `POST /signin` gives for a PIN. With `current` (who is signed in on the screen) it says `same` while that
  person is the one at the screen and `present` while their face is in view at all, and signs in someone else
  once they clearly are the one at the screen.
- `GET /admin/staff` (manager token): the staff by name with each one's face enrollment and tag.
- `PUT /admin/staff/{id}/tag` `{tag_uid, device}` and `DELETE /admin/staff/{id}/tag` (manager token): the
  person's tag, as the reader typed it; a tag that is someone else's is refused with their name.
- `GET /settings/presence`, `PUT /settings/presence` `{switch, away_seconds}` (manager token): hands-free
  switching, for faces and tags alike.
- `POST /admin/staff/{id}/face/samples` `{device, jpeg_b64, replace}` (manager token): one view of the
  person; `accepted` or `reason` why not, and how many views are kept of the five wanted.
- `DELETE /admin/staff/{id}/face` (manager token): forgets the person's templates.
- `GET /settings/faces`, `PUT /settings/faces` `{enabled}` (manager token): the location's switch.
"""

from __future__ import annotations

import base64
import time
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel

from ..identity.faces import FaceSignIn, TooManyPixels, clean_faces, is_jpeg, measured, photo_for
from ..identity.sign_in import clean_presence
from ..identity.staff import Directory
from ..identity.tags import NO_TAG, TagStore, TagTaken, clean_tag_uid
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.settings import FacesKept, PresenceKept
from .answers.staff import FaceSample, FaceSeen, FacesNow, Forgotten, StaffEnrollment, TagSet
from .auth import a_manager, sign_in_token

if TYPE_CHECKING:
    from ..devices import DevicesSeen
    from ..identity.photos import PhotoStore
    from ..identity.preferences import PreferenceStore
    from ..identity.tokens import Tokens
    from ..settings import SettingStore
    from .feed import ChangeFeed

MAX_FRAME = 400_000  # a 480 px JPEG is 30 to 60 KB; refuse anything that is clearly not a frame


class FrameIn(BaseModel):
    device: str
    jpeg_b64: str
    current: str | None = None  # who is signed in on the screen, while someone is


class SampleIn(FrameIn):
    replace: bool = False  # the first view of a fresh enrollment: the person's old templates go


class FacesIn(BaseModel):
    enabled: bool = False


class PresenceIn(BaseModel):
    switch: bool = True
    away_seconds: int = 60


class TagIn(BaseModel):
    tag_uid: str
    device: str | None = None


FRAME_LETTERS = -(-MAX_FRAME // 3) * 4
"""The most letters a frame has as it comes: base64 of the most it may weigh."""


def _frame(jpeg_b64: str) -> bytes:
    """The frame a call carries, measured before each thing that costs: by its letters before it is decoded,
    by the pixels its first bytes say before it is unfolded (docs/security.md, "How much the hub takes")."""
    if len(jpeg_b64) > FRAME_LETTERS:
        raise HTTPException(413, {"error": "too_large"})
    try:
        jpeg = base64.b64decode(jpeg_b64, validate=True)
    except ValueError as err:  # what is no base64 (`binascii.Error`), and a letter outside ASCII
        raise HTTPException(422, {"error": "bad_base64"}) from err
    if not is_jpeg(jpeg):
        raise HTTPException(422, {"error": "not_jpeg"})
    if len(jpeg) > MAX_FRAME:
        raise HTTPException(413, {"error": "too_large"})
    try:
        measured(jpeg)
    except TooManyPixels as err:
        raise HTTPException(413, {"error": "too_large"}) from err
    except ValueError as err:
        raise HTTPException(422, {"error": "not_jpeg"}) from err
    return jpeg


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    devices: DevicesSeen
    faces: FaceSignIn
    feed: ChangeFeed
    photos: PhotoStore
    preferences: PreferenceStore
    settings: SettingStore
    staff: Directory
    tags: TagStore
    tokens: Tokens


def add_face_signin(app: FastAPI) -> None:
    hub: Needs = app.state

    def faces() -> FaceSignIn:
        return hub.faces

    def tags() -> TagStore:
        return hub.tags

    @app.get("/faces/status", responses=gives(FacesNow))
    def face_status() -> dict[str, Any]:
        """Whether a sign-in screen should look for faces at all."""
        return faces().status()

    @app.post("/signin/face", responses=gives(FaceSeen))
    def sign_in_face(body: FrameIn) -> dict[str, Any]:
        """One frame off a screen's camera. `signed_in` comes once the match is strong on its own or two frames
        in a row agree; with `current`, only for someone other than the person signed in."""
        hub.devices.heard(body.device)
        jpeg = _frame(body.jpeg_b64)
        result = faces().identify(jpeg, device=body.device, current=body.current)
        out = result.as_json()
        if result.signed_in is not None:
            photo_for(result, jpeg, device=body.device, photo_store=hub.photos, taken_at=time.time())
            out["signed_in"]["preferences"] = hub.preferences.get(result.signed_in.staff_id)
            out["signed_in"].update(sign_in_token(hub.tokens, result.signed_in))
        return out

    @app.get("/admin/staff", dependencies=[Depends(a_manager)], responses=gives(StaffEnrollment))
    def list_staff() -> dict[str, Any]:
        """The staff by name, each with how many face views are enrolled and when the last was, and their tag."""
        directory: Directory = hub.staff
        enrolled = faces().enrolled()
        owned = tags().all()
        return {
            "staff": [
                {
                    "staff_id": s.staff_id,
                    "name": s.name,
                    "role": s.role,
                    "face": enrolled.get(s.staff_id) or {"samples": 0, "updated_at": 0.0, "stale": 0},
                    "tag": owned[s.staff_id].summary() if s.staff_id in owned else dict(NO_TAG),
                }
                for s in directory.all()
            ]
        }

    @app.put("/admin/staff/{staff_id}/tag", dependencies=[Depends(a_manager)], responses=gives(TagSet))
    def set_tag(staff_id: str, body: TagIn) -> dict[str, Any]:
        """The person's tag, as the reader at the manager's screen typed it. Replaces the one they had."""
        directory: Directory = hub.staff
        if directory.get(staff_id) is None:
            raise HTTPException(404, {"error": "unknown_staff"})
        try:
            uid = clean_tag_uid(body.tag_uid)
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_tag", "message": str(err)}) from err
        try:
            tag = tags().assign(staff_id, uid, device=body.device)
        except TagTaken as err:
            owner = directory.get(err.staff_id)
            name = owner.name if owner is not None else err.staff_id
            raise HTTPException(409, {"error": "tag_taken", "name": name, "message": f"That tag is {name}'s"}) from err
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return {"staff_id": staff_id, "tag": tag.summary()}

    @app.delete("/admin/staff/{staff_id}/tag", dependencies=[Depends(a_manager)], responses=gives(Forgotten))
    def forget_tag(staff_id: str) -> dict[str, Any]:
        """Forgets the person's tag; they sign in by PIN or face until given another."""
        try:
            removed = tags().forget(staff_id)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return {"staff_id": staff_id, "removed": removed}

    @app.post("/admin/staff/{staff_id}/face/samples", dependencies=[Depends(a_manager)], responses=gives(FaceSample))
    def enroll_face(staff_id: str, body: SampleIn) -> dict[str, Any]:
        """One view of the person from the enrollment screen: kept when it is good and new."""
        directory: Directory = hub.staff
        if directory.get(staff_id) is None:
            raise HTTPException(404, {"error": "unknown_staff"})
        jpeg = _frame(body.jpeg_b64)
        try:
            result = faces().enroll(staff_id, jpeg, device=body.device, replace=body.replace)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return result.as_json()

    @app.delete("/admin/staff/{staff_id}/face", dependencies=[Depends(a_manager)], responses=gives(Forgotten))
    def forget_face(staff_id: str) -> dict[str, Any]:
        """Forgets the person's templates; they sign in by PIN until enrolled again."""
        try:
            removed = faces().forget(staff_id)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        return {"staff_id": staff_id, "removed": removed}

    @app.get("/settings/faces", responses=gives(FacesKept))
    def read_faces_setting() -> dict[str, Any]:
        """Whether this location signs staff in by face."""
        return hub.settings.get("faces")

    @app.put("/settings/faces", dependencies=[Depends(a_manager)], responses=gives(FacesKept))
    def write_faces_setting(body: FacesIn) -> dict[str, Any]:
        """A manager switches face sign-in on or off for every terminal of the location."""
        try:
            cleaned = clean_faces(body.model_dump())
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        try:
            saved = hub.settings.put("faces", cleaned)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("settings")
        return saved

    @app.get("/settings/presence", responses=gives(PresenceKept))
    def read_presence_setting() -> dict[str, Any]:
        """Whether a face or tag seen while someone is signed in switches the screen to that person, and how
        long the camera may miss the signed-in person before the screen signs them out."""
        return hub.settings.get("presence")

    @app.put("/settings/presence", dependencies=[Depends(a_manager)], responses=gives(PresenceKept))
    def write_presence_setting(body: PresenceIn) -> dict[str, Any]:
        """A manager sets the hands-free switching for every terminal of the location."""
        try:
            cleaned = clean_presence(body.model_dump())
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        try:
            saved = hub.settings.put("presence", cleaned)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        hub.feed.changed("settings")
        return saved
