"""Amounts of money, read one way everywhere.

An amount a screen or a file gives is dollars and cents: a finite number with no more than two places, no
larger than anybody ever paid, and not below zero unless the place it is read for takes one. `"Infinity"`
compares greater than zero and `"NaN"` cannot be compared at all, so an amount that is only tried against
zero lets both through; and the log is never edited, so one that got in would fail every reading of its check
and of every report over it from then on. `money` reads what comes in, and `read` what the log already
holds, where nothing may fail.

An amount that is worked out (a percentage off, a tax) can fall between two cents, and `cents` says which
cent it is: by the rule the location picked (`ROUNDINGS`, the setting `cent_rounding`), and by the one
every check went by before there was a choice (`STANDARD`) wherever no rule is named. docs/rounding.md
has the rules with worked examples.
"""

from __future__ import annotations

from collections.abc import Mapping
from decimal import (
    ROUND_CEILING,
    ROUND_FLOOR,
    ROUND_HALF_DOWN,
    ROUND_HALF_EVEN,
    ROUND_HALF_UP,
    Decimal,
    InvalidOperation,
)
from typing import Any

CENT = Decimal("0.01")
ZERO = Decimal(0)
MOST = Decimal(1_000_000)
"""The most one amount may be: far above any check, a deposit or a catering order, and far below a slip of
the finger with the exponent key."""
WIDEST = Decimal(10) ** 12
"""The widest a number that is no money may be (a measure of the menu's: a factor, a weight, a yield)."""


HALF_UP = "half_up"
HALF_DOWN = "half_down"
HALF_AWAY_FROM_ZERO = "half_away_from_zero"
HALF_TOWARD_ZERO = "half_toward_zero"
HALF_EVEN = "half_even"
CEILING = "ceiling"
FLOOR = "floor"
ROUNDINGS = (HALF_UP, HALF_DOWN, HALF_AWAY_FROM_ZERO, HALF_TOWARD_ZERO, HALF_EVEN, CEILING, FLOOR)
"""The rules an amount is rounded to the cent by, in the order a screen lists them.

The five that begin with `half` go to the nearest cent and differ only where an amount is exactly half way
between two: `half_up` takes the higher cent and `half_down` the lower, `half_away_from_zero` the one
further from zero and `half_toward_zero` the one nearer to it, and `half_even` the one whose last digit is
even. The other two never look for the nearest: `ceiling` is the next cent up and `floor` the next cent
down, for anything that is not a whole cent already.

Above zero `half_up` and `half_away_from_zero` come to the same, and so do `half_down` and
`half_toward_zero`: they part below zero, where up is toward zero (-2.345 is -2.34 a half going up, and
-2.35 a half going away from zero)."""
STANDARD = HALF_AWAY_FROM_ZERO
"""The rule every check was rounded by before the location could pick one, and the one it starts with: so
it is the rule of an order that names none, and no earlier day's totals move."""
DEFAULT_CENT_ROUNDING: dict[str, Any] = {"rule": STANDARD}
"""The `cent_rounding` setting to start with."""

_TIES = {
    HALF_AWAY_FROM_ZERO: ROUND_HALF_UP,  # the decimal module calls up what is away from zero
    HALF_TOWARD_ZERO: ROUND_HALF_DOWN,
    HALF_EVEN: ROUND_HALF_EVEN,
    CEILING: ROUND_CEILING,
    FLOOR: ROUND_FLOOR,
}


def rule_of(said: Any) -> str:
    """The rule `said` names, and `STANDARD` for anything that names none: no rule at all (an order from
    before there was a choice), or a word this hub does not know. Never fails, whatever the log holds."""
    return said if isinstance(said, str) and said in ROUNDINGS else STANDARD


def cents(value: Decimal, rule: str = STANDARD) -> Decimal:
    """`value` to the cent by `rule` (one of `ROUNDINGS`; any other word is `STANDARD`): how every amount
    on a check is rounded, by the rule the check was opened under (`pos.orders.cent_rule`)."""
    if rule == HALF_UP:
        how = ROUND_HALF_UP if value >= ZERO else ROUND_HALF_DOWN  # below zero, up is toward zero
    elif rule == HALF_DOWN:
        how = ROUND_HALF_DOWN if value >= ZERO else ROUND_HALF_UP
    else:
        how = _TIES.get(rule, ROUND_HALF_UP)
    return value.quantize(CENT, rounding=how)


def clean_cent_rounding(data: Mapping[str, Any]) -> dict[str, Any]:
    """The `cent_rounding` setting as the app may set it, checked: `rule`, one of `ROUNDINGS` (the standard
    one when left out). Raises ValueError on a bad value."""
    rule = data.get("rule")
    if rule is None:
        rule = STANDARD
    if not isinstance(rule, str) or rule not in ROUNDINGS:
        raise ValueError(f"rule must be one of {', '.join(ROUNDINGS)}")
    return {"rule": rule}


def number(value: Any, *, widest: Decimal = WIDEST) -> Decimal | None:
    """A number as a screen or a file gave it: finite and no wider than `widest` either way. None when it is
    none: a truth value, a list, words, infinity, not-a-number."""
    if isinstance(value, bool) or not isinstance(value, int | float | str | Decimal):
        return None
    try:
        got = Decimal(str(value).strip())
    except InvalidOperation:
        return None
    if not got.is_finite() or abs(got) > widest:
        return None
    return got


def money(value: Any, *, most: Decimal = MOST, signed: bool = False) -> Decimal | None:
    """An amount of money as a screen or a file gave it, to the cent. None when it is no amount: no number,
    more places than cents, more than `most`, or below zero where `signed` does not allow it."""
    got = number(value, widest=most)
    if got is None or (got < ZERO and not signed):
        return None
    whole = got.quantize(CENT)
    return (whole if whole else abs(whole)) if whole == got else None


def read(value: Any) -> Decimal:
    """An amount the log holds, for adding up: itself when it is a finite number, and nothing otherwise.
    Never fails, whatever was written."""
    got = number(value)
    return got if got is not None else ZERO


def text(value: Any) -> str:
    """An amount as the log keeps it: the words it was given in when they are a number, `"0"` when not."""
    return str(value).strip() if number(value) is not None else "0"


ROUND_UP_STEPS = (1, 5, 10)
"""What a tip may round a check's total up to: the next whole dollar, the next $5, the next $10."""


def round_ups(total: Decimal, steps: Any) -> list[tuple[int, Decimal, Decimal]]:
    """The tips that round `total` up to the next multiple of each of `steps` (whole dollars), as
    `(step, the total it comes to, the tip)`, smallest step first. "Up" is always up: a total that is a
    multiple already goes to the next one ($40.00 to the next $5 is $45.00), since a tip of nothing is no
    suggestion. A step that comes to the same total as a smaller one is left out ($44.30 is $45.00 to the
    next dollar and to the next $5: one suggestion). None for a total of nothing. No rounding to the cent
    is in it: a total is whole cents, and so is a whole dollar less it."""
    rows: list[tuple[int, Decimal, Decimal]] = []
    if total <= ZERO:
        return rows
    for step in sorted({int(step) for step in steps or () if int(step) in ROUND_UP_STEPS}):
        to = (total // step + 1) * step
        if rows and rows[-1][1] == to:
            continue
        rows.append((step, Decimal(to).quantize(CENT), (to - total).quantize(CENT)))
    return rows
