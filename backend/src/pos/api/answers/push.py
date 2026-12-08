"""The push relay (`pos.api.phones`, docs/push-relay.md): the tokens the screens register, and what the hub
knows of waking them."""

from __future__ import annotations

from typing import NotRequired, TypedDict


class PushRegistered(TypedDict):
    ok: bool
    configured: bool  # this hub has an Apple key to push with
    kind: str  # voip | alert
    extension: str
    env: str | None  # where Apple took the token, once known


class PushRemoved(TypedDict):
    ok: bool
    removed: bool


class PushToken(TypedDict):
    device: str
    platform: str
    kind: str
    extension: str
    env: str | None
    token: str  # shortened
    seen_ms: int


class PushStatus(TypedDict):
    """The relay as it stands. What is said of Apple (`bundle` to `by_env`) is there only on a hub that has
    an Apple key."""

    configured: bool
    bundle: NotRequired[str]
    key_id: NotRequired[str]
    team_id: NotRequired[str]
    sent: NotRequired[int]
    failed: NotRequired[int]
    last_error: NotRequired[str | None]
    last_sent: NotRequired[int | None]
    by_env: NotRequired[dict[str, int]]
    devices: dict[str, int]  # how many tokens of each kind
    pushes: dict[str, int]  # how many pushes of each kind went out
    pbx: bool
    marks: list[str]  # the extensions marked on the PBX
    marks_error: str | None
    marked_at: int | None
    hook_seen: int | None  # when the PBX's hook last spoke
    list: list[PushToken]


class PushOutcome(TypedDict):
    device: str
    platform: str
    kind: str
    ok: bool
    env: str | None
    reason: str | None


class PushTried(TypedDict):
    device: str
    kind: str
    configured: bool
    tokens: int
    sent: int
    results: list[PushOutcome]


__all__ = ["PushRegistered", "PushRemoved", "PushStatus", "PushTried"]
