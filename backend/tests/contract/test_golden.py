"""The worked examples a screen's own arithmetic is held to (`golden.json`, beside this file).

The hub owns every business rule. A screen still works some money out itself: what a check comes to while no
hub answers (`estimateCheck` in apps/pos_app/lib/local_order.dart), what a choice with a word on it adds
(`choiceCents`), which check of a split table a dish is on (`placedOn`), and whether a discount may be offered
at all (lib/pricing.dart), and what a number said of a dish the kitchen has makes of the check (`withLocalOps`
in lib/local_order.dart). Each of those is a second copy of a rule that lives here, and a second copy drifts.

So every example in `golden.json` is worked out by the hub's own code, in `build` below, and this test fails
when the file says anything else: after a change to how the hub reckons, write the file again
(`POS_GOLDEN_WRITE=1 pytest tests/contract`) and read the difference. The app's test
(apps/pos_app/test/golden_contract_test.dart) reads the same file and holds the Dart code to it, so a change
on either side that the other does not follow turns one of the two suites red.
"""

from __future__ import annotations

import json
import os
from dataclasses import replace
from decimal import Decimal
from pathlib import Path
from typing import Any

from pos.api.ops import COUNTED_OUT
from pos.menu.defs import Attachment, Group, Option
from pos.menu.engine import MenuEngine, all_problems
from pos.menu.fixtures.example import build_example
from pos.menu.request import LineRequest, Selection
from pos.menu.service import MenuService
from pos.menu.why_not import choose
from pos.money import CEILING, FLOOR, HALF_EVEN, ROUNDINGS, cents, money, read
from pos.orders.adjustments import PricingRules, default_rules
from pos.orders.check import check_for
from pos.orders.delivery_fee import fee_ops
from pos.orders.more import more_ops
from pos.orders.points import money_of
from pos.orders.sales import aim_price, over_aim, percent
from pos.orders.split import parts, placed, split_of
from pos.printing import barcodes
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, OpStore, replay
from pos.tax import TaxProfile, massachusetts

from ..conftest import T0
from ..menu.conftest import DINNER_TIME

GOLDEN = Path(__file__).parent / "golden.json"
HUNDRED = Decimal(100)


def in_cents(amount: Decimal) -> int:
    return int(cents(amount) * HUNDRED)


# --- money as it is read ------------------------------------------------------------------------------------------

READ = ["17.95", "5", "0", "0.5", ".5", "5.", "-2.50", "17.955", "17.945", "0.005", "-0.005", "1e2", " 12.30 "]
READ += ["", "abc", "1,000", "12.3.4", "NaN", "Infinity", "$5", "--1", "1e", "0x10"]
"""What the log may hold where an amount belongs: `pos.money.read` makes a number of it, or nothing."""

TYPED = ["18.50", "18.5", "18", "0", "0.00", ".5", "1e2", "999999.99", "1000000", "1000000.01", "18.505"]
TYPED += ["-1", "", "abc", "NaN", "Infinity", "1,000", " 7 "]
"""What somebody types where an amount is asked: `pos.money.money` takes dollars and cents, or refuses."""

PERCENT = [(1795, "6.25"), (10000, "6.875"), (1000, "8.875"), (999, "7"), (1, "50"), (3, "50"), (0, "7")]
PERCENT += [(-1000, "6.25"), (2050, "0.75"), (123456, "6.875"), (333, "33.333"), (1795, "7.00"), (1795, "abc")]
"""So many cents, and a rate in percent with as many places as its jurisdiction writes."""

POINTS = [(100, "5"), (250, "5"), (33, "0.5"), (199, "0.75"), (1, "0.99"), (0, "5"), (-5, "5"), (120, "0")]
POINTS += [(100, "0.125"), (40, "0.125"), (100, "abc"), (100, "-5")]  # a worth is not rounded before it is used
"""So many points, where 100 of them are worth so many dollars (`pos.orders.points.money_of`)."""


ROUNDED = ["2.345", "2.355", "-2.345", "-2.355", "2.341", "2.349", "-2.341", "-2.349", "0.005", "-0.005", "0.015"]
ROUNDED += ["17.95", "0", "-3.20", "0.6250000001", "0.6249999999", "1e-9", "-1e-9", "123456.785", "5e-3", "abc"]
"""Amounts half way between two cents and off the half, above zero and below it: what each of the rules a
location may round by makes of them (`pos.money.ROUNDINGS`, docs/rounding.md)."""

SHARED = [(1000, 3), (1001, 2), (-1001, 2), (5, 10), (15, 10), (25, 10), (-5, 10), (7, 7), (0, 3), (1, 3), (2, 3)]
SHARED += [(1850, 3), (1949, 6), (100000001, 2)]
"""So many cents over so many: what one of a dish comes to, as its line stands."""


def by_rule(amount: Decimal, rule: str) -> int:
    return int(cents(amount, rule) * HUNDRED)


def money_cases() -> dict[str, Any]:
    return {
        # by each rule a location may pick: an amount as it is written, a percentage of one, one of so many
        "rounded": [
            {"text": text, "rule": rule, "cents": by_rule(read(text), rule)} for text in ROUNDED for rule in ROUNDINGS
        ],
        "percent_by": [
            {
                "cents": amount,
                "rate": rate,
                "rule": rule,
                "of": by_rule(Decimal(amount) / HUNDRED * read(rate) / HUNDRED, rule),
            }
            for amount, rate in PERCENT
            for rule in ROUNDINGS
        ],
        "shared_by": [
            {"cents": amount, "over": over, "rule": rule, "each": by_rule(Decimal(amount) / HUNDRED / over, rule)}
            for amount, over in SHARED
            for rule in ROUNDINGS
        ],
        "cents": [{"text": text, "cents": in_cents(read(text))} for text in READ],
        "typed": [
            {"text": text, "cents": None if money(text) is None else in_cents(money(text))}  # type: ignore[arg-type]
            for text in TYPED
        ],
        "percent": [
            {"cents": amount, "rate": rate, "of": in_cents(Decimal(amount) / HUNDRED * read(rate) / HUNDRED)}
            for amount, rate in PERCENT
        ],
        "points": [
            {"points": points, "worth": worth, "cents": in_cents(money_of(points, read(worth)))}
            for points, worth in POINTS
        ],
    }


# --- what a choice adds -------------------------------------------------------------------------------------------

CHOICES = [
    # (the option's price, what the word charges in its group, the word, how many)
    ("4.00", "2", "extra", 1),
    ("4.00", "2", "extra", 2),
    ("4.00", "1", "side", 1),
    ("0.50", "1.5", "extra", 1),
    ("0.50", "0.75", "light", 1),  # 0.375: a half cent goes up
    ("0.35", "1.1", "extra", 1),  # 0.385
    ("0.35", "1.1", "extra", 3),  # 1.155
    ("1.15", "0.3", "light", 1),  # 0.345
    ("1.15", "1.5", "extra", 3),  # 5.175
    ("0.99", "0.5", "light", 5),  # 2.475
    ("0.99", "2.5", "extra", 1),  # 2.475
    ("0.05", "0.5", "light", 1),  # 0.025
    ("2.25", "1.1", "extra", 3),  # 7.425
    # through floating point these four come a cent short: 0.45 x 0.7 is 0.315 there only nearly
    ("0.45", "0.7", "light", 1),
    ("0.25", "2.3", "extra", 1),
    ("0.25", "1.15", "extra", 2),
    ("0.90", "0.35", "light", 1),
    ("4.00", "2", "no", 1),
    ("4.00", "2", None, 3),
    ("0.00", "2", "extra", 2),
]


def choice_cases() -> list[dict[str, Any]]:
    out = []
    for price, factor, word, qty in CHOICES:
        defs = build_example()
        words = {"extra": Decimal(1), "side": Decimal(1), "light": Decimal(1)}
        if word in words:
            words[word] = Decimal(factor)
        defs.add(
            Group("golden", {"en": "Golden"}, 0, None, allow_quantity=True, word_factors=words),
            Option("golden:it", "golden", "it", {"en": "It"}, "IT", price=Decimal(price)),
        )
        defs.attachments.append(replace(defs.attachments[0], owner_kind="item", owner="GTC", group="golden", sort=9))
        engine = MenuEngine(defs, now=lambda: DINNER_TIME)
        line = engine.resolve(
            LineRequest("GTC:pint", 1, "dinner:87", (Selection("golden", "golden:it", qty, prefix=word),))
        )
        assert list(all_problems(line)) == []
        delta = next(m.price_delta for m in line.modifiers if m.option_id == "golden:it")
        out.append(
            {
                "price": price,
                "words": {code: str(times) for code, times in words.items()},
                "word": word,
                "qty": qty,
                "cents": in_cents(delta),
            }
        )
    return out


# --- the picks of a group whose first ones are free ---------------------------------------------------------------

TWO = {"a": ("2.00", "delta"), "b": ("1.50", "delta")}

DISH = TWO | {"a": ("2.00", "delta", "EGGROLL:regular")}

PICKS: list[tuple[int, dict[str, tuple[str, ...]], list[tuple[str, str | None, int]]]] = [
    # (how many the group gives free, its options with their prices, what is picked: which, its word, how many)
    (0, TWO, [("a", None, 1), ("b", None, 1)]),
    (1, TWO, [("a", None, 1), ("b", None, 1)]),
    (1, TWO, [("b", None, 1), ("a", None, 1)]),  # the one picked first is the free one
    (2, TWO, [("a", None, 1), ("b", None, 1)]),
    (2, TWO, [("a", None, 3)]),  # two of the three
    (2, TWO, [("a", None, 1), ("b", None, 3)]),
    (1, TWO, [("a", "extra", 2)]),  # one of them free, the other charged twice
    (1, TWO, [("a", "extra", 1)]),
    (1, TWO, [("a", "no", 1), ("b", None, 1), ("c", None, 1)]),  # what is left off takes no free pick
    (1, TWO, [("c", None, 1), ("a", None, 1)]),  # a choice that costs nothing takes one all the same
    (1, TWO | {"a": ("2.00", "free")}, [("a", None, 1), ("b", None, 1)]),  # and one that is always free does not
    (1, TWO | {"a": ("2.00", "absolute")}, [("a", None, 1), ("b", None, 1)]),  # nor one charged whatever is free
    (1, DISH, [("a", None, 1), ("b", None, 1)]),  # nor one that is a dish of its own
    (0, DISH, [("a", "extra", 2)]),  # which a word does not charge again
]


def pick_cases() -> list[dict[str, Any]]:
    out = []
    for free, priced, picked in PICKS:
        options = {"c": ("0.00", "delta")} | priced
        defs = build_example()
        defs.add(
            Group("golden", {"en": "Golden"}, 0, None, free_count=free, allow_quantity=True),
            *(
                Option(
                    f"golden:{code}",
                    "golden",
                    code,
                    {"en": code},
                    code,
                    price_mode=mode,
                    price=Decimal(price),
                    linked_variant=dish[0] if dish else None,
                )
                for code, (price, mode, *dish) in options.items()
            ),
        )
        defs.attachments.append(replace(defs.attachments[0], owner_kind="item", owner="GTC", group="golden", sort=9))
        engine = MenuEngine(defs, now=lambda: DINNER_TIME)
        chosen = tuple(Selection("golden", f"golden:{code}", qty, prefix=word) for code, word, qty in picked)
        line = engine.resolve(LineRequest("GTC:pint", 1, "dinner:87", chosen))
        assert list(all_problems(line)) == []
        adds = {m.option_id: in_cents(m.price_delta) for m in line.modifiers}
        # (a choice that is a dish is charged in a line of its own, under the dish)
        adds |= {inside.option_id: in_cents(inside.line_total) for inside in line.children if inside.option_id}
        dish = engine.item_detail("GTC", "dinner:87")
        group = next(g for g in dish.groups if g.group_id == "golden")
        out.append(
            {
                "free_count": group.free_count,
                "words": {code: str(times) for code, times in group.words.items()},
                "options": [
                    {"option_id": o.option_id, "price": str(o.price), "price_mode": o.price_mode}
                    | ({"linked_item": o.linked_item} if o.linked_item else {})
                    for o in group.options
                ],
                "picks": [{"option_id": s.option_id, "word": s.prefix, "qty": s.qty} for s in chosen],
                "cents": [adds[s.option_id] for s in chosen],
            }
        )
    return out


# --- a dish with its choices, whole --------------------------------------------------------------------------------

ASKED = [
    "Rice",
    "Lunch Rice",
    "Choice of rice",
    "Your Choice of Sauce",
    "Choose your sauce",
    "Pick a side",
    "BBQ Sauce",
]
ASKED += ["Select one", "米饭", ""]
"""How a group may be named, and so what a choice still missing is asked for as (`pos.menu.why_not.choose`)."""


def pick(option: str, **more: Any) -> dict[str, Any]:
    return {"group_id": option.split(":")[0], "option_id": option, **more}


DISHES: list[tuple[str, list[dict[str, Any]]]] = [
    # (what is chosen on a quart of General Tso's with a side, the side being a dish with choices of its own)
    ("nothing is chosen", []),
    ("a side whose own question is open, and the rice above it too", [pick("side:wings")]),
    ("everything", [pick("rice:brown"), pick("side:wings", children=[pick("spice:extra")])]),
    (
        "extras on the side",
        [pick("rice:white"), pick("side:wings", children=[pick("spice:mild"), pick("dips:hot", qty=2)])],
    ),
    # a dish left off is not there: its question is not asked, and nothing on it is charged
    ("no side", [pick("rice:white"), pick("side:wings", prefix="no", children=[pick("dips:hot")])]),
    ("the side with a word", [pick("rice:white"), pick("side:wings", prefix="light", children=[pick("spice:mild")])]),
    # a side of which nothing is said comes with what the menu gives it, and that is charged
    ("a side as it comes", [pick("rice:white"), pick("side:rolls")]),
    ("a side as it comes, said", [pick("rice:white"), pick("side:rolls", children=[pick("sauce:duck")])]),
    ("a side with another sauce", [pick("rice:white"), pick("side:rolls", children=[pick("sauce:soy")])]),
]


def on_a_check(priced: dict[str, Any], qty: int = 2) -> dict[str, Any]:
    """What a check says of a dish sold as [priced]: what so many of it come to, and the choices listed under it."""
    opened = op(0, "create", table="12", order_type="dine_in")
    rung = op(1, "add_line", line_id="L1", item="A dish", qty=qty, priced=priced)
    row = check_for(replay([opened, rung]), massachusetts(), default_rules())["lines"][0]
    return {key: row[key] for key in ("qty", "unit_price", "total", "tax_class", "modifiers")}


SOLD_WITH: list[tuple[str, list[tuple[str, str, bool, int]]]] = [
    ("nothing but what it comes with", [("White rice", "0.00", True, 0), ("Medium", "0.00", True, 0)]),
    ("a choice of its own", [("White rice", "0.00", True, 0), ("Add shrimp", "3.35", False, 0)]),
    # the roll the combination comes with is named, or its other sauce would read as the combination's
    (
        "another sauce on a dish it comes with",
        [("Tuna roll", "0.00", True, 0), ("Soy sauce", "0.00", True, 1), ("Hot sauce", "0.75", False, 1)],
    ),
    (
        "the dish before a changed one, which nobody changed",
        [("Tuna roll", "0.00", True, 0), ("Soy sauce", "0.00", True, 1), ("Eel roll", "1.00", False, 0)],
    ),
    (
        "two dishes down",
        [
            ("Plate", "0.00", True, 0),
            ("Roll", "0.00", True, 1),
            ("Brown rice", "0.50", False, 2),
            ("Tea", "0.00", True, 0),
        ],
    ),
    ("less than nothing", [("No shrimp", "-2.005", False, 0)]),
]
"""What a dish was sold with as its line on the order says it: the choice, what it adds, whether the dish comes
with it, and how deep it stands. A screen that has the order and not its check lists the same under the dish."""


def listed_cases() -> list[dict[str, Any]]:
    cases = []
    for name, rows in SOLD_WITH:
        choices = [dict(zip(("label", "price", "defaulted", "depth"), row, strict=True)) for row in rows]
        sold = {"name": "A dish", "unit_price": "12.345", "tax_class": "alcohol", "modifiers": choices}
        cases.append({"name": name, "sold": sold, "on_the_check": on_a_check(sold)})
    return cases


def dish_cases() -> dict[str, Any]:
    """What a sheet shows under its choices before the hub has answered, and what the hub then says: the price of one,
    and what is still to be chosen, in the same words and the same order, or the lines there change by themselves."""
    defs = build_example()
    for option in ("rice:white", "spice:medium"):
        defs.options[option] = replace(defs.options[option], is_default=False)
    defs.groups["spice"] = replace(defs.groups["spice"], min_select=1)
    defs.add(
        Group("side", {"en": "Pick a side"}, 1, 1),
        Option("side:wings", "side", "wings", {}, None, linked_variant="WINGS:6pc", price=Decimal("2.00")),
        Group("dips", {"en": "Dips"}, 0, None, allow_quantity=True),
        Option("dips:hot", "dips", "hot", {"en": "Hot sauce"}, "辣", price=Decimal("0.75")),
        Option("side:rolls", "side", "rolls", {}, None, linked_variant="SPRINGROLL:regular", price=Decimal("1.00")),
        Group("sauce", {"en": "Sauce"}, 1, 1),
        Option("sauce:duck", "sauce", "duck", {"en": "Duck sauce"}, "鸭", price=Decimal("0.50"), is_default=True),
        Option("sauce:soy", "sauce", "soy", {"en": "Soy sauce"}, "酱"),
    )
    defs.attachments = [
        Attachment("item", "GTC", "side", sort=1),
        Attachment("item", "GTC", "rice", sort=2),
        Attachment("item", "WINGS", "spice", sort=1),
        Attachment("item", "WINGS", "dips", sort=2),
        Attachment("item", "SPRINGROLL", "sauce", sort=1),
    ]
    menu = MenuService(defs, now=lambda: DINNER_TIME)
    cases = []
    for name, selections in DISHES:
        request = {"variant_id": "GTC:quart", "entry_id": "dinner:87", "selections": selections}
        priced = menu.priced(request)
        assert {problem["code"] for problem in priced["problems"]} <= {"too_few"}, name
        cases.append(
            {
                "name": name,
                "request": request,
                "unit_price": priced["unit_price"],
                "problems": [problem["message"] for problem in priced["problems"]],
                # what each row of the check adds, and how deep it stands; what a dish comes with is not listed
                "rows": [[row["price"], row["depth"]] for row in priced["modifiers"] if not row["defaulted"]],
                # what the order's own line says it was sold as, and what the check then says of two of it
                "sold": {key: priced[key] for key in ("name", "unit_price", "tax_class", "modifiers")},
                "on_the_check": on_a_check(priced),
            }
        )
    return {"dish": menu.item("GTC", "dinner:87"), "cases": cases}


UNSAID: list[tuple[str, list[dict[str, Any]], list[dict[str, Any]]]] = [
    # (what a line says of a quart of General Tso's that comes with a spring roll, a cookie and tea; what is made of it)
    (
        "nothing but the dish",
        [],
        [
            pick("spice:medium"),
            pick("rice:white"),
            pick("side:rolls", children=[pick("sauce:duck")]),
            pick("with:cookie"),
            pick("with:tea"),
        ],
    ),
    (
        "the rice alone",
        [pick("rice:brown")],
        [
            pick("spice:medium"),
            pick("rice:brown"),
            pick("side:rolls", children=[pick("sauce:duck")]),
            pick("with:cookie"),
            pick("with:tea"),
        ],
    ),
    # what is said of the spring roll stands, and so does a spring roll nobody wants
    (
        "the spring roll with another sauce, and the tea without the cookie",
        [pick("side:rolls", children=[pick("sauce:soy")]), pick("with:tea")],
        [
            pick("spice:medium"),
            pick("rice:white"),
            pick("side:rolls", children=[pick("sauce:soy")]),
            pick("with:tea"),
        ],
    ),
    (
        "no spring roll, and neither cookie nor tea",
        [pick("side:rolls", prefix="no"), pick("with:cookie", prefix="no")],
        [
            pick("spice:medium"),
            pick("rice:white"),
            pick("side:rolls", prefix="no"),
            pick("with:cookie", prefix="no"),
        ],
    ),
]
"""A line that does not say all of its dish, as the website sends one, and the same line as a screen writes it once it
has been opened there (`fillUnsaid` in the app's `choosing.dart`): the two have to be one dish."""


def unsaid_cases() -> dict[str, Any]:
    defs = build_example()
    defs.add(
        Group("side", {"en": "Comes with"}, 0, 1),
        Option(
            "side:rolls",
            "side",
            "rolls",
            {},
            None,
            linked_variant="SPRINGROLL:regular",
            price=Decimal("1.00"),
            is_default=True,
        ),
        Group("sauce", {"en": "Sauce"}, 1, 1),
        Option("sauce:duck", "sauce", "duck", {"en": "Duck sauce"}, "鸭", price=Decimal("0.50"), is_default=True),
        Option("sauce:soy", "sauce", "soy", {"en": "Soy sauce"}, "酱"),
        Group("with", {"en": "And with"}, 0, None),
        Option("with:cookie", "with", "cookie", {"en": "Fortune cookie"}, "饼", price=Decimal("0.25"), is_default=True),
        Option("with:tea", "with", "tea", {"en": "Tea"}, "茶", is_default=True),
    )
    defs.attachments += [
        Attachment("item", "GTC", "side", sort=8),
        Attachment("item", "GTC", "with", sort=9),
        Attachment("item", "SPRINGROLL", "sauce", sort=1),
    ]
    menu = MenuService(defs, now=lambda: DINNER_TIME)
    cases = []
    for name, said, made in UNSAID:
        request = {"variant_id": "GTC:quart", "entry_id": "dinner:87", "selections": said}
        sold = menu.priced(request)
        assert sold == menu.priced({**request, "selections": made}), name
        assert sold["problems"] == [], name
        cases.append({"name": name, "request": request, "made": made, "unit_price": sold["unit_price"]})
    return {"dish": menu.item("GTC", "dinner:87"), "cases": cases}


WINGS_MILD = pick("sides:wings", children=[pick("spice:mild")])
ROLL_WITH_SOY = pick("sides:rolls", children=[pick("sauce:soy")])
WHITE, SHRIMP, EXTRA_SAUCE = pick("rice:white"), pick("addons:shrimp"), pick("addons:sauce")

RAN_OUT: list[tuple[str, list[str], list[dict[str, Any]]]] = [
    # (what of a quart of General Tso's ran out since the dish was read, by its id, and what is picked on it: two sides
    # out of two, a rice, and extras of which the first is free)
    ("nothing that is on it", ["rice:none"], [EXTRA_SAUCE, SHRIMP, WINGS_MILD, ROLL_WITH_SOY, WHITE]),
    (
        "two extras, the later one on the menu picked first",
        ["addons:shrimp", "addons:sauce"],
        [EXTRA_SAUCE, SHRIMP, WINGS_MILD, ROLL_WITH_SOY, WHITE],
    ),
    (
        "the extra that was free, and so the next one is",
        ["addons:sauce"],
        [EXTRA_SAUCE, pick("addons:shrimp", qty=2), WINGS_MILD, ROLL_WITH_SOY, WHITE],
    ),
    (
        "an extra nobody wants",
        ["addons:shrimp"],
        [pick("addons:shrimp", prefix="no"), EXTRA_SAUCE, WINGS_MILD, ROLL_WITH_SOY, WHITE],
    ),
    ("an extra, with the rice still to pick", ["addons:shrimp"], [SHRIMP, WINGS_MILD, ROLL_WITH_SOY]),
    ("the rice", ["rice:white"], [WINGS_MILD, ROLL_WITH_SOY, WHITE]),
    ("one side, with the other still to pick", ["WINGS:6pc"], [WINGS_MILD, WHITE]),
    ("a side with its own question open", ["WINGS:6pc"], [ROLL_WITH_SOY, pick("sides:wings"), WHITE]),
    (
        "both sides, the later one on the menu picked first",
        ["SPRINGROLL:regular", "WINGS:6pc"],
        [WINGS_MILD, ROLL_WITH_SOY, WHITE],
    ),
    ("nothing, with a question open on each side", [], [pick("sides:wings"), pick("sides:rolls"), WHITE]),
    ("what is on a side", ["sauce:soy"], [WINGS_MILD, ROLL_WITH_SOY, WHITE]),
    (
        "the size, an extra and a side, with the rice still to pick",
        ["GTC:quart", "addons:shrimp", "SPRINGROLL:regular"],
        [ROLL_WITH_SOY, WINGS_MILD, SHRIMP],
    ),
]


def ran_out_cases() -> dict[str, Any]:
    """What a sheet that is open says once something on the dish was marked sold out, and what the hub then says: the
    price without it, and the same lines in the same order, or they change places by themselves a moment after."""
    defs = build_example()
    for option in ("rice:white", "spice:medium"):
        defs.options[option] = replace(defs.options[option], is_default=False)
    defs.groups["spice"] = replace(defs.groups["spice"], min_select=1)
    defs.groups["addons"] = replace(defs.groups["addons"], free_count=1)
    defs.add(
        Group("sides", {"en": "Pick two sides"}, 2, 2),
        Option("sides:rolls", "sides", "rolls", {}, None, linked_variant="SPRINGROLL:regular", price=Decimal("1.00")),
        Option("sides:wings", "sides", "wings", {}, None, linked_variant="WINGS:6pc", price=Decimal("2.00"), sort=1),
        Group("sauce", {"en": "Sauce"}, 1, 1),
        Option("sauce:duck", "sauce", "duck", {"en": "Duck sauce"}, "鸭", price=Decimal("0.50")),
        Option("sauce:soy", "sauce", "soy", {"en": "Soy sauce"}, "酱"),
    )
    defs.attachments = [
        Attachment("item", "GTC", "addons", sort=1),
        Attachment("item", "GTC", "sides", sort=2),
        Attachment("item", "GTC", "rice", sort=3),
        Attachment("item", "WINGS", "spice", sort=1),
        Attachment("item", "SPRINGROLL", "sauce", sort=1),
    ]
    menu = MenuService(defs, now=lambda: DINNER_TIME)

    def case(name: str, out: list[str], selections: list[dict[str, Any]], *, all_sold: bool = False) -> dict[str, Any]:
        for target in out:
            menu.set_availability(target, "available" if all_sold else "sold_out", remaining=0 if all_sold else None)
        request = {"variant_id": "GTC:quart", "entry_id": "dinner:87", "selections": selections}
        priced, sizes = menu.priced(request), menu.item("GTC", "dinner:87")["variants"]
        for target in out:
            menu.set_availability(target, "available")
        said = [(problem["code"], problem["message"]) for problem in priced["problems"]]
        assert {code for code, _ in said} <= {"too_few", "sold_out", COUNTED_OUT}, name
        return {
            "name": name,
            "request": request,
            "unit_price": priced["unit_price"],
            "problems": [words for _, words in said],
            "out": out,
            # what the price says that a screen asks for (`price_line`), and the screen of a line rung in before: the
            # last one of a dish may be the one that line has, and changed it gives that back first
            "rung": [words for code, words in said if code != COUNTED_OUT],
            **({"all_sold": out, "variants": sizes} if all_sold else {}),
        }

    dish = menu.item("GTC", "dinner:87")
    cases = [case(name, out, selections) for name, out, selections in RAN_OUT]
    for name, target in (("the last one of the size", "GTC:quart"), ("the last one of a side", "WINGS:6pc")):
        cases.append(case(name, [target], [WINGS_MILD, ROLL_WITH_SOY, WHITE], all_sold=True))
    return {"dish": dish, "cases": cases}


def asked_cases() -> list[dict[str, Any]]:
    return [
        {"group": name, "on": on, "words": choose(name, on)} for name in ASKED for on in (None, "General Tso's Chicken")
    ]


# --- a table that pays on several checks --------------------------------------------------------------------------

PARTS = [(1000, 3), (1001, 3), (1002, 3), (1, 4), (0, 3), (999, 2), (5000, 20), (7, 7), (10, 1)]


def op(order: int, does: str, **data: Any) -> Op:
    return Op(op_id=f"op-{order}", order_id="o1", hlc=HLC(T0 + order, 0, "t1"), device="t1", kind=does, data=data)


def a_dish(line_id: str, **more: Any) -> dict[str, Any]:
    return {"line_id": line_id, "item": line_id, "qty": 1, "priced": {"unit_price": "10.00", "name": line_id}, **more}


PLACED = [
    ("by seat", {"by": "seat"}, [a_dish("a", seat=1), a_dish("b", seat=2), a_dish("c", seat=2)]),
    ("by seat, a dish for the table", {"by": "seat"}, [a_dish("a", seat=1), a_dish("b", seat=3), a_dish("c")]),
    ("by seat, every dish the table's", {"by": "seat"}, [a_dish("a"), a_dish("b")]),
    ("by seat, a seat past the last check", {"by": "seat"}, [a_dish("a", seat=1), a_dish("b", seat=21)]),
    ("by seat, one put by hand", {"by": "seat"}, [a_dish("a", seat=1), a_dish("b", seat=1, checks=[2, 4])]),
    ("by hand", {"by": "dish"}, [a_dish("a"), a_dish("b", checks=[2]), a_dish("c", checks=[1, 2])]),
    ("by hand, nothing moved", {"by": "dish"}, [a_dish("a"), a_dish("b", seat=3)]),
    ("in equal parts", {"by": "even", "ways": 3}, [a_dish("a", seat=1), a_dish("b", seat=2)]),
    ("one check", None, [a_dish("a", seat=1), a_dish("b", seat=2)]),
]


ON_TWO = [a_dish("a", checks=[1]), a_dish("b", checks=[2]), a_dish("c", checks=[2])]  # 10.71 and 21.40 with the tax

PAID: list[tuple[str, dict[str, Any], list[tuple[str, int | None]]]] = [
    ("one check's own money", {"by": "dish"}, [("21.40", 2)]),
    ("a part of what it comes to", {"by": "dish"}, [("5.00", 2)]),
    ("the table's money fills the checks in order", {"by": "dish"}, [("15.00", None)]),
    ("a check's own money before the table's", {"by": "dish"}, [("21.40", None), ("10.71", 1)]),
    ("a dish it paid for went to another check", {"by": "dish"}, [("30.00", 2)]),
    ("more than the table comes to", {"by": "dish"}, [("5.00", 1), ("40.00", 2)]),
    ("a check that is not there any more", {"by": "dish"}, [("10.70", 5), ("2.00", 1)]),
    ("two for one check, and the table's between them", {"by": "dish"}, [("10.70", 2), ("3.00", None), ("10.70", 2)]),
    ("a part of an even split, and the table's", {"by": "even", "ways": 3}, [("10.70", 2), ("20.00", None)]),
]
"""Who paid how much, in this order, and for which check: None for the table as a whole."""


def paid_cases() -> list[dict[str, Any]]:
    out = []
    for name, split, payments in PAID:
        ops = [op(0, "create", table="12", split=split)]
        ops += [op(n + 1, "add_line", **dish) for n, dish in enumerate(ON_TWO)]
        for n, (amount, on) in enumerate(payments):
            named = {} if on is None else {"check": on}
            ops.append(op(10 + n, "pay", payment_id=f"p{n}", method="cash", amount=amount, **named))
        check = check_for(replay(ops), massachusetts(), default_rules())
        checks = [{key: part[key] for key in ("check", "total", "paid", "due")} for part in check["checks"]]
        said = [{"amount": amount, "check": on} for amount, on in payments]
        out.append({"name": name, "payments": said, "checks": checks})
    return out


def split_cases() -> dict[str, Any]:
    placing = []
    for name, split, dishes in PLACED:
        ops = [op(0, "create", table="12", split=split)]
        ops += [op(n + 1, "add_line", **dish) for n, dish in enumerate(dishes)]
        state = replay(ops)
        numbers, on = placed(state, split_of(state.fields))
        placing.append(
            {
                "name": name,
                "split": split,
                "lines": [{"line_id": d["line_id"], "seat": d.get("seat"), "checks": d.get("checks")} for d in dishes],
                "numbers": numbers,
                "on": on,
            }
        )
    return {
        "parts": [
            {"cents": amount, "n": n, "parts": [in_cents(p) for p in parts(Decimal(amount) / HUNDRED, n)]}
            for amount, n in PARTS
        ],
        "placed": placing,
        "paid": paid_cases(),
    }


# --- more of a dish the kitchen has -------------------------------------------------------------------------------

RUNG = (1, "add_line", {"line_id": "L1", "item": "Beer", "qty": 1, "course": "1"})
SENT = (5, "fire", {"course": "*"})


def beside(at: int, line_id: str, of: str, qty: int = 1) -> tuple[int, str, dict[str, Any]]:
    """More of the dish `of`, rung in beside it by a screen that knew it was sent."""
    return at, "add_line", {"line_id": line_id, "item": "Beer", "qty": qty, "course": "1", "more_of": of}


MORE: list[tuple[str, list[tuple[int, str, dict[str, Any]]], list[tuple[int, int]]]] = [
    ("nobody has sent it", [RUNG], [(10, 3)]),
    ("sent meanwhile", [RUNG, SENT], [(10, 3)]),
    ("sent meanwhile, a tap for each one", [RUNG, SENT], [(10, 2), (11, 3), (12, 4)]),
    ("one tap too many, taken back", [RUNG, SENT], [(10, 2), (11, 3), (12, 2)]),
    ("every extra one taken back", [RUNG, SENT], [(10, 2), (11, 1)]),
    ("as many as there are", [RUNG, SENT], [(10, 1)]),
    ("said before it was sent", [RUNG, SENT], [(3, 2), (4, 3)]),
    ("two of it wait by another screen's word", [RUNG, SENT, beside(6, "M1", "L1", 2)], [(10, 3), (11, 4)]),
    ("two more were sent too", [RUNG, SENT, beside(6, "M1", "L1", 2), (7, "fire", {"course": "*"})], [(10, 4)]),
    (
        "more of what was more of it",
        [RUNG, SENT, beside(6, "M1", "L1"), (7, "fire", {"course": "*"}), beside(8, "M2", "M1")],
        [(10, 5)],
    ),
    ("fewer than were sent", [(1, "add_line", {**RUNG[2], "qty": 3}), SENT], [(10, 2)]),
    ("a dish that was taken off", [RUNG, SENT, (6, "void_line", {"line_id": "L1", "reason": "void"})], [(10, 3)]),
]
"""What the log holds of a beer, and how many of it a screen says that shows it as nobody's having sent."""


def more_cases() -> list[dict[str, Any]]:
    cases = []
    for name, before, said in MORE:
        store = OpStore(lambda: T0 + 100)
        store.append([op(0, "create", table="12"), *(op(at, does, **data) for at, does, data in before)])
        was = {
            line_id: {
                key: line[key] for key in ("item", "qty", "course", "status", "fired", "sent_ms", "more_of", "rank")
            }
            for line_id, line in store.state("o1").snapshot()["lines"].items()
        }
        says = [op(at, "set_line", line_id="L1", qty=qty) for at, qty in said]
        store.append(more_ops(store, says)[0])
        cases.append(
            {
                "name": name,
                "lines": was,
                "says": [
                    {"op_id": o.op_id, "hlc": str(o.hlc), "kind": o.kind, "order_id": "o1", "data": o.data}
                    for o in says
                ],
                "after": [
                    {"line_id": line.line_id, "qty": line.qty, "fired": line.fired_at is not None}
                    for line in store.state("o1").ordered_lines()
                    if line.active
                ],
            }
        )
    return cases


# --- what a discount may be ---------------------------------------------------------------------------------------

RULES = {
    "discounts": [
        *default_rules().as_json()["discounts"],
        {
            "code": "happy_hour",
            "name": "Happy hour",
            "kinds": ["percent", "amount"],
            "scopes": ["line"],
            "max_percent": "12.5",
            "max_amount": "7.25",
            "approval": "none",
            "stacks": True,
        },
        {"code": "birthday", "name": "Birthday", "kinds": ["amount"], "scopes": ["check"], "stacks": True},
    ],
    "charges": default_rules().as_json()["charges"],
}

VALUES = [
    ("loyalty", "percent", ["10", "20", "20.00", "20.01", "0", "-5", "100", "100.01", "12.5", "12.555", ""]),
    ("loyalty", "percent", ["abc", "NaN", "Infinity", "1e1", " 15 ", ".5"]),
    ("loyalty", "amount", ["5", "20", "20.01", "0.01", "0", "0.005", "abc", "NaN", "5.5", "5.555"]),
    ("staff_meal", "percent", ["50", "50.0", "50.00", "49.99", "5e1", "25"]),
    ("staff_meal", "amount", ["5"]),
    ("comp", "comp", [None]),
    ("comp", "percent", ["10"]),
    ("happy_hour", "percent", ["12.5", "12.50", "12.51", "12"]),
    ("happy_hour", "amount", ["7.25", "7.26", "7.250"]),
    ("service_recovery", "amount", ["5000", "1000000", "1000000.01"]),
    ("birthday", "amount", ["3"]),
]
"""A reason, a kind, and what is typed for it. `approved` throughout: who must be there is another matter."""

STACKING = [
    # (the reason, the dish it is put on or None for the check, what stands on the check already)
    ("loyalty", None, []),
    ("loyalty", None, [("comp", "L1")]),
    ("loyalty", "L2", [("comp", "L1")]),  # two discounts on two dishes take from different things
    ("loyalty", "L1", [("comp", "L1")]),
    ("loyalty", "L1", [("loyalty", None)]),  # a discount on the check takes from every dish
    ("happy_hour", "L1", [("happy_hour", "L1")]),  # both stack
    ("happy_hour", "L1", [("comp", "L1")]),  # the one that is there does not
    ("happy_hour", "L1", [("comp", "L2")]),
    ("happy_hour", "L1", [("birthday", None)]),
    ("birthday", None, [("happy_hour", "L1"), ("happy_hour", "L2")]),
    ("birthday", None, [("happy_hour", "L1"), ("loyalty", "L2")]),
    ("happy_hour", "L1", [("gone_from_the_list", "L1")]),  # a reason the list no longer names holds nothing back
    ("loyalty", "L1", [("gone_from_the_list", "L1")]),
]
"""The hub leaves a guest's points out of what stands on the check (`pos.api.ops.adjust_ops`): points
neither stack nor are stacked on, so no row here spends any."""


def pricing_cases() -> dict[str, Any]:
    rules = PricingRules.from_json(RULES)

    def codes(data: dict[str, Any], existing: list[dict[str, Any]] | None = None) -> list[str]:
        return [p["code"] for p in rules.problems("discount", data, approved=True, existing=existing or [])]

    values = []
    for reason, kind, typed in VALUES:
        scope = {} if "check" in rules.discounts[reason].scopes else {"line_id": "L1"}
        for value in typed:
            data = {"reason": reason, "kind": kind, **scope, **({} if value is None else {"value": value})}
            values.append({"reason": reason, "kind": kind, "value": value, "problems": codes(data)})
    stacking = []
    for reason, line_id, standing in STACKING:
        kind = rules.discounts[reason].kinds[0]
        data = {"reason": reason, "kind": kind, "value": "5", **({"line_id": line_id} if line_id else {})}
        existing = [{"reason": r, "line_id": on} for r, on in standing]
        stacking.append(
            {
                "reason": reason,
                "line_id": line_id,
                "existing": existing,
                "refused": "no_stacking" in codes(data, existing),
            }
        )
    return {"rules": rules.as_json(), "values": values, "stacking": stacking}


# --- what a check comes to while no hub answers -------------------------------------------------------------------

TWO_RATES = {
    "location": "Bar Town",
    "rounding": "check",
    "components": [
        {"code": "state", "name": "State sales tax", "jurisdiction": "State", "rate_pct": "6.875"},
        {"code": "liquor", "name": "Liquor tax", "jurisdiction": "State", "rate_pct": "2.5"},
    ],
    "groups": [{"code": "food", "components": ["state"]}, {"code": "drink", "components": ["state", "liquor"]}],
    "rules": [
        {"tax_class": "default", "group": "food"},
        {"tax_class": "alcohol", "group": "drink"},
        {"tax_class": "gratuity", "group": None, "reason": "paid over to staff"},
        {"tax_class": "gift_card", "group": None, "reason": "not a sale"},
    ],
}
BY_LINE = {**TWO_RATES, "location": "Line Town", "rounding": "line"}
ONE_RATE = {
    "location": "Yonkers",
    "rounding": "check",
    "components": [{"code": "sales", "name": "Sales tax", "jurisdiction": "Yonkers", "rate_pct": "8.875"}],
    "groups": [{"code": "all", "components": ["sales"]}],
    "rules": [{"tax_class": "default", "group": "all"}],
}
PROFILES = {"massachusetts": None, "two_rates": TWO_RATES, "by_line": BY_LINE, "one_rate": ONE_RATE}


def dish(line_id: str, price: str, tax_class: str = "prepared_food", qty: int = 1, **more: Any) -> tuple[str, dict]:
    priced = {"unit_price": price, "tax_class": tax_class, "name": line_id}
    return "add_line", {"line_id": line_id, "item": line_id, "qty": qty, "priced": priced, **more}


def off(discount_id: str, reason: str, kind: str, value: str | None = None, **more: Any) -> tuple[str, dict]:
    return "discount", {
        "discount_id": discount_id,
        "reason": reason,
        "kind": kind,
        **({} if value is None else {"value": value}),
        **more,
    }


def points(discount_id: str, value: str, **more: Any) -> tuple[str, dict]:
    """A guest's points as the hub writes them into the log once it has judged them (pos.orders.spend)."""
    spent = {"points": 80, "worth": "5", "guest": "7815550101", "not_on": ["alcohol"], **more}
    return off(discount_id, "points", "amount", value, **spent)


def charge(charge_id: str, kind: str, value: str, tax_class: str, **more: Any) -> tuple[str, dict]:
    return "charge", {
        "charge_id": charge_id,
        "name": charge_id,
        "kind": kind,
        "value": value,
        "tax_class": tax_class,
        **more,
    }


EXEMPT = {
    "organisation": "Winchester Public Schools",
    "certificate": "E-123",
    "approved_by": {"staff_id": "s3", "name": "Mike"},
    "by": "Amy",
    "at_ms": T0,
}
GUEST = {"phone": "781 555 0101"}
DELIVERY = {"order_type": "delivery", "handover": "delivery"}

NOBODY_COUNTED = "a table opened with a tap"
THE_PARTY = "the size of the party: "
SIX_SEATS = {"guests": 6, "guests_guessed": 6}
THE_FEE = "what a delivery costs: "
UP_TO_4 = {"by": "miles", "up_to": "4.5", "amount": "5.00", "taxed": False}
TO_GO = {"order_type": "takeout"}

ESTIMATES: list[dict[str, Any]] = [
    {
        "name": "a beer and a second tea go on where drinks pay a tax of their own",
        "taxes": "two_rates",
        "before": [dish("tea", "10.00"), dish("beer", "8.00", "alcohol")],
        "after": [dish("ale", "7.50", "alcohol"), ("set_line", {"line_id": "tea", "qty": 2})],
    },
    {
        # (the order and its check are two answers of the hub: one can be the older of the two)
        "name": "a glass of wine and a soup only the order has yet, and a tea of this screen",
        "taxes": "two_rates",
        "before": [dish("tea", "10.00"), off("d1", "loyalty", "percent", "15")],
        "after": [dish("wine", "9.50", "alcohol", qty=2), dish("soup", "4.90"), dish("tea2", "3.00")],
        "read": ["wine", "soup"],
    },
    {
        "name": "a rate with three places is the rate, not its first two",
        "taxes": "one_rate",
        "before": [dish("duck", "100.00")],
        "after": [dish("rice", "19.99")],
    },
    {
        "name": "a gift card is sold beside the food and pays no tax",
        "taxes": "two_rates",
        "before": [dish("tea", "10.00")],
        "after": [dish("card", "50.00", "gift_card")],
    },
    {
        "name": "where each dish's tax is rounded by itself",
        "taxes": "by_line",
        "before": [dish("a", "0.99"), dish("b", "0.99"), dish("c", "0.99", "alcohol")],
        "after": [dish("d", "1.07"), dish("e", "3.33", "alcohol")],
    },
    {
        "name": "ten percent off the check is spread over food and drink",
        "taxes": "two_rates",
        "before": [dish("tea", "10.00"), dish("beer", "8.00", "alcohol"), off("d1", "loyalty", "percent", "10")],
        "after": [dish("wine", "12.35", "alcohol")],
    },
    {
        "name": "a dish is comped, and the percentage is of what is left",
        "taxes": "two_rates",
        "before": [
            dish("duck", "20.00"),
            dish("tea", "10.00"),
            dish("beer", "8.00", "alcohol"),
            # put on the check first, and still reckoned after the comp: a dish's own discount comes first
            off("d1", "promotion", "percent", "15"),
            off("d2", "comp", "comp", line_id="duck"),
        ],
        "after": [dish("noodles", "11.95")],
    },
    {
        "name": "an amount off the check lands its odd cent on the largest dish",
        "taxes": "two_rates",
        "before": [
            dish("a", "3.33"),
            dish("b", "3.33", "alcohol"),
            dish("c", "3.34"),
            off("d1", "loyalty", "amount", "1.00"),
        ],
        "after": [dish("d", "5.55", "alcohol")],
    },
    {
        "name": "a guest's points take nothing off the drinks",
        "taxes": "two_rates",
        "fields": GUEST,
        "before": [dish("tea", "10.00"), dish("beer", "8.00", "alcohol"), points("p1", "4.00")],
        "after": [dish("ale", "7.50", "alcohol")],
    },
    {
        "name": "the food the points paid for comes off and less food goes on",
        "taxes": "two_rates",
        "fields": GUEST,
        "before": [dish("tea", "10.00"), dish("beer", "8.00", "alcohol"), points("p1", "4.00")],
        "after": [("void_line", {"line_id": "tea"}), dish("rice", "3.00")],
    },
    {
        "name": "points come off last, whenever they were put on",
        "taxes": "two_rates",
        "fields": GUEST,
        "before": [
            dish("tea", "10.00"),
            dish("beer", "8.00", "alcohol"),
            points("p1", "6.00"),
            off("d1", "promotion", "percent", "50"),
        ],
        "after": [dish("soup", "1.00")],
    },
    {
        "name": "a dish had for points is one of it, however many are rung",
        "taxes": "massachusetts",
        "fields": GUEST,
        "before": [
            dish("roll", "6.50", qty=2),
            dish("tea", "10.00"),
            points("p1", "6.50", line_id="roll", reward="free_roll", points=200, not_on=[]),
        ],
        "after": [("set_line", {"line_id": "roll", "qty": 3}), dish("beer", "8.00", "alcohol")],
    },
    {
        "name": "a party of six: the gratuity is not taxed, the service charge is",
        "taxes": "massachusetts",
        "fields": {"guests": 6},
        "before": [dish("tea", "10.00"), dish("duck", "20.00"), charge("c1", "percent", "5", "service_charge")],
        "after": [dish("beer", "8.00", "alcohol")],
    },
    {
        "name": "a corkage that is taxed as a drink",
        "taxes": "two_rates",
        "before": [dish("tea", "10.00"), charge("c1", "amount", "15.00", "alcohol")],
        "after": [dish("duck", "20.00")],
    },
    {
        "name": "a delivery with the fee the list charges",
        "taxes": "massachusetts",
        "fields": {"order_type": "delivery"},
        "before": [dish("duck", "20.00")],
        "after": [dish("rice", "3.00", qty=2)],
    },
    {
        "name": "a delivery with a fee picked for it, taxed",
        "taxes": "massachusetts",
        "fields": {**DELIVERY, "delivery_fee": {"by": "custom", "amount": "6.00", "taxed": True}},
        "before": [dish("duck", "20.00")],
        "after": [dish("rice", "3.00", qty=2)],
    },
    {
        "name": "a delivery with a fee picked for it, not taxed",
        "taxes": "massachusetts",
        "fields": {**DELIVERY, "delivery_fee": {"by": "custom", "amount": "6.00", "taxed": False}},
        "before": [dish("duck", "20.00")],
        "after": [dish("rice", "3.00", qty=2)],
    },
    {
        "name": "a check a manager marked exempt stays exempt",
        "taxes": "two_rates",
        "fields": {"tax_exempt": EXEMPT},
        "before": [dish("tea", "10.00")],
        "after": [dish("beer", "8.00", "alcohol")],
    },
    {
        "name": "money taken here comes off what is due",
        "taxes": "massachusetts",
        "before": [dish("duck", "20.00"), ("pay", {"payment_id": "pay1", "method": "cash", "amount": "10.00"})],
        "after": [dish("tea", "10.00"), ("pay", {"payment_id": "pay2", "method": "cash", "amount": "5.00"})],
    },
    {
        "name": "a dish that was changed keeps its comp",
        "taxes": "massachusetts",
        "before": [dish("duck", "20.00"), dish("tea", "10.00"), off("d1", "comp", "comp", line_id="duck")],
        "after": [("void_line", {"line_id": "duck"}), dish("duck2", "22.00", replaces="duck")],
    },
    {
        "name": "a dish comes off and its discount with it",
        "taxes": "massachusetts",
        "before": [dish("tea", "10.00"), dish("duck", "20.00"), off("d1", "loyalty", "percent", "20", line_id="tea")],
        "after": [("void_line", {"line_id": "tea"})],
    },
    {
        "name": "an amount off a dish is no more than the dish",
        "taxes": "massachusetts",
        "before": [
            dish("tea", "10.00", qty=2),
            dish("duck", "20.00"),
            off("d1", "loyalty", "amount", "15.00", line_id="tea"),
        ],
        "after": [("set_line", {"line_id": "tea", "qty": 1})],
    },
    {
        "name": "nothing on the check yet",
        "taxes": "two_rates",
        "before": [],
        "after": [dish("beer", "8.00", "alcohol"), dish("tea", "10.00")],
    },
    # A table for six that was opened with one tap: its gratuity waits until somebody has counted
    # (`pos.orders.party`), and the screen that counts puts it on without waiting for the hub.
    {
        "name": NOBODY_COUNTED + ", and another dish goes on",
        "taxes": "massachusetts",
        "fields": SIX_SEATS,
        "before": [dish("tea", "10.00", seat=1)],
        "after": [dish("roll", "6.45", seat=1)],
    },
    {
        "name": NOBODY_COUNTED + ", and somebody counts six",
        "taxes": "massachusetts",
        "fields": SIX_SEATS,
        "before": [dish("tea", "10.00"), charge("cake", "amount", "15.00", "service_charge")],
        "after": [("set_field", {"guests": 6})],
    },
    {
        "name": NOBODY_COUNTED + ", and somebody counts two",
        "taxes": "massachusetts",
        "fields": SIX_SEATS,
        "before": [dish("tea", "10.00")],
        "after": [("set_field", {"guests": 2}), dish("roll", "6.45")],
    },
    {
        "name": NOBODY_COUNTED + ", and a sixth seat has a dish",
        "taxes": "massachusetts",
        "fields": {"guests": 8, "guests_guessed": 8},
        "before": [dish(f"rice{seat}", "2.25", seat=seat) for seat in range(1, 6)],
        "after": [dish("rice6", "2.25", seat=6)],
    },
    {
        "name": NOBODY_COUNTED + ", and a counted party of six joins it",
        "taxes": "massachusetts",
        "fields": SIX_SEATS,
        "before": [dish("tea", "10.00")],
        "after": [("set_field", {"guests": 12, "guests_guessed": 6}), dish("roll", "6.45")],
    },
    # and one that was counted from the start: the charge follows the number on the screen
    {
        "name": THE_PARTY + "five were counted and a sixth comes",
        "taxes": "massachusetts",
        "fields": {"guests": 5},
        "before": [dish("tea", "10.00")],
        "after": [("set_field", {"guests": 6})],
    },
    {
        "name": THE_PARTY + "six were counted and one leaves",
        "taxes": "massachusetts",
        "fields": {"guests": 6},
        "before": [dish("tea", "10.00"), charge("cake", "amount", "15.00", "service_charge")],
        "after": [("set_field", {"guests": 5})],
    },
    {
        "name": THE_PARTY + "a manager took the gratuity off, and a seventh comes",
        "taxes": "massachusetts",
        "fields": {"guests": 6},
        "before": [
            dish("tea", "10.00"),
            ("remove_charge", {"charge_id": "auto_gratuity", "approved_by": {"id": "s3", "name": "Mike"}}),
        ],
        "after": [("set_field", {"guests": 7}), dish("roll", "6.45")],
    },
    {
        "name": THE_PARTY + "food to take out for eight",
        "taxes": "massachusetts",
        "fields": {"order_type": "takeout", "guests": 8},
        "before": [dish("tea", "10.00")],
        "after": [dish("roll", "6.45")],
    },
    # What a delivery costs goes by the order on the screen: its price was picked, or another one, or the
    # customer comes for it after all, and no hub has answered since.
    {
        "name": THE_FEE + "its price is picked",
        "taxes": "massachusetts",
        "fields": {**TO_GO, "handover": "delivery"},
        "before": [dish("duck", "20.00")],
        "after": [("set_field", {"delivery_fee": UP_TO_4})],
    },
    {
        "name": THE_FEE + "it goes further than the first one said, and that price is taxed",
        "taxes": "massachusetts",
        "fields": {**TO_GO, "handover": "delivery", "delivery_fee": UP_TO_4},
        "before": [dish("duck", "20.00"), charge("bag", "amount", "1.00", "service_charge")],
        "after": [("set_field", {"delivery_fee": {"by": "custom", "up_to": None, "amount": "12.50", "taxed": True}})],
    },
    {
        "name": THE_FEE + "nothing, on purpose",
        "taxes": "massachusetts",
        "fields": {**TO_GO, "handover": "delivery", "delivery_fee": UP_TO_4},
        "before": [dish("duck", "20.00")],
        "after": [("set_field", {"delivery_fee": {"up_to": None, "amount": "0.00"}})],
    },
    {
        "name": THE_FEE + "the customer comes for it after all",
        "taxes": "massachusetts",
        "fields": {**TO_GO, "handover": "delivery", "delivery_fee": UP_TO_4},
        "before": [dish("duck", "20.00")],
        "after": [("set_field", {"handover": "pickup"})],
    },
    {
        "name": THE_FEE + "a pickup is brought to the customer after all",
        "taxes": "massachusetts",
        "fields": TO_GO,
        "before": [dish("duck", "20.00")],
        "after": [("set_field", {"handover": "delivery", "address": "12 Elm Street", "delivery_fee": UP_TO_4})],
    },
    {
        "name": THE_FEE + "the price picked takes the place of the one fee for every delivery",
        "taxes": "massachusetts",
        "fields": DELIVERY,
        "before": [dish("duck", "20.00")],
        "after": [("set_field", {"delivery_fee": UP_TO_4})],
    },
    {
        "name": THE_FEE + "charged on the website, and a dish goes on",
        "taxes": "massachusetts",
        "fields": {
            **TO_GO,
            "handover": "delivery",
            "delivery_fee": {"by": "online", "up_to": None, "amount": "4.00", "taxed": False},
        },
        "before": [dish("duck", "20.00")],
        "after": [dish("rice", "3.00")],
    },
]


OPENED_UNDER = "a check opened where the cent is rounded "
EACH_DISH_UNDER = "each dish's tax by itself, where the cent is rounded "
ONE_OF_IT_UNDER = "a dish had for points is one of it as it stands, where the cent is rounded "
for _rule in ROUNDINGS:
    # A check keeps the rule it was opened under (`pos.orders.cent_rule`), and a screen's own estimate
    # follows it: a percentage off, a percentage charged, the tax, by each of the seven. 15% off 14.90 is
    # 2.235, and off the 28.30 it is afterwards 4.245: half way both times. A quarter of what is left is
    # then 6.0125 or 6.015, by the cent the discount took: past a cent, or half way again.
    ESTIMATES.append(
        {
            "name": OPENED_UNDER + _rule,
            "taxes": "massachusetts",
            "fields": {"cent_rule": _rule},
            "before": [
                dish("tea", "10.00"),
                dish("soup", "4.90"),
                off("d1", "loyalty", "percent", "15"),
                charge("c1", "percent", "25", "gratuity", gratuity=True),
            ],
            "after": [dish("roll", "3.40"), ("set_line", {"line_id": "tea", "qty": 2})],
        }
    )
    # Where each dish's tax is rounded by itself, at 6.875% and 2.5% on drinks: a pint at 1.00 and a
    # glass at 0.60 are taxed 0.025 and 0.015 as drinks, and 2.40 and 0.80 of food 0.165 and 0.055.
    ESTIMATES.append(
        {
            "name": EACH_DISH_UNDER + _rule,
            "taxes": "by_line",
            "fields": {"cent_rule": _rule},
            "before": [
                dish("a", "0.99"),
                dish("b", "0.99"),
                dish("c", "0.99", "alcohol"),
                dish("pint", "1.00", "alcohol"),
            ],
            "after": [dish("d", "2.40"), dish("glass", "0.60", "alcohol"), dish("f", "0.80")],
        }
    )
for _rule in (FLOOR, CEILING, HALF_EVEN):
    ESTIMATES.append(
        {
            "name": ONE_OF_IT_UNDER + _rule,
            "taxes": "massachusetts",
            "fields": {**GUEST, "cent_rule": _rule},
            "before": [
                dish("roll", "6.50", qty=3),
                dish("tea", "10.00"),
                off("d1", "loyalty", "amount", "1.00", line_id="roll"),
                points("p1", "6.50", line_id="roll", reward="free_roll", points=200, not_on=[]),
            ],
            # one of three is a third of 18.50, and one of six a sixth of 38.00
            "after": [dish("beer", "8.00", "alcohol"), ("set_line", {"line_id": "roll", "qty": 6})],
        }
    )


CHARGED_BY = ("guests", "guests_guessed", "handover", "delivery_fee")
"""The fields of an order that say what its check is charged beside the dishes."""


def estimate_cases() -> list[dict[str, Any]]:
    out = []
    for case in ESTIMATES:
        profile = PROFILES[case["taxes"]]
        taxes = massachusetts() if profile is None else TaxProfile.from_json(profile)
        rules = default_rules()
        fields = {"table": "12", "order_type": "dine_in", **case.get("fields", {})}
        first = [op(0, "create", **fields)]
        first += [op(n + 1, does, **data) for n, (does, data) in enumerate(case["before"])]
        later = [op(n + 100, does, **data) for n, (does, data) in enumerate(case["after"])]
        before = check_for(replay(first), taxes, rules)
        state = replay(first + later)
        after = check_for(state, taxes, rules)
        out.append(
            {
                "name": case["name"],
                # what the hub last said of the check, whole, as a screen holds it
                "check": before,
                # the order as the screen has it now, with its own taps laid on
                "order": {
                    "lines": [
                        {
                            "line_id": line.line_id,
                            "item": line.item,
                            "qty": line.qty,
                            "status": line.status,
                            "seat": line.seat,
                            "replaces": line.replaces,
                            # a dish the order was read with says itself what it was sold as
                            **({"priced": dict(line.priced or {})} if line.line_id in case.get("read", ()) else {}),
                        }
                        for line in state.ordered_lines()
                    ],
                    "payments": [
                        {"payment_id": pid, "method": p.method, "amount": p.amount}
                        for pid, p in sorted(state.payments.items())
                    ],
                    "fields": {k: v for k, v in state.fields.items() if k in CHARGED_BY and v is not None},
                },
                # what the screen knew of each dish it added: the menu's price and the class it is taxed as
                "local": {
                    data["line_id"]: {
                        "unit_price": data["priced"]["unit_price"],
                        "tax_class": data["priced"]["tax_class"],
                    }
                    for does, data in case["after"]
                    if does == "add_line" and data["line_id"] not in case.get("read", ())
                },
                # what the hub says of that order: what the screen's estimate has to come to
                "expected": {
                    **{
                        k: after[k]
                        for k in ("subtotal", "discount_total", "charge_total", "tax", "total", "paid", "due")
                    },
                    "lines": [{k: row[k] for k in ("line_id", "qty", "total", "discount")} for row in after["lines"]],
                    "discounts": [
                        {k: row[k] for k in ("discount_id", "line_id", "amount")} for row in after["discounts"]
                    ],
                    "charges": [{k: row[k] for k in ("charge_id", "amount")} for row in after["charges"]],
                    "waiting": [row["charge_id"] for row in after["charge_table"] if row["stands"] == "waits"],
                    "tax_lines": [
                        {k: row[k] for k in ("component", "rate_pct", "amount")} for row in after["tax_lines"]
                    ],
                    "exempt_tax": after["tax_exempt"]["tax"] if "tax_exempt" in after else None,
                },
            }
        )
    return out


# --- what a delivery costs, by the band somebody picked -------------------------------------------------------

BY_MILES = {
    "enabled": True,
    "by": "miles",
    "bands": [{"up_to": "2", "fee": "0.00"}, {"up_to": "4.5", "fee": "5.00"}, {"up_to": "8", "fee": "7.50"}],
    "taxed": False,
    "origin": "",
    "custom": True,
}
FEE_SETTINGS: dict[str, dict[str, Any]] = {
    "by miles": BY_MILES,
    "by minutes, and taxed": {
        **BY_MILES,
        "by": "minutes",
        "bands": [{"up_to": "15", "fee": "4.00"}, {"up_to": "30", "fee": "8.00"}],
        "taxed": True,
    },
    "where nobody types a price": {**BY_MILES, "custom": False},
    "with no price on the list": {**BY_MILES, "bands": []},
    "turned off": {**BY_MILES, "enabled": False},
}
FEE_PICKS: list[Any] = [
    {"up_to": "4.5"},
    {"up_to": "2", "measured": {"miles": "1.6", "minutes": 6, "service": "geocodio", "from": "3fa9c2d1"}},
    {"up_to": "15"},
    {"up_to": "30"},
    {"up_to": "5"},
    {"up_to": None},
    {"custom": "12.50"},
    {"custom": "0.00"},
]


def fee_cases() -> list[dict[str, Any]]:
    """What the hub writes on an order for a price somebody picked (`pos.orders.delivery_fee.fee_ops`), under each
    of these settings, or null where it takes none. A screen that reaches no hub reckons its own total by the same."""

    def kept(setting: dict[str, Any], picked: Any) -> Any:
        stored, refused = fee_ops(lambda: setting, [op(1, "set_field", delivery_fee=picked)])
        return None if refused else stored[0].data["delivery_fee"]

    return [
        {
            "name": name,
            "setting": setting,
            "picks": [{"picked": picked, "kept": kept(setting, picked)} for picked in FEE_PICKS],
        }
        for name, setting in FEE_SETTINGS.items()
    ]


# --- a food cost to aim for ---------------------------------------------------------------------------------

AIM = [(450, 1295, 30), (389, 1295, 30), (390, 1295, 30), (509, 1695, 30), (510, 1695, 30), (600, 2000, 30)]
AIM += [(601, 2000, 30), (275, 325, 30), (275, 325, 25), (250, 895, 25), (250, 895, 28), (451, 1500, 30)]
AIM += [(0, 500, 30), (100, 0, 30), (0, 0, 30), (2500, 1000, 30), (1, 3, 33), (333, 999, 33), (334, 999, 33)]
AIM += [(1, 1, 99), (99, 100, 99), (100, 100, 99), (5, 1, 1), (1, 100, 1), (2, 100, 1), (602, 2000, 30)]
AIM += [(899, 2995, 30), (900, 2995, 30), (120, 400, 30), (121, 400, 30), (123456, 400000, 31)]
"""What a size costs to make and what it sells for, in cents, and the food cost the location aims for, in
whole percent (docs/food-cost-aim.md). The menu editor holds a cost against the aim as it is typed, before
any hub has seen it."""


def aim_cases() -> list[dict[str, Any]]:
    cases = []
    for cost, price, aim in AIM:
        costs, sells = Decimal(cost) / HUNDRED, Decimal(price) / HUNDRED
        shown = percent(costs, sells)
        cases.append(
            {
                "cost": cost,
                "price": price,
                "aim": aim,
                "tenths": None if shown is None else int(Decimal(shown) * 10),
                "over": over_aim(costs, sells, aim),
                "meets": in_cents(aim_price(costs, aim)),
            }
        )
    return cases


CODES = {"qr": 270, "pdf417": 240, "datamatrix": 140}
"""How many bytes each kind of 2D barcode holds (`pos.printing.barcodes`)."""


def code_cases() -> list[dict[str, Any]]:
    """Whether a 2D barcode holds its data. One that does not is left off its paper, and the layout editor
    leaves it off the paper it draws by itself (`codeTooLong` in apps/pos_app/lib/print_layouts/model.dart)."""
    said = []
    for most in CODES.values():
        said += ["", " ", "a" * most, f"  {'a' * most}\n", "a" * (most + 1), "7" * most, "7" * (most + 1)]
        said += ["左" * (most // 3), "左" * (most // 3 + 1), "é" * (most // 2), "🍜" * (most // 4 + 1)]
    said += ["左" * 24, "左" * 25, "https://example.com/" + "左" * 20, "https://example.com/" + "左" * 21]
    said += ["12" * 70, "1a" * 70, "é" * 36, "é" * 37]
    said += ["é" * 35 + more for more in ("12345678", "123456789", "1a2b", "1a2b3")]
    cases = [{"symbology": kind, "data": data} for kind in CODES for data in dict.fromkeys(said)]
    return [{**case, "fits": barcodes.too_much(case["symbology"], case["data"]) is None} for case in cases]


def build() -> dict[str, Any]:
    return {
        "about": "Worked out by the hub's own code (backend/tests/contract/test_golden.py). Never edited by hand.",
        "money": money_cases(),
        "choice": choice_cases(),
        "picks": pick_cases(),
        "dishes": dish_cases(),
        "unsaid": unsaid_cases(),
        "ran_out": ran_out_cases(),
        "asked": asked_cases(),
        "listed": listed_cases(),
        "split": split_cases(),
        "more": more_cases(),
        "pricing": pricing_cases(),
        "estimate": estimate_cases(),
        "delivery_fee": fee_cases(),
        "aim": aim_cases(),
        "codes": code_cases(),
    }


def written(cases: dict[str, Any]) -> str:
    return json.dumps(cases, indent=1, ensure_ascii=False) + "\n"


def test_the_examples_are_what_the_hub_works_out():
    cases = build()
    if os.environ.get("POS_GOLDEN_WRITE"):
        GOLDEN.write_text(written(cases), encoding="utf-8")
    assert GOLDEN.exists(), "no golden.json: POS_GOLDEN_WRITE=1 pytest tests/contract writes it"
    held = json.loads(GOLDEN.read_text(encoding="utf-8"))
    # through JSON both ways, so a tuple and a list, or 1 and 1.0, are not a difference
    assert held == json.loads(written(cases)), (
        "golden.json is not what the hub works out now. If the hub's arithmetic was changed on purpose: "
        "POS_GOLDEN_WRITE=1 pytest tests/contract, read the difference, and bring the app's own arithmetic "
        "after it (apps/pos_app/test/golden_contract_test.dart)."
    )


def test_the_examples_cover_what_they_are_for():
    """A case that quietly stopped showing its point shows nothing: each of these is why a case is there."""
    codes = build()["codes"]
    for kind, most in CODES.items():
        fits = {case["data"]: case["fits"] for case in codes if case["symbology"] == kind}
        assert fits["a" * most] and not fits["a" * (most + 1)] and fits[f"  {'a' * most}\n"], kind
        assert {True, False} == set(fits.values()), kind
    matrix = {case["data"]: case["fits"] for case in codes if case["symbology"] == "datamatrix"}
    # a Data Matrix counts what its letters take, and not their bytes alone: under 140 bytes and too much
    assert matrix["左" * 24] and not matrix["左" * 25] and matrix["é" * 36] and not matrix["é" * 37]
    # (two figures side by side take the room of one letter)
    assert matrix["12" * 70] and matrix["é" * 35 + "12345678"] and not matrix["é" * 35 + "123456789"]
    assert matrix["é" * 35 + "1a2b"] and not matrix["é" * 35 + "1a2b3"]
    dishes = {case["name"]: (case["unit_price"], case["problems"]) for case in build()["dishes"]["cases"]}
    assert dishes == {
        "nothing is chosen": ("24.95", ["Pick a side", "Choose rice"]),
        # the dish's own first, though the side stands above the rice
        "a side whose own question is open, and the rice above it too": (
            "26.95",
            ["Choose rice", "Choose spice level for Chicken wings"],
        ),
        "everything": ("27.95", []),
        "extras on the side": ("28.45", []),
        "no side": ("24.95", []),
        "the side with a word": ("26.95", []),
        # what it comes with is charged whether anybody says so or not
        "a side as it comes": ("26.45", []),
        "a side as it comes, said": ("26.45", []),
        "a side with another sauce": ("25.95", []),
    }
    made = {case["name"]: case["unit_price"] for case in build()["unsaid"]["cases"]}
    assert made == {
        "nothing but the dish": "26.70",
        "the rice alone": "27.70",
        "the spring roll with another sauce, and the tea without the cookie": "25.95",
        "no spring roll, and neither cookie nor tea": "24.95",
    }
    listed = {case["name"]: case["on_the_check"] for case in build()["listed"]}
    assert {name: [row["label"] for row in said["modifiers"]] for name, said in listed.items()} == {
        "nothing but what it comes with": [],
        "a choice of its own": ["Add shrimp"],
        "another sauce on a dish it comes with": ["Tuna roll", "Hot sauce"],
        "the dish before a changed one, which nobody changed": ["Eel roll"],
        "two dishes down": ["Plate", "Roll", "Brown rice"],
        "less than nothing": ["No shrimp"],
    }
    assert {(said["unit_price"], said["total"], said["tax_class"]) for said in listed.values()} == {
        ("12.345", "24.69", "alcohol")
    }
    assert listed["less than nothing"]["modifiers"][0]["amount"] == "-4.01"
    paid = {case["name"]: [(c["paid"], c["due"]) for c in case["checks"]] for case in paid_cases()}
    assert paid["a check's own money before the table's"] == [("10.71", "0.00"), ("21.40", "0.00")]
    assert paid["a dish it paid for went to another check"] == [("8.60", "2.11"), ("21.40", "0.00")]
    assert paid["more than the table comes to"] == [("10.71", "0.00"), ("34.29", "0.00")]
    cases = {case["name"]: case for case in build()["estimate"]}
    read_only = cases["a glass of wine and a soup only the order has yet, and a tea of this screen"]
    assert [line["line_id"] for line in read_only["check"]["lines"]] == ["tea"]
    assert [line["line_id"] for line in read_only["order"]["lines"] if "priced" in line] == ["wine", "soup"]
    assert list(read_only["local"]) == ["tea2"]
    two = cases["a beer and a second tea go on where drinks pay a tax of their own"]["expected"]
    assert [t["component"] for t in two["tax_lines"]] == ["state", "liquor"]
    assert cases["a rate with three places is the rate, not its first two"]["expected"]["tax"] == "10.65"  # not 10.64
    assert cases["a gift card is sold beside the food and pays no tax"]["expected"]["tax"] == "0.69"
    spent = cases["the food the points paid for comes off and less food goes on"]["expected"]["discounts"]
    assert [d["amount"] for d in spent] == ["3.00"]
    last = cases["points come off last, whenever they were put on"]["expected"]["discounts"]
    assert [d["discount_id"] for d in last] == ["d1", "p1"]
    one = cases["a dish had for points is one of it, however many are rung"]["expected"]["discounts"]
    assert [d["amount"] for d in one] == ["6.50"]
    kept = cases["a dish that was changed keeps its comp"]["expected"]["discounts"]
    assert [(d["line_id"], d["amount"]) for d in kept] == [("duck2", "22.00")]
    assert cases["a check a manager marked exempt stays exempt"]["expected"]["tax"] == "0.00"
    listed = cases["a delivery with the fee the list charges"]["expected"]
    assert [c["charge_id"] for c in listed["charges"]] == ["delivery_fee"]
    picked = cases["a delivery with a fee picked for it, taxed"]["expected"]
    assert ([c["charge_id"] for c in picked["charges"]], picked["tax"]) == (["fee:delivery"], "2.24")
    party = {
        name: ([(c["charge_id"], c["amount"]) for c in case["expected"]["charges"]], case["expected"]["waiting"])
        for name, case in cases.items()
        if name.startswith((NOBODY_COUNTED, THE_PARTY))
    }
    assert party == {
        NOBODY_COUNTED + ", and another dish goes on": ([], ["auto_gratuity"]),
        NOBODY_COUNTED + ", and somebody counts six": ([("auto_gratuity", "1.80"), ("cake", "15.00")], []),
        NOBODY_COUNTED + ", and somebody counts two": ([], []),
        NOBODY_COUNTED + ", and a sixth seat has a dish": ([("auto_gratuity", "2.43")], []),
        NOBODY_COUNTED + ", and a counted party of six joins it": ([("auto_gratuity", "2.96")], []),
        THE_PARTY + "five were counted and a sixth comes": ([("auto_gratuity", "1.80")], []),
        THE_PARTY + "six were counted and one leaves": ([("cake", "15.00")], []),
        THE_PARTY + "a manager took the gratuity off, and a seventh comes": ([], []),
        THE_PARTY + "food to take out for eight": ([], []),
    }
    fees = {
        name.removeprefix(THE_FEE): (case["expected"]["charge_total"], case["expected"]["tax"])
        for name, case in cases.items()
        if name.startswith(THE_FEE)
    }
    assert fees == {
        "its price is picked": ("5.00", "1.40"),
        "it goes further than the first one said, and that price is taxed": ("13.50", "2.34"),
        "nothing, on purpose": ("0.00", "1.40"),
        "the customer comes for it after all": ("0.00", "1.40"),
        "a pickup is brought to the customer after all": ("5.00", "1.40"),
        "the price picked takes the place of the one fee for every delivery": ("5.00", "1.40"),
        "charged on the website, and a dish goes on": ("4.00", "1.61"),
    }
    plain = cases["a delivery with a fee picked for it, not taxed"]["expected"]
    assert ([c["charge_id"] for c in plain["charges"]], plain["tax"]) == (["fee:delivery"], "1.83")
    # the seven rules a location may round by: each shows on a check, and they do not all come to the same
    opened = {rule: cases[OPENED_UNDER + rule] for rule in ROUNDINGS}
    assert all(case["check"]["cent_rule"] == rule for rule, case in opened.items())
    assert len({case["check"]["total"] for case in opened.values()}) >= 3  # what the hub last said
    assert len({case["expected"]["total"] for case in opened.values()}) >= 3  # and what the estimate comes to
    assert opened[FLOOR]["expected"]["total"] < opened[CEILING]["expected"]["total"]
    off = {rule: case["expected"]["discounts"][0]["amount"] for rule, case in opened.items()}
    charged = {rule: case["expected"]["charges"][0]["amount"] for rule, case in opened.items()}
    assert len(set(off.values())) == 2, "no percentage off that falls half way between two cents"
    # the charge is of what the discount left: where two rules took the same cent off and charge another
    # cent, the rule shows in the charge by itself
    assert off[FLOOR] == off["half_even"] and charged[FLOOR] != charged["half_even"]
    assert off[CEILING] == off["half_up"] and charged[CEILING] != charged["half_up"]
    each = {rule: cases[EACH_DISH_UNDER + rule]["expected"]["tax"] for rule in ROUNDINGS}
    assert len({each["half_up"], each["half_down"], each["half_even"]}) == 3
    assert each["floor"] < each["half_down"] and each["half_up"] < each["ceiling"]
    one = {rule: cases[ONE_OF_IT_UNDER + rule]["expected"]["discounts"][-1]["amount"] for rule in (FLOOR, CEILING)}
    assert one[FLOOR] != one[CEILING], "no dish whose one of it falls between two cents"
    rounded = build()["money"]["rounded"]
    for text in ("2.345", "-2.345"):  # on the half, the five half rules come to two cents between them
        assert len({case["cents"] for case in rounded if case["text"] == text}) == 2
    assert {case["rule"] for case in rounded} == set(ROUNDINGS)
    prices = {case["name"]: [pick["kept"] for pick in case["picks"]] for case in build()["delivery_fee"]}
    amounts = {kept["amount"] for picks in prices.values() for kept in picks if kept is not None}
    assert amounts == {"0.00", "4.00", "5.00", "8.00", "12.50"}
    assert all(None in picks for picks in prices.values()), "no price the hub does not take"
    aims = build()["aim"]
    assert any(c["over"] for c in aims) and any(c["tenths"] is not None and not c["over"] for c in aims)
    # a food cost that reads as the aim though it is a shade more, and is not over it for that
    assert any(not c["over"] and c["cost"] * 100 > c["aim"] * c["price"] > 0 for c in aims)
    assert any(c["tenths"] is None for c in aims), "nothing charged: no food cost"
    assert any(c["meets"] * c["aim"] != c["cost"] * 100 for c in aims), "no price that had to be rounded up"
    more = {case["name"]: [(d["qty"], d["fired"]) for d in case["after"]] for case in build()["more"]}
    assert more["nobody has sent it"] == [(3, False)] and more["sent meanwhile"] == [(1, True), (2, False)]
    assert more["sent meanwhile, a tap for each one"] == [(1, True), (3, False)]
    assert more["said before it was sent"] == [(1, True), (2, True)]
    assert more["every extra one taken back"] == [(1, True)] and more["fewer than were sent"] == [(3, True)]
    drift = [c for c in build()["choice"] if c["word"] in ("extra", "light") and c["cents"] % 5]
    assert drift, "no choice whose price with its word is a half cent rounded"
