"""The checks nobody ever closed (docs/left-open.md). Which ones those are, how they are listed and what is
written when they are closed is `pos.orders.left_open`; this is the shape of the calls.

- `GET /orders/left-open`: every open check that nobody touched for three days of service and that is for none of
  them, by the day it counts on: what the lists of checks leave out (`recent`) and count (`left_open`). Anyone at
  a terminal may read it, like the list of checks.
- `POST /orders/left-open/close` `{approval, day}`: closes them, or the ones of one day, on a manager's PIN
  (`POST /approvals` with purpose `void` and `order_id` `left-open`): 403 `needs_approval` without it. At most
  `AT_ONCE` a call; `left` says how many are still to close, and the screen asks again until that is none.

A check somebody touched since the list was read is no longer one of them and stays open. Nothing prints, nobody
is texted, and no sale and no payment is changed: each check closes with what it owes written down beside the
manager's name (`pos.orders.unpaid`).

One that came from the old DOS POS is closed here too. A screen changes no such check (`pos.oldpos.gate`): it is
changed and paid there, and its word opens or closes it here. But the old POS begins a new file every day, and what
it left open days ago it never speaks of again.
"""

from __future__ import annotations

from threading import Lock
from typing import TYPE_CHECKING, Protocol

from fastapi import FastAPI, HTTPException
from fastapi.responses import Response
from pydantic import BaseModel, Field

from ..identity.powers import holds
from ..orders.check import check_for
from ..orders.closed import DEVICE
from ..orders.left_open import THEM, close_op, listed, on_day, parted
from ..orders.voids import granted
from ..sync.hlc import Clock
from .answers import gives
from .answers.left_open import LeftOpen, LeftOpenClosed
from .auth import Admitting, powers_of
from .conditional import polled
from .day import DAY, the_day
from .ops import settle_ops
from .owed import follow

if TYPE_CHECKING:
    from ..orders.adjustments import PricingRules
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile

AT_ONCE = 100
"""How many checks one call closes. The hub holds every other close and payment while it does (`closing`), so it
takes them in pieces a dinner does not notice."""


class CloseThemIn(BaseModel):
    """A manager's word on the checks that were left open: `approval`, the token their PIN gave, and the `day`
    whose checks to close; without one, all of them."""

    approval: str = Field(max_length=2000)
    day: str | None = Field(None, pattern=DAY)


class Needs(Admitting, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    closing: Lock
    pricing: PricingRules
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_left_open(app: FastAPI) -> None:
    """`GET /orders/left-open` and `POST /orders/left-open/close`."""
    hub: Needs = app.state
    clock = Clock(DEVICE, lambda: hub.store.now_ms())

    @app.get("/orders/left-open", responses=gives(LeftOpen))
    def read_left_open() -> Response:
        """The open checks nobody touched for three days of service and that are for none of them
        (`pos.orders.left_open`), by the day each counts on, the newest day first: how many there are
        (`count`), how many of those owe money (`unpaid`) and how much (`due`), altogether and for each of the
        `days`, with its `orders` as the day's report names an open check. `since` is the first day the lists
        of checks hold. Anyone at a terminal may read it, like the list of checks."""
        store = hub.store
        now_ms = store.now_ms()
        _, left = parted(store.index(status="open"), now_ms)
        return polled(listed(store.views(left), now_ms=now_ms, taxes=hub.taxes, rules=hub.pricing))

    @app.post("/orders/left-open/close", responses=gives(LeftOpenClosed))
    def close_left_open(body: CloseThemIn) -> dict[str, int]:
        """Closes the checks that were left open, or those of one `day`, on the word of whoever may approve a
        void: `approval` is the token of their PIN for `left-open` (`POST /approvals`), 403 `needs_approval`
        for any other. At most a hundred a call, the oldest first: `closed` says how many this one closed and
        `left` how many are still to close. One that owes money closes with how much, that it was left open and
        who approved it; nothing is voided and nothing is paid by it."""
        store = hub.store
        manager = granted(hub.tokens, body.approval, THEM, lambda role, power: holds(powers_of(hub), role, power))
        if manager is None:
            message = "A manager's PIN is needed to close the checks that were left open."
            raise HTTPException(403, {"error": "needs_approval", "message": message})
        # a log that takes no write just now says so here, before anything is held for it (`pos.api.ops`)
        admit = getattr(store, "admit", None)
        if admit is not None:
            admit()
        # Which are left open is asked again, and they are closed, as one step: nobody rings a dish on one, or
        # takes the money for it, in between (`closing`, pos.orders.closed)
        with hub.closing:
            now_ms = store.now_ms()
            _, left = parted(store.index(status="open"), now_ms)
            if body.day is not None:
                left = [entry for entry in left if on_day(entry, the_day(body.day, now_ms))]
            left.sort(key=lambda entry: (entry.first_ms or 0, entry.order_id))
            these = {entry.order_id: entry for entry in left[:AT_ONCE]}
            ops = [
                close_op(
                    these[state.order_id],
                    str(check_for(state, hub.taxes, hub.pricing)["due"]),
                    manager,
                    clock.now(),
                )
                for state in store.views(list(these.values()))
            ]
            # each with the automatic charges of its check written down, as at any close
            accepted = store.append(settle_ops(hub.pricing, store, ops), owes=())
        follow(app, accepted, ())  # the screens hear of it; nothing prints and nobody is texted
        return {"closed": len(accepted), "left": len(left) - len(these)}
