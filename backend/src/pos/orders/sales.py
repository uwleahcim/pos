"""Sales over a span of days, to hold beside the days before.

The day's report (`pos.orders.day`) is one day read closely: what is still open, the money, what came off.
This is the longer look: any days from one to a quarter of a year, added up the same way, with each day of
the span on a line of its own. `comparison` names the days to hold it against: as many days, whole weeks
earlier, so that a Friday stands beside a Friday.

A day is a day of service (4 AM to 4 AM), and a check counts on the day it was opened, or on the day it is
promised for when that is later, exactly as in the day's report: a span of one day reads the same sales
there and here. A check voided whole is no sale. A payment counts on the day it was taken. Everything is
reckoned from the operation log; nothing is written down, and nothing here changes a sale.

A quarter of a year is tens of thousands of checks, and replaying each from its log takes about a
thousandth of a second, so what one check comes to (`Sale`, from `sale_of`) is remembered in the hub's
memory under the exact state of its log (`SaleMemo`): a check nobody touched since is not replayed again,
and one that changed in any way is. Nothing remembered outlives the hub's process.

The figures add up:

- `sales.gross` is every dish on the span's checks at the price it was sold at; `days`, `hours`, `menus`,
  `categories` and `kinds` each split that one figure.
- `sales.net` = gross - discounts; `sales.total` = net + charges + gratuity + tax.
- `per_check` = net / checks. `per_guest` = the net of the checks that say how many guests they were,
  over those guests: a to-go order has no guests and is left out of it rather than counted as nobody.
- `turn` is how long a table's check stood, from opened to closed: how many closed table checks there were
  and the middle one of their times (the median: one table forgotten open overnight does not move it).
- A bar tab that never sat down is a kind of its own in `kinds` (`tab`), apart from the tables, and is no
  table's turn; one that was given a table is that table's check.
- `money.taken` is every payment recorded in the span, by how it was paid, whatever check it was for.
- `food_cost` (docs/cost-per-dish.md), on the span and on each of its days, is there only where a cost is
  known for a dish sold: `cost`, what those dishes cost to make, the options they went out with in it
  where a cost is typed for an option (`options_cost`); `costed_count` and `costed_amount`, how many they
  are and what they sold for, a part of `sales.gross`; `left` = costed_amount - cost; and
  `cost_percent`. A dish with no cost is in none of them (`cost_of`): it is not known, not free. It changes
  no other figure, and no sale.
- `servers` (docs/sales-report.md, "By server") is the span by whose check it was: a row for each person a
  check of the span names as its server (`server_id`; whoever opened it, or whoever it was given to), with
  the checks, their guests, the dishes on them (`gross`), what came off them (`discounts`), `net`, and the
  average check and guest reckoned as the span's own are; the sent dishes voided on their checks during
  the span (`voids`) and their checks voided whole (`voided_checks`). The rows' `gross`, `discounts`, `net`,
  `checks` and `guests` add up to the span's, a check that names no server being a row of its own (no
  name). `rang` is the other way to count a person: the dishes they rang in themselves, on anybody's check,
  as the day's report counts its staff; the rows' `rang` adds up to `sales.gross` too, and somebody who
  rang dishes in and had no check is a row with no checks.

`day_sheet` is the same days laid out for a spreadsheet, a line a day and a line of totals under them: the
figures a bookkeeper enters (docs/sales-report.md, "For the accountant"). Every figure in it is one the
sales or the day's report shows, and every sale and every payment is in it. A line ties out by itself (`SETTLES`):
total = money taken - for other days - on voided checks + paid on other days + still owed - paid over.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator, Mapping, Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import ROUND_CEILING, ROUND_HALF_UP, Decimal
from statistics import median
from sys import intern
from typing import Any, NamedTuple

from .. import localtime
from ..menu.defs import Definitions, portions
from ..money import number, read
from ..sync.oplog import COST, OPTION_COSTS, OrderEntry, OrderState, is_tab
from ..tax import TaxProfile
from .adjustments import PricingRules
from .check import POINTS, check_for
from .day import METHODS, PAID_AS, ZERO, MenuPlaces, Tally, guests_of, how_paid, kind_of, most_first, order_day
from .memo import OrderMemo
from .voids import void_rows

MAX_DAYS = 92
"""The longest span one reading adds up: a quarter of a year."""
CENT = Decimal("0.01")


def comparison(first: date, last: date) -> tuple[date, date]:
    """The days to hold beside `first`..`last`: as many days, the fewest whole weeks earlier that do not
    overlap them. One day stands beside the same weekday a week before, a week beside the week before, ten
    days beside the ten days two weeks before."""
    days = (last - first).days + 1
    back = timedelta(weeks=-(-days // 7))
    return first - back, last - back


def span_ms(first: date, last: date) -> tuple[int, int]:
    """The wall-clock stamps the service of `first`..`last` runs between."""
    return localtime.service_day(first)[0], localtime.service_day(last)[1]


def for_each(total: Decimal, over: int) -> str | None:
    return str((total / over).quantize(CENT, ROUND_HALF_UP)) if over > 0 else None


class Picked(NamedTuple):
    """One choice on a sold dish, as its line kept it."""

    group: str
    option: str
    word: str  # the one-tap instruction in front of it (no, extra, side, light), or ""
    qty: int  # how many of it on one of the dish
    label: str  # what the check called it, without the count: the name to fall back on
    price: Decimal  # what it added to one of the dish
    depth: int  # 1 for a choice of a choice (the sauce on a roll of a combination)
    # What it added to what one of the dish cost to make, as the line kept it when it was rung (for all its
    # portions on one of the choice it stands under); None where its option had no cost then (`options_cost`).
    cost: Decimal | None = None


class Sold(NamedTuple):
    """The same dish sold the same way in the same hour of one check, rung in by the same person and taken
    from the same suggestion or from none, added up."""

    item: str | None
    entry: str
    hour: int | None
    amount: Decimal
    qty: int
    variant: str = ""
    name: str = ""  # what the menu called the dish when it was sold, without its size
    size: str = ""  # what its size was called
    typed: str = ""  # the name typed for an off-menu dish
    picked: tuple[Picked, ...] = ()  # its choices, in the order of the check
    by_id: str = ""  # who rang it in: their staff id where the line carries one,
    by: str = ""  # and their name as the line says it (the day's report counts its staff by these two)
    went_with: str = ""  # the dish whose suggestion it was taken from (docs/goes-with.md); "" for any other
    # What they cost to make (docs/cost-per-dish.md), as far as the lines themselves kept it when they were
    # rung: the cost of the ones that did, how many those are, and what those sold for. The rest are costed,
    # where they can be, when a report is read (`cost_of`).
    cost: Decimal = ZERO
    costed: int = 0
    costed_amount: Decimal = ZERO


def as_it_is(thing: Any) -> Any:
    return thing


def _written(amount: Decimal, one: Callable[[Any], Any]) -> Decimal:
    """The one copy to keep of an amount written exactly this way. Two amounts that are equal are not for
    that written the same (12.50 and 12.500), and a report writes an amount as its checks do: so the copy
    is kept under the amount's own words, and never stands for one written otherwise."""
    if one is as_it_is:
        return amount
    kept: Decimal = one((str(amount), amount))[1]
    return kept


def _sold(key: tuple[Any, ...], sold: Sequence[Any], one: Callable[[Any], Any]) -> Sold:
    """One line of a sale, from how the dish was sold (`key`) and what that came to (`sold`); and the one
    copy to keep of it. The same dish sold the same way in the same hour by the same person is on hundreds
    of checks, and each kept its own: half of what a remembered check took. The line's amounts are the one
    copy of each as it is written (`_written`), so a copy found is this very line when its amounts are
    those very ones; a line that is only equal to the copy stays its own."""
    amount, qty, cost, costed, costed_amount = sold
    # every field of the record, in its order: the dish, what it came to, how it was sold, what it cost
    line = Sold._make(
        (*key[:3], _written(amount, one), qty, *key[3:], _written(cost, one), costed, _written(costed_amount, one))
    )
    kept: Sold = one(line)
    same = kept.amount is line.amount and kept.cost is line.cost and kept.costed_amount is line.costed_amount
    return kept if same else line


def _text(names: Any, fallback: Any = "") -> str:
    said = names.get("en") if isinstance(names, Mapping) else None
    return intern(str(said or fallback or ""))


def _picked(rows: Any, one: Callable[[Any], Any], costs: Any = None) -> tuple[Picked, ...]:
    """The choices a line's snapshot lists, without the kitchen notes written under a dish inside it.
    `costs` is what the snapshot kept beside them of what each added to the dish's cost (`OPTION_COSTS`),
    read only where it is a list in step with the rows."""
    out: list[Picked] = []
    rows = rows if isinstance(rows, list | tuple) else ()
    costs = costs if isinstance(costs, list | tuple) and len(costs) == len(rows) else (None,) * len(rows)
    for row, kept in zip(rows, costs, strict=True):
        if not isinstance(row, Mapping) or row.get("note"):
            continue
        cost = number(kept) if kept is not None else None
        qty = row.get("qty")
        qty = qty if isinstance(qty, int) and not isinstance(qty, bool) and qty > 0 else 1
        label = str(row.get("label") or "")
        if qty > 1:
            label = label.removeprefix(f"{qty}x ")
        out.append(
            one(
                Picked(
                    intern(str(row.get("group_id") or "")),
                    intern(str(row.get("option_id") or "")),
                    intern(str(row.get("prefix") or "")),
                    qty,
                    intern(label),
                    read(row.get("price")),
                    int(row.get("depth") or 0),
                    cost if cost is not None and cost >= 0 else None,
                )
            )
        )
    picked: tuple[Picked, ...] = one(tuple(out))
    return picked


@dataclass(frozen=True, slots=True)
class Sale:
    """What one order comes to for the sales: worked out from its log, and good for as long as the log, the
    taxes and the location's rules stay as they were. The menu is not in it: a dish is kept by its code and
    named when a report is read, so a category renamed since reads by its new name."""

    day: date  # the day of service it counts on
    void: bool  # voided whole: no sale, and the rest below is empty
    payments: tuple[tuple[int, str, Decimal], ...]  # each payment taken: when, how, how much
    gross: Decimal = ZERO
    off: Decimal = ZERO
    tax: Decimal = ZERO
    total: Decimal = ZERO
    charges: Decimal = ZERO
    gratuity: Decimal = ZERO
    discounts: tuple[tuple[str, Decimal], ...] = ()  # by the name the location gives each
    guests: int = 0
    kind: str = ""
    exempt: Decimal | None = None  # a check marked tax exempt: the tax that was not charged
    stood_ms: int | None = None  # a table's check, closed: from opened to closed
    lines: tuple[Sold, ...] = ()
    """The dishes sold, added up by dish, menu entry, hour of the day, the way each was sold and who rang it."""
    voids: tuple[tuple[int, Decimal], ...] = ()  # each void of a sent dish: when, and what it was worth
    voided: Decimal = ZERO  # a check voided whole: what its dishes came to
    alcohol: Decimal = ZERO  # of gross less off, what its alcoholic drinks come to (the lines taxed as alcohol)
    # A guest's points spent on it (pos.orders.spend): how many as the check stands, the digits of the
    # number whose points they are, and when they were put on. The money they take off is in `off` and in
    # `discounts`, as every discount's is.
    spent: int = 0
    spender: str = ""
    spent_ms: int | None = None
    # Whose check it is (docs/table-servers.md): whoever opened it, or whoever it was given to, as the check
    # says it now. Both empty for a check nobody of the staff opened (an order from the website).
    server_id: str = ""
    server: str = ""


def sale_of(
    state: OrderState,
    taxes: TaxProfile,
    rules: PricingRules | None,
    one: Callable[[Any], Any] = as_it_is,
) -> Sale | None:
    """What this order comes to, or None for an order with nothing in its log. `one` gives back the one
    copy to keep of a choice or a list of choices: the same few on every check, so whoever remembers many
    sales passes its own and holds each once."""
    its_day = order_day(state)
    if its_day is None:
        return None
    payments = tuple(
        (payment.stamp.wall_ms, intern(how_paid(payment)), Decimal(payment.amount or "0"))
        for payment in state.payments.values()
        if payment.stamp is not None
    )
    voids = tuple((row["at_ms"], Decimal(row["amount"])) for row in void_rows(state))
    check = check_for(state, taxes, rules)
    # whose check it is, where the log holds words for that: anything else a log from before the door holds
    # there names nobody (docs/operations.md, "A log from before the door")
    server_id, server = (
        intern(" ".join(said.split())) if isinstance(said := state.fields.get(name), str) else ""
        for name in ("server_id", "server")
    )
    if state.status == "void":
        voided = Decimal(check["subtotal"])
        return Sale(its_day, True, payments, voids=voids, voided=voided, server_id=server_id, server=server)
    kind = kind_of(state, check)
    charges = gratuity = ZERO
    for charge in check["charges"]:
        if charge["gratuity"]:
            gratuity += Decimal(charge["amount"])
        else:
            charges += Decimal(charge["amount"])
    zone = localtime.zone()
    lines: dict[tuple[Any, ...], list[Any]] = {}
    for row in check["lines"]:
        line = state.lines[row["line_id"]]
        priced = line.priced or {}
        item = priced.get("item")
        at = line.added_at
        hour = datetime.fromtimestamp(at.wall_ms / 1000, zone).hour if at is not None else None
        typed = priced.get("typed")
        typed = typed if isinstance(typed, Mapping) else {}
        # the same few codes and names on every check: one copy of each, however many checks are remembered
        key = (
            intern(item) if isinstance(item, str) else None,
            intern(str(priced.get("entry_id") or "")),
            hour,
            intern(str(priced.get("variant_id") or "")),
            # an off-menu dish is called what was typed for it: the menu's own name for it is kept beside
            intern(str(typed["menu_name"])) if typed.get("menu_name") else _text(priced.get("names"), row["name"]),
            _text(priced.get("variant_names")),
            intern(str(typed.get("name") or "")),
            _picked(priced.get("modifiers"), one, priced.get(OPTION_COSTS)),
            intern(str(line.by_id or "")),
            intern(str(line.by or "")),
            intern(str(line.went_with or "")),
        )
        sold = lines.setdefault(key, [ZERO, 0, ZERO, 0, ZERO])
        sold[0] += Decimal(row["total"])
        sold[1] += row["qty"]
        each = number(priced.get(COST))
        if each is not None and each >= 0:  # what one cost to make when it was rung, where the menu said so
            sold[2] += each * row["qty"]
            sold[3] += row["qty"]
            sold[4] += Decimal(row["total"])
    spent, spender, spent_ms = 0, "", None
    for row in check["discounts"]:
        if row["reason"] == POINTS and row.get("points"):
            put_on = state.discounts[row["discount_id"]]
            spent += row["points"]
            spender = intern(put_on.guest)
            spent_ms = put_on.stamp.wall_ms if put_on.stamp is not None else spent_ms
    stood = None
    # a tab emptied onto a table's check sat nowhere, and neither did a table's check emptied onto another's:
    # that party's time is the joined check's
    at_table = kind == "dine_in" and not is_tab(state.fields) and not state.fields.get("merged_into")
    if at_table and state.status == "closed" and state.closed_at is not None and state.first is not None:
        stood = state.closed_at.wall_ms - state.first.wall_ms
    return Sale(
        its_day,
        False,
        payments,
        gross=Decimal(check["subtotal"]),
        off=_written(Decimal(check["discount_total"]), one),  # nothing, on nine checks in ten
        tax=Decimal(check["tax"]),
        total=Decimal(check["total"]),
        charges=charges,
        gratuity=gratuity,
        discounts=tuple((intern(str(row["name"])), Decimal(row["amount"])) for row in check["discounts"]),
        guests=guests_of(state),
        kind=intern(str(kind)),
        exempt=Decimal(check["tax_exempt"]["tax"]) if check.get("tax_exempt") else None,
        stood_ms=stood,
        lines=tuple(_sold(key, sold, one) for key, sold in lines.items()),
        voids=voids,
        alcohol=class_net(check, ALCOHOL_CLASS),
        spent=spent,
        spender=spender,
        spent_ms=spent_ms,
        server_id=server_id,
        server=server,
    )


ALCOHOL_CLASS = "alcohol"
"""The tax class of an alcoholic drink (`pos.menu.bar`)."""


def class_net(check: Mapping[str, Any], tax_class: str) -> Decimal:
    """What the lines of one tax class come to on a check after discounts: each line less what came off the
    line itself, and less its share of what came off the whole check, by what it is worth (as the check
    spreads such a discount for the tax). Nothing for a check with no line of that class.

    A check says what each of its lines is worth after all of that (`net`): those are added up, so a
    discount that comes off some dishes only (a guest's points, which take nothing off the drinks) counts
    where it came off. A check that does not say it is reckoned by shares."""
    rows = check["lines"]
    if rows and all("net" in row for row in rows):
        return max(sum((Decimal(row["net"]) for row in rows if row.get("tax_class") == tax_class), ZERO), ZERO)
    mine = whole = on_lines = ZERO
    for row in check["lines"]:
        off = Decimal(row["discount"])
        after = Decimal(row["total"]) - off
        on_lines += off
        whole += after
        if row.get("tax_class") == tax_class:
            mine += after
    if mine <= ZERO or whole <= ZERO:
        return ZERO
    off_check = Decimal(check["discount_total"]) - on_lines
    if off_check <= ZERO:
        return mine
    return max(mine - (off_check * mine / whole).quantize(CENT, rounding=ROUND_HALF_UP), ZERO)


def options_cost(picked: Iterable[Picked], defs: Definitions | None) -> Decimal:
    """What the choices on one dish add to what it costs to make (docs/cost-per-dish.md, "What an option
    costs"). Each choice by the same rule as the dish itself: one rung since its option had a cost kept
    that cost, and keeps it whatever is typed later; one rung before has none of its own and is reckoned
    at what the menu says the option costs today, for as many portions as it put on the dish (`portions`).
    A choice whose option has no cost, then or now, adds nothing: the dish costs what it costs as it
    comes. A choice of a choice counts once for each of the choice it stands under, as it is counted."""
    total = ZERO
    above: list[int] = []  # how many of each choice this one stands under, down to the dish
    for choice in picked:
        del above[choice.depth :]
        each = above[-1] if above else 1
        cost = choice.cost
        if cost is None and defs is not None:
            option = defs.options.get(choice.option)
            today = option.cost if option is not None else None
            if today is not None and today >= 0:
                cost = today * portions(choice.qty, choice.word)
        if cost:
            total += cost * each
        above.append(choice.qty * each)
    return total


def cost_of(line: Sold, defs: Definitions | None) -> tuple[Decimal, int, Decimal]:
    """What the dishes of this line cost to make: the cost, how many of them it is known for, and what
    those were sold for (before comps and discounts, as a dish's money always is).

    A dish rung since its size had a cost kept that cost with it, and keeps it whatever is typed later.
    One rung before (or before the hub kept costs at all) has none of its own: it is reckoned at what the
    menu says its size costs today, where it says anything, so the days before a cost was typed read too.
    A dish the menu gives no cost, then or now, is left out of all three: it is said as not known, never
    as costing nothing.

    To each dish whose cost is known is added what the choices on it cost (`options_cost`). The choices on
    a dish with no cost of its own add nothing to anything: what the dish costs is still not known."""
    cost, units, amount = line.cost, line.costed, line.costed_amount
    rest = line.qty - units
    if rest > 0 and defs is not None:
        variant = defs.variants.get(line.variant)
        today = variant.cost if variant is not None else None
        if today is not None and today >= 0:
            cost += today * rest
            amount = line.amount
            units = line.qty
    if units and line.picked:
        cost += options_cost(line.picked, defs) * units
    return cost, units, amount


def percent(cost: Decimal, sales: Decimal) -> str | None:
    """The food cost: what the dishes cost to make as so many hundredths of what they sold for, to a tenth.
    None where they sold for nothing."""
    return str((cost / sales * 100).quantize(Decimal("0.1"), ROUND_HALF_UP)) if sales > 0 else None


def over_aim(cost: Decimal, sales: Decimal, aim: int) -> bool:
    """Whether a food cost is over the one the location aims for (`food_cost` in pos.settings: so many
    hundredths of the price, docs/food-cost-aim.md). Held to what is shown: the percentage as `percent`
    says it, to a tenth, so that nothing reading "food cost 30.0%" is said to be over 30. Never over where
    nothing was charged: there is no food cost to hold against the aim."""
    shown = percent(cost, sales)
    return shown is not None and Decimal(shown) > aim


def aim_price(cost: Decimal, aim: int) -> Decimal:
    """The price that would meet the aim: the lowest, to the cent, of which `cost` is `aim` hundredths or
    less. Rounded up, so that the price it says does meet it."""
    return (cost * 100 / aim).quantize(CENT, ROUND_CEILING)


def after_cost(cost: Decimal, units: int, sales: Decimal) -> dict[str, Any]:
    """What a report says of the cost of some dishes: `cost`, what they cost to make; `costed_count` and
    `costed_amount`, how many of them that is known for and what those sold for; `left`, what those leave
    after it; and `cost_percent`, their food cost. Amounts to the cent."""
    cost, sales = cost.quantize(CENT, ROUND_HALF_UP), sales.quantize(CENT, ROUND_HALF_UP)
    return {
        "cost": str(cost),
        "costed_count": units,
        "costed_amount": str(sales),
        "left": str(sales - cost),
        "cost_percent": percent(cost, sales),
    }


KEEP = 80_000
"""How many orders `SaleMemo` remembers at the most. The longest reading is a quarter beside the quarter
before: every check from the first day it is held beside to its own last day, 190 days (`comparison`), so
this is 421 checks a day, every day. At 40,000 it was 210 a day: a restaurant with 300 lost 17,000 checks
of every such reading, and replayed them each time it was asked (docs/sales-report.md, "A year of
history")."""


class SaleMemo(OrderMemo):
    """Each order's `Sale`, remembered (`OrderMemo`): 80,000 orders at the most (`KEEP`), and past that
    the ones read longest ago are let go. A check of five dishes takes under 1,500 bytes where it took
    about 3,000, because a dish sold the same way in the same hour by the same person is kept once for all
    the checks it is on (`_sold`): 120 MB at the most when full of such checks, about what the 40,000
    before took. Were every dish on every check like no other, a check would take 2,400 bytes and the
    memory 210 MB at the most (tests/orders/test_a_year_of_history.py holds the number and both sizes)."""

    def __init__(self, keep: int = KEEP, at_once: int = 500) -> None:
        super().__init__(sale_of, keep, at_once)

    def sales(
        self,
        entries: Sequence[OrderEntry],
        views: Callable[[Sequence[OrderEntry]], Sequence[OrderState]],
        *,
        taxes: TaxProfile,
        rules: PricingRules | None,
    ) -> Iterator[Sale]:
        """The sale of each of these orders."""
        return self.each(entries, views, taxes=taxes, rules=rules)


def _no_cost() -> list[Any]:
    """What some dishes cost to make, before any is added: the cost, how many of them it is known for, and
    what those sold for. `cost_of` gives the three of a line and `after_cost` reads them."""
    return [ZERO, 0, ZERO]


SETTLES = {
    "due": "Still owed",
    "over": "Paid over",
    "paid_other_days": "Paid on other days",
    "for_other_days": "Taken for other days",
    "on_voided": "Taken on voided checks",
}
"""What stands between what a day's checks come to and the money taken on it, by the names the day's report has for
each (`money` there), and as the accountant's sheet heads it."""


def _a_day() -> dict[str, Any]:
    """One day of a span with nothing on it yet: its sales as the span adds them up, the checks charged no
    tax, what came off, and the money taken by how it was paid."""
    return {
        "checks": 0,
        "guests": 0,
        **dict.fromkeys(("gross", "discounts", "charges", "gratuity", "tax", "total"), ZERO),
        "exempt": {"count": 0, "sales": ZERO, "tax": ZERO},
        "voids": {"count": 0, "amount": ZERO},  # sent dishes voided in the day, on whatever check
        "voided_checks": {"count": 0, "amount": ZERO},  # the day's checks voided whole
        "taken": {},  # how it was paid -> how much
        **dict.fromkeys(SETTLES, ZERO),
        "sold": {},  # (dish, menu entry) -> what it sold for
        "cost": _no_cost(),
    }


class _Span:
    """What one span of days comes to, added up one order at a time."""

    def __init__(self, first: date, last: date, defs: Definitions | None = None) -> None:
        self.first, self.last = first, last
        self.defs = defs  # today's menu: what a dish with no cost of its own is reckoned at (`cost_of`)
        self.cost = _no_cost()
        self.since, self.until = span_ms(first, last)
        self.days = {first + timedelta(days=i): _a_day() for i in range((last - first).days + 1)}
        self.checks = self.guests = 0
        self.guest_net = ZERO
        self.sums = dict.fromkeys(("gross", "discounts", "charges", "gratuity", "tax", "total"), ZERO)
        self.lines: dict[tuple[str | None, str, int | None], list[Any]] = {}  # dish, entry, hour -> amount, qty
        self.kinds, self.discounts, self.taken = Tally(), Tally(), Tally()
        self.taken_total = ZERO
        self.turns: list[int] = []
        # the checks marked tax exempt: how many, and two amounts
        self.exempt: dict[str, Any] = {"count": 0, "sales": ZERO, "tax": ZERO}
        self.servers: dict[str, dict[str, Any]] = {}  # whose check, or who rang a dish in -> what that came to

    def _person(self, staff_id: str, name: str) -> dict[str, Any]:
        """The row of one person among `servers`: by their staff id, or by their name where a check or a
        dish kept no id. A check that names nobody is the row with neither."""
        row = self.servers.get(staff_id or name)
        if row is None:
            row = self.servers[staff_id or name] = {
                "staff_id": staff_id or None,
                "name": name,
                "checks": 0,
                "guests": 0,
                "discount_count": 0,
                "rang_count": 0,
                "void_count": 0,
                "voided_count": 0,
                **dict.fromkeys(("gross", "discounts", "guest_net", "rang", "voids", "voided"), ZERO),
            }
        elif name and not row["name"]:
            row["name"] = name
        return row

    def paid(self, sale: Sale) -> None:
        """The money taken on this order during the span, whatever day the order counts on, and the sent
        dishes voided on it during the span: each on the day it happened."""
        for at_ms, method, amount in sale.payments:
            if self.since <= at_ms < self.until:
                self.taken.add(method, amount, method=method)
                self.taken_total += amount
                then = localtime.service_day_of(at_ms)
                day = self.days[then]
                day["taken"][method] = day["taken"].get(method, ZERO) + amount
                if sale.void:
                    day["on_voided"] += amount
                elif sale.day != then:
                    day["for_other_days"] += amount
        for at_ms, amount in sale.voids:
            if self.since <= at_ms < self.until:
                voids = self.days[localtime.service_day_of(at_ms)]["voids"]
                voids["count"] += 1
                voids["amount"] += amount
                whose = self._person(sale.server_id, sale.server)
                whose["void_count"] += 1
                whose["voids"] += amount

    def voided(self, sale: Sale) -> None:
        """One check of the span voided whole: no sale, and said as what it is."""
        voided = self.days[sale.day]["voided_checks"]
        voided["count"] += 1
        voided["amount"] += sale.voided
        whose = self._person(sale.server_id, sale.server)
        whose["voided_count"] += 1
        whose["voided"] += sale.voided

    def sold(self, sale: Sale) -> None:
        """One check of the span, not voided whole."""
        self.checks += 1
        self.guests += sale.guests
        if sale.guests:
            self.guest_net += sale.gross - sale.off
        whose = self._person(sale.server_id, sale.server)
        whose["checks"] += 1
        whose["guests"] += sale.guests
        whose["gross"] += sale.gross
        whose["discounts"] += sale.off
        whose["discount_count"] += len(sale.discounts)
        if sale.guests:
            whose["guest_net"] += sale.gross - sale.off
        sums = self.sums
        sums["gross"] += sale.gross
        sums["discounts"] += sale.off
        sums["tax"] += sale.tax
        sums["total"] += sale.total
        sums["charges"] += sale.charges
        sums["gratuity"] += sale.gratuity
        if sale.exempt is not None:
            self.exempt["count"] += 1
            self.exempt["sales"] += sale.total
            self.exempt["tax"] += sale.exempt
        for name, amount in sale.discounts:
            self.discounts.add(name, amount, name=name)
        day = self.days[sale.day]
        day["checks"] += 1
        day["guests"] += sale.guests
        day["gross"] += sale.gross
        day["discounts"] += sale.off
        day["charges"] += sale.charges
        day["gratuity"] += sale.gratuity
        day["tax"] += sale.tax
        day["total"] += sale.total
        for at_ms, _, amount in sale.payments:
            if localtime.service_day_of(at_ms) != sale.day:
                day["paid_other_days"] += amount
        paid = sum((amount for _, _, amount in sale.payments), ZERO)
        day["due"] += max(sale.total - paid, ZERO)
        day["over"] += max(paid - sale.total, ZERO)
        if sale.exempt is not None:
            day["exempt"]["count"] += 1
            day["exempt"]["sales"] += sale.total
            day["exempt"]["tax"] += sale.exempt
        sold_that_day = day["sold"]
        self.kinds.add(sale.kind, ZERO, kind=sale.kind, guests=0)
        kind = self.kinds.rows[sale.kind]
        kind["guests"] += sale.guests
        if sale.stood_ms is not None:
            self.turns.append(sale.stood_ms)
        for line in sale.lines:
            kind["amount"] += line.amount
            sold = self.lines.setdefault((line.item, line.entry, line.hour), [ZERO, 0])
            sold[0] += line.amount
            sold[1] += line.qty
            dish = (line.item, line.entry)
            sold_that_day[dish] = sold_that_day.get(dish, ZERO) + line.amount
            rang = self._person(line.by_id, line.by)
            rang["rang"] += line.amount
            rang["rang_count"] += line.qty
            cost, units, amount = cost_of(line, self.defs)
            if units:
                for sums_up in (self.cost, day["cost"]):
                    sums_up[0] += cost
                    sums_up[1] += units
                    sums_up[2] += amount

    def _servers(self) -> list[dict[str, Any]]:
        """The span by whose check it was (see the module's own words on `servers`): whoever's checks came
        to most first, then whoever rang most in, and the checks that name no server last."""
        rows = []
        for row in self.servers.values():
            net = row["gross"] - row["discounts"]
            rows.append(
                {
                    "staff_id": row["staff_id"],
                    "name": row["name"],
                    "checks": row["checks"],
                    "guests": row["guests"],
                    "gross": str(row["gross"]),
                    "discounts": str(row["discounts"]),
                    "discount_count": row["discount_count"],
                    "net": str(net),
                    "per_check": for_each(net, row["checks"]),
                    "per_guest": for_each(row["guest_net"], row["guests"]),
                    "voids": {"count": row["void_count"], "amount": str(row["voids"])},
                    "voided_checks": {"count": row["voided_count"], "amount": str(row["voided"])},
                    "rang": {"count": row["rang_count"], "amount": str(row["rang"])},
                }
            )
        rows.sort(key=lambda row: (not row["name"], -Decimal(row["net"]), -Decimal(row["rang"]["amount"]), row["name"]))
        return rows

    def report(self, menu: MenuPlaces, now_ms: int) -> dict[str, Any]:
        menus, categories, hours = Tally(), Tally(), Tally()
        named: dict[tuple[str | None, str], tuple[str, str, str, str]] = {}
        for (item, entry, hour), (amount, qty) in self.lines.items():
            names = named.get((item, entry))
            if names is None:
                names = named[(item, entry)] = menu.of({"item": item, "entry_id": entry})
            menu_code, menu_name, category_code, category_name = names
            menus.add(menu_code, amount, qty, menu=menu_code, name=menu_name)
            categories.add(
                (menu_code, category_code), amount, qty, menu=menu_code, code=category_code, name=category_name
            )
            # in the order a night runs: from the hour it begins, round to the hour before it
            place = 24 if hour is None else (hour - localtime.NIGHT_ENDS.hour) % 24
            hours.add(hour, amount, qty, hour=hour, place=place)
        methods = {name: i for i, name in enumerate(METHODS)}
        sums = self.sums
        net = sums["gross"] - sums["discounts"]
        return {
            "first": self.first.isoformat(),
            "last": self.last.isoformat(),
            "since_ms": self.since,
            "until_ms": self.until,
            "running": self.since <= now_ms < self.until,
            "checks": self.checks,
            "guests": self.guests,
            "sales": {
                "gross": str(sums["gross"]),
                "discounts": str(sums["discounts"]),
                "net": str(net),
                "charges": str(sums["charges"]),
                "gratuity": str(sums["gratuity"]),
                "tax": str(sums["tax"]),
                "total": str(sums["total"]),
            },
            # checks charged no tax: their sales are in the figures above, `sales.tax` is the tax charged
            "tax_exempt": {
                "count": self.exempt["count"],
                "sales": str(self.exempt["sales"]),
                "tax": str(self.exempt["tax"]),
            },
            "per_check": for_each(net, self.checks),
            "per_guest": for_each(self.guest_net, self.guests),
            "turn": {
                "tables": len(self.turns),
                "minutes": round(median(self.turns) / 60000) if self.turns else None,
            },
            # What the dishes sold cost to make (docs/cost-per-dish.md), only where a cost is known for any of
            # them: a location that typed none reads what it always read. Of the dishes it is known for:
            # their sales are before comps and discounts, like every dish's money.
            **({"food_cost": after_cost(*self.cost)} if self.cost[1] else {}),
            "days": [
                {
                    "day": day.isoformat(),
                    "checks": row["checks"],
                    "guests": row["guests"],
                    "gross": str(row["gross"]),
                    "net": str(row["gross"] - row["discounts"]),
                    "total": str(row["total"]),
                    **({"food_cost": after_cost(*row["cost"])} if row["cost"][1] else {}),
                }
                for day, row in self.days.items()
            ],
            "hours": [{k: v for k, v in row.items() if k != "place"} for row in hours.listed(lambda row: row["place"])],
            "menus": menus.listed(most_first),
            "categories": categories.listed(lambda row: (row["menu"], -row["amount"], row["name"])),
            "kinds": self.kinds.listed(lambda row: (-row["amount"], row["kind"])),
            "discounts": self.discounts.listed(most_first),
            "servers": self._servers(),
            "money": {
                "taken": self.taken.listed(lambda row: (methods.get(row["method"], len(methods)), row["method"])),
                "taken_total": str(self.taken_total),
            },
        }

    def sheet(self, menu: MenuPlaces, now_ms: int) -> dict[str, Any]:
        """The span as a table for a spreadsheet: `columns`, the name of each; `rows`, a line for each day
        of the span, sold on or not; and `total`, the line that adds them up. Amounts are plain figures with
        two decimals and what came off a sale is written as it is (no minus sign), so a spreadsheet adds
        the columns as they stand. Where the location has more than one menu, a column for each splits the
        dishes sold; the money taken has a column for each way of paying, and behind it stands what is between
        the money and the total (`SETTLES`)."""
        named: dict[tuple[str | None, str], str] = {}

        def by_menu(sold: Mapping[tuple[str | None, str], Decimal]) -> dict[str, Decimal]:
            split: dict[str, Decimal] = {}
            for dish, amount in sold.items():
                code = named.get(dish)
                if code is None:
                    code = named[dish] = menu.of({"item": dish[0], "entry_id": dish[1]})[0]
                split[code] = split.get(code, ZERO) + amount
            return split

        splits = {day: by_menu(row["sold"]) for day, row in self.days.items()}
        # every menu of the location, sold on or not, so that one month's columns are the next month's
        menus = list(menu.defs.menus)
        menus += sorted({code for split in splits.values() for code in split} - set(menus))
        if len(menus) < 2:
            menus = []  # one menu is the dishes sold, which has its column
        methods = [*METHODS, *sorted({how for row in self.days.values() for how in row["taken"]} - set(METHODS))]

        def menu_name(code: str) -> str:
            its = menu.defs.menus.get(code)
            return (menu._text(its.names, code) if its is not None else "") or "Off the menu now"

        def figures(row: Mapping[str, Any], split: Mapping[str, Decimal]) -> list[int | Decimal]:
            taken = row["taken"]
            return [
                row["checks"],
                row["guests"],
                *(split.get(code, ZERO) for code in menus),
                row["gross"],
                row["discounts"],
                row["gross"] - row["discounts"],
                row["charges"],
                row["gratuity"],
                row["tax"],
                row["total"],
                row["exempt"]["count"],
                row["exempt"]["sales"],
                row["exempt"]["tax"],
                row["voids"]["count"],
                row["voids"]["amount"],
                row["voided_checks"]["count"],
                row["voided_checks"]["amount"],
                *(taken.get(how, ZERO) for how in methods),
                sum(taken.values(), ZERO),
                *(row[figure] for figure in SETTLES),
            ]

        def written(name: str, line: Sequence[int | Decimal]) -> list[str]:
            return [name, *(str(n) if isinstance(n, int) else str(n.quantize(CENT)) for n in line)]

        lines = {day: figures(row, splits[day]) for day, row in self.days.items()}
        total = [sum(column[1:], column[0]) for column in zip(*lines.values(), strict=True)]
        return {
            "first": self.first.isoformat(),
            "last": self.last.isoformat(),
            "running": self.since <= now_ms < self.until,
            "columns": [
                "Day",
                "Checks",
                "Guests",
                *(_cell(menu_name(code)) for code in menus),
                "Dishes sold",
                "Comps and discounts",
                "Net sales",
                "Charges",
                "Gratuity",
                "Sales tax",
                "Total",
                "Tax-exempt checks",
                "Tax-exempt sales",
                "Tax not charged",
                "Voids after sending",
                "Voids after sending, amount",
                "Checks voided whole",
                "Checks voided whole, amount",
                *(_cell(PAID_AS.get(how, how)) for how in methods),
                "Money taken",
                *SETTLES.values(),  # the last ones, so that every column before stands where it always stood
            ],
            "rows": [written(day.isoformat(), line) for day, line in lines.items()],
            "total": written("Total", total),
        }


def _cell(words: str) -> str:
    """A name as one cell of a table: nothing in it that ends a cell or a line."""
    return " ".join(words.split())


def _added_up(
    sales: Iterable[Sale], spans: Sequence[tuple[date, date]], defs: Definitions | None = None
) -> list[_Span]:
    """Each of `spans` (first day, last day; no day in two of them) added up in one pass over the orders'
    sales given. `defs` is today's menu, for what a dish with no cost of its own is reckoned at."""
    sums = [_Span(first, last, defs) for first, last in spans]
    for sale in sales:
        for span in sums:
            span.paid(sale)
        for span in sums:
            if sale.day in span.days:
                if sale.void:
                    span.voided(sale)
                else:
                    span.sold(sale)
                break
    return sums


def sales_reports(
    sales: Iterable[Sale],
    spans: Sequence[tuple[date, date]],
    *,
    defs: Definitions,
    now_ms: int,
) -> list[dict[str, Any]]:
    """The sales of each of `spans` (first day, last day; no day in two of them), in one pass over the
    orders' sales given: every order opened before the latest span's service ended and changed since the
    earliest began, and every order promised for a day in between. An order that belongs to no day of any
    span costs a look and counts only for the money taken on it."""
    menu = MenuPlaces(defs)
    return [span.report(menu, now_ms) for span in _added_up(sales, spans, defs)]


def day_sheet(sales: Iterable[Sale], first: date, last: date, *, defs: Definitions, now_ms: int) -> dict[str, Any]:
    """The days `first`..`last` as a table for a spreadsheet, a line a day and a line of totals
    (`_Span.sheet`), from the same orders' sales `sales_reports` is given for those days. A day's line reads
    what the day's report reads for it, and the totals what the sales of the span read."""
    return _added_up(sales, [(first, last)])[0].sheet(MenuPlaces(defs), now_ms)
