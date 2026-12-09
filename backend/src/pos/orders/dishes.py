"""Dishes sold over a span of days, best to worst, with their sizes and their options.

The sales report (`pos.orders.sales`) says what the days came to. This says what was sold in them: every
dish, how many and for how much, beside the same days whole weeks earlier, and under each dish the sizes it
went out in and every choice made on it, with how many times. It is reckoned from the same `Sale` of each
check as the sales report, so the two can never disagree, and the same checks count: a check on the day it
was opened (or the day it is for, when that is later), a check voided whole not at all, a dish voided or
taken off not at all.

How it adds up:

- A dish's `amount` is what it was sold for, its options in the price, before comps and discounts: the
  amounts of all the dishes are the sales report's `sales.gross`, and each category's are its category's.
- A dish's sizes add up to the dish. So do the names typed for an off-menu dish.
- An option's `count` is how many of it went out (two egg rolls on each of three platters are six) and
  its `amount` what it added to its dishes. That money is in the dish's amount already, not on top of it.
  The option a dish comes with (white rice, medium) is counted like one that was picked: together the
  options of a group say how the dish went out.
- A dish chosen inside another (the soup of a lunch special, a roll of a combination) is an option of that
  dish, not a dish sold: its own line in the list counts only the ones rung by themselves.
- What a dish cost to make (docs/cost-per-dish.md) is on the dish, each of its sizes, its category and the
  span, only where it is known for any of them: `cost`, `costed_count` and `costed_amount` (how many it is
  known for and what those sold for), `left` = costed_amount - cost, and `cost_percent`; the days before
  as `before_...`. The sizes add up to the dish and the dishes to the span. What the options a dish went
  out with cost (`pos.orders.sales.options_cost`, where a cost is typed for an option) is in the dish's
  own `cost`; an option's row says none of its own.

- Which dishes to push and which to fix (`_advise`, docs/dishes-sold.md): a dish the menu shows stands
  beside the others of its category by how often it sold and by what one of it leaves, and is one of four:
  `advice` = "keep", "raise_price", "promote" or "rethink", with `often`, `much` and `left_each` on the dish
  and the two lines it was held against on its category (`often_from`, `left_each_from`). A dish that
  cannot be held against anything says why (`advice_why`). None of it where no dish can be: a menu with no
  cost typed reads what it always read.

- The food cost the location aims for (`aim`, docs/food-cost-aim.md), where it set one: the report says it
  (`aim_percent`), and a dish the menu shows, and each of its sizes, whose food cost in the span is over it
  says so (`over_aim`), with what one of them would have to sell for to meet it (`aim_each`) beside what one
  did sell for (`sold_each`): both with the options the dishes went out with, as the food cost itself is.
  Held to what is shown (`pos.orders.sales.over_aim`). None of it with no aim, and nothing on a dish that
  is within it: a hub with no aim answers what it always did.
- A category that aims for a food cost of its own (`aims`, by the category's code): its dishes and their
  sizes are held to that and not to the location's, and so are those of a category under it that has none
  of its own (the nearest category above it that has one). The category says it (`aim_percent`), and so
  does each dish and size of it that is over (`aim_percent` beside `over_aim`: the number it was held to).
  The category says which of the two it is as well: `aim_own` where the number is its own as it is kept, and
  `aim_above`, the number of the nearest category above it that has one, which is what it goes by without
  its own. Each is a key only where there is such a number.
  With no category of its own the answer has none of these keys, and reads what it read with the one aim.
- A dish that aims for a food cost of its own (`dish_aims`, by the dish's code; one kept cheap on purpose,
  one that must earn more): the dish and its sizes are held to that and to no other number, whatever its
  category goes by. A dish the menu shows says it (`aim_own`), over or not, and where it or a size of it is
  over, the number it was held to (`aim_percent` beside `over_aim`, as with a category's own). It is no part
  of what its category's dishes together are held to (below): it is held to its own number, and to no other.
- A category's dishes together against the number they are held to (`whole` on the category, `_Sold.whole`):
  what the category sold in the span with a cost known, every dish of it that goes by the category's number,
  also one the menu shows no more, held as one food cost against the category's own number, else the nearest
  above it, else the location's. A dish that aims for a food cost of its own is left out of it. Where that
  leaves any out that has a cost known, in the span or in the days before, the category says how many
  (`apart`) and what the others came to (`rest`: their count, money and cost as a row says them, in the
  span and before), which is then what was held; its own figures stay every dish's, so every sale stays in
  them. With nothing left to hold it says `apart` and `rest` and no `whole`.
  It says that number (`aim_percent`), by how much money it is over where it is (`over_by`: what its dishes
  cost more than so many hundredths of what they sold for), and its `place` among the categories held, the
  furthest over its number first and the furthest within it last. None of it on a category with no number
  to go by or no cost known in the span, and none anywhere with no aim: the app only lays them out.
- The dishes that put a category over its number (`over_from` on its `whole`, `_over_from`): where it is over,
  those of its dishes held to that number that are over it themselves, each with its name and by how much money
  (`over_by`, reckoned as the category's is: `_Sold.over`), the most money first and `OVER_FROM` of them at
  the most; `over_more` says how many more are over where there are more. What the dishes within the number
  give back is in the category's own `over_by`, so the dishes named can come to more than it. Nothing of
  it on a category within its number.
- What Today says of all that (`food_cost_of`, docs/today.md): the food cost of some days in a few words,
  from their report here, so that the two can never disagree: the food cost of all the dishes, how many
  categories were held to a number and how many are over theirs, and the first `OVER_NAMED` of those as the
  list by food cost has them; and beside each of those figures what it was in the days before, so that
  Today can say which way it is going.
- The food cost week after week (`food_cost_weeks`, docs/food-cost-aim.md): the last `WEEKS` spans of seven
  whole days (`weeks_before`), the newest first, each as this report reads those seven days beside the seven
  before them, without its list of dishes: the days, what all the dishes came to and cost, and every
  category with its food cost and what it is held to. A week there is this report's own reading of it.

A dish is one line however many menus it is on, under the first menu it stands on today. Every dish on the
menu is listed, sold or not, so that worst first begins with what nobody ordered. Dishes, sizes, options and
categories are called what the menu calls them today; one the menu no longer has keeps the name it was sold
under and stands under "Off the menu now".
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from datetime import date, timedelta
from decimal import ROUND_CEILING, ROUND_HALF_UP, Decimal
from itertools import chain
from typing import Any

from ..menu.defs import Definitions, Item
from ..menu.engine import PREFIXES
from .day import ZERO, MenuPlaces
from .sales import CENT, Picked, Sale, after_cost, aim_price, cost_of, over_aim, percent, span_ms

NOW, BEFORE = 0, 1
LAST = 1_000_000  # sorts after everything the menu still has

OFTEN = Decimal("0.7")
"""A dish sells often from seven tenths of an even share of its category: where ten dishes sold 200 between
them an even share is 20, and a dish sells often from 14. (The line menu engineering has always drawn: a
dish need not reach the average to be one people order.)"""

OVER_FROM = 3
"""How many of the dishes that put a category over its number the category names, the most money first."""
OVER_NAMED = 3
"""How many of the categories over their number Today names (`food_cost_of`), the furthest over first."""
WEEKS = 8
"""How many weeks the food cost week after week goes back (`food_cost_weeks`)."""
WEEK_DAYS = 7

KEEP, RAISE_PRICE, PROMOTE, RETHINK = "keep", "raise_price", "promote", "rethink"
ADVICE = {(True, True): KEEP, (True, False): RAISE_PRICE, (False, True): PROMOTE, (False, False): RETHINK}
"""What to do with a dish, by whether it sells often and whether one of it leaves much."""


class _Sold:
    """How many and for how much, in the span and in the days before; and, of a dish or a size, what they
    cost to make as far as that is known (`pos.orders.sales.cost_of`)."""

    __slots__ = ("amount", "cost", "costed", "count", "of")

    def __init__(self) -> None:
        self.count = [0, 0]
        self.amount = [ZERO, ZERO]
        self.cost = [ZERO, ZERO]  # what they cost to make,
        self.costed = [0, 0]  # how many of them that is known for,
        self.of = [ZERO, ZERO]  # and what those sold for

    def add(self, which: int, count: int, amount: Decimal, cost: tuple[Decimal, int, Decimal] | None = None) -> None:
        self.count[which] += count
        self.amount[which] += amount
        if cost is not None and cost[1]:
            self.cost[which] += cost[0]
            self.costed[which] += cost[1]
            self.of[which] += cost[2]

    def row(self, **about: Any) -> dict[str, Any]:
        return {
            **about,
            "count": self.count[NOW],
            "amount": str(self.amount[NOW]),
            "before_count": self.count[BEFORE],
            "before_amount": str(self.amount[BEFORE]),
            **self.costs(),
        }

    def costs(self) -> dict[str, Any]:
        """What these cost to make and what they leave after it (`after_cost`), in the span and, as
        `before_...`, in the days before; nothing where a cost is known for none of them in either, so a
        menu with no cost typed reads what it always read."""
        if not self.costed[NOW] and not self.costed[BEFORE]:
            return {}
        now = after_cost(self.cost[NOW], self.costed[NOW], self.of[NOW])
        before = after_cost(self.cost[BEFORE], self.costed[BEFORE], self.of[BEFORE])
        return {**now, **{f"before_{key}": value for key, value in before.items()}}

    def aimed(self, aim: int | None, *, own: bool = False) -> dict[str, Any]:
        """Where the food cost of these in the span is over the one the location aims for (`over_aim`, of
        the same cost and sales `after_cost` says): `over_aim`, what one of them would have to sell for to
        meet it (`aim_each`: `aim_price` of what one cost) and what one did sell for (`sold_each`), each
        with the options they went out with. Nothing with no aim, with no cost known, or within the aim.
        `own`: the aim is their category's own and not the location's, and is said with it (`aim_percent`)."""
        units = self.costed[NOW]
        if aim is None or not units:
            return {}
        cost, sales = self.cost[NOW].quantize(CENT, ROUND_HALF_UP), self.of[NOW].quantize(CENT, ROUND_HALF_UP)
        if not over_aim(cost, sales, aim):
            return {}
        sold = (sales / units).quantize(CENT, ROUND_HALF_UP)
        # (never the cent they sold at: two figures a fraction of a cent apart would round to the same one)
        meets = max(aim_price(cost / units, aim), sold + CENT)
        return {
            "over_aim": True,
            "aim_each": str(meets),
            "sold_each": str(sold),
            **({"aim_percent": aim} if own else {}),
        }

    def whole(self, aim: int | None) -> tuple[Decimal, dict[str, Any]] | None:
        """These together against the food cost they aim for (a category's dishes): how far their food cost
        in the span stands from `aim`, in hundredths of what they sold for, and what is said of it:
        `aim_percent`, and where they are over it `over_by`, what they cost more than `aim` hundredths of
        what they sold for, to the cent and never less than one. Held to what is shown, as a dish is
        (`over_aim`): the food cost to a tenth, the cost and the sales to the cent. None with no aim, with
        no cost known for any of them, and where those sold for nothing."""
        if aim is None or not self.costed[NOW]:
            return None
        cost, sales = self.cost[NOW].quantize(CENT, ROUND_HALF_UP), self.of[NOW].quantize(CENT, ROUND_HALF_UP)
        shown = percent(cost, sales)
        if shown is None:
            return None
        apart = Decimal(shown) - aim
        said: dict[str, Any] = {"aim_percent": aim}
        if apart > 0:
            said["over_by"] = str(self.over(aim))
        return apart, said

    def over(self, aim: int) -> Decimal | None:
        """By how much money these are over `aim` in the span: what they cost more than `aim` hundredths of
        what they sold for, to the cent and never less than one. None where they are not over it, held to
        what is shown as everything is (`over_aim`: nothing that reads "30.0%" is over 30), and with no
        cost known for any of them. Those that sold for nothing have no food cost to read, and what they
        cost is in their category's all the same: they are over by all of it."""
        if not self.costed[NOW]:
            return None
        cost, sales = self.cost[NOW].quantize(CENT, ROUND_HALF_UP), self.of[NOW].quantize(CENT, ROUND_HALF_UP)
        if sales > 0:
            if not over_aim(cost, sales, aim):
                return None
            return max((cost - sales * aim / 100).quantize(CENT, ROUND_HALF_UP), CENT)
        return cost if cost >= CENT else None

    def most_first(self) -> tuple[Any, ...]:
        return (-self.count[NOW], -self.amount[NOW], -self.count[BEFORE])


class _Dish:
    def __init__(self) -> None:
        self.sold = _Sold()
        self.name = ""  # as it was sold: the name of a dish the menu no longer has
        self.sizes: dict[str, tuple[str, _Sold]] = {}  # variant -> what it was called, how many
        self.typed: dict[str, _Sold] = {}
        self.options: dict[tuple[tuple[str, str, str], ...], tuple[tuple[str, ...], _Sold]] = {}

    def add(self, which: int, line: Any, cost: tuple[Decimal, int, Decimal] | None = None) -> None:
        self.sold.add(which, line.qty, line.amount, cost)
        self.name = line.name or self.name
        size = self.sizes.get(line.variant)
        if size is None:
            size = self.sizes[line.variant] = (line.size, _Sold())
        size[1].add(which, line.qty, line.amount, cost)
        if line.typed and which == NOW:
            self.typed.setdefault(line.typed, _Sold()).add(which, line.qty, line.amount)
        # A choice of a choice follows the choice it belongs to, one level deeper: it is kept under that
        # one, and there are as many of it as of that one.
        above: list[tuple[tuple[tuple[str, str, str], ...], tuple[str, ...], int]] = []
        picked: Picked
        for picked in line.picked:
            del above[picked.depth :]
            path, labels, each = above[-1] if above else ((), (), 1)
            path = (*path, (picked.group, picked.option, picked.word))
            labels = (*labels, picked.label)
            option = self.options.get(path)
            if option is None:
                option = self.options[path] = (labels, _Sold())
            option[1].add(which, picked.qty * each * line.qty, picked.price * each * line.qty)
            above.append((path, labels, picked.qty * each))


def _left_each(dish: _Dish, item: Item, defs: Definitions) -> Decimal | None:
    """What one of this dish leaves after what it costs to make, to the cent. Of the ones sold in the span,
    where a cost is known for any of them: what those left, as the report says it, by how many they were.
    Of a dish that sold none: its menu price less the cost typed for it, a size with a cost at a time and
    evenly between them (nobody ordered one, so no size counts for more). None where neither says: no cost
    typed, or a price that is typed when the dish is rung and none rung."""
    sold = dish.sold
    if sold.costed[NOW]:
        left = sold.of[NOW].quantize(CENT, ROUND_HALF_UP) - sold.cost[NOW].quantize(CENT, ROUND_HALF_UP)
        return (left / sold.costed[NOW]).quantize(CENT, ROUND_HALF_UP)
    if sold.count[NOW] or item.asks_price:
        return None
    sizes = [v.base_price - v.cost for v in defs.variants_of(item.code) if v.active and v.cost is not None]
    return (sum(sizes, ZERO) / len(sizes)).quantize(CENT, ROUND_HALF_UP) if sizes else None


def _advise(
    shown: dict[tuple[str, str], list[tuple[_Dish, Item, dict[str, Any]]]], defs: Definitions
) -> dict[tuple[str, str], dict[str, Any]]:
    """Says on each dish the menu shows which of the four it is (`ADVICE`), and gives for each category the
    two lines its dishes were held against. `shown` is those dishes by category, each with its row.

    A dish stands beside the others of its own category, never beside the whole menu: a soda and a lobster
    are not rivals. It **sells often** from `OFTEN` of an even share of what the category's dishes sold in
    the span, and from one at the least. One of it **leaves much** from what one dish of the category left
    on average, each dish sold counting once (what the category's dishes left together, by how many they
    were). Both are held to what is shown: whole dishes, and cents.

    A category is only sorted where it sold something a cost is known for and has two dishes to hold
    against each other. Elsewhere, and for a dish with nothing to go by, the row says why not. Where no
    dish of any category can be sorted nothing is said at all."""
    lines: dict[tuple[str, str], dict[str, Any]] = {}
    said: list[tuple[dict[str, Any], dict[str, Any]]] = []
    for place, dishes in shown.items():
        asked = [(dish, item, row) for dish, item, row in dishes if not item.asks_name]
        each = {id(row): _left_each(dish, item, defs) for dish, item, row in asked}
        known = [one for one in each.values() if one is not None]
        left, units = ZERO, 0
        for dish, _, _ in asked:
            if dish.sold.costed[NOW]:
                sold = dish.sold
                left += sold.of[NOW].quantize(CENT, ROUND_HALF_UP) - sold.cost[NOW].quantize(CENT, ROUND_HALF_UP)
                units += sold.costed[NOW]
        sorted_here = units > 0 and len(known) >= 2
        if sorted_here:
            count = sum(dish.sold.count[NOW] for dish, _, _ in asked)
            often_from = max(1, int((OFTEN * count / len(asked)).to_integral_value(ROUND_CEILING)))
            much_from = (left / units).quantize(CENT, ROUND_HALF_UP)
            lines[place] = {"often_from": often_from, "left_each_from": str(much_from)}
        for dish, item, row in dishes:
            one = each.get(id(row))
            if item.asks_name:
                said.append((row, {"advice_why": "typed"}))
            elif one is None:
                typed = any(v.cost is not None for v in defs.variants_of(item.code))
                said.append((row, {"advice_why": "no_price" if item.asks_price and typed else "no_cost"}))
            elif not sorted_here:
                said.append((row, {"advice_why": "nothing_beside"}))
            else:
                often, much = dish.sold.count[NOW] >= often_from, one >= much_from
                about = {"advice": ADVICE[often, much], "often": often, "much": much, "left_each": str(one)}
                said.append((row, about))
    if not lines:
        return {}
    for row, about in said:
        row.update(about)
    return lines


def _over_from(dishes: Iterable[tuple[str, str, _Sold]], aim: int) -> dict[str, Any]:
    """The dishes that put a category over the number its dishes together are held to (`aim`): those of
    `dishes` (each its code, its name and what it sold) that are over that number themselves (`_Sold.over`),
    the most money first and `OVER_FROM` of them at the most, equals by their names; and how many more are
    over (`over_more`) where there are more. Nothing where no dish of it is over by itself."""
    over = sorted(
        ((-by, name, code) for code, name, sold in dishes if (by := sold.over(aim)) is not None),
    )
    if not over:
        return {}
    named = [{"item": code, "name": name, "over_by": str(-by)} for by, name, code in over[:OVER_FROM]]
    return {"over_from": named, **({"over_more": len(over) - OVER_FROM} if len(over) > OVER_FROM else {})}


def _held_cost(category: Mapping[str, Any]) -> dict[str, Any]:
    """Of a category held to a number, as its row of a report says it: that number (`aim_percent`), and the
    food cost of what was held to it in the span (`cost_percent`) and in the days before
    (`before_cost_percent`). Where it was held without its dishes that aim for their own, those are the
    figures of the others (`rest`), the ones the list by food cost reads on its row: the days before are
    held as these days are, by the numbers of today. Each only where the row says it: nothing with a cost
    sold in the days before, or it sold for nothing, and there is no figure to hold these days against."""
    held = category.get("rest", category)
    said = {"aim_percent": category["whole"].get("aim_percent")}
    said |= {key: held.get(key) for key in ("cost_percent", "before_cost_percent")}
    return {key: value for key, value in said.items() if value is not None}


def food_cost_of(report: Mapping[str, Any]) -> dict[str, Any] | None:
    """What Today says of the food cost of some days, from their report (`dishes_report`): the days (`first`,
    `last`); the food cost of all their dishes that have a cost (`cost_percent`); the one number they all go
    by (`aim_percent`), where the location aims for one and no category and no dish of those days for one of
    its own; how many categories were held to a number (`held`, each without its dishes that aim for their
    own, as the report holds it) and how many of those are over theirs (`over_count`); and the
    ones over (`over`), in the order the list by food cost has them (their `place`: the furthest over its
    number first) and `OVER_NAMED` of them at the most, each with its menu and code, its name and by how
    much money it is over (`over_by`), with how many more there are (`over_more`) where there are more.
    Which way it is going, against the days the report is held beside: the food cost of all the dishes in
    those days (`before_cost_percent`), and of each category named the number it is held to (`aim_percent`)
    with its food cost in the span and in the days before (`_held_cost`), so that each can be said to be
    better or worse than it was. Every figure is the report's own, and a figure it does not say is left
    out. None where no category was held to anything: nobody typed a number to aim for, or nothing sold in
    those days has a cost."""
    held = sorted(
        (category for category in report["categories"] if "whole" in category),
        key=lambda category: category["whole"]["place"],
    )
    if not held:
        return None
    over = [category for category in held if "over_by" in category["whole"]]
    span = report["span"]
    # (the one number is said only where every dish goes by it: no category has its own, and no dish either)
    theirs = any("aim_percent" in category for category in report["categories"])
    theirs = theirs or any("aim_own" in dish for dish in report.get("dishes", ()))
    one = None if theirs else report.get("aim_percent")
    was = (report.get("before") or {}).get("cost_percent")
    return {
        "first": span["first"],
        "last": span["last"],
        "cost_percent": span.get("cost_percent"),
        **({"before_cost_percent": was} if was is not None else {}),
        **({"aim_percent": one} if one is not None else {}),
        "held": len(held),
        "over_count": len(over),
        "over": [
            {
                "menu": category["menu"],
                "code": category["code"],
                "name": category["name"],
                "over_by": category["whole"]["over_by"],
                **_held_cost(category),
            }
            for category in over[:OVER_NAMED]
        ],
        **({"over_more": len(over) - OVER_NAMED} if len(over) > OVER_NAMED else {}),
    }


def dishes_report(
    sales: Iterable[Sale],
    span: tuple[date, date],
    before: tuple[date, date],
    *,
    defs: Definitions,
    now_ms: int,
    aim: int | None = None,
    aims: Mapping[str, int] | None = None,
    sizes_of: Mapping[str, Mapping[str, str]] | None = None,
    dish_aims: Mapping[str, int] | None = None,
) -> dict[str, Any]:
    """The dishes sold in `span` (first day, last day) and in the days `before`, from the sales of the
    orders given: at least every order that counts on a day of either. `aim` is the food cost the location
    aims for, in hundredths of the price, where it set one; `aims` the categories that aim for one of their
    own, by code; `dish_aims` the dishes that do, by code.

    `sizes_of` is for a dish read span after span (`food_cost_weeks`): the sizes to tell apart of a dish of
    the menu, by its code, each by its variant with the name it was sold under (`sizes_told`). Such a dish
    says every one of them, also one none of which sold in these days, each with its `variant`, and says
    them wherever they are more than one: so every span lists the same sizes in the same order. It changes
    no figure, and the dish is listed or not as it would be without."""
    aims = aims or {}
    dish_aims = dish_aims or {}
    sizes_of = sizes_of or {}
    spans = (span, before)
    dishes: dict[Any, _Dish] = {}
    totals = _Sold()
    for sale in sales:
        if sale.void:
            continue
        which = next((i for i, (first, last) in enumerate(spans) if first <= sale.day <= last), None)
        if which is None:
            continue
        for line in sale.lines:
            # by its code while the menu has it; a dish gone since by its code too, else by its name
            key = line.item if line.item in defs.items else ("gone", line.item or line.name)
            dish = dishes.get(key)
            if dish is None:
                dish = dishes[key] = _Dish()
            cost = cost_of(line, defs)
            dish.add(which, line, cost)
            totals.add(which, line.qty, line.amount, cost)

    menu = MenuPlaces(defs)
    loc = defs.localizer
    shown = {entry.item for entry in defs.entries if entry.visible}
    for code, listed in defs.items.items():
        if listed.active and code in shown:
            dishes.setdefault(code, _Dish())  # on the menu and nobody ordered it: listed all the same
    for code, told in sizes_of.items():
        has = dishes.get(code)
        if has is not None:  # (a dish these days have no row for gets none for its sizes' sake)
            for variant_id, said in told.items():
                # under the name it is told by, so that a size reads the same in every span
                has.sizes[variant_id] = (said, has.sizes[variant_id][1] if variant_id in has.sizes else _Sold())

    def option_name(option: str, word: str, label: str) -> str:
        known = defs.options.get(option)
        if known is None:
            return label
        name = loc.text(defs.option_names(known), "en") or label
        return f"{PREFIXES[word]} {name}" if word in PREFIXES else name

    def group_name(group: str) -> str:
        known = defs.groups.get(group)
        return (loc.text(known.names, "en") if known is not None else "") or ""

    menu_place = {code: i for i, code in enumerate(defs.menus)}
    categories: dict[tuple[str, str], dict[str, Any]] = {}
    rows: list[tuple[Any, dict[str, Any]]] = []
    on_the_menu: dict[tuple[str, str], list[tuple[_Dish, Item, dict[str, Any]]]] = {}
    for key, dish in dishes.items():
        item = defs.items.get(key) if isinstance(key, str) else None
        menu_code, menu_name, category_code, category_name = menu.of({"item": key if item is not None else None})
        name = (
            (loc.text(item.names, "en") if item is not None else "")
            or dish.name
            or str(key[1] if item is None else key)
        )

        on_menu = item is not None and item.active and item.code in shown
        # its category aims for a food cost of its own, or the nearest category above it does: the menu's
        # own rule for what a dish takes from its categories (`Definitions.inherited`)
        its_own = next((aims[c.code] for c in defs.category_chain(category_code) if c.code in aims), None)
        own = its_own is not None
        # the dish aims for one of its own: it and its sizes go by that, whatever its category goes by
        dish_own = dish_aims.get(item.code) if on_menu and item is not None else None
        # (a dish the menu no longer shows has no price to change)
        held = (dish_own if dish_own is not None else its_own if own else aim) if on_menu else None
        named = own or dish_own is not None  # held to a number that is not the location's: it is said

        sizes: list[tuple[Any, dict[str, Any]]] = []
        known_sizes = len(defs.variants_of(item.code)) if item is not None else 0
        told_apart = isinstance(key, str) and key in sizes_of  # its sizes are said whatever these days sold
        if len(dish.sizes) > 1 or (dish.sizes and known_sizes > 1 and not told_apart):
            for variant_id, (said, sold) in dish.sizes.items():
                variant = defs.variants.get(variant_id)
                size_name = (loc.text(variant.names, "en") if variant is not None else "") or said or variant_id
                place = (variant.sort, variant.code) if variant is not None else (LAST, size_name)
                which_size = {"variant": variant_id} if told_apart else {}
                sizes.append((place, sold.row(name=size_name, **which_size, **sold.aimed(held, own=named))))

        # the groups in the order the dish asks them, then any it no longer has
        asked = {group.code: i for i, (group, _) in enumerate(defs.attachments_for(item.code))} if item else {}

        def group_place(group: str, top: bool, asked: dict[str, int] = asked) -> tuple[Any, ...]:
            known = defs.groups.get(group)
            return (asked.get(group, LAST) if top else 0, known.sort if known is not None else LAST, group)

        options: list[tuple[Any, dict[str, Any]]] = []
        for path, (labels, sold) in dish.options.items():
            names = [option_name(option, word, label) for (_, option, word), label in zip(path, labels, strict=True)]
            # under its group; a choice of a choice under the choice it belongs to and then its own group
            heading = " · ".join(part for part in (*names[:-1], group_name(path[-1][0])) if part)
            under: list[Any] = []  # its place among the dish's choices
            for depth, (group, _, _) in enumerate(path):
                under += [group_place(group, depth == 0), 0 if depth == len(path) - 1 else 1]
                if depth < len(path) - 1:
                    under.append(names[depth])
            options.append(((tuple(under), *sold.most_first(), names[-1]), sold.row(group=heading, name=names[-1])))

        row = dish.sold.row(
            item=item.code if item is not None else None,
            name=name,
            menu=menu_code,
            menu_name=menu_name,
            category=category_code,
            category_name=category_name,
            on_menu=on_menu,
            **({"aim_own": dish_own} if dish_own is not None else {}),
            **dish.sold.aimed(held, own=named),
        )
        row["sizes"] = [size for _, size in sorted(sizes, key=lambda pair: pair[0])]
        row["typed"] = [
            {"name": said, "count": sold.count[NOW], "amount": str(sold.amount[NOW])}
            for said, sold in sorted(dish.typed.items(), key=lambda pair: (*pair[1].most_first(), pair[0]))
        ]
        row["options"] = [option for _, option in sorted(options, key=lambda pair: pair[0])]
        rows.append(((*dish.sold.most_first(), name, str(key)), row))
        if on_menu and item is not None:
            on_the_menu.setdefault((menu_code, category_code), []).append((dish, item, row))

        category = defs.categories.get(category_code)
        its = categories.get((menu_code, category_code))
        if its is None:
            above = next((aims[c.code] for c in defs.category_chain(category_code)[1:] if c.code in aims), None)
            its = categories[(menu_code, category_code)] = {
                "place": (
                    menu_place.get(menu_code, LAST),
                    category.sort if category is not None else LAST,
                    category_name,
                ),
                "sold": _Sold(),
                # its dishes that go by its number: all of them but the ones that aim for one of their own
                "rest": _Sold(),
                "apart": 0,  # how many aim for their own, of those a cost is known for in these days or before
                "dishes": 0,
                "of": [],  # its dishes that go by its number, each with its code, its name and what it sold
                # what its dishes together are held to: its own or the nearest above it, else the location's
                # (what the menu no longer has stands under no category, and is held to nothing)
                "held": (its_own if own else aim) if category is not None else None,
                "about": {
                    "menu": menu_code,
                    "menu_name": menu_name,
                    "code": category_code,
                    "name": category_name,
                    **({"aim_percent": its_own} if own else {}),
                    # which of the two that number is: its own as it is kept, and the nearest above it that
                    # has one, which is what it goes by without its own (the box of Dishes sold says both)
                    **({"aim_own": aims[category_code]} if category_code in aims and category is not None else {}),
                    **({"aim_above": above} if above is not None else {}),
                },
            }
        its["dishes"] += 1
        # A dish that aims for a food cost of its own is held to that and to no other number: it is no part
        # of what its category's dishes together are held to. Its sales stay in the category's own figures.
        together = (its["sold"], its["rest"]) if dish_own is None else (its["sold"],)
        if dish_own is not None:
            its["apart"] += bool(dish.sold.costed[NOW] or dish.sold.costed[BEFORE])
        elif item is not None:
            its["of"].append((item.code, name, dish.sold))
        for which in (NOW, BEFORE):
            for tally in together:
                tally.add(
                    which,
                    dish.sold.count[which],
                    dish.sold.amount[which],
                    (dish.sold.cost[which], dish.sold.costed[which], dish.sold.of[which]),
                )

    def about(which: int) -> dict[str, Any]:
        first, last = spans[which]
        since, until = span_ms(first, last)
        return {
            "first": first.isoformat(),
            "last": last.isoformat(),
            "since_ms": since,
            "until_ms": until,
            "running": since <= now_ms < until,
            "count": totals.count[which],
            "amount": str(totals.amount[which]),
            **(after_cost(totals.cost[which], totals.costed[which], totals.of[which]) if totals.costed[which] else {}),
        }

    # each category's dishes together against its number: the furthest over it first, then the ones within
    # it from the nearest to the furthest; equals by the money over, and then as the menu lists them
    wholes = []
    for its in categories.values():
        # (where a dish of it was left out, the category says so, and what the others came to: what was held)
        if its["apart"] and its["held"] is not None:
            its["about"].update(apart=its["apart"], rest=its["rest"].row())
        whole = its["rest"].whole(its["held"])
        if whole is not None:
            apart, said = whole
            wholes.append(((-apart, -Decimal(said.get("over_by", "0")), its["place"]), its, said))
    for at, (_, its, said) in enumerate(sorted(wholes, key=lambda one: one[0]), start=1):
        # and where it is over, the dishes of it that put it there
        from_which = _over_from(its["of"], its["held"]) if "over_by" in said else {}
        its["about"]["whole"] = {**said, "place": at, **from_which}

    lines = _advise(on_the_menu, defs)
    return {
        **({"aim_percent": aim} if aim is not None else {}),
        "span": about(NOW),
        "before": about(BEFORE),
        "dishes": [row for _, row in sorted(rows, key=lambda pair: pair[0])],
        "categories": [
            its["sold"].row(**its["about"], dishes=its["dishes"], **lines.get(place, {}))
            for place, its in sorted(categories.items(), key=lambda pair: pair[1]["place"])
        ],
    }


def weeks_before(day: date, weeks: int = WEEKS) -> list[tuple[date, date]]:
    """The last `weeks` spans of seven whole days before `day` (first day, last day), the newest first: the
    first of them ends the day before `day`, and each of the others the day before the one above it begins.
    They are the days the app's "7 days" reads, and the same days a week, two weeks, ... earlier."""
    return [
        (day - timedelta(days=WEEK_DAYS * (back + 1)), day - timedelta(days=WEEK_DAYS * back + 1))
        for back in range(weeks)
    ]


def food_cost_weeks(
    sales: Iterable[Sale],
    day: date,
    *,
    defs: Definitions,
    now_ms: int,
    aim: int | None = None,
    aims: Mapping[str, int] | None = None,
    weeks: int = WEEKS,
    dish: str | None = None,
    dish_aims: Mapping[str, int] | None = None,
) -> list[dict[str, Any]]:
    """The food cost week after week, as it stands on `day`: for each of the last `weeks` spans of seven
    whole days before `day` (`weeks_before`), the newest first, what `dishes_report` says of those seven days
    beside the seven before them, without its list of dishes: `span`, `before`, the number aimed for
    (`aim_percent`) and `categories`, every category with what its dishes sold for and cost and, where it is
    held to a number, its `whole`. Every figure is that report's own, so a week here and Dishes sold read
    for its days can never disagree. `sales` are those of the orders given: at least every order that counts
    on a day of any of the weeks or of the seven days before the oldest.

    With `dish`, the code of a dish of the menu, each week also says that dish alone (`dishes`, its one row
    as the report writes it: how many, for how much, what it cost and whether it is over its number), and
    `dishes` is empty in a week whose report has no row for it. That row also says what one of the dish
    sold for in the week (`each`, see `_with_each`), which the report itself does not.

    And it says each size of the dish by itself in every week (`sizes` of that row; docs/dishes-sold.md,
    "Each size week after week"): the same sizes in the same order in all of them (`sizes_told`: every size
    the menu has of the dish and every size any of these weeks sold), each with its `variant`, also in a
    week none of that size sold, and each with what one of that size sold for (`each`). They add up to the
    dish, as in the report. A dish of one size has none to tell apart."""
    spans = weeks_before(day, weeks + 1)  # one more: the days the oldest week is held beside
    of: list[list[Sale]] = [[] for _ in spans]
    for sale in sales:
        back = (day - sale.day).days
        if 1 <= back <= WEEK_DAYS * len(spans):
            of[(back - 1) // WEEK_DAYS].append(sale)
    sizes_of = {dish: sizes_told(chain.from_iterable(of), dish, defs)} if dish is not None else None
    said = []
    for at in range(weeks):
        report = dishes_report(
            chain(of[at], of[at + 1]),
            spans[at],
            spans[at + 1],
            defs=defs,
            now_ms=now_ms,
            aim=aim,
            aims=aims,
            sizes_of=sizes_of,
            dish_aims=dish_aims,
        )
        if dish is None:
            del report["dishes"]
        else:
            report["dishes"] = [_with_each(row) for row in report["dishes"] if row.get("item") == dish]
        said.append(report)
    return said


def sizes_told(sales: Iterable[Sale], dish: str, defs: Definitions) -> dict[str, str]:
    """The sizes of a dish of the menu that its weeks tell apart, each by its variant with the name it was
    sold under: every size the menu has of the dish today, and every size any of `sales` has of it, also one
    the menu has no more. (A size the menu has is called what the menu calls it today, whatever this says.)
    Of the names a size the menu has no more was sold under, the first that `sales` come to."""
    sizes = {variant.id: "" for variant in defs.variants_of(dish) if variant.active}
    for sale in sales:
        for line in sale.lines:  # (a check voided whole has none)
            if line.item == dish and not sizes.get(line.variant):
                sizes[line.variant] = line.size
    return sizes


def sizes_said(weeks: Iterable[Mapping[str, Any]]) -> list[dict[str, str]]:
    """The sizes the weeks of a dish tell apart (`food_cost_weeks` with `dish`), as its rows list them: each
    with its `variant` and its `name`, in the order every week has them. None for a dish of one size, and
    none where no week has a row for the dish."""
    for week in weeks:
        for row in week.get("dishes", ()):
            return [{"variant": size["variant"], "name": size["name"]} for size in row["sizes"]]
    return []


def _with_each(row: dict[str, Any]) -> dict[str, Any]:
    """A dish's row of a week with what one of it sold for in that week (`each`): what all of them sold for
    over how many there were, to the cent. It is of the row's own `amount`, so the options they went out
    with and every size are in it, and it is before comps and discounts. Nothing where none sold: a week
    without a sale has no price to say. Each of its sizes says its own in the same way: what that size sold
    for over how many of that size there were."""
    said = dict(row)
    if row["count"]:
        said["each"] = str((Decimal(row["amount"]) / row["count"]).quantize(CENT, ROUND_HALF_UP))
    if row.get("sizes"):
        said["sizes"] = [_with_each(size) for size in row["sizes"]]
    return said
