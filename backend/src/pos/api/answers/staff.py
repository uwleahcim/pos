"""The people of the location: who signs in and what a sign-in answers (`pos.api.identity`, `pos.api.faces`,
docs/face-signin.md), the staff as the screens name them, and the staff list a manager keeps
(`pos.api.staff`, docs/staff.md). Nothing a sign-in is checked against (a PIN, a tag, a face) is in any of
them."""

from __future__ import annotations

from typing import TypedDict


class Preferences(TypedDict):
    """What a person set for themselves, with the defaults filled in (`pos.identity.preferences`)."""

    text_scale: float
    high_contrast: bool
    locale: str
    my_tables: bool


class PreferencesOf(TypedDict):
    staff_id: str
    preferences: Preferences


class SignedIn(TypedDict):
    """Who a PIN, a tag or a face belongs to, and the `token` the screen sends with every call from now on."""

    staff_id: str
    name: str
    role: str
    method: str  # pin | tag | face
    preferences: Preferences
    token: str
    expires: float


class FaceSeen(TypedDict):
    """What the hub says of one frame off a screen's camera (`pos.identity.faces.FrameResult`)."""

    face: bool
    reason: str | None  # off | not_ready | no_face | too_small | unknown | again | same
    candidate: str | None  # who the frame looks like, before a second frame agrees
    score: float | None
    present: bool  # the person signed in on the device is in view
    signed_in: SignedIn | None


class Approval(TypedDict):
    """A manager's PIN on the spot, for one thing on one order: the token the operation carries."""

    approval: str
    staff_id: str
    name: str
    role: str
    expires: float


class BackOfficeSession(TypedDict):
    token: str
    staff_id: str
    name: str
    role: str
    expires: float
    powers: list[str]  # what this person's role holds at this location


class OnStaff(TypedDict):
    staff_id: str
    name: str
    role: str
    takes_tables: bool
    assigns_tables: bool
    delivers: bool


class Roster(TypedDict):
    staff: list[OnStaff]


class FacesNow(TypedDict):
    """Whether a sign-in screen should look for faces at all."""

    enabled: bool
    ready: bool
    active: bool
    enrolled: int
    model: str | None
    error: str | None


class FaceEnrolled(TypedDict):
    samples: int
    updated_at: float
    stale: int  # views enrolled with another model: enroll again


class TagHeld(TypedDict):
    enrolled: bool
    ends: str | None  # the tag's last characters, to tell badges apart
    updated_at: float


class StaffEnrolled(TypedDict):
    staff_id: str
    name: str
    role: str
    face: FaceEnrolled
    tag: TagHeld


class StaffEnrollment(TypedDict):
    staff: list[StaffEnrolled]


class TagSet(TypedDict):
    staff_id: str
    tag: TagHeld


class Forgotten(TypedDict):
    staff_id: str
    removed: int  # how many were forgotten


class FaceSample(TypedDict):
    """What became of one view from the enrollment screen (`pos.identity.faces.EnrollResult`)."""

    accepted: bool
    reason: str | None  # not_ready | no_face | several_faces | too_small | blurry | same_view | looks_like | full
    samples: int
    wanted: int
    done: bool
    looks_like: str | None  # the name of the staff member this view already matches


PinFrom = TypedDict("PinFrom", {"from": str, "by": str, "at_ms": int | None})
"""Where a person's PIN came from (`app`, `hub`, `terminal`, `demo`), who set it and when. Never the PIN."""


class StaffMay(TypedDict):
    """What the manager asking may do to a person, for a screen to offer no more."""

    change: bool
    role: bool
    remove: bool
    why: str | None  # owner_only | yourself


class StaffMember(TypedDict):
    staff_id: str
    name: str
    role: str
    you: bool
    pin: PinFrom
    can: StaffMay


class StaffListNow(TypedDict):
    staff: list[StaffMember]
    source: str  # app | hub | demo
    roles: list[str]  # the roles the manager asking can give
    demo_pins: int
    demo: bool


class StaffAdded(StaffListNow):
    added: str  # the id the new person was given


__all__ = [
    "Approval",
    "BackOfficeSession",
    "FaceSample",
    "FaceSeen",
    "FacesNow",
    "Forgotten",
    "PreferencesOf",
    "Roster",
    "SignedIn",
    "StaffAdded",
    "StaffEnrollment",
    "StaffListNow",
    "TagSet",
]
