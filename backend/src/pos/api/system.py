"""The hub itself on the wire: whether it is up, the change feed, the screens it hears from, the texts it sent.

- `GET /health`: `status`, the log's `cursor`, the hub's `role` (primary, replica or memory), its `node`, how
  many `screens` hold the change feed open and, with a database, its `schema`. `hubctl` and the screens ask it
  to know which hub is in charge.
- `GET /live?device=`: the change feed, a stream of server-sent events a screen holds open instead of polling
  (`pos.api.feed`). 503 `busy` when as many screens listen as the hub holds streams for (`Live`).
- `GET /devices`: the screens the hub hears from, for a manager to pick one.
- `GET /messages` (manager token): the texts the hub sent, or would have, newest first.
"""

from __future__ import annotations

import os
from collections.abc import Mapping
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.responses import JSONResponse, StreamingResponse
from starlette.types import Receive, Scope, Send

from ..devices import DevicesSeen
from ..messaging import LogMessenger, Messenger
from .answers import gives
from .answers.screens import DevicesHeard
from .answers.system import Health, TextsSent
from .auth import a_manager
from .feed import ChangeFeed

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore

BUSY = {"error": "busy", "message": "Too many screens are listening."}


class Live(StreamingResponse):
    """The change feed's answer (`GET /live`): a stream that takes its place among the hub's streams as it
    starts and gives it back when it ends.

    Whether there is a place is settled in the same breath as the place is taken (`ChangeFeed.admit`), so
    screens that all ask at once get no more streams than the hub holds: the one too many is answered 503
    `busy` here, where nothing was sent yet. And the place is given back in a `finally` around the whole
    answer, not in the stream's own: a screen that is gone before the first line never starts the stream."""

    # Not kept by anything on the way, and not held back by a proxy that buffers (nginx reads the last).
    UNKEPT = {"Cache-Control": "no-store", "X-Accel-Buffering": "no"}

    def __init__(self, feed: ChangeFeed, hello: Mapping[str, Any]) -> None:
        super().__init__(iter(()), media_type="text/event-stream", headers=dict(self.UNKEPT))
        self._feed, self._hello = feed, hello

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        screen = self._feed.admit()
        if screen is None:
            await JSONResponse({"detail": BUSY}, 503)(scope, receive, send)
            return
        self.body_iterator = self._feed.stream(self._hello, screen)
        try:
            await super().__call__(scope, receive, send)
        finally:
            self._feed.leave(screen)


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    devices: DevicesSeen
    feed: ChangeFeed
    menu: MenuService
    messenger: Messenger
    store: OpStore | PgOpStore


def add_system(app: FastAPI) -> None:
    """`GET /health`, `/live`, `/devices` and `/messages`."""
    hub: Needs = app.state

    @app.get("/health", responses=gives(Health))
    def health() -> dict[str, Any]:
        """`role` is primary (takes orders), replica (reads only, a standby hub) or memory (no database);
        `screens` counts the terminals holding the change feed open (`/live`) on this process; `schema`,
        where there is a database, is the newest migration it has (`pos.migrations`, docs/migrations.md)."""
        store = hub.store
        role = getattr(store, "role", "memory")
        answer = {
            "status": "ok",
            "cursor": store.cursor,
            "role": role,
            "node": os.environ.get("POS_NODE", ""),
            "screens": hub.feed.screens,
        }
        schema = getattr(store, "schema", None)
        if schema is not None:
            answer["schema"] = schema
        return answer

    @app.get("/live")
    def live(device: str = Query("", max_length=120)) -> StreamingResponse:
        """The change feed: a stream of server-sent events a screen holds open instead of polling. `hello`
        first, with the log's cursor, the menu's revision and how often the hub writes when there is no news
        (`heartbeat`, seconds); then a `changed` naming the orders that changed and the `topics` (`menu`,
        `settings`) whenever something does, and a comment line every `heartbeat` seconds otherwise. The
        screen reads what changed with the calls it always used, and reads everything once on `hello` (and
        on a `changed` with `everything`). See `pos.api.feed`."""
        if hub.feed.full:
            # As many screens hold it open as a location could have: this one asks as it did before the feed.
            # Said early here to save the reads below; the place itself is taken when the stream starts (`Live`).
            raise HTTPException(503, BUSY)
        if device:
            hub.devices.heard(device)
        store = hub.store
        hello = {
            "cursor": store.cursor,
            "menu": hub.menu.revision,
            "role": getattr(store, "role", "memory"),
            "node": os.environ.get("POS_NODE", ""),
        }
        return Live(hub.feed, hello)

    @app.get("/devices", responses=gives(DevicesHeard))
    def read_devices() -> dict[str, Any]:
        """The screens this hub hears from (every running app asks it for desk-phone answers; a sign-in counts
        too), by name with when each was last heard, for a manager to pick a screen from."""
        devices: DevicesSeen = hub.devices
        return {"devices": devices.listed()}

    # Counter mode and takeout: the texts that went out -----------------------------------------------------
    @app.get("/messages", dependencies=[Depends(a_manager)], responses=gives(TextsSent))
    def read_messages(limit: int = Query(50, ge=1, le=500)) -> dict[str, Any]:
        """The texts this backend sent (or would have: the log messenger keeps them), newest first. They name
        customers and their numbers: a manager's session reads them, and nobody else's."""
        messenger = hub.messenger
        sent = list(reversed(messenger.sent)) if isinstance(messenger, LogMessenger) else []
        return {"messages": [m.as_json() for m in sent[:limit]], "provider": type(messenger).__name__}
