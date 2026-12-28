"""Today so far on the wire: one reading for a phone. The figures live in `pos.orders.day`,
`pos.orders.sales` and `pos.orders.today`; this is the call.

- `GET /reports/today` (a token whose holder may see the reports): `day`, the report of the day that is
  running exactly as `GET /reports/day` answers it (the sales so far, what is still open, what came off, who
  is on the clock), its `clock` with `net_per_hour` added; `before`, the sales of the same weekday a week
  earlier, the whole of it, as `GET /reports/sales` answers a span; `pace`, the dishes rung in by this
  time of day on both (`now`, `before`, and `before_ms`, the moment a week ago they are held against), so
  that tonight can be said to be ahead or behind; `per_check`, today's net sales for each check (null
  before the first); `hours`, each hour of the night with the dishes rung in it on both days (`now`,
  `before`), in the order a night runs; and `open`, the checks open at this moment added up (`count`, what
  they come to in `total`, what is not paid on them in `due`), tonight's and any left open from an earlier
  day. With `recent=true` a check nobody touched for days is in neither: `day.left_open` says how many those
  are (docs/left-open.md).
- `food_cost`, only where the location or a category of it aims for a food cost and something sold in
  those days has a cost (docs/food-cost-aim.md): the seven whole days before today, the days "7 days"
  reads in Dishes sold, as `pos.orders.dishes.food_cost_of` says them: their food cost, how many
  categories are over the number they are held to, and the first of those with what each is over by; and
  what the food cost of all the dishes and of each category named was in the seven days before those, the
  days "7 days" holds them beside, so that each can be said to be better or worse. It is that report's own
  figures, so the card on Today and the list by food cost never disagree. No key at all otherwise: a hub
  with no number to aim for answers what it always did, and reads no day it did not read.

Reading it changes nothing and nothing is written down. It is one call so that a phone on the restaurant's
Wi-Fi asks once, and asks again every half minute while somebody looks at it.

What it answers is written down in `pos.api.answers.today` (docs/answers.md). `food_cost` is Dishes
sold's own, and is declared there as anything until that report declares its answer.
"""

from __future__ import annotations

from datetime import date, timedelta
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, Query

from .. import localtime
from ..orders.day import ZERO, place_of
from ..orders.dishes import dishes_report, food_cost_of
from ..orders.food_cost import food_cost_aims, food_cost_dishes
from ..orders.sales import comparison, sales_reports, span_ms
from ..orders.today import RungMemo, rung_by, same_time
from .answers import gives
from .answers.today import Today
from .auth import holder
from .day import report_for
from .sales import clock_part, net_per_hour, orders_between

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from ..orders.adjustments import PricingRules
    from ..orders.sales import SaleMemo
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile

WEEK = 7
"""How many whole days before today the food cost on Today is of: the "7 days" of Dishes sold."""


def hours_beside(now: list[dict[str, Any]], before: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The hours either day sold anything in, in the order a night runs (as a span's `hours` come: from the
    hour the night ends round to the hour before it, dishes with no time kept last), each with what the
    dishes rung in it sell for on both days."""
    sold = {row["hour"]: row["amount"] for row in now}
    then = {row["hour"]: row["amount"] for row in before}
    return [
        {"hour": hour, "now": sold.get(hour, "0.00"), "before": then.get(hour, "0.00")}
        for hour in sorted({*sold, *then}, key=place_of)
    ]


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    menu: MenuService
    pricing: PricingRules
    rung_memo: RungMemo
    sale_memo: SaleMemo
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_today(app: FastAPI, memo: RungMemo | None = None) -> None:
    """`GET /reports/today`. Added after the sales report, whose remembered sales it reads."""
    hub: Needs = app.state
    memo = memo if memo is not None else RungMemo()
    hub.rung_memo = memo

    def food_cost(day: date, now_ms: int) -> dict[str, Any]:
        """The food cost of the seven whole days before `day` beside the seven before those (`food_cost`),
        from the sales of every order that can count in either: the orders Dishes sold reads for "7 days"
        on that day, so the two say the same. They are read here and not with the rest of Today, which
        looks no further back than the weekday held beside today. Nothing where no number is aimed for: no
        order is then read for it, and the dishes are not added up at all."""
        aim, aims = food_cost_aims(hub.settings)
        if aim is None and not aims:
            return {}
        week = (day - timedelta(days=WEEK), day - timedelta(days=1))
        before = comparison(*week)
        picked = orders_between(app, *span_ms(before[0], week[1]))
        sold = hub.sale_memo.sales(picked, hub.store.views, taxes=hub.taxes, rules=hub.pricing)
        # (with the dishes that aim for their own, as Dishes sold reads the same days: such a dish is no
        # part of what its category is held for, here as there)
        report = dishes_report(
            sold,
            week,
            before,
            defs=hub.menu.defs,
            now_ms=now_ms,
            aim=aim,
            aims=aims,
            dish_aims=food_cost_dishes(hub.settings),
        )
        said = food_cost_of(report)
        return {} if said is None else {"food_cost": said}

    @app.get("/reports/today", dependencies=[Depends(holder("reports"))], responses=gives(Today))
    def read_today(
        recent: bool = Query(False, description="without the checks left open for days: `day.left_open` counts them"),
    ) -> dict[str, Any]:
        """The day so far beside the same weekday a week ago: the day's report, that day's sales, and how
        far each had come by this time of day. `recent` is the day's report's own: no open check that nobody
        touched for days is named or added up, and `day.left_open` says how many those are."""
        store = hub.store
        taxes, rules = hub.taxes, hub.pricing
        today = report_for(app, recent=recent)
        now_ms = today["now_ms"]
        day = localtime.service_day_of(now_ms)
        earlier = comparison(day, day)[0]
        if today["clock"] is not None:
            today["clock"]["net_per_hour"] = net_per_hour(today["sales"]["net"], today["clock"]["worked_ms"])

        # Every order of the week that can count on either day: the two days' own, and one rung long before
        # for either. The days between cost a look each and count for nothing.
        picked = orders_between(app, localtime.service_day(earlier)[0], today["until_ms"])
        sold = list(hub.sale_memo.sales(picked, store.views, taxes=taxes, rules=rules))
        spans = [(day, day), (earlier, earlier)]
        so_far, before = sales_reports(sold, spans, defs=hub.menu.defs, now_ms=now_ms)
        before["clock"] = clock_part(app, before["since_ms"], before["until_ms"], before["sales"]["net"])

        rungs = list(memo.each(picked, store.views, taxes=taxes, rules=rules))
        before_ms = same_time(now_ms, day, earlier)
        still_open = [*today["open"], *today["earlier"]]
        return {
            **food_cost(day, now_ms),
            "now_ms": now_ms,
            "day": today,
            "before": before,
            "per_check": so_far["per_check"],
            "hours": hours_beside(so_far["hours"], before["hours"]),
            "open": {
                "count": len(still_open),
                "total": str(sum((Decimal(row["total"]) for row in still_open), ZERO)),
                "due": str(sum((Decimal(row["due"]) for row in still_open), ZERO)),
            },
            "pace": {
                "now": str(rung_by(rungs, day, now_ms + 1)),
                "before": str(rung_by(rungs, earlier, before_ms + 1)),
                "before_ms": before_ms,
            },
        }
