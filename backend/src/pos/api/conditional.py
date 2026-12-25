"""A read that has not changed is answered with `304 Not Modified` and no body.

The screens poll: the open orders, the floor and the open check every two seconds, the menu when an order
opens. Most of those answers are the same as the one before, and the same answer sent again is bytes on the
network, a decode and a redraw on every screen for nothing. Every JSON answer to a GET therefore carries an
`ETag` (a hash of its bytes), and a client that sends it back in `If-None-Match` gets 304 while the answer
is still the same. A client that sends nothing gets what it always got.

The answer is still worked out to be compared, so this saves the network and the screen, not the hub: the
reads the screens poll are made cheap in the order log's own index (`pos.sync`).

`polled` writes the answer to such a read: the floor, a check, the menu, the staff.

Two answers are too large to be written for every caller. Every dish at once is over nine megabytes for
this restaurant's menu, and every screen asks for it in the instant it hears that the menu was saved. The
list of the day's checks is a megabyte and a half late on a busy day, and every screen that shows it asks
for it whenever an order changes. `written` writes such an answer once and `answered` gives it to each
caller: the same `ETag`, the same 304, and the bytes compressed as the gzip middleware would have sent
them, which it and the class below then leave as they are (an answer that names its own `ETag` and
`Content-Encoding` is passed on untouched). For these two a 304 costs the hub nothing but the look whether
anything changed. `written_from` does the same for an answer that is JSON already: the list of checks is
put together from its checks as they were written before (`as_json`, one check at a time), so a change
writes one check (`pos.api.orders.Lists`).
"""

from __future__ import annotations

import gzip
import json
from dataclasses import dataclass
from hashlib import blake2b
from typing import Any

from fastapi import Request, Response
from fastapi.encoders import jsonable_encoder

Scope = dict[str, Any]
Message = dict[str, Any]


def etag_of(body: bytes) -> str:
    """Weak, because the same answer also travels compressed (the gzip middleware sits outside this one)."""
    return f'W/"{blake2b(body, digest_size=12).hexdigest()}"'


def _matches(wanted: str, etag: str) -> bool:
    bare = etag.removeprefix("W/")
    return any(tag.strip().removeprefix("W/") == bare for tag in wanted.split(","))


class ConditionalGet:
    def __init__(self, app: Any) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Any, send: Any) -> None:
        if scope["type"] != "http" or scope["method"] != "GET":
            await self.app(scope, receive, send)
            return
        wanted = next((v.decode("latin-1") for k, v in scope["headers"] if k == b"if-none-match"), "")
        start: Message | None = None  # held back until the whole body is here
        chunks: list[bytes] = []

        async def held(message: Message) -> None:
            nonlocal start
            if message["type"] == "http.response.start":
                headers = dict(message.get("headers", ()))
                json = headers.get(b"content-type", b"").startswith(b"application/json")
                if message["status"] == 200 and json and b"etag" not in headers:
                    start = message
                    return
            elif message["type"] == "http.response.body" and start is not None:
                chunks.append(message.get("body", b""))
                if message.get("more_body"):
                    return
                body = b"".join(chunks)
                etag = etag_of(body)
                first, start = start, None
                kept = [(k, v) for k, v in first.get("headers", ()) if k != b"content-length"]
                if wanted and _matches(wanted, etag):
                    unchanged = [(k, v) for k, v in kept if k != b"content-type"]
                    await send({**first, "status": 304, "headers": [*unchanged, (b"etag", etag.encode())]})
                    await send({"type": "http.response.body", "body": b""})
                    return
                length = (b"content-length", str(len(body)).encode())
                await send({**first, "headers": [*kept, length, (b"etag", etag.encode())]})
                await send({"type": "http.response.body", "body": body})
                return
            await send(message)

        await self.app(scope, receive, held)


def as_json(content: Any) -> bytes:
    """`content` written to JSON as every answer here is written: nothing between its parts, every letter
    as it is. Written so, the parts of a list joined by commas are the list written whole."""
    body = json.dumps(content, ensure_ascii=False, allow_nan=False, separators=(",", ":"), default=jsonable_encoder)
    return body.encode("utf-8")


def polled(content: Any) -> Response:
    """The answer to a read the screens poll, written straight to JSON. Handing FastAPI the same dict has it
    walk and validate every value first, which for forty open checks took ten times as long as writing them
    (21 ms against 2 ms, measured 2026-11-12); the bytes are the same."""
    return Response(as_json(content), media_type="application/json")


PACKED = 5
"""The gzip level a written answer is kept at: the one the hub's middleware sends every other answer at."""


@dataclass(frozen=True, slots=True)
class Written:
    """An answer as it travels, written once for every caller that is to get it: the `ETag` of its JSON, and
    that JSON compressed. Only the compressed bytes are kept (every dish at once: under 200 kilobytes of over
    nine megabytes); nearly every caller takes them as they are."""

    etag: str
    packed: bytes


def written_from(body: bytes) -> Written:
    """An answer that is JSON already, as it travels: tagged and compressed as `written` does it."""
    return Written(etag_of(body), gzip.compress(body, compresslevel=PACKED, mtime=0))


def written(content: Any) -> Written:
    return written_from(as_json(content))


def answered(request: Request, kept: Written) -> Response:
    """`kept` as this caller gets it: 304 with no body when it says it has that answer (`If-None-Match`),
    the compressed bytes when it accepts gzip (the app does), and otherwise the JSON unpacked again."""
    tag = {"ETag": kept.etag}
    if _matches(request.headers.get("if-none-match", ""), kept.etag):
        return Response(status_code=304, headers=tag)
    if "gzip" in request.headers.get("accept-encoding", ""):
        packed = {**tag, "Content-Encoding": "gzip", "Vary": "Accept-Encoding"}
        return Response(kept.packed, media_type="application/json", headers=packed)
    return Response(gzip.decompress(kept.packed), media_type="application/json", headers=tag)
