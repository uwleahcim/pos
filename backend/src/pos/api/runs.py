"""The drivers' runs on the wire. The reading lives in `pos.orders.runs`; this is the call.

- `GET /deliveries/runs?day=YYYY-MM-DD`: every driver who took a delivery out on that day of service, their
  runs in the order they left, and what became of each bag (`runs_report`); without `day`, the day that is
  running. Anyone at a terminal may read it, like the list of orders: it names the customers and where
  their orders went, as that list does, and holds no money.

Reading it changes nothing and nothing is written down: it is reckoned from the orders' own logs.

What it answers is written down in `pos.api.answers.runs`, and every test that reads it holds it to that
(docs/answers.md).
"""

from __future__ import annotations

from typing import TYPE_CHECKING, Any, Protocol

from fastapi import FastAPI, Query

from .. import localtime
from ..orders.runs import runs_report
from ..sync.oplog import is_delivery
from .answers import gives
from .answers.runs import Runs
from .day import DAY, the_day
from .sales import orders_between

if TYPE_CHECKING:
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    store: OpStore | PgOpStore


def runs_for(app: FastAPI, asked: str | None = None) -> dict[str, Any]:
    """The runs as `GET /deliveries/runs` answers them, reckoned now: for the day asked, else the one that
    is running."""
    hub: Needs = app.state
    store = hub.store
    day = the_day(asked, store.now_ms())
    since, until = localtime.service_day(day)
    entries = orders_between(app, since, until)
    # only what was ever brought to a customer: it is one now, or it once left with somebody
    brought = [
        state.order_id
        for state in store.views(entries)
        if is_delivery(state.fields) or state.fields.get("out_at") is not None
    ]
    return runs_report(((order_id, store.for_order(order_id)) for order_id in brought), day)


def add_runs(app: FastAPI) -> None:
    @app.get("/deliveries/runs", responses=gives(Runs))
    def read_runs(
        day: str | None = Query(None, pattern=DAY, description="the day of service; the running one without it"),
    ) -> dict[str, Any]:
        """A day's deliveries by who took them out. `drivers`: each driver with their `runs`, how many bags
        were `delivered`, came `back` or are still `out`, and the `list` of the runs, each with when it
        `left_ms`, when its last bag was marked (`ended_ms`, null while one is out), the `minutes` between
        and its `bags` (the order's number, name and address, its `outcome` and when that was marked). The
        totals count every driver; `no_driver` counts the deliveries marked delivered that day with nobody
        having taken them out. No amount of money is in it."""
        return runs_for(app, day)
