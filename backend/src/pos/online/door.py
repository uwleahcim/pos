"""The push door: the one thing on a hub that a way in from outside the building may reach.

GloriaFood sends an accepted order to an address on the internet (docs/online-orders.md, "Push"). Whatever
brings that address to the hub, a tunnel or the restaurant's own router, must never be pointed at the hub's
API: that is the whole POS. It is pointed here instead. The door is a second, tiny server (`uvicorn --factory
pos.online.door:door_from_env`, the `door` service in infra/hub/docker-compose.yml) that does one thing:

- `POST /online/push` that carries this restaurant's key for pushes is handed on to the API's own
  `/online/push` on the hub's inside network, and the API's answer is handed back.

- A call of Twilio's whose path carries the hub's word for Twilio (`pos.online.twilio_way`: a text came,
  something became of one, or a picture of a text the restaurant is sending is fetched) is handed on to
  the API under the same path, with Twilio's signature on it and nothing else of its headers, and the
  API's answer is handed back: a few fixed letters for the first two, the picture for the third and
  nothing else of any answer.

- `GET /f/<token>/<name>` is a customer's phone following the link in a text to a file the restaurant
  sent them (`pos.online.file_links`). The token carries a mark and a day, and the door checks both
  itself: only a token the hub made, that has not run out, is asked for at the API, and the file is
  handed back as something to keep, never as a page to show.

Everything else is answered 404 with nothing in it: every other path, every other method, and so is every
call while the hub has no key for pushes, and every call of Twilio's kind while it has no word for Twilio.
There is no page that says what this is.

The door runs all the time, shut until the hub has a key for pushes, and it is told of that key by the API
(`pos.online.wayin`): a small file in a folder the door may only read (`/door/key.json`), which holds the
key's SHA-256 and not the key. The door looks at the file with every call, so a key a manager types in the
app (Location, Keys and connections) opens the door at once, and one that is removed shuts it; the door is
never restarted for it. A door that was told nothing yet goes by `POS_GLORIAFOOD_PUSH_KEY`, as it always
did. A file that cannot be read keeps the door shut. The word for Twilio is told the same way, in a second
file beside the first (`/door/twilio.json`), and without that file no call of Twilio's kind gets in. The key
the links to files are marked with is in that second file too, and without it no link leads anywhere.

A push without the key is answered here, 401, and that is the end of it: it is not read, and nothing of it
is handed on, however many come (docs/security.md, "The door"). The door is on the internet and the API is
the whole POS, so nobody without the key makes the API do anything. The door counts what it turns away, and
the API asks it for that count now and then, so that the hub's status can say that pushes are being turned
away (`pos.online.service`). A push that says it is bigger than a push may be, or turns out to be, is
answered 413 and is not handed on.

Two words of the API's own get an answer without the key, and the API leaves the door the SHA-256 of each in
a third file, `knock.json` (`pos.online.wayin`): the word it asks the door's count with, which never leaves
the hub, and a word for each try of the way in ("Try the way in"), good for half a minute and for one call,
which is handed on to the API as a push with nothing in it so that the API sees its own word arrive.

Nothing is kept here and nothing is written to a log but the line a server writes for each call (the time,
the path, the answer's number): no header, no body, no key. The hub's word for Twilio is in a path, so it is
taken out of that line before the line is written (`pos.online.twilio_way.hush`), and so is a link's token.
"""

from __future__ import annotations

import hmac
import json
import os
import re
import time
from collections.abc import Awaitable, Callable, MutableMapping
from pathlib import Path
from typing import Any

import httpx
from starlette.requests import Request
from starlette.responses import JSONResponse, Response

from . import file_links
from .gloriafood import PUSH_MOST, allowed, push_key_from_env
from .tunnel import digest_of
from .twilio_way import CALL_MOST, PATHS, SENT_KINDS, SENT_NAME, TWIML, hush

PATH = "/online/push"
INSIDE = "http://api:8000"
"""Where the API is, seen from the door's container."""
WAIT_SECONDS = 12.0
"""How long the API is waited for: GloriaFood itself waits fifteen seconds for the door."""
ANSWER_MOST = 2_000
"""The most of an answer of the API's that is handed back. Its answers to a push are a few words."""

DOOR_DIR = "/door"
"""Where the API leaves the door its word (`POS_DOOR_DIR` names another place). The volume `pos-door`."""
KEY_FILE = "key.json"
TWILIO_FILE = "twilio.json"
KNOCK_FILE = "knock.json"
"""Where the API leaves the SHA-256 of its own words: the one it asks the door with, and its tries."""
KNOCKS_MOST = 8
"""The most tries of the way in the door knows at a time: a manager presses a button for each."""
"""Where the API leaves the SHA-256 of the hub's word for Twilio."""
SIGNATURE_MOST = 200
"""The most of a signature of Twilio's that is handed on: its own is 28 letters."""
PICTURE_MOST = 6_000_000
"""The most of a picture that is handed out, in bytes: Twilio takes five million of a whole text."""
_DIGEST = re.compile(r"^[0-9a-f]{64}$")
_KIND = re.compile(r"^[a-z0-9][a-z0-9.+-]{0,80}/[a-z0-9][a-z0-9.+-]{0,80}$")
_NAMED = re.compile(r'^(attachment|inline); filename="[A-Za-z0-9._-]{1,64}"$')
"""What the API may say a linked file is and is called: nothing else of its headers is handed on."""
KEPT_APART = {
    "Cache-Control": "private, no-store",
    "X-Content-Type-Options": "nosniff",
    "Content-Security-Policy": "sandbox; default-src 'none'",
    "Referrer-Policy": "no-referrer",
    "X-Robots-Tag": "noindex, nofollow",
}
"""What goes with every file a link hands out: it is not kept on the way, it is what it says it is and
nothing else, it runs nothing, and no search engine lists it."""

Scope = MutableMapping[str, Any]
Receive = Callable[[], Awaitable[MutableMapping[str, Any]]]
Send = Callable[[MutableMapping[str, Any]], Awaitable[None]]


class Told:
    """What the API told the door of the key for pushes, read again whenever the file changed."""

    def __init__(self, path: Path) -> None:
        self._path = path
        self._stamp: tuple[int, int, int] | None = None
        self._digest: str | None = None
        self._links: str | None = None

    def links(self) -> str | None:
        """The key the links to files are marked with, where the file beside Twilio's word holds one and
        holds the word too. None otherwise: no link leads anywhere then."""
        _, digest = self.now()
        return self._links if digest is not None else None

    def now(self) -> tuple[bool, str | None]:
        """Whether the door was told anything, and the key's SHA-256: None when the hub has no key for
        pushes, and when what was left cannot be read."""
        try:
            found = os.stat(self._path)
        except FileNotFoundError:
            self._stamp = None
            return False, None
        except OSError:
            return True, None
        stamp = (found.st_mtime_ns, found.st_size, found.st_ino)
        if stamp != self._stamp:
            digest, links = None, None
            try:
                told = json.loads(self._path.read_bytes()[:1000])
                given = told.get("sha256") if isinstance(told, dict) else None
                if isinstance(given, str) and _DIGEST.fullmatch(given):
                    digest = given
                key = told.get("links") if isinstance(told, dict) else None
                if isinstance(key, str) and file_links.KEY.fullmatch(key):
                    links = key
            except (OSError, ValueError):
                digest, links = None, None
            self._stamp, self._digest, self._links = stamp, digest, links
        return True, self._digest


class Words:
    """The API's own words as it left them (`KNOCK_FILE`), read again whenever the file changed: the SHA-256
    of the word it asks the door with (`inside`), and of each try of the way in with until when it is good."""

    def __init__(self, path: Path) -> None:
        self._path = path
        self._stamp: tuple[int, int, int] | None = None
        self._inside: str | None = None
        self._knocks: list[tuple[str, int]] = []

    def now(self) -> tuple[str | None, list[tuple[str, int]]]:
        """The word for asking and the tries. None and none when nothing was left, or nothing readable."""
        try:
            found = os.stat(self._path)
        except OSError:
            self._stamp, self._inside, self._knocks = None, None, []
            return None, []
        stamp = (found.st_mtime_ns, found.st_size, found.st_ino)
        if stamp != self._stamp:
            inside, knocks = None, []
            try:
                told = json.loads(self._path.read_bytes()[:4000])
            except (OSError, ValueError):
                told = None
            if isinstance(told, dict):
                given = told.get("inside")
                if isinstance(given, str) and _DIGEST.fullmatch(given):
                    inside = given
                listed = told.get("knocks")
                for one in listed[:KNOCKS_MOST] if isinstance(listed, list) else []:
                    digest, until = (one.get("sha256"), one.get("until_ms")) if isinstance(one, dict) else (None, None)
                    if isinstance(digest, str) and _DIGEST.fullmatch(digest) and type(until) is int:
                        knocks.append((digest, until))
            self._stamp, self._inside, self._knocks = stamp, inside, knocks
        return self._inside, self._knocks


class Door:
    """The door as a server (ASGI). `to` is the API's address on the inside. What a push must carry is what
    the API left in `told` (the key's SHA-256), and until it left anything, `key` (None: the door is shut).
    What a call of Twilio's must carry in its path is what the API left in `twilio` (the word's SHA-256);
    without it there is no such call. `knocks` is where the API leaves its own words (`Words`); without it
    every call without the key is turned away. `client` and `now` are for the tests, which stand an API
    behind it and move the clock by hand."""

    def __init__(
        self,
        *,
        to: str = INSIDE,
        key: str | None = None,
        told: Path | None = None,
        twilio: Path | None = None,
        knocks: Path | None = None,
        client: httpx.AsyncClient | None = None,
        now: Callable[[], int] = lambda: int(time.time() * 1000),
    ) -> None:
        self._inside_at = to.rstrip("/")
        self._to = self._inside_at + PATH
        self._key = key or None
        self._told = Told(told) if told is not None else None
        self._twilio = Told(twilio) if twilio is not None else None
        self._words = Words(knocks) if knocks is not None else None
        self._client = client
        self._now = now
        # what was turned away since the door started: how many, when the last, and whether that one
        # carried anything at all where the key would be. Kept here, and told only to the API's own word.
        self._since_ms = now()
        self._refused = 0
        self._refused_ms: int | None = None
        self._keyless = False
        self._handed: dict[str, int] = {}  # the tries that were handed on already, until each runs out

    def _judge(self, authorization: str | None) -> tuple[bool, bool]:
        """Whether the door is open at all, and whether this call carries the key. The comparison takes the
        same time whatever was sent."""
        said, digest = self._told.now() if self._told is not None else (False, None)
        if not said:
            return self._key is not None, allowed(authorization, self._key)
        if digest is None:
            return False, False
        given = (authorization or "").strip()
        return True, bool(given) and hmac.compare_digest(digest_of(given), digest)

    def _own(self, authorization: str | None) -> str | None:
        """Whether a call without the key carries a word of the API's own: `inside` for the word it asks the
        door with, `knock` for a try of the way in that is still good and was not handed on before."""
        given = (authorization or "").strip()
        if not given or self._words is None:
            return None
        inside, knocks = self._words.now()
        digest = digest_of(given)
        if inside is not None and hmac.compare_digest(digest, inside):
            return "inside"
        now = self._now()
        for known, until in knocks:
            if hmac.compare_digest(digest, known) and until > now:
                if known in self._handed:
                    return None  # once: whoever saw the word on its way gets nothing for it
                self._handed = {one: till for one, till in self._handed.items() if till > now}
                self._handed[known] = until
                return "knock"
        return None

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] == "lifespan":
            await self._lifespan(receive, send)
            return
        if scope["type"] != "http":
            return  # no sockets, nothing else: whoever asks is left without an answer
        request = Request(scope, receive)
        response = await self._answer(request)
        await response(scope, receive, send)

    async def _answer(self, request: Request) -> Response:
        if request.url.path != PATH:
            linked = file_links.PATH.fullmatch(request.url.path)
            if linked is not None:
                return await self._file(request, linked[1])
            return await self._from_twilio(request)
        if request.method != "POST":
            return Response(status_code=404)
        authorization = request.headers.get("authorization")
        is_open, with_key = self._judge(authorization)
        if not is_open:
            return Response(status_code=404)
        body: bytes | None = b""
        if with_key:
            body = await body_of(request)
            if body is None:
                return JSONResponse({"error": "too_big"}, 413)
        else:
            whose = self._own(authorization)
            if whose == "inside":
                # the API asks what the door turned away: its own word, on the hub's inside network
                said = {"refused": self._refused, "at_ms": self._refused_ms, "keyless": self._keyless}
                return JSONResponse({**said, "since_ms": self._since_ms})
            if whose is None:
                # turned away here: not read, not handed on, and the API is not called for it
                self._refused += 1
                self._refused_ms = self._now()
                self._keyless = not (authorization or "").strip()
                return JSONResponse({"error": "refused"}, 401)
            # a try of the hub's own way in: handed on with nothing in it, so the API sees its word arrive
        headers = {"Content-Type": request.headers.get("content-type") or "application/json"}
        if authorization is not None:
            headers["Authorization"] = authorization
        try:
            inside = await self._inside().post(self._to, content=body, headers=headers)
        except httpx.TimeoutException:
            return JSONResponse({"error": "late"}, 504)
        except httpx.HTTPError:
            return JSONResponse({"error": "down"}, 502)
        if len(inside.content) > ANSWER_MOST or not inside.headers.get("content-type", "").startswith(
            "application/json"
        ):
            return JSONResponse({"error": "trouble"}, 502)
        return Response(inside.content, inside.status_code, media_type="application/json")

    async def _from_twilio(self, request: Request) -> Response:
        """A call of Twilio's kind: handed on when its path carries the hub's word for Twilio, and
        otherwise not found, like every path there is nothing behind. What comes back is the API's number
        and, of its answer, only what Twilio is to have: the fixed "nothing to send back" for a call about
        a text, and a picture for a picture."""
        found = PATHS.fullmatch(request.url.path)
        if found is None or self._twilio is None:
            return Response(status_code=404)
        _, digest = self._twilio.now()
        if digest is None:
            return Response(status_code=404)
        if not hmac.compare_digest(digest_of(found[1]), digest):
            # not the hub's word. A try of the hub's own way in from outside carries a word made for that
            # one call where the hub's would be (`pos.online.wayin`): that call gets in, once
            if found[2] != "text" or request.method != "POST" or self._own(found[1]) != "knock":
                return Response(status_code=404)
        to = self._inside_at + request.url.path
        about_text = found[2] in ("text", "status")
        if request.method not in (("POST",) if about_text else ("GET", "HEAD")):
            return Response(status_code=404)
        try:
            if about_text:
                body = await body_of(request, CALL_MOST)
                if body is None:
                    return Response(status_code=413)
                kind = request.headers.get("content-type") or "application/x-www-form-urlencoded"
                headers = {"Content-Type": kind}
                signature = request.headers.get("x-twilio-signature", "")
                if signature and len(signature) <= SIGNATURE_MOST:
                    headers["X-Twilio-Signature"] = signature  # Twilio's own, for the API to check
                inside = await self._inside().post(to, content=body, headers=headers)
            else:
                # Twilio asks with HEAD first: the API is asked the same way, and sends no picture for it
                inside = await self._inside().request(request.method, to)
        except httpx.TimeoutException:
            return Response(status_code=504)
        except httpx.HTTPError:
            return Response(status_code=502)
        if inside.status_code != 200:
            return Response(status_code=inside.status_code if inside.status_code in (403, 404, 410) else 502)
        if about_text:
            return Response(TWIML, 200, media_type="text/xml")
        kind = inside.headers.get("content-type", "").split(";")[0].strip().lower()
        headers = {"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"}  # the picture's
        named = inside.headers.get("content-disposition", "")
        if SENT_NAME.fullmatch(named):
            headers["Content-Disposition"] = named  # a file's name, for the customer's phone to show it under
        if request.method == "HEAD":
            # what the picture is and how much it weighs, by what the API says of it; nothing of it came
            weighs = inside.headers.get("content-length", "")
            if kind not in SENT_KINDS or not weighs.isdigit() or int(weighs) > PICTURE_MOST:
                return Response(status_code=502)
            return Response(b"", 200, media_type=kind, headers={**headers, "Content-Length": weighs})
        if kind not in SENT_KINDS or len(inside.content) > PICTURE_MOST:
            return Response(status_code=502)
        return Response(inside.content, 200, media_type=kind, headers=headers)

    async def _file(self, request: Request, token: str) -> Response:
        """A customer's phone following a link to a file. Not found unless the token is one the hub made
        and has not run out: the door sees that by the token's own mark, and asks the API for nothing
        before. What comes back is the file, what it is, what it is called, and nothing else of the
        API's answer."""
        key = self._twilio.links() if self._twilio is not None else None
        if key is None or request.method not in ("GET", "HEAD"):
            return Response(status_code=404)
        if not file_links.good(key, token, self._now() / 1000):
            return Response(status_code=404)
        try:
            inside = await self._inside().request(request.method, self._inside_at + request.url.path)
        except httpx.TimeoutException:
            return Response(status_code=504)
        except httpx.HTTPError:
            return Response(status_code=502)
        if inside.status_code != 200:
            return Response(status_code=404 if inside.status_code in (404, 410) else 502)
        kind = inside.headers.get("content-type", "").split(";")[0].strip().lower()
        named = inside.headers.get("content-disposition", "")
        if not _KIND.fullmatch(kind) or not _NAMED.fullmatch(named):
            return Response(status_code=502)
        headers = {**KEPT_APART, "Content-Disposition": named}
        if request.method == "HEAD":
            weighs = inside.headers.get("content-length", "")
            if not weighs.isdigit() or int(weighs) > file_links.FILE_MOST:
                return Response(status_code=502)
            return Response(b"", 200, media_type=kind, headers={**headers, "Content-Length": weighs})
        if len(inside.content) > file_links.FILE_MOST:
            return Response(status_code=502)
        return Response(inside.content, 200, media_type=kind, headers=headers)

    def _inside(self) -> httpx.AsyncClient:
        if self._client is None:
            self._client = httpx.AsyncClient(timeout=WAIT_SECONDS)
        return self._client

    async def _lifespan(self, receive: Receive, send: Send) -> None:
        while True:
            message = await receive()
            if message["type"] == "lifespan.startup":
                await send({"type": "lifespan.startup.complete"})
            elif message["type"] == "lifespan.shutdown":
                if self._client is not None:
                    await self._client.aclose()
                await send({"type": "lifespan.shutdown.complete"})
                return


async def body_of(request: Request, most: int = PUSH_MOST) -> bytes | None:
    """What a push holds, or None for one that is bigger than a push may be (`most`, in bytes): by what
    it says of itself, or by what actually comes."""
    said = request.headers.get("content-length", "")
    if said.isdigit() and int(said) > most:
        return None
    parts: list[bytes] = []
    size = 0
    async for part in request.stream():
        size += len(part)
        if size > most:
            return None
        parts.append(part)
    return b"".join(parts)


def door_from_env(environ: MutableMapping[str, str] | None = None) -> Door:
    """The hub's door: the API at `POS_DOOR_TO` (the `api` service unless set), open for the key the API
    tells it of in `POS_DOOR_DIR` (`/door` unless set), and until it is told anything, for the key in
    `POS_GLORIAFOOD_PUSH_KEY`. Shut without one. Twilio's calls get in once the API left its word for them
    in the same folder, and so do the API's own words (`KNOCK_FILE`)."""
    env = os.environ if environ is None else environ
    folder = Path((env.get("POS_DOOR_DIR") or "").strip() or DOOR_DIR)
    hush()
    return Door(
        to=(env.get("POS_DOOR_TO") or INSIDE).strip(),
        key=push_key_from_env(env),
        told=folder / KEY_FILE,
        twilio=folder / TWILIO_FILE,
        knocks=folder / KNOCK_FILE,
    )
