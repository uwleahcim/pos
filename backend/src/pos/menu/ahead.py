"""New prices that start on a day (docs/prices-ahead.md): the owner saves new prices today and says the day
they start. Until that day everything rings at the price the menu has; on it the hub puts the new ones on
the menu by itself, as a save like any other (`MenuService.refresh` looks, `MenuStore.ahead_start` writes).

What is kept is a set: a day, who kept it and when, and the new price of each size and each option in it.
Nothing of the menu changes when a set is kept, and nothing is sent anywhere. A set can be taken back any
time before its day. This file holds the rules, with no database in them:

- `day_asked`: the day must be after today (new prices for today are a save) and within a year.
- `asked`: each price is checked against the menu, a price the menu has already is left out, and a set
  with nothing left is refused.
- `free_of`: a size or an option waits for one new price at a time. A second raise would be reckoned from
  the price the menu has now, not from the one that waits, and the later day could then bring the lower
  price: so the first is taken back before another is kept.
- `applied`: the menu with a set's prices on it. A size or an option that is gone by then is passed over.
- `listed`: the sets as a screen and a paper say them, each price as the menu has it now and as it will be,
  named and ordered as the menu names and orders things now.

`InMemory` is where a hub with no database keeps the sets (`MenuStore` keeps them in PostgreSQL).
"""

from __future__ import annotations

import re
import threading
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass, replace
from datetime import date, datetime, timedelta
from decimal import Decimal
from typing import Any

from .. import localtime
from . import price_changes
from .admin import copy_of
from .defs import Definitions, Option

MOST_DAYS = 366
"""How far ahead a day may be: a year, and the day more of a leap year."""

MOST_PRICE = Decimal("99999.99")
"""The most a price may be: what the box of a price takes in the app."""

CENT = Decimal("0.01")

_DIGITS = re.compile(r"\d+(\.\d*)?|\.\d+")
"""A price as it is written: digits, with a point among them or none."""

CHARGED = ("delta", "absolute")
"""The ways of pricing in which an option's own number is what the guest is charged (`Option.price_mode`):
an option that is free, or that rings at the price of another dish, has no price to keep ahead."""


class Refused(ValueError):
    """What was asked is not kept. `code` is for a program (`bad_day`, `bad_price`, `nothing_new`,
    `already_waits`), `message` for whoever asked."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


class CannotStart(ValueError):
    """A set whose day has come could not be put on the menu: the database would not take what it holds.
    The menu stays as it was, the set still waits (and can be taken back), and the hub tries again."""


@dataclass(frozen=True)
class Kept:
    """New prices kept for a day: one set."""

    id: int
    day: date
    saved_at: datetime
    saved_by: str | None  # as the menu's log names who saved: "Mike (s3)"
    prices: tuple[Mapping[str, Any], ...]  # {kind, id, price, names}, as `asked` gives them


Check = Callable[[Sequence[Kept]], None]
"""What is held against the sets that wait before another is kept (`free_of`); it raises `Refused`."""


def service_day(at: datetime) -> date:
    """The day whose service a moment falls in (`localtime.service_day_of`): new prices for a day start
    when that day's service does, not at midnight, so a check opened late the night before is rung to its
    end at the prices of that night."""
    return localtime.service_day_of(int(at.timestamp() * 1000))


def day_words(day: date, today: date | None = None) -> str:
    """A day as a sentence says it: "January 1", with its year where that is another than today's."""
    words = f"{day:%B} {day.day}"
    return words if today is not None and day.year == today.year else f"{words}, {day.year}"


def day_asked(text: object, today: date) -> date:
    """The day new prices are asked to start on, read from "2027-01-01". It must be after `today` (the day
    whose service is running), and no more than `MOST_DAYS` after it."""
    try:
        day = date.fromisoformat(text) if isinstance(text, str) else None
    except ValueError:
        day = None
    if day is None:
        raise Refused("bad_day", "Pick the day the new prices start.")
    if day <= today:
        raise Refused("bad_day", "Pick a day after today. Prices that start today are saved with Save.")
    if day > today + timedelta(days=MOST_DAYS):
        raise Refused("bad_day", "Pick a day within a year from now.")
    return day


def _amount(value: object) -> Decimal | None:
    """A price as dollars and cents, or None for what is none: not a number written in digits ("1e3" is a
    thousand to a program and a slip of the hand to a person), under nothing, with a part of a cent, or
    more than a box of the app takes."""
    if isinstance(value, bool) or not isinstance(value, (str, int, float, Decimal)):
        return None
    # (a number that came as JSON's own is read as it was written: 10.95, not the nearest binary to it)
    written = value.strip() if isinstance(value, str) else str(value)
    if not _DIGITS.fullmatch(written):
        return None
    amount = Decimal(written)
    if amount > MOST_PRICE or amount != amount.quantize(CENT):
        return None
    return amount.quantize(CENT)


def charged(option: Option) -> bool:
    """Whether what an option's own number says is what a guest is charged."""
    return option.price_mode in CHARGED


def _what(defs: Definitions, kind: str, key: str, locale: str = "en") -> str:
    """What a sentence calls a size or an option: "Chicken Wings, 6 pieces", "Egg Roll (2)" for a dish with
    one size, an option by its own name."""
    text = defs.localizer.text
    if kind == "size":
        variant = defs.variants[key]
        item = defs.items.get(variant.item)
        dish = text(item.names, locale) if item is not None else variant.item
        several = sum(1 for one in defs.variants.values() if one.item == variant.item) > 1
        return f"{dish}, {text(variant.names, locale)}" if several else dish
    return text(defs.option_names(defs.options[key]), locale)


def asked(defs: Definitions, prices: object) -> list[dict[str, Any]]:
    """What is asked to be kept, held against the menu: a list of `{kind, id, price}` in, and out the same
    with each price as dollars and cents ("10.95") and the names the size or the option has now. A price
    the menu has already is left out: it is no new price. Refused (`Refused`) where a row is of nothing
    the menu has, names an option whose number nobody is charged, is there twice or has no price, and
    where nothing is left."""
    if not isinstance(prices, Sequence) or isinstance(prices, (str, bytes)):
        raise Refused("bad_price", "No prices were sent.")
    out: list[dict[str, Any]] = []
    seen: set[tuple[str, str]] = set()
    for row in prices:
        kind, key = (row.get("kind"), row.get("id")) if isinstance(row, Mapping) else (None, None)
        if kind not in ("size", "option") or not isinstance(key, str):
            raise Refused("bad_price", "A price was sent for neither a size nor an option.")
        if kind == "size":
            variant = defs.variants.get(key)
            if variant is None:
                raise Refused("bad_price", f"The menu has no size {key!r} any more. Reload the menu.")
            has, names = variant.base_price, variant.names
        else:
            option = defs.options.get(key)
            if option is None:
                raise Refused("bad_price", f"The menu has no option {key!r} any more. Reload the menu.")
            if not charged(option):
                raise Refused("bad_price", f"{_what(defs, kind, key)} has no price of its own to change.")
            has, names = option.price, option.names
        if (kind, key) in seen:
            raise Refused("bad_price", f"{_what(defs, kind, key)} was sent twice.")
        seen.add((kind, key))
        amount = _amount(row.get("price"))
        if amount is None:
            raise Refused("bad_price", f"{_what(defs, kind, key)}: {row.get('price')!r} is not a price.")
        if amount != has:
            out.append({"kind": kind, "id": key, "price": format(amount, "f"), "names": dict(names)})
    if not out:
        raise Refused("nothing_new", "None of these is another price than the menu has now.")
    return out


def free_of(rows: Sequence[Mapping[str, Any]], waiting: Iterable[Kept], defs: Definitions, today: date) -> None:
    """Refuses (`already_waits`) rows of which one waits for a new price already, and says which and for
    what day: the first of them as the menu orders what was asked, and how many more."""
    waits = {(price["kind"], price["id"]): one for one in waiting for price in one.prices}
    again = [row for row in rows if (row["kind"], row["id"]) in waits]
    if not again:
        return
    first = again[0]
    day = waits[first["kind"], first["id"]].day
    others = len(again) - 1
    who = _what(defs, first["kind"], first["id"])
    have = "already has a new price" if not others else f"and {others} more already have a new price"
    raise Refused(
        "already_waits",
        f"{who} {have} that waits for {day_words(day, today)}. Take those prices back first, then keep these.",
    )


def applied(defs: Definitions, prices: Iterable[Mapping[str, Any]]) -> Definitions:
    """The menu with these prices on it: a copy, in which each size sells for its new price and each option
    adds its new one. A size or an option that is gone from the menu is passed over, and so is an option
    whose number nobody is charged any more. Nothing else of the menu is another."""
    new = copy_of(defs)
    for price in prices:
        amount = _amount(price.get("price"))
        key = price.get("id")
        if amount is None or not isinstance(key, str):
            continue
        if price.get("kind") == "size":
            variant = new.variants.get(key)
            if variant is not None and variant.base_price != amount:
                new.variants[key] = replace(variant, base_price=amount)
        elif price.get("kind") == "option":
            option = new.options.get(key)
            if option is not None and charged(option) and option.price != amount:
                new.options[key] = replace(option, price=amount)
    return new


def listed(sets: Iterable[Kept], defs: Definitions, locale: str = "en") -> list[dict[str, Any]]:
    """The sets as a screen and a paper say them, in the order given. Each says its day, when and by whom it
    was kept, and its prices as "the prices that changed" lists a save's (`price_changes.saves`): the sizes
    in the order of the menu, then the options, each with what the menu has now (`was`) and what it will be
    from the day (`now`), and how many go up and how many down.

    It is what the day would do to the menu as it stands: a size or an option that is gone is not listed,
    and neither is one the menu has at that price already. A set of which nothing is left lists nothing."""
    out = []
    for one in sets:
        rows = []
        for n, price in enumerate(one.prices):
            amount = _amount(price.get("price"))
            key = price.get("id")
            if amount is None or not isinstance(key, str):
                continue
            row = {"id": n, "at": one.saved_at, "actor": one.saved_by, "now": amount}
            if price.get("kind") == "size":
                variant = defs.variants.get(key)
                if variant is None or variant.base_price == amount:
                    continue
                rows.append(
                    {
                        **row,
                        "kind": "size",
                        "owner": variant.item,
                        "code": variant.code,
                        "names": variant.names,
                        "was": variant.base_price,
                    }
                )
            elif price.get("kind") == "option":
                option = defs.options.get(key)
                if option is None or not charged(option) or option.price == amount:
                    continue
                rows.append(
                    {
                        **row,
                        "kind": "option",
                        "owner": option.group,
                        "code": option.code,
                        "names": option.names,
                        "was": option.price,
                    }
                )
        made = price_changes.saves(rows, defs, locale)
        lines = made[0] if made else {"up": 0, "down": 0, "sizes": [], "options": []}
        out.append(
            {
                "id": one.id,
                "day": one.day.isoformat(),
                "saved_at": one.saved_at.isoformat(),
                "by": price_changes.by_whom(one.saved_by),
                "up": lines["up"],
                "down": lines["down"],
                "sizes": lines["sizes"],
                "options": lines["options"],
            }
        )
    return out


BACK = "back"
STARTED = "started"
UNKNOWN = "unknown"
"""What became of a set that was asked to be taken back: it is taken back (also where somebody had done so
before), it had started and is on the menu, or there is no such set."""


@dataclass
class _Row:
    kept: Kept
    started_at: datetime | None = None
    started_save: int | None = None
    back_at: datetime | None = None
    back_by: str | None = None

    @property
    def waits(self) -> bool:
        return self.started_at is None and self.back_at is None


class InMemory:
    """The sets of a hub that keeps its menu in no database (a test, a demonstration): in memory, and gone
    with the program. It answers what `MenuStore` answers for the same questions."""

    def __init__(self) -> None:
        self._rows: list[_Row] = []
        self._lock = threading.Lock()

    def ahead_keep(
        self, day: date, by: str | None, rows: Sequence[Mapping[str, Any]], at: datetime, check: Check
    ) -> Kept:
        with self._lock:
            check([row.kept for row in self._rows if row.waits])
            kept = Kept(len(self._rows) + 1, day, at, by, tuple(dict(row) for row in rows))
            self._rows.append(_Row(kept))
            return kept

    def ahead_waiting(self) -> list[Kept]:
        with self._lock:
            return sorted((row.kept for row in self._rows if row.waits), key=lambda kept: (kept.day, kept.id))

    def ahead_due(self, day: date) -> list[Kept]:
        """The sets whose day has come, the earliest day first."""
        return [kept for kept in self.ahead_waiting() if kept.day <= day]

    def ahead_started(self, set_id: int, at: datetime, save: int | None) -> None:
        with self._lock:
            for row in self._rows:
                if row.kept.id == set_id and row.waits:
                    row.started_at, row.started_save = at, save

    def ahead_back(self, set_id: int, by: str | None, at: datetime) -> str:
        with self._lock:
            row = next((row for row in self._rows if row.kept.id == set_id), None)
            if row is None:
                return UNKNOWN
            if row.started_at is not None:
                return STARTED
            if row.back_at is None:
                row.back_at, row.back_by = at, by
            return BACK
