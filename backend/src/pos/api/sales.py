"""Sales over a span of days on the wire. The figures live in `pos.orders.sales`; this is the call.

- `GET /reports/sales?from=YYYY-MM-DD&to=YYYY-MM-DD` (manager token): `span`, the sales of those days of
  service, and `before`, the same figures for as many days the fewest whole weeks earlier
  (`pos.orders.sales.comparison`), to hold beside them. Without `from` and `to`, the day that is running;
  with one of them, that one day. 422 `bad_value` for a first day after the last, 422 `too_long` for more
  than `max_days` days.
- Each of the two carries `clock` where the location uses the time clock, else null: the hours worked on
  shifts that began in those days, by how many people, how many shifts nobody clocked out of, and
  `net_per_hour`, the net sales for each hour worked.

- `GET /reports/sales/sheet?from=&to=` (manager token), the same days asked the same way, as a table for a
  spreadsheet (docs/sales-report.md, "For the accountant"): `columns`, `rows` (a line for each day) and
  `total`, every cell a string; `running` while the last day is not over. Nothing is held beside it.

- `GET /reports/dishes?from=&to=` (manager token), the same days asked the same way: `dishes`, every dish
  sold in them or on the menu, most sold first, each with how many and for how much, the same for the days
  before (`before_count`, `before_amount`), its `sizes`, the names `typed` for an off-menu dish and its
  `options` (each under the `group` it belongs to); `categories`, the same added up by menu and category;
  and `span` and `before`, the days and what all their dishes come to (`pos.orders.dishes`).

- `GET /reports/dishes/weeks` (manager token): the food cost week after week (docs/food-cost-aim.md):
  `weeks`, the last eight spans of seven whole days before the day that is running, the newest first, each
  as `GET /reports/dishes` answers for those seven days without its `dishes`: `span`, `before`,
  `aim_percent` and `categories` (`pos.orders.dishes.food_cost_weeks`). With `?dish=` and the code of a
  dish of the menu, a dish week after week (docs/dishes-sold.md): each week then has that dish's one row
  in `dishes` (none in a week that has no row for it), and the answer says the code back (`dish`), which
  is how the app tells a hub that reads it from one that does not. 422 for a code the menu does not have.
  That row also says what one of the dish sold for in the week (`each`), where any sold. And each size
  of the dish is in every week's row by itself (`sizes`, each with its `variant` and its own `each`), the
  same sizes in the same order, which the answer names once (`sizes`: none for a dish of one size).

- `GET /reports/suggestions?from=&to=` (manager token), the same days asked the same way, with nothing
  held beside them: the suggestions taken (docs/goes-with.md): how many dishes were added from "Goes with
  ..." and for how much, under the dish each went with (`dishes`, each with how many of it were `sold`) and
  by who rang them in (`staff`) (`pos.orders.suggested`).

Reading any of them changes nothing and nothing is written down: all are reckoned from the log. What each
check comes to is remembered in memory while its log stays as it was (`pos.orders.sales.SaleMemo`), so the
first reading of a long span takes a few seconds and the next ones do not, whichever of them is read.

What the sales and their sheet answer is written down in `pos.api.answers.sales`, what the dishes sold and
the food cost week after week answer in `pos.api.answers.dishes`, and every test that reads one holds it to
that (docs/answers.md). So are the suggestions taken, in `pos.api.answers.suggestions`.
"""

from __future__ import annotations

from collections.abc import Iterator
from datetime import date
from decimal import ROUND_HALF_UP, Decimal
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query

from .. import localtime
from ..orders.dishes import WEEKS, dishes_report, food_cost_weeks, sizes_said, weeks_before
from ..orders.food_cost import food_cost_aims, food_cost_dishes
from ..orders.sales import MAX_DAYS, Sale, SaleMemo, comparison, day_sheet, sales_reports, span_ms
from ..orders.suggested import suggestions_report
from ..sync.oplog import OrderEntry
from .answers import gives
from .answers.dishes import DishesSold, FoodCostWeeks
from .answers.sales import Sales, SalesSheet
from .answers.suggestions import SuggestionsTaken
from .auth import holder

if TYPE_CHECKING:
    from ..menu.service import MenuService
    from ..orders.adjustments import PricingRules
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from ..timeclock import TimeClock

DAY = r"^\d{4}-\d{2}-\d{2}$"
HOUR_MS = 3_600_000


def net_per_hour(net: str, worked_ms: int) -> str | None:
    """The net sales for each hour worked; None while nobody has worked any."""
    if worked_ms <= 0:
        return None
    return str((Decimal(net) * HOUR_MS / worked_ms).quantize(Decimal("0.01"), ROUND_HALF_UP))


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    clock: TimeClock
    menu: MenuService
    pricing: PricingRules
    sale_memo: SaleMemo
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile


def clock_part(app: FastAPI, since: int, until: int, net: str) -> dict[str, Any] | None:
    """The time clock's part of a span, where the location uses it: the hours worked on shifts that began
    in it, by how many people, the shifts nobody clocked out of, and the net sales for each hour worked."""
    hub: Needs = app.state
    setting = hub.settings.get("time_clock")
    if not setting["enabled"]:
        return None
    hours = hub.clock.report(since, until, breaks_paid=setting["breaks_paid"])
    return {
        "worked_ms": hours["worked_ms"],
        "people": len(hours["people"]),
        "unended": hours["unended"],
        "net_per_hour": net_per_hour(net, hours["worked_ms"]),
    }


def orders_between(app: FastAPI, since: int, until: int) -> list[OrderEntry]:
    """Every order that can count on a day of service between two moments, or was paid in one: changed
    since `since` (the days' own, an older tab paid in them) or promised for a time in between (one rung
    long before counts on its day), as long as it was opened before `until`."""
    hub: Needs = app.state
    store = hub.store
    entries = {e.order_id: e for e in store.index(active_since=since)}
    for entry in store.index(promised=(since, until)):
        entries.setdefault(entry.order_id, entry)
    return [e for e in entries.values() if e.first_ms is not None and e.first_ms < until]


def a_day(asked: str) -> date:
    try:
        return date.fromisoformat(asked)
    except ValueError as err:
        raise HTTPException(422, {"error": "bad_value", "message": "That is not a day."}) from err


def the_span(first: str | None, last: str | None, now_ms: int) -> tuple[date, date]:
    """The days a report over a span was asked for (`from`, `to`): the day that is running when neither is
    given, that one day when one is. 422 for a first day after the last and for more than `MAX_DAYS` days."""
    if first is None and last is None:
        today = localtime.service_day_of(now_ms)
        return today, today
    days = (a_day(first or last or ""), a_day(last or first or ""))
    if days[0] > days[1]:
        raise HTTPException(422, {"error": "bad_value", "message": "The first day is after the last."})
    if (days[1] - days[0]).days + 1 > MAX_DAYS:
        raise HTTPException(
            422, {"error": "too_long", "message": f"At most {MAX_DAYS} days at a time.", "max_days": MAX_DAYS}
        )
    return days


def add_sales_report(app: FastAPI, memo: SaleMemo | None = None) -> None:
    hub: Needs = app.state
    memo = memo if memo is not None else SaleMemo()
    hub.sale_memo = memo

    def sold_in(before: tuple[date, date], span: tuple[date, date]) -> Iterator[Sale]:
        """What each order comes to that can count in either span, or was paid in either."""
        store = hub.store
        picked = orders_between(app, *span_ms(before[0], span[1]))
        return memo.sales(picked, store.views, taxes=hub.taxes, rules=hub.pricing)

    @app.get("/reports/sales", dependencies=[Depends(holder("reports"))], responses=gives(Sales))
    def read_sales(
        first: str | None = Query(None, alias="from", pattern=DAY, description="the first day of service"),
        last: str | None = Query(None, alias="to", pattern=DAY, description="the last day of service"),
    ) -> dict[str, Any]:
        """The sales of a span of days and of the days to hold beside it: checks, guests, the sales and what
        they come to, the average check and guest, how long a table stood, and the sales by day, by hour,
        by menu and category and by kind of order, with the money taken by how it was paid."""
        now_ms = hub.store.now_ms()
        span = the_span(first, last, now_ms)
        before = comparison(*span)
        reports = sales_reports(sold_in(before, span), [span, before], defs=hub.menu.defs, now_ms=now_ms)
        for report in reports:
            report["clock"] = clock_part(app, report["since_ms"], report["until_ms"], report["sales"]["net"])
        return {"span": reports[0], "before": reports[1], "max_days": MAX_DAYS, "now_ms": now_ms}

    @app.get("/reports/sales/sheet", dependencies=[Depends(holder("reports"))], responses=gives(SalesSheet))
    def read_sales_sheet(
        first: str | None = Query(None, alias="from", pattern=DAY, description="the first day of service"),
        last: str | None = Query(None, alias="to", pattern=DAY, description="the last day of service"),
    ) -> dict[str, Any]:
        """A span of days as a table for a spreadsheet: a line for each day with its checks and guests, the
        dishes sold (by menu where there are several), comps and discounts, net sales, charges, gratuity,
        the sales tax, the total, the checks charged no tax, the voids and the money taken by how it was
        paid; and a line of totals. Every sale and every payment of the days is in it."""
        now_ms = hub.store.now_ms()
        span = the_span(first, last, now_ms)
        sheet = day_sheet(sold_in(span, span), *span, defs=hub.menu.defs, now_ms=now_ms)
        return {**sheet, "max_days": MAX_DAYS, "now_ms": now_ms}

    @app.get("/reports/dishes", dependencies=[Depends(holder("reports"))], responses=gives(DishesSold))
    def read_dishes(
        first: str | None = Query(None, alias="from", pattern=DAY, description="the first day of service"),
        last: str | None = Query(None, alias="to", pattern=DAY, description="the last day of service"),
    ) -> dict[str, Any]:
        """The dishes sold in a span of days and in the days to hold beside it: each dish with how many and
        for how much, its sizes and its options, and every dish on the menu that sold none. Where the
        location aims for a food cost (`PUT /settings/food_cost`), which dishes and sizes are over it, each
        held to its category's own where the category has one."""
        now_ms = hub.store.now_ms()
        span = the_span(first, last, now_ms)
        before = comparison(*span)
        settings = getattr(hub, "settings", None)
        aim, aims = food_cost_aims(settings)
        report = dishes_report(
            sold_in(before, span),
            span,
            before,
            defs=hub.menu.defs,
            now_ms=now_ms,
            aim=aim,
            aims=aims,
            dish_aims=food_cost_dishes(settings),
        )
        return {**report, "max_days": MAX_DAYS, "now_ms": now_ms}

    @app.get("/reports/dishes/weeks", dependencies=[Depends(holder("reports"))], responses=gives(FoodCostWeeks))
    def read_dish_weeks(
        dish: str | None = Query(None, min_length=1, max_length=120, description="one dish of the menu, by its code"),
    ) -> dict[str, Any]:
        """The food cost week after week: the last eight spans of seven whole days before today, the newest
        first, each as the dishes sold in those seven days read beside the seven before them, without the
        list of dishes: what all the dishes came to and cost, and every category with its food cost and,
        where the location aims for one (`PUT /settings/food_cost`), what it is held to. With `dish`, each
        week also says that one dish: how many sold, for how much, what one sold for, and its food cost; and
        the same of each of its sizes by itself, the sizes named once in `sizes`."""
        defs = hub.menu.defs
        if dish is not None and dish not in defs.items:
            raise HTTPException(422, {"error": "unknown_dish", "message": "The menu has no such dish now."})
        now_ms = hub.store.now_ms()
        day = localtime.service_day_of(now_ms)
        spans = weeks_before(day, WEEKS + 1)  # and the seven days the oldest week is held beside
        settings = getattr(hub, "settings", None)
        aim, aims = food_cost_aims(settings)
        weeks = food_cost_weeks(
            sold_in(spans[-1], spans[0]),
            day,
            defs=defs,
            now_ms=now_ms,
            aim=aim,
            aims=aims,
            dish=dish,
            dish_aims=food_cost_dishes(settings),
        )
        of_dish = {"dish": dish, "sizes": sizes_said(weeks)} if dish is not None else {}
        return {"weeks": weeks, **of_dish, "now_ms": now_ms}

    @app.get("/reports/suggestions", dependencies=[Depends(holder("reports"))], responses=gives(SuggestionsTaken))
    def read_suggestions(
        first: str | None = Query(None, alias="from", pattern=DAY, description="the first day of service"),
        last: str | None = Query(None, alias="to", pattern=DAY, description="the last day of service"),
    ) -> dict[str, Any]:
        """The suggestions taken in a span of days: the dishes added from "Goes with ...", under the dish
        each went with, and who rang them in."""
        now_ms = hub.store.now_ms()
        span = the_span(first, last, now_ms)
        report = suggestions_report(sold_in(span, span), span, defs=hub.menu.defs, now_ms=now_ms)
        return {**report, "max_days": MAX_DAYS}
