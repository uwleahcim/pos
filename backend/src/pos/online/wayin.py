"""The way in for GloriaFood's pushes, as the API tends it (docs/online-orders.md, "Push").

Two programs beside the API bring a push in: the push door (`pos.online.door`), which checks the key a push
carries, and the tunnel (`pos.online.tunnel`), which holds a line open to Cloudflare. Each needs one secret
of the hub's: the door the key for pushes, the tunnel its token. Both are a manager's to type in the app
(`pos.keys`), and the API cannot start or restart a program: it has no hold on the hub's containers, and is
not given one. So both programs run all the time, idle without their secret, and the API **hands** each
what it needs, in a folder it shares with that one program and no other:

- **The door** (`/door`, the volume `pos-door`, which the door may only read): `key.json`, which holds not
  the key but its SHA-256. The door can tell a push that carries the key from one that does not, and has
  nothing to give away.
- **The tunnel** (`/tunnel`, the volume `pos-tunnel`): `token`, the tunnel's token as it is, since the tunnel
  has to show it to Cloudflare; readable by the hub's own user alone, as `/opt/pos/.env` is root's alone.
  The tunnel writes `status.json` beside it: whether it has reached Cloudflare, and if not, why.

The door is left a second file the same way, `twilio.json`: the SHA-256 of the hub's word for Twilio's
calls (`pos.online.twilio_way`; docs/text-inbox.md), which a manager turns on in the app.

Both look at their file as they work, so a key typed in the app is in force within a second or two, and
nothing is restarted. What is handed is always the key in force (`pos.keys.HubKeys`: the app's over the
hub's own file), so a hub set up with `hubctl` goes on as it did.

**Trying it** (`WayIn.knock`): the API knocks at the door, and at the address GloriaFood sends to, with a
word made for that one knock in place of the key. The door hands nothing without the key on to the API, so
the API first leaves it the word's SHA-256 (`knock.json`, good for half a minute and one call): that one
call the door hands on, and the API knows its own word when it arrives (`OnlineOrders.expect`). So the
whole way in is proven, from the address at Cloudflare to this very hub, and the key for pushes never
leaves it.

**What the door turned away** (`WayIn.door_said`): the door answers a push without the key by itself and
counts it. The API asks it for the count with a word of its own, made new each time the API starts and
left in the same file as a SHA-256; that word goes to the door on the hub's inside network and nowhere
else.

Nothing here is written to a log but that a hand-over failed. No message carries a key or a token.
"""

from __future__ import annotations

import asyncio
import ipaddress
import json
import logging
import os
import re
import secrets
import socket
import time
from collections.abc import Awaitable, Callable, Mapping, Sequence
from pathlib import Path
from typing import Any

import httpx

from .door import DOOR_DIR, KEY_FILE, KNOCK_FILE, KNOCKS_MOST, TWILIO_FILE
from .tunnel import REASONS, STATES, STATUS_FILE, TOKEN_FILE, TUNNEL_DIR, digest_of, mark_of, write_whole

log = logging.getLogger(__name__)

DOOR_URL = "http://door:8090"
"""The door, seen from the API's container (`POS_DOOR_URL`)."""
PATH = "/online/push"
STALE_MS = 45_000
"""A tunnel that has not said how it stands for this long is not running."""
STATUS_MOST = 4_000
SAID_MOST = 200
KNOCK_SECONDS = 15.0
"""How long a knock is waited for: GloriaFood itself waits fifteen seconds."""
KNOCK_FOR_MS = 30_000
"""For how long the door hands a try of the way in on: as long as the API knows its word
(`pos.online.service.KNOCK_MS`)."""
ASK_SECONDS = 3.0
"""How long the door is waited for when it is asked what it turned away: it is on the same machine."""

REACH_MOST = 3
"""The most addresses of a name that are tried, one after the other, when one does not answer."""
ANSWER_MOST = 4_096
"""The most that is read of what answers at a name a manager typed, in bytes. This hub's own door answers
with a few dozen; whatever else is there may answer with anything, for as long as it likes."""
OUTSIDE = {"Connection": "close", "Accept-Encoding": "identity"}
"""What every call to a name on the internet says. `Connection: close`: the connection is not kept. It was
made for one name (that name's certificate was checked on it), it is filed under the address, and two
names can lead to one address (every Cloudflare Tunnel's do): kept, the next name's call would go out on
it, to be answered by the first name's holder, or by Cloudflare with 421. `identity`: nothing packed is
asked for, so what is read is what comes."""
_NOT_OUTSIDE = (ipaddress.ip_network("64:ff9b::/96"), ipaddress.ip_network("2002::/16"))
"""Addresses that stand for another, which may be inside: they are not called either."""

Resolve = Callable[[str], Awaitable[Sequence[str]]]
"""Where a name leads: every address it has."""


async def addresses_of(name: str) -> list[str]:
    """Where a name on the internet leads, as this machine's own resolver says: its addresses, in order."""
    found = await asyncio.get_running_loop().getaddrinfo(name, 443, type=socket.SOCK_STREAM)
    return list(dict.fromkeys(str(one[4][0]) for one in found))


def on_the_internet(address: str) -> bool:
    """Whether an address is one on the internet: not this machine, not a network inside a building, not
    a link's own, not a cloud's pages about itself (169.254.169.254), not one kept back for anything else."""
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return False
    if isinstance(ip, ipaddress.IPv6Address):
        if ip.ipv4_mapped is not None:
            ip = ip.ipv4_mapped
        elif any(ip in net for net in _NOT_OUTSIDE):
            return False
    return ip.is_global and not ip.is_multicast


HOST = re.compile(r"^(?=.{4,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$")
"""A name on the internet: no number alone, no port, nothing after it."""
ADDRESS_SETTING = "online_push_address"


def clean_address(typed: str) -> str:
    """The name GloriaFood sends pushes to, as a manager typed it: `orders.example.com`, with or without
    `https://` before it and `/online/push` after. Nothing for nothing typed. ValueError for what is not a
    name on the internet: a number, a port, a name without a dot."""
    text = re.sub(r"^https?://", "", typed.strip().lower())
    text = text.split("/", 1)[0]
    if not text:
        return ""
    if not HOST.fullmatch(text):
        raise ValueError(
            "that does not look like an address on the internet (a name such as orders.example.com, with no port)"
        )
    return text


def _folder(named: str | None, usual: str) -> Path | None:
    """One of the two folders, where this machine has it: a hub does, a laptop and the cloud do not."""
    path = Path((named or "").strip() or usual)
    return path if path.is_dir() else None


def _words(value: Any, most: int) -> str:
    """What another program wrote, as a screen may show it: a line of plain text, not long."""
    if not isinstance(value, str):
        return ""
    return "".join(ch if ch.isprintable() else " " for ch in value).strip()[:most]


def _whole(value: Any) -> int | None:
    return value if isinstance(value, int) and not isinstance(value, bool) and value >= 0 else None


class WayIn:
    """What the API hands the door and the tunnel, what it hears back, and its knocks at both ends.

    `door` and `tunnel` are the two folders (None: this machine has none, and nothing is handed). `client`
    and `resolve` are for the tests, which stand a door and an internet behind them and say where each
    name leads."""

    def __init__(
        self,
        door: Path | None = None,
        tunnel: Path | None = None,
        *,
        door_url: str = DOOR_URL,
        client: httpx.AsyncClient | None = None,
        now: Callable[[], int] = lambda: int(time.time() * 1000),
        resolve: Resolve = addresses_of,
    ) -> None:
        self._resolve = resolve
        self._door = door
        self._tunnel = tunnel
        self._door_at = door_url.rstrip("/")
        self._door_url = self._door_at + PATH
        self._client = client
        self._now = now
        self._door_told: bool | None = None
        self._twilio_told: bool | None = None
        self._tunnel_told: bool | None = None
        self._mark = ""  # of the token the tunnel was last handed
        # the word the door's count is asked with: this API's own, new with every start, never sent outside
        self._inside_word = secrets.token_urlsafe(32)
        self._knocks: list[tuple[str, int]] = []  # the tries still good, as the door is told: SHA-256, until
        self._knocks_told = False

    # --- handing over ------------------------------------------------------------------------------------

    def hand(self, push_key: str | None, token: str | None) -> None:
        """The key for pushes and the tunnel's token in force now, or none of either: each program is told.
        A folder that cannot be written is said in the log, once for each time it happens, and in
        `about`; the hub goes on."""
        self._mark = mark_of(token)
        if self._door is not None:
            said = json.dumps({"sha256": digest_of(push_key) if push_key else None})
            self._door_told = self._write(self._door / KEY_FILE, said, "the door")
        if self._tunnel is not None:
            self._tunnel_told = self._hand_token(self._tunnel / TOKEN_FILE, token)

    def hand_twilio(self, word: str | None) -> None:
        """The hub's word for Twilio's calls in force now, or none: the door is told, so that a call whose
        path carries the word gets in and no other of that kind does."""
        if self._door is not None:
            said = json.dumps({"sha256": digest_of(word) if word else None})
            self._twilio_told = self._write(self._door / TWILIO_FILE, said, "the door, of Twilio's word,")

    def _write(self, path: Path, text: str, whom: str) -> bool:
        try:
            write_whole(path, text)
        except OSError as err:
            log.warning("the way in: %s could not be told (%s)", whom, type(err).__name__)
            return False
        return True

    def _hand_token(self, path: Path, token: str | None) -> bool:
        if token:
            return self._write(path, token, "the tunnel")
        try:
            path.unlink(missing_ok=True)
        except OSError as err:
            log.warning("the way in: the tunnel's token could not be taken away (%s)", type(err).__name__)
            return False
        return True

    # --- hearing back ------------------------------------------------------------------------------------

    def tunnel(self) -> dict[str, Any]:
        """How the tunnel stands, as it says itself: `there` (the hub runs a tunnel program that speaks),
        `state` (one of `STATES`), since when (`since_ms`), and while it is failing why (`reason`, one of
        `REASONS`, and `said`: the tunnel program's own last word on it). A tunnel that is still on the
        token before the one it was handed is `starting`. What it wrote is another program's, so nothing of
        it is taken but what is named here."""
        gone = {"there": False, "state": "off", "since_ms": None, "reason": None, "said": "", "version": ""}
        if self._tunnel is None:
            return gone
        try:
            with open(self._tunnel / STATUS_FILE, "rb") as f:
                told = json.loads(f.read(STATUS_MOST))
        except (OSError, ValueError):
            return gone
        if not isinstance(told, dict):
            return gone
        beat = _whole(told.get("beat_ms"))
        if beat is None or self._now() - beat > STALE_MS:
            return gone
        state = told.get("state") if told.get("state") in STATES else "starting"
        reason = told.get("reason") if told.get("reason") in REASONS else None
        out = {
            "there": True,
            "state": state,
            "since_ms": _whole(told.get("since_ms")),
            "reason": reason if state == "failing" else None,
            "said": _words(told.get("said"), SAID_MOST) if state == "failing" else "",
            "version": _words(told.get("version"), 40),
        }
        if told.get("mark") != self._mark:
            # its word is about another token than the one in force: it has not looked yet
            fresh = "starting" if self._mark else "off"
            out.update(state=fresh, since_ms=None, reason=None, said="")
        return out

    def about(self) -> dict[str, Any]:
        """The way in as a manager's screen is told of it: whether the door could be told its key (`door`:
        null on a machine that runs none), and the tunnel as it stands."""
        return {"door": self._door_told, "tunnel_told": self._tunnel_told, "tunnel": self.tunnel()}

    @property
    def twilio_told(self) -> bool | None:
        """Whether the door could be told the hub's word for Twilio; None on a machine that runs no door,
        and before anything was handed."""
        return self._twilio_told

    # --- knocking ----------------------------------------------------------------------------------------

    def _knocker(self) -> httpx.AsyncClient:
        if self._client is None:
            self._client = httpx.AsyncClient(timeout=KNOCK_SECONDS, follow_redirects=False)
        return self._client

    async def close(self) -> None:
        if self._client is not None:
            await self._client.aclose()

    def _tell_words(self, knock: str | None = None) -> bool:
        """The door is left the SHA-256 of the API's own words: the one it is asked with and, with `knock`,
        one more try of the way in beside those still good. Nothing on a machine that runs no door."""
        if self._door is None:
            return False
        now = self._now()
        self._knocks = [(digest, until) for digest, until in self._knocks if until > now]
        if knock is not None:
            self._knocks = [*self._knocks, (digest_of(knock), now + KNOCK_FOR_MS)][-KNOCKS_MOST:]
        said = {
            "inside": digest_of(self._inside_word),
            "knocks": [{"sha256": digest, "until_ms": until} for digest, until in self._knocks],
        }
        self._knocks_told = self._write(self._door / KNOCK_FILE, json.dumps(said), "the door, of the hub's own words,")
        return self._knocks_told

    async def door_said(self) -> dict[str, Any] | None:
        """What the door turned away since it started, as it says itself to this API's own word: how many
        pushes without the key (`refused`), when the last (`at_ms`), whether that one carried nothing at all
        where the key would be (`keyless`), and since when the door runs (`since_ms`). None on a machine
        with no door, from a door that is shut or does not answer, and for an answer that is not that."""
        if self._door is None or not (self._knocks_told or self._tell_words()):
            return None
        try:
            answer = await self._knocker().post(
                self._door_url, content=b"", headers={"Authorization": self._inside_word}, timeout=ASK_SECONDS
            )
            told = answer.json() if answer.status_code == 200 else None
        except (httpx.HTTPError, OSError, ValueError):
            return None
        if not isinstance(told, dict):
            return None
        refused, since = _whole(told.get("refused")), _whole(told.get("since_ms"))
        if refused is None or since is None:
            return None
        return {
            "refused": refused,
            "at_ms": _whole(told.get("at_ms")),
            "keyless": told.get("keyless") is True,
            "since_ms": since,
        }

    async def knock(self, word: str, host: str | None = None) -> dict[str, Any]:
        """One knock with `word` where the key would be: at the door from inside the hub, or with `host` at
        `https://<host>/online/push` from outside. The door is first told of the word, so that it hands this
        one call on. Gives what came back: `code` (the answer's number, or None when nothing answered) and
        `refused` (it was the answer this hub gives a push without the key). Whether the knock reached this
        hub is for the caller to say: only it knows its word."""
        self._tell_words(word)
        url = self._door_url if host is None else f"https://{host}{PATH}"
        sent: dict[str, Any] = {
            "content": b'{"count": 0, "orders": []}',
            "headers": {"Authorization": word, "Content-Type": "application/json"},
        }
        nothing = {"url": url, "code": None, "refused": False, "late": False}
        if host is None:
            try:
                answer = await self._knocker().post(url, **sent)
            except httpx.TimeoutException:
                return {**nothing, "late": True}
            except (httpx.HTTPError, OSError):
                return nothing
        else:
            came = await self._outside(host, PATH, **sent)
            if isinstance(came, str):
                return {**nothing, "late": came == "late", "inside": came == "inside"}
            answer = came
        refused = False
        if answer.status_code == 401:
            try:
                refused = answer.json() == {"error": "refused"}
            except ValueError:
                refused = False
        return {"url": url, "code": answer.status_code, "refused": refused, "late": False}

    async def _outside(self, host: str, path: str, **sent: Any) -> httpx.Response | str:
        """One call from this hub to a name on the internet, as a try of the way in. The hub first looks
        where the name leads, and calls nothing that is not on the internet: a name can be made to lead to
        this very machine, to the printers or the router, or to a cloud's pages about itself. It then calls
        the address it looked at, under the name (so a name that is made to lead elsewhere a moment later
        changes nothing), follows no redirect, keeps no connection (`OUTSIDE`) and reads no more than
        the start of what comes back (`ANSWER_MOST`). Gives the answer (its number, and that start), or why
        there is none: `inside` (the name leads inside a building), `late`, `none`."""
        try:
            leads = [str(one) for one in await self._resolve(host)]
        except (OSError, UnicodeError):
            leads = []
        if not leads:
            return "none"
        if not all(on_the_internet(one) for one in leads):
            return "inside"
        headers = {**sent.pop("headers", {}), "Host": host, **OUTSIDE}
        for address in leads[:REACH_MOST]:
            at = f"[{address}]" if ":" in address else address
            try:
                async with self._knocker().stream(
                    "POST", f"https://{at}{path}", headers=headers, extensions={"sni_hostname": host}, **sent
                ) as answer:
                    start = b""
                    async for piece in answer.aiter_raw():
                        start += piece
                        if len(start) >= ANSWER_MOST:
                            break
                    return httpx.Response(answer.status_code, content=start[:ANSWER_MOST])
            except httpx.TimeoutException:
                return "late"
            except httpx.ConnectError:
                continue  # that address does not answer: the name's next one
            except (httpx.HTTPError, OSError):
                return "none"
        return "none"

    async def knock_twilio(self, word: str, knock: str) -> dict[str, Any]:
        """One knock the way Twilio comes, at the door from inside the hub: the hub's own text address
        (`/twilio/<word>/text`), with `knock` in it where Twilio would name a text. Gives the answer's
        `code` (None when nothing answered) and whether it was `late`. The address is not given back: it
        holds the hub's word, which goes to the hub's own door and nowhere else."""
        try:
            answer = await self._knocker().post(f"{self._door_at}/twilio/{word}/text", data={"Knock": knock})
        except httpx.TimeoutException:
            return {"code": None, "late": True}
        except (httpx.HTTPError, OSError):
            return {"code": None, "late": False}
        return {"code": answer.status_code, "late": False}

    async def knock_twilio_outside(self, knock: str, host: str) -> dict[str, Any]:
        """The same knock from outside, at `https://<host>/twilio/<knock>/text`. The hub's word for Twilio
        is not in it: whatever answers at a name a manager typed is shown a word made for this one try,
        which the door is told of first and lets in once. Gives the answer's `code`, whether it was `late`,
        and `inside` when the name leads inside a building and was not called."""
        self._tell_words(knock)
        came = await self._outside(
            host, f"/twilio/{knock}/text", content=b"", headers={"Content-Type": "application/x-www-form-urlencoded"}
        )
        if isinstance(came, str):
            return {"code": None, "late": came == "late", "inside": came == "inside"}
        return {"code": came.status_code, "late": False}


def wayin_from_env(environ: Mapping[str, str] | None = None) -> WayIn:
    """The hub's way in: the folders `/door` and `/tunnel` where the machine has them (`POS_DOOR_DIR`,
    `POS_TUNNEL_DIR`), and the door at `POS_DOOR_URL`."""
    env = os.environ if environ is None else environ
    return WayIn(
        _folder(env.get("POS_DOOR_DIR"), DOOR_DIR),
        _folder(env.get("POS_TUNNEL_DIR"), TUNNEL_DIR),
        door_url=(env.get("POS_DOOR_URL") or "").strip() or DOOR_URL,
    )


__all__ = [
    "ADDRESS_SETTING",
    "DOOR_DIR",
    "KEY_FILE",
    "KNOCK_FILE",
    "REASONS",
    "STATES",
    "STATUS_FILE",
    "TOKEN_FILE",
    "TUNNEL_DIR",
    "WayIn",
    "addresses_of",
    "clean_address",
    "digest_of",
    "mark_of",
    "on_the_internet",
    "wayin_from_env",
    "write_whole",
]
