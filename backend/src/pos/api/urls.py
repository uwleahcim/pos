"""A call whose path or query holds a NUL is turned away before any of the hub's own code reads it
(docs/operations.md, "At the door").

A path names a thing by its id (`/orders/{order_id}`) and a query says which ones are asked for. Neither is
ever written with a NUL in it by a screen: an id is made of letters and digits, and nobody types a NUL. But
anybody on the restaurant's network can write `%00` into an address, and PostgreSQL takes no NUL in a
`text` column, not even to look one up. So the store's question failed and the call was answered 500: 29 of
the 58 calls that take an id in their path, and `GET /print/log/paper` by its query, on a hub that keeps
everything in PostgreSQL (2026-12-10). The stores in memory answered as for any id nobody has: that there
is no such thing, or with what a new one starts with.

`NoNul` refuses such a call with 422 `bad_url`, the same on both kinds of store, and reads nothing of it.

- **Refused, and not cleaned.** The text of a body is cleaned (`pos.api.bodies`), because a step of an
  order that is refused is set aside on the screen. An address is not words somebody typed. One with a NUL
  taken out would name another thing than the one that was asked for.
- **Half of a surrogate pair does not come this way.** An address is bytes, read as UTF-8, and what is no
  UTF-8 in it is read as U+FFFD by the server before the hub sees it.
- **Just inside the weighing** (`pos.api.limits.BodyCap`), which stays the first thing a call meets.

What is not read here: a form (Twilio's calls) and a body a route reads as bytes, as `pos.api.bodies` says.
"""

from __future__ import annotations

import json
from collections.abc import Awaitable, Callable, MutableMapping
from typing import Any

Scope = MutableMapping[str, Any]
Message = MutableMapping[str, Any]
Receive = Callable[[], Awaitable[Message]]
Send = Callable[[Message], Awaitable[None]]

WORDS = "That is no address of the hub: there is a NUL in it."


class NoNul:
    """Turns away a call whose path or query holds a NUL (ASGI), with nothing of it read.

    The path comes with `%00` already read as a NUL. The query comes as it was written, so there it is
    looked for both ways: `%00` is read as a NUL wherever it stands."""

    def __init__(self, app: Callable[[Scope, Receive, Send], Awaitable[None]]) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] == "http":
            query = scope.get("query_string") or b""
            if "\x00" in scope.get("path", "") or b"%00" in query or b"\x00" in query:
                await _refuse(send)
                return
        await self.app(scope, receive, send)


async def _refuse(send: Send) -> None:
    body = json.dumps({"detail": {"error": "bad_url", "message": WORDS}}).encode()
    headers = [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]
    await send({"type": "http.response.start", "status": 422, "headers": [*headers, (b"connection", b"close")]})
    await send({"type": "http.response.body", "body": body})


__all__ = ["NoNul"]
