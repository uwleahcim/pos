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

A number is another matter: one that JSON does not have is refused, and the call with it (422, as a body
that is no JSON is answered). Python's reader takes three words for numbers that JSON has no word for
(`NaN`, `Infinity`, `-Infinity`), and reads a number too big for a float (`1e400`) as infinity. PostgreSQL
keeps none of them in a `jsonb` column: under any key of an order's step the write failed and the call was
answered 500. The log in memory took the step, and with such a number for the ticket's number could then
answer neither that order nor the list of open orders (the audit of 2026-12-10). Refused, and not taken
out: there is nothing to put in its place, and no screen sends one (Dart's `jsonEncode` throws on each),
so no tap is lost.

What is no JSON body is not read here: a form (Twilio's calls), and a body a route reads as bytes
(GloriaFood's push, which `pos.online.gloriafood` cleans the same way as it parses it; the menu's
workbook). A path and a query are not cleaned: a call with a NUL in either is refused (`pos.api.urls`).
"""

from __future__ import annotations

import json
import math
from collections.abc import Callable, Coroutine
from typing import Any

from fastapi import Request, Response
from fastapi.routing import APIRoute

from ..words import kept


def _no_such_number(word: str) -> Any:
    """`NaN`, `Infinity` or `-Infinity` where a value stands: Python's reader asks what it is to be."""
    raise json.JSONDecodeError(f"{word} is no number in JSON", "", 0)


def _finite(digits: str) -> float:
    """A number written with a point or an exponent, as long as a float holds it. The digits are not said
    back: they can be as long as the call."""
    number = float(digits)
    if math.isinf(number):
        raise json.JSONDecodeError("a number too big to keep", "", 0)
    return number


class _Body(Request):
    """A call whose JSON body is read once, however many ask for it: with no number JSON does not have in
    it (a body that holds one is no JSON, and is answered so), and as `kept` leaves its text."""

    async def json(self) -> Any:
        if not hasattr(self, "_json"):
            read = json.loads(await self.body(), parse_constant=_no_such_number, parse_float=_finite)
            self._json = kept(read)
        return self._json


class Kept(APIRoute):
    """A route of the hub: whatever reads its call's JSON body reads it without what cannot be kept."""

    def get_route_handler(self) -> Callable[[Request], Coroutine[Any, Any, Response]]:
        answer = super().get_route_handler()

        async def read(request: Request) -> Response:
            return await answer(_Body(request.scope, request.receive))

        return read


__all__ = ["Kept"]
