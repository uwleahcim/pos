"""Orders rung on the old DOS POS, put on the hub (docs/old-pos-orders.md).

The old POS's terminals stay where orders are rung. A DOS PC on their network sends each order that is new
or changed down a serial cable (`infra/hub/oldpos-relay`), `python -m pos.oldpos.cable` keeps a mirror of the
day's file in `POS_OLDPOS_DIR`, and this is the last step: once a second the hub looks at the mirror
(`pos.oldpos.watch`), and every order that changed is made to say here what it says there
(`pos.oldpos.place.ops_for`). What that takes is stored like a screen's operations, so the screens hear of it
and its tickets print (`pos.api.owed`).

Nothing runs on a hub without `POS_OLDPOS_DIR`. There are no routes: the old POS is never told anything.

- **An order is taken once it is stored.** One that could not be stored (the database away) is given again at
  the next look, and its operations carry the same ids, so a step that was stored after all is not stored
  twice.
- **Nothing is refused.** A dish rung on the old POS was sold there: it goes on whatever the numbers left
  say, and is taken off them.
- **A standby hub takes nothing.** Its database takes no writes; the hub in charge has the cable.
- **What was rung before the bridge was switched on prints nothing** (`Look.quiet`): it is stored and the
  screens hear of it, and nothing is owed for it. The kitchen had it from the old POS's own printers.
- **The old POS's numbers stay on its to-go orders**, so this hub's own count from 901 (`own_numbers_after`).
"""

from __future__ import annotations

import asyncio
import logging
import os
from collections.abc import Callable
from pathlib import Path
from typing import TYPE_CHECKING, Protocol

import psycopg
from fastapi import FastAPI
from starlette.concurrency import run_in_threadpool

from ..oldpos.place import DEVICE, OldOrder, ops_for, order_id_for
from ..oldpos.reader import MOST_ORDERS
from ..oldpos.watch import Watch
from ..orders.counts import holds
from ..sync.hlc import Clock
from ..sync.pgstore import ReadOnlyError
from .owed import TICKETS, follow

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore

log = logging.getLogger("pos.oldpos")

LOOK_SECONDS = 1.0
"""How often the mirror is looked at. A look that finds nothing new asks two files their size and time."""
UNREADABLE = (ValueError, LookupError, TypeError, ArithmeticError)
"""What one order fails with when it is the order that is wrong: something in it the POS cannot make sense
of. The other orders of the look go on."""
AWAY = (*UNREADABLE, OSError, RuntimeError, AttributeError, AssertionError, psycopg.Error)
"""What a whole look fails with: the database or the mirror's disk away, a printer's failure that reached
here. The next look comes all the same."""


class Needs(Protocol):
    """What this reads of the hub (`app.state`), and all it reads: tests/test_route_needs.py."""

    menu: MenuService
    oldpos: Watch | None
    store: OpStore | PgOpStore
    take_old_pos: Callable[[], int]


def watch_from_env() -> Watch | None:
    """The watch on the mirror's directory, on a hub that has one (`POS_OLDPOS_DIR`)."""
    directory = (os.environ.get("POS_OLDPOS_DIR") or "").strip()
    return Watch(Path(directory)) if directory else None


def own_numbers_after(app: FastAPI) -> int:
    """The number this hub's own to-go orders count on from. A hub that takes the old POS's orders keeps the
    old POS's numbers on them, so its own start past the last one the old POS can give: no number is out
    twice in a day. Any other hub starts at 1. Asked when a day is first counted (`pos.orders.numbers`)."""
    hub: Needs = app.state
    return MOST_ORDERS if hub.oldpos is not None else 0


def add_old_pos(app: FastAPI, watch: Watch | None) -> None:
    """Wires the old POS's orders into the hub: `app.state.take_old_pos()` is one look at the mirror, with
    every order that changed put on the POS. It gives how many orders it changed here."""
    hub: Needs = app.state
    hub.oldpos = watch
    clock = Clock(DEVICE, lambda: hub.store.now_ms())
    failed: dict[str, str] = {}  # the orders that could not be put on, and why: said in the log once each

    def take() -> int:
        watch = hub.oldpos
        if watch is None:
            return 0
        look = watch.look()
        if look.day is None or not look.orders:
            return 0
        hub.menu.refresh()
        changed_here = 0
        for old in look.orders:
            try:
                changed_here += put(old, look.day, quiet=old.number in look.quiet)
            except UNREADABLE as err:
                # one order that cannot go on does not hold up the others, and is tried again at each look
                why = f"{type(err).__name__}: {err}"
                if failed.get(old.number) != why:
                    log.error("old POS order %s could not be put on the POS (%s)", old.number, why)
                failed[old.number] = why
                continue
            failed.pop(old.number, None)
            watch.taken(old.number)
        return changed_here

    def put(old: OldOrder, day: str, *, quiet: bool) -> int:
        """One order made to say here what it says on the old POS. Gives 1 when that changed anything.
        `quiet`: the order was in the file when the bridge began (`pos.oldpos.watch`), so the kitchen had it
        from the old POS's own printer. It goes on the POS and the screens hear of it, and no ticket is made."""
        store, menu = hub.store, hub.menu
        order_id = order_id_for(old.number, day)
        held = store.state(order_id) if store.entry(order_id) is not None else None
        changed = ops_for(old, held, menu, day=day, stamp=clock.now)
        if not changed.ops:
            return 0
        owes = () if quiet else (TICKETS,)
        with menu.counting():
            counted = menu.counts()
            before = holds(held, counted) if held is not None and counted else {}
            accepted = store.append(list(changed.ops), owes=owes)
            if accepted and counted:
                after = holds(store.state(order_id), counted)
                menu.take({dish: n - before.get(dish, 0) for dish, n in after.items() if n != before.get(dish, 0)})
        follow(app, accepted, owes)  # the screens hear of it, then its tickets print (pos.api.owed)
        if changed.as_written:
            log.info(
                "old POS order %s: %s went on as written, the menu does not have it",
                old.number,
                ", ".join(changed.as_written),
            )
        return 1

    hub.take_old_pos = take


async def watch_old_pos(app: FastAPI, every: float = LOOK_SECONDS) -> None:
    """For as long as the API runs: the mirror is looked at, and what changed is put on the POS. A look that
    fails is never the last. It is said in the log once, and not again every second for as long as it lasts:
    the next line says that the looks are back. A standby's refusal is not a failure.

    What is caught is named (`AWAY`): the database or the disk away, and a mistake in this program of any
    of the usual kinds. The old POS itself goes on whatever happens here: nothing is ever asked of it."""
    hub: Needs = app.state
    failing = False
    while True:
        try:
            await run_in_threadpool(hub.take_old_pos)
            if failing:
                log.warning("old POS: its orders are taken again")
            failing = False
        except asyncio.CancelledError:
            raise
        except ReadOnlyError:
            pass  # a standby: the hub in charge takes them
        except AWAY as err:
            if not failing:
                log.error("old POS: its orders could not be taken (%s: %s)", type(err).__name__, err)
            failing = True
        await asyncio.sleep(every)
