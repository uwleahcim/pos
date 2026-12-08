"""The page Keys and connections (`pos.api.keys`, docs/hub-keys.md): the keys the hub holds, never a key
itself, and how each thing they open is doing. Every call of the page answers the whole page again, and a
try adds what came of it."""

from __future__ import annotations

from typing import TypedDict

from .shipday import ShipdayTrouble


class KeyHeld(TypedDict):
    """A key the hub can hold, as a screen may see it (`pos.keys.HubKeys.views`)."""

    name: str
    set: bool  # one is in force
    source: str | None  # app: typed in the app | hub: in the hub's own file | null: none
    ending: str  # its last characters, "" for a short one
    shown: dict[str, str]  # the parts of it that are no secret (an account's id, Apple's ids), by name
    by: str  # who touched it in the app last, "" where nobody did
    at_ms: int | None
    removed: bool
    unreadable: bool  # typed in the app, but sealed by another hub


class OnlineAccountHeld(TypedDict):
    """An account of GloriaFood's the hub takes orders from, with its key."""

    id: str
    name: str
    test: bool
    key: KeyHeld


class TunnelNow(TypedDict):
    """The tunnel as its own program says it stands (`pos.online.wayin.WayIn.tunnel`)."""

    there: bool
    state: str  # off | starting | connected | failing | ...
    since_ms: int | None
    reason: str | None  # only while it is failing
    said: str
    version: str


class WayInNow(TypedDict):
    address: str  # the name GloriaFood sends its pushes to, "" where none was typed
    door: bool | None  # whether the door could be told its key; null on a machine that runs none
    tunnel_told: bool | None
    tunnel: TunnelNow


class TextsDay(TypedDict):
    texts: int
    delivered: int
    failed: int


class TextFailed(TypedDict):
    """The last text that failed, named by its order's number as the lists of orders show it: nothing of
    the customer."""

    at_ms: int
    kind: str
    order_id: str
    state: str
    code: int | None  # Twilio's number for what went wrong, where it gave one
    said: str
    order_no: int | None


class TextsNow(TypedDict):
    provider: str  # log: no texting service | twilio
    sender: str
    day: TextsDay | None  # the last day's count, with a service
    last_failed: TextFailed | None


class TextsWayNow(TypedDict):
    """Twilio's way in, for the manager who sets it up: the address is theirs to copy into Twilio's console."""

    on: bool
    address: str
    url: str | None
    door: bool | None
    called_ms: int | None  # when Twilio last called


class ShipdayAsking(TypedDict):
    """How the asking of Shipday goes: no order and no customer in it."""

    on: bool
    running: bool
    asked_ms: int | None
    answered_ms: int | None
    trouble: ShipdayTrouble | None
    eta: str
    orders: int
    drivers: int
    on_shift: int


class HubKeysNow(TypedDict):
    keys: list[KeyHeld]
    kept: bool  # whether the hub keeps what is typed past a restart
    online_accounts: list[OnlineAccountHeld]
    way_in: WayInNow
    texts: TextsNow
    texts_way: TextsWayNow
    shipday: ShipdayAsking


class OnlineAccountAdded(HubKeysNow):
    added: str  # the id the new account was given


class Knock(TypedDict):
    """Whether one knock reached the hub, and why not."""

    ok: bool
    reason: str | None
    code: int | None  # the status that came back, where one did


class WayInKnockOutside(Knock):
    address: str
    url: str


class WayInKnocks(TypedDict):
    door: Knock
    outside: WayInKnockOutside | None  # null where no address is typed, or the door itself did not answer


class WayInTried(HubKeysNow):
    tried: WayInKnocks


class TextsWayKnockOutside(Knock):
    address: str


class TextsWayKnocks(TypedDict):
    door: Knock
    outside: TextsWayKnockOutside | None


class TextsWayTried(HubKeysNow):
    way_tried: TextsWayKnocks


class TextTry(TypedDict):
    ok: bool
    state: str  # sent | delivered | failed
    code: int | None
    said: str


class TextTried(HubKeysNow):
    tried: TextTry


class ShipdayTry(TypedDict):
    ok: bool
    reason: str | None
    said: str
    orders: int | None  # how many Shipday listed, where it answered
    drivers: int | None
    on_shift: int | None


class ShipdayTried(HubKeysNow):
    shipday_tried: ShipdayTry


__all__ = ["HubKeysNow", "OnlineAccountAdded", "ShipdayTried", "TextTried", "TextsWayTried", "WayInTried"]
