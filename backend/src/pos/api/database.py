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
- **A write the order log did not take in time** (`pos.sync.pgstore.StuckError`, docs/hub-reliability.md,
  "A write that is held up") is one of those errors too, and is answered with a word of its own: 503
  `not_written`. The database is there and answers what is read; it is this write that did not go
  through, and nothing of it is stored. To the app it is a 503 like the other, and the screen sends the
  step again. No line is written for the call: the log's store says once that it is stuck and once that
  it is over, where a line a call would be hundreds a minute.
"""

from __future__ import annotations

import json
import logging
from collections.abc import Awaitable, Callable, MutableMapping
from typing import Any

from psycopg import OperationalError

from ..sync.pgstore import StuckError

log = logging.getLogger(__name__)

Scope = MutableMapping[str, Any]
Message = MutableMapping[str, Any]
Receive = Callable[[], Awaitable[Message]]
Send = Callable[[Message], Awaitable[None]]

WORDS = "The hub cannot reach its database just now. Try again in a moment."
AWAY = {"error": "no_database", "message": WORDS}

NOT_WRITTEN = "The hub cannot write this down just now. Try again in a moment."
STUCK = {"error": "not_written", "message": NOT_WRITTEN}


class NoDatabase:
    """Answers 503 `no_database` for a call that failed on the database before its answer began (ASGI), and
    503 `not_written` for one whose write the order log did not take in time."""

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
            if isinstance(err, StuckError):
                await _refuse(send, STUCK)
                return
            said = (str(err).strip().splitlines() or [""])[0]
            log.warning(
                "the database did not answer for %s %s (%s: %s)",
                scope.get("method", ""),
                scope.get("path", ""),
                type(err).__name__,
                said,
            )
            await _refuse(send, AWAY)


async def _refuse(send: Send, detail: dict[str, str]) -> None:
    body = json.dumps({"detail": detail}).encode()
    headers = [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]
    await send({"type": "http.response.start", "status": 503, "headers": headers})
    await send({"type": "http.response.body", "body": body})


__all__ = ["NoDatabase"]
