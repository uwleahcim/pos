"""A call the database did not answer for is answered 503 `no_database`, in JSON, whatever part of the hub
the failure came up in (docs/hub-reliability.md, "The database").

PostgreSQL restarts, or is away for a while, and the hub is still there. A call that needed the database
then fails with one of psycopg's `OperationalError`s: no connection came within the hub's wait
(`pos.db.WAIT`), or the connection was cut under a question. Nothing answered for that, so the server did:
500, in plain text, with a page of where it happened in the log for every call. A screen could not tell it
from a fault of the hub's own, and neither could whoever read the log (audit of 2026-12-24, part 2,
finding 1).

`NoDatabase` answers it instead: 503 with `{"detail": {"error": "no_database", "message": ...}}`, and one
line in the log that names the call and what psycopg said.

- **Around the gate, not only around the routes.** The gate every call passes (`pos.api.screens`) and the
  reading of who is at the screen (`pos.api.auth`) ask the database before a route is reached. What fails
  there never comes by an exception handler of the routes, so this is a layer of its own, outside both.
- **Any `OperationalError`.** Besides a database that is away, that is a question PostgreSQL gave up on
  (a deadlock, a statement cancelled, no room left). None of them is the caller's doing and each may go
  through when asked again, which is what 503 says. A store that knows better catches its own first
  (`pos.sync.pgstore` turns a write on a standby into `ReadOnlyError`, answered 503 `read_only`).
- **The app** takes any answer of 500 or more as "this hub did not do it" and asks the location's other hub,
  or says that the hub is not answering (`lib/api/transport.dart`). 503 changes nothing there, and must not
  say `read_only`: that word tells a screen the hub is a standby.
- **An answer that has begun is left alone.** A stream that fails on its way out cannot be taken back:
  the failure goes on to the server as it came.
"""

from __future__ import annotations

import json
import logging
from collections.abc import Awaitable, Callable, MutableMapping
from typing import Any

from psycopg import OperationalError

log = logging.getLogger(__name__)

Scope = MutableMapping[str, Any]
Message = MutableMapping[str, Any]
Receive = Callable[[], Awaitable[Message]]
Send = Callable[[Message], Awaitable[None]]

WORDS = "The hub cannot reach its database just now. Try again in a moment."


class NoDatabase:
    """Answers 503 `no_database` for a call that failed on the database before its answer began (ASGI)."""

    def __init__(self, app: Callable[[Scope, Receive, Send], Awaitable[None]]) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        begun = False

        async def sending(message: Message) -> None:
            nonlocal begun
            begun = begun or message["type"] == "http.response.start"
            await send(message)

        try:
            await self.app(scope, receive, sending)
        except OperationalError as err:
            if begun:
                raise
            said = (str(err).strip().splitlines() or [""])[0]
            log.warning(
                "the database did not answer for %s %s (%s: %s)",
                scope.get("method", ""),
                scope.get("path", ""),
                type(err).__name__,
                said,
            )
            await _refuse(send)


async def _refuse(send: Send) -> None:
    body = json.dumps({"detail": {"error": "no_database", "message": WORDS}}).encode()
    headers = [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]
    await send({"type": "http.response.start", "status": 503, "headers": headers})
    await send({"type": "http.response.body", "body": body})


__all__ = ["NoDatabase"]
