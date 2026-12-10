"""What a call carries is read as text the hub can keep, before any of the hub's own code reads it
(docs/operations.md, "At the door").

The text of a JSON body may hold two things no store of the hub can keep: a NUL (`"\\u0000"`), and half of
a surrogate pair (`"\\ud83d"` with no second half, which is what a cut through an emoji leaves of it).
PostgreSQL takes neither in a `text` or a `jsonb` column, so the write failed and the call was answered
500. For a step of an order that is the one answer a screen never lets go of: it asks again every three
seconds for as long as it takes, with everything rung in on it since waiting behind (`pos.api.door`). The
log in memory took the step, and could then answer neither that order nor the list of open orders to
anybody: an answer cannot be written with half a pair in it.

So both are taken out as the body is read (`pos.words.kept`), in the one place the JSON body of every call
passes. `Kept` is the class of every route of the hub (`pos.api.app.create_app`), and the request it hands
on answers `json()` with the body cleaned. The framework reads what a route declares through that call,
and so does a rule that asks for the body itself (`pos.api.limits.few_enough`): they all read the one
cleaned value.

- **Taken out, and not refused.** A refused step is set aside on the screen, and an allergy has to reach
  the kitchen. The note arrives without the half of an emoji, which nobody could have read anyway.
- **Before anything judges it.** No rule reads one text while another is kept: a PIN, an id and a name
  are checked as they will be stored.
- **For next to nothing.** The walk over a usual call (three operations) took 6 microseconds on the build
  machine (2026-12-09). Over the largest batch a screen sends (2,000 operations,
  `pos.api.limits.OPS_MOST`) it took 4 ms, of the 74 ms the hub took over that call.

What is no JSON body is not read here: a form (Twilio's calls), and a body a route reads as bytes
(GloriaFood's push, which `pos.online.gloriafood` cleans the same way as it parses it; the menu's
workbook). A path and a query are not cleaned: a call with a NUL in either is refused (`pos.api.urls`).
"""

from __future__ import annotations

from collections.abc import Callable, Coroutine
from typing import Any

from fastapi import Request, Response
from fastapi.routing import APIRoute

from ..words import kept


class _Body(Request):
    """A call whose JSON body is read as `kept` leaves it, once, however many ask for it."""

    async def json(self) -> Any:
        if not hasattr(self, "_json"):
            self._json = kept(await super().json())
        return self._json


class Kept(APIRoute):
    """A route of the hub: whatever reads its call's JSON body reads it without what cannot be kept."""

    def get_route_handler(self) -> Callable[[Request], Coroutine[Any, Any, Response]]:
        answer = super().get_route_handler()

        async def read(request: Request) -> Response:
            return await answer(_Body(request.scope, request.receive))

        return read


__all__ = ["Kept"]
