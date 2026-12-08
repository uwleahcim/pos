"""The desk phones: what the hub hears of the PBX and tells the screens (`pos.api.phones`,
docs/desk-phones.md), and how it stands with the PBX's recordings (`pos.api.calls`,
docs/call-recordings.md). None of it reads an order."""

from __future__ import annotations

from typing import NotRequired, TypedDict


class AnsweredCall(TypedDict):
    """An outside call somebody picked up on a desk phone linked to the screen that asks."""

    id: str  # the call and the extension: each is told once
    extension: str
    number: str
    name: str
    dialed: str
    at: int  # when it was answered, in ms
    seq: int
    age_ms: int  # on the hub's clock, so a screen whose clock drifts still judges it right


class CallsAnswered(TypedDict):
    """`GET /phones/answered`."""

    device: str
    linked: bool  # a phone is linked to this device at all
    calls: list[AnsweredCall]  # of the last two minutes, the oldest first
    cursor: int  # what the screen brings back as `after`


class PbxLink(TypedDict):
    """`GET /phones/status`: the hub's link to the PBX. A hub that was told of no PBX says so and leaves the
    link's own keys out."""

    configured: bool
    connected: bool
    answers: int  # seen on any extension
    pops: int  # how many of them reached a linked screen
    waiting: int  # screens waiting for the next one right now
    links: int  # the desk phones a manager linked
    host: NotRequired[str]
    port: NotRequired[int]
    tls: NotRequired[bool]
    since: NotRequired[int | None]  # connected since, in ms
    attempts: NotRequired[int]
    connections: NotRequired[int]
    events: NotRequired[int]
    last_error: NotRequired[str | None]


class PbxExtension(TypedDict):
    extension: str
    online: bool  # a phone is registered on it


class PbxExtensions(TypedDict):
    """`GET /phones/extensions`: what a manager linking desk phones picks from."""

    extensions: list[PbxExtension]  # the lowest first; none while the PBX is not reached
    connected: bool


class CallStanding(TypedDict):
    """`GET /phones/calls/{call_id}`: where a call stands, for a phone that was woken for it."""

    call: str
    state: str  # ringing | answered | ended | unknown
    answered: list[str]  # the extensions that did
    number: str
    name: str
    dialed: str


class RecordingsProblem(TypedDict):
    code: str
    message: str


class RecordingTools(TypedDict):
    sox: bool
    lame: bool
    ffmpeg: bool


class RecordingsStanding(TypedDict):
    """`GET /phones/recordings`: how the hub stands with the PBX's call recordings. A hub that reads none
    says `configured` false and nothing else."""

    configured: bool
    pbx: NotRequired[str]
    calls: NotRequired[int]  # how many calls the hub knows
    looked_ms: NotRequired[int | None]
    problem: NotRequired[RecordingsProblem | None]
    program: NotRequired[str | None]  # the version of the program on the PBX; null where it did not say
    tools: NotRequired[RecordingTools | None]
    stereo: NotRequired[bool | None]  # the step that puts the two sides of a call together is in place


__all__ = ["CallStanding", "CallsAnswered", "PbxExtensions", "PbxLink", "RecordingsStanding"]
