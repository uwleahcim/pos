"""What follows a stored step, and what the hub still owes for one (docs/after-a-step.md).

A step of an order is two things. The log takes it, and then the hub does what the step calls for: the
kitchen's tickets are made, the customer is texted that the order is ready, a party follows its check to
the table it was merged into. The first is one transaction. The second came after it, in the same call, and
nothing said that it was still to come: a call that failed between the two, or a hub that stopped there,
left a dish the log counts as sent and no ticket for it. The screen that sent the step again was told the
log had it already, and nothing ever printed.

So whoever stores a step says what follows it (`store.append(ops, owes=...)`), which the log writes down
with the batch in the same transaction (`pos.sync.oplog.Owed`), and then calls `follow`, which does it and
strikes it out. That is every call, and it costs one small write. What is still written down a while later
was left undone, and `catch_up` does it: every few seconds for as long as the API runs (`watch_owed`), so at
once when a hub starts again.

What can be owed (`owes`):

- `TICKETS`: the kitchen's tickets and slips for the batch (`PrintService.on_ops`). Done again they print
  nothing twice: a print job has the id of the operation it is for, and the print jobs take an id once.
- `TEXTS`: the text to the customer of a to-go order (`Notifier.on_ops`). Made up only while it is news
  (`TEXT_FRESH_MS`): nobody is told that an order is ready an hour after it was.
- `MERGES`: a party seated on a check that was merged into another sits on the one that was kept
  (`follow_merges`). Done again it ends at the same check.

What follows a batch is done on the order as it stood when the batch was stored (`as_it_stood`), by the
call that stored it and by whoever does it late: a dish sent since is not taken for one this batch sent, and
two calls that stored a step of one order in the same instant do not each take the other's for done. A dish
voided since is left off, and a check voided whole since asks for nothing. A ticket made more than ten
minutes late says so by itself, with the time the step was taken, as one from a screen that had no hub does.

A batch is left to the call that stored it for `GRACE_MS`. A batch that fails when it is taken up waits
twice as long before each new try (`wait_ms`), is said in the log each time, and keeps nothing else waiting.
One older than `TOO_OLD_MS` is given up, with a line in the log that names the order.

Nothing stores a step of an order without saying what follows it: tests/test_owed.py holds every
`append` in this package to that.
"""

from __future__ import annotations

import asyncio
import logging
from collections.abc import Callable, Collection, Sequence
from dataclasses import dataclass
from typing import Protocol

from fastapi import FastAPI
from fastapi.concurrency import run_in_threadpool

from ..messaging import Message, Notifier
from ..printing.jobs import PrintJob
from ..printing.service import PrintService
from ..sync.oplog import Op, OpStore
from ..sync.pgstore import PgOpStore
from .feed import ChangeFeed
from .seated import Merging, follow_merges

log = logging.getLogger(__name__)

MERGES, TICKETS, TEXTS = "merges", "tickets", "texts"
"""What a caller can say follows the batch it stores."""

GRACE_MS = 10_000
"""How long a batch is the business of the call that stored it. That call makes its tickets in a fraction of
a second; one still written down after this was left."""

LOOK_SECONDS = 5.0
"""How often a hub looks for what was left undone."""

FIRST_WAIT_MS = 5_000
LONGEST_WAIT_MS = 5 * 60_000
"""A batch that failed when it was taken up is tried again after this long, then twice as long each time, up
to five minutes."""

TEXT_FRESH_MS = 10 * 60_000
"""A text to a customer is made up for this long after the step it is about, and not after."""

TOO_OLD_MS = 12 * 60 * 60_000
"""A batch left undone for longer than a day of service is given up: its dishes were made or not long ago."""

TAKES_OFF = frozenset({"void_line"})
"""The operations that take a dish off an order for the kitchen: read with a batch that is followed late,
whenever they came. (A check voided whole takes no dish off in the log, it is void: `catch_up` asks.)"""


class Needs(Merging, Protocol):
    """What is read of the hub (`app.state`) here, and all that is read: tests/test_route_needs.py."""

    feed: ChangeFeed
    notifier: Notifier
    printing: PrintService
    store: OpStore | PgOpStore


@dataclass(frozen=True)
class Followed:
    """What was made for a batch: the print jobs and the texts, for the call that answers with them."""

    jobs: Sequence[PrintJob] = ()
    texts: Sequence[Message] = ()


def follow(app: FastAPI, accepted: Sequence[Op], owes: Collection[str]) -> Followed:
    """What follows the operations the log just took, done now: called by whoever stored them, with what it
    told the log it owes for them. The screens are told first (the change feed), so they hear of the step
    before its tickets print. Then what was written down is struck out. Nothing for a batch the log had
    already.

    Each order is read as it stood when this batch was stored (`as_it_stood`), not as the log stands by now.
    Two calls can store a step of one order in the same instant, each before the other goes on to what
    follows its own: two screens that press Ready, or Send, at once. Read as the log stands by then, each
    finds that the other's step already made the order ready, or sent its dishes, and neither texts the
    customer or prints the ticket. Read as it stood, the call whose step the log took first does it, and the
    other finds it done.

    A part that fails raises, as it always did, and the batch stays written down: `catch_up` does it."""
    hub: Needs = app.state
    if not accepted:
        return Followed()
    batch = frozenset(op.op_id for op in accepted)

    def stood(order_id: str) -> list[Op]:
        return as_it_stood(hub.store.for_order(order_id), batch)

    done = _do(hub, stood, list(accepted), owes)
    if owes:
        hub.store.settled(accepted[0].op_id)
    return done


def _do(hub: Needs, ops_of: Callable[[str], list[Op]], ops: list[Op], parts: Collection[str]) -> Followed:
    if MERGES in parts:
        follow_merges(hub, ops)
    hub.feed.poke()
    jobs = hub.printing.on_ops(ops_of, ops) if TICKETS in parts else []
    texts = hub.notifier.on_ops(ops_of, ops) if TEXTS in parts else []
    return Followed(jobs, texts)


def as_it_stood(everything: Sequence[Op], batch: Collection[str]) -> list[Op]:
    """An order's operations as the call that stored `batch` found them: all that had arrived by the last of
    the batch, in the order they arrived. And what took a dish off since (`TAKES_OFF`), so a ticket that is
    made late does not ask for a dish that was voided meanwhile."""
    last = max((at for at, op in enumerate(everything) if op.op_id in batch), default=-1)
    return [op for at, op in enumerate(everything) if at <= last or op.kind in TAKES_OFF]


def wait_ms(tries: int) -> int:
    """How long a batch that was taken up `tries` times is left alone before the next."""
    return 0 if tries < 1 else min(FIRST_WAIT_MS * 2 ** min(tries - 1, 16), LONGEST_WAIT_MS)


def catch_up(app: FastAPI) -> int:
    """Does what is still owed for the batches a call or a hub left behind, oldest first, and says how many
    it settled. A batch another look has in hand, here or on the location's other hub, is left to it, and a
    standby takes none up (`take_up`).

    A batch that fails raises: it was counted as tried and waits its turn (`wait_ms`), the ones after it are
    looked at the next time."""
    hub: Needs = app.state
    store = hub.store
    settled = 0
    for found in store.owed(GRACE_MS):
        owed = store.take_up(found.batch, wait_ms(found.tries))
        if owed is None:
            continue
        age = store.now_ms() - owed.at_ms
        where = ", ".join(owed.orders)
        if age > TOO_OLD_MS:
            log.error("after a step: given up after %d hours, order %s: %s", age // 3_600_000, where, owed.parts)
            store.settled(owed.batch)
            continue
        batch = frozenset(owed.op_ids)
        # a check that was voided whole since asks the kitchen for nothing and tells its customer nothing
        stands = [order_id for order_id in owed.orders if getattr(store.view(order_id), "status", "") != "void"]
        logs = {order_id: store.for_order(order_id) for order_id in stands}
        ops = [op for order_id in stands for op in logs[order_id] if op.op_id in batch]
        parts = [part for part in owed.parts if part != TEXTS or age <= TEXT_FRESH_MS]

        def stood(order_id: str, logs: dict[str, list[Op]] = logs, batch: frozenset[str] = batch) -> list[Op]:
            return as_it_stood(logs.get(order_id) or store.for_order(order_id), batch)

        made: Followed | None = None
        try:
            made = _do(hub, stood, ops, parts)
        finally:
            if made is None:  # it raised: said here, with the order and what it failed on
                log.error("after a step: try %d failed, order %s: %s", owed.tries, where, owed.parts, exc_info=True)
        store.settled(owed.batch)
        settled += 1
        log.warning(
            "after a step: done %d s late, order %s: %s (%d print jobs, %d texts)",
            age // 1000,
            where,
            parts,
            len(made.jobs),
            len(made.texts),
        )
    return settled


async def watch_owed(app: FastAPI, every: float = LOOK_SECONDS) -> None:
    """For as long as the API runs: what was left undone is done (`catch_up`), first as the hub starts.
    A look that fails is never the last. It is said in the log once, and not again every few seconds for as
    long as the database is away: the next line says that the looks are back."""
    failing = False
    while True:
        try:
            await run_in_threadpool(catch_up, app)
            if failing:
                log.warning("after a step: the look for what was left undone works again")
            failing = False
        except asyncio.CancelledError:
            raise
        except Exception as err:  # noqa: BLE001 - whatever a ticket or a text failed on, the next look comes
            if not failing:
                log.error("after a step: the look for what was left undone failed (%s)", type(err).__name__)
            failing = True
        await asyncio.sleep(every)
