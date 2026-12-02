"""How much the hub takes of one call (docs/security.md, "How much the hub takes").

Anybody on the restaurant's network can call the hub, and a call is read into memory before the hub knows
what it is. So a call is weighed first: by what it says of itself (`Content-Length`), which costs nothing,
and by what actually comes, for one that does not say or says less. Past the most it is answered 413
`too_large` and the rest of it is never asked for.

`BodyCap` is the outermost thing a call meets, before it is unzipped, parsed or handed to any of the hub's
own code. What a call's parts may weigh (a picture, a workbook, a batch of operations) is said where each
is read; the numbers that more than one place needs are here.

`few_enough` is what the order log's call depends on (`pos.api.ops`): a batch of more operations than one
call carries is refused before any of them is looked at.
"""

from __future__ import annotations

import json
from collections.abc import Awaitable, Callable, Mapping, MutableMapping
from typing import Any

from fastapi import HTTPException, Request

BODY_MOST = 8_000_000
"""The most any call may weigh, in bytes. The heaviest a screen sends is a text with its pictures: four and
a half million bytes of pictures (`pos.texts.SEND_BYTES`), a third more as the letters they travel as."""
SMALLER: Mapping[str, int] = {"/events/photos": 400_000, "/signin/face": 700_000}
"""The calls that anybody may make and that carry one small picture: each has a most of its own, a little
over what its picture may weigh as letters (`pos.identity.photos.MAX_BYTES`, `pos.api.faces.MAX_FRAME`)."""
OPS_MOST = 2_000
"""The most operations one call to an order's log carries. A screen sends an order's operations as it makes
them, a few at a time; one that was offline all evening sends that order's in one call, some hundreds for
the largest party. Past this it is not one order."""

Scope = MutableMapping[str, Any]
Message = MutableMapping[str, Any]
Receive = Callable[[], Awaitable[Message]]
Send = Callable[[Message], Awaitable[None]]


class BodyCap:
    """Weighs every call that carries something before the hub reads it (ASGI). `most` is for every path
    that `smaller` does not name."""

    def __init__(
        self,
        app: Callable[[Scope, Receive, Send], Awaitable[None]],
        *,
        most: int = BODY_MOST,
        smaller: Mapping[str, int] = SMALLER,
    ) -> None:
        self.app = app
        self._most = most
        self._smaller = dict(smaller)

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or scope.get("method") in ("GET", "HEAD", "OPTIONS"):
            await self.app(scope, receive, send)
            return
        most = self._smaller.get(scope.get("path", ""), self._most)
        said = next((value for name, value in scope.get("headers") or () if name == b"content-length"), b"")
        if said.isdigit() and int(said) > most:
            await _refuse(send, most)  # by its own word: nothing of it is read
            return
        taken = 0
        cut = started = refused = False

        async def weighed() -> Message:
            nonlocal taken, cut
            if cut:
                return {"type": "http.disconnect"}
            message = await receive()
            if message["type"] == "http.request":
                taken += len(message.get("body") or b"")
                if taken > most:
                    # more came than a call may carry: the hub's own code is told the caller went away,
                    # and nothing more is asked of the caller
                    cut = True
                    return {"type": "http.disconnect"}
            return message

        async def answered(message: Message) -> None:
            nonlocal started, refused
            if cut and not started:
                if not refused:
                    refused = True
                    await _refuse(send, most)  # whatever the hub's own code made of the cut, this is the answer
                return
            if message["type"] == "http.response.start":
                started = True
            await send(message)

        try:
            await self.app(scope, weighed, answered)
        except Exception:
            if not cut:
                raise
        if cut and not started and not refused:
            await _refuse(send, most)


async def _refuse(send: Send, most: int) -> None:
    body = json.dumps({"detail": {"error": "too_large", "most": most}}).encode()
    headers = [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]
    await send({"type": "http.response.start", "status": 413, "headers": [*headers, (b"connection", b"close")]})
    await send({"type": "http.response.body", "body": body})


async def few_enough(request: Request) -> None:
    """Refuses (413 `too_many`) a batch of more operations than one call carries, before any of them is
    looked at (`POST /orders/{id}/ops` depends on it, and what a call depends on comes before its body is
    checked). A list of things that are no operations is answered with a line for every field each of them
    lacks: 400,000 `{}`, 1.2 MB to send, cost the hub half a minute and two gigabytes to refuse one by one."""
    try:
        sent = await request.json()  # the framework's own copy when it is JSON: read and parsed once
    except ValueError:
        return  # no JSON at all: the framework says so
    if isinstance(sent, list) and len(sent) > OPS_MOST:
        message = f"One call carries at most {OPS_MOST} operations."
        raise HTTPException(413, {"error": "too_many", "most": OPS_MOST, "message": message})


__all__ = ["BODY_MOST", "OPS_MOST", "SMALLER", "BodyCap", "few_enough"]
