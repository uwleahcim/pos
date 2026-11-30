"""Amounts of money, read one way everywhere.

An amount a screen or a file gives is dollars and cents: a finite number with no more than two places, no
larger than anybody ever paid, and not below zero unless the place it is read for takes one. `"Infinity"`
compares greater than zero and `"NaN"` cannot be compared at all, so an amount that is only tried against
zero lets both through; and the log is never edited, so one that got in would fail every reading of its check
and of every report over it from then on. `money` reads what comes in, and `read` what the log already
holds, where nothing may fail.
"""

from __future__ import annotations

from decimal import ROUND_HALF_UP, Decimal, InvalidOperation
from typing import Any

CENT = Decimal("0.01")
ZERO = Decimal(0)
MOST = Decimal(1_000_000)
"""The most one amount may be: far above any check, a deposit or a catering order, and far below a slip of
the finger with the exponent key."""
WIDEST = Decimal(10) ** 12
"""The widest a number that is no money may be (a measure of the menu's: a factor, a weight, a yield)."""


def cents(value: Decimal) -> Decimal:
    """To the cent, a half going up: how every amount on a check is rounded."""
    return value.quantize(CENT, rounding=ROUND_HALF_UP)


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
