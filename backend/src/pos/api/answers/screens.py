"""The screens of the location (`pos.api.screens`, docs/screens.md): which are enrolled, the rules that turn
the others away, the hub's certificate, and what the hub makes of the screen asking. With them the names the
hub hears from at all (`GET /devices`)."""

from __future__ import annotations

from typing import NotRequired, TypedDict


class TlsNow(TypedDict):
    """The location's authority and what the hub's certificate is good for (docs/tls.md)."""

    ca: str
    fingerprint: str
    port: int
    names: list[str]
    expires: int


class ScreenRow(TypedDict):
    """A screen on the hub's list (`pos.identity.screens.Enrolled.listed`)."""

    screen_id: str
    name: str
    enrolled_by: str
    enrolled_ms: int
    revoked_ms: int | None
    revoked_by: str  # "" for one whose key was not taken back
    seen_ms: int | None


class ScreenListed(ScreenRow):
    this: bool  # the screen asking


class DeviceHeard(TypedDict):
    device: str
    seen_ms: int


class ScreensNow(TypedDict):
    enrolled_only: bool
    encrypted_only: bool
    tls: bool  # whether this hub serves https at all
    kept: bool  # whether the hub keeps its keys past a restart
    screens: list[ScreenListed]
    unenrolled: list[DeviceHeard]  # the names the hub hears from without a key


class ScreenEnrolled(ScreenRow):
    """A screen's new key: the `token` it sends with every call from now on."""

    token: str
    expires: float
    kept: bool
    tls: TlsNow | None


class ScreensRuleKept(TypedDict):
    enrolled_only: bool
    encrypted_only: bool


class ScreenStanding(TypedDict):
    """What the hub makes of the key of the screen asking. The last four only for a key that is good."""

    enrolled: bool
    key: str  # ok | none | unknown | revoked | expired
    enrolled_only: bool
    encrypted_only: bool
    tls: TlsNow | None
    encrypted: bool  # this call came over https
    screen_id: NotRequired[str]
    name: NotRequired[str]
    expires: NotRequired[float]
    listed: NotRequired[bool]  # this hub has the screen on its list


class DevicesHeard(TypedDict):
    devices: list[DeviceHeard]


__all__ = ["DevicesHeard", "ScreenEnrolled", "ScreenRow", "ScreenStanding", "ScreensNow", "ScreensRuleKept", "TlsNow"]
