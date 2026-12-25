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
- `changed`: a set that waits, changed: one of its prices, a price taken out of it, or its day. A price can
  be changed only where the set has one, the menu's own price for it takes it out, and a set keeps at least
  one price (the whole set is taken back, not emptied).

Prices for a stretch of days (docs/prices-ahead.md, "Prices that end by themselves"): a set may be kept with
a last day (`last_asked`). It starts as any set does, and at that moment the hub keeps a second set by
itself: the prices the menu had just before (`before`), for the day after the last. That set is a set like
any other, which is the whole of how an end works: it is listed, said beside the boxes, changed, taken back
(the prices of the stretch then stay) and started as every set is. It says what it is by `back_from`, the
day the prices it ends were kept for.

A name for a set (docs/prices-ahead.md, "A name for a holiday's prices"): whoever keeps prices may say what
they are called (`name_asked`: "New Year's Eve"), and may say so, or say another, at any time afterwards,
also once the prices ran. A name is a label and no more: no price and no day is another for it, and it is
no change of the set. The prices that come back after a stretch are called what the stretch is called.

Ending a stretch before its last day (docs/prices-ahead.md, "End holiday prices early"): the prices that
come back are a set that waits, and whoever may change the menu can have it start now, at a press, in place
of on its day. That is a start that is somebody's doing and not the day's, so it is held to more
(`ended`): the set must be one of prices that come back, it must change something, and what it would put on
the menu must be exactly what the screen that asks had shown (`shown_of`, `moves`; `NotAsShown` where not).
The save is in the name of whoever pressed, the set says so in its changes (`EARLY`), and the stretch it
ends has the day of the press as its last day from then on, where that is before the one it was kept with.

Starting prices before their day (docs/prices-ahead.md, "Start prices early") is the same press on a set
that waits for its first day (`started_early`): held to the same, and no set of prices that come back.
Kept with a last day, it leaves the prices that come back behind as the day's own start does, and they say
the day of the press as the day their stretch began.

Adding to prices that wait (docs/prices-ahead.md, "Add to prices that wait"): new prices may join a set
that waits for its first day, in place of being kept as a second set for the same day (`added`). They are
held to what new prices are held to when they are kept (`asked`, `free_of`), the set must still have the
days the screen that asks showed, and nothing of the menu changes: they wait, as the others of the set do.
No price is added to prices that come back.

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
from ..words import one_line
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
    """What was asked is not kept. `code` is for a program (`bad_day`, `bad_price`, `bad_name`,
    `nothing_new`, `already_waits`, `not_running`), `message` for whoever asked."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


class CannotStart(ValueError):
    """A set whose day has come could not be put on the menu: the database would not take what it holds.
    The menu stays as it was, the set still waits (and can be taken back), and the hub tries again."""


class NotAsShown(ValueError):
    """What starting a set now would put on the menu is not what the screen that asked for it had shown:
    the set was changed since that screen read it. Nothing is put on the menu."""


@dataclass(frozen=True)
class Kept:
    """New prices kept for a day: one set."""

    id: int
    day: date
    saved_at: datetime
    saved_by: str | None  # as the menu's log names who saved: "Mike (s3)"
    prices: tuple[Mapping[str, Any], ...]  # {kind, id, price, names}, as `asked` gives them
    # each time it was changed while it waited, oldest first: {at, by, day: {was, now}, last: {was, now},
    # prices: [{kind, id, was, now}]}, with `day`, `last` and `prices` only where they were another (`changed`);
    # the last of them says `early` where the set was started at a press, before its day (`EARLY`)
    changes: tuple[Mapping[str, Any], ...] = ()
    # the last day its prices are to ring, where it was kept with one: as the next day's service begins the
    # prices from before come back by themselves (the set that does it is kept when this one starts)
    last: date | None = None
    # for prices that come back: the day the prices they end were kept for; None for every other set
    back_from: date | None = None
    # what whoever kept them called them ("New Year's Eve"), where they gave a name: a label that changes
    # nothing, said beside the days; the prices that come back carry the name of the prices they end
    name: str | None = None


Check = Callable[[Sequence[Kept]], None]
"""What is held against the sets that wait before another is kept (`free_of`); it raises `Refused`."""

Change = Callable[[Kept], tuple[date, list[dict[str, Any]], dict[str, Any] | None]]
"""What a set that waits is to be from now on (`changed`, with the menu and the day in it): its day, its
prices, and what the row keeps of the change, None where nothing is another. Where that entry names a last
day (`last`), it is the set's from now on (`last_after`). It raises `Refused`."""

Add = Callable[[Kept, Sequence[Kept]], tuple[list[dict[str, Any]], dict[str, Any]]]
"""What a set that waits is to hold once new prices were added to it (`added`, with the prices, the menu and
the days in it): from the set and every set that waits, its prices from now on and what the row keeps of
the change. It raises `Refused`."""

NO_LAST = "none"
"""What a change says in place of a last day to drop the one a set has: its prices then stay."""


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


def last_asked(text: object, first: date, today: date) -> date:
    """The last day prices are asked to ring, read from "2027-01-01": the day they start (`first`) or one
    after it, and no more than `MOST_DAYS` after `today`. The prices from before come back as the service
    of the day after it begins."""
    try:
        day = date.fromisoformat(text) if isinstance(text, str) else None
    except ValueError:
        day = None
    if day is None:
        raise Refused("bad_day", "Pick the last day of these prices.")
    if day < first:
        raise Refused("bad_day", "Pick a last day that is not before the day the prices start.")
    if day > today + timedelta(days=MOST_DAYS):
        raise Refused("bad_day", "Pick a last day within a year from now.")
    return day


def last_after(kept: Kept, entry: Mapping[str, Any]) -> date | None:
    """The last day of a set once a change is written: the one the change's entry names (none for an end
    that was dropped), and where it names none the one the set had."""
    moved = entry.get("last")
    if not isinstance(moved, Mapping):
        return kept.last
    now = moved.get("now")
    return date.fromisoformat(now) if isinstance(now, str) else None


MOST_NAME = 40
"""How long a name for prices may be, in letters: it is said in a heading beside the days, on a phone as
on a wide screen, and on one line of the paper, which is 42 letters wide at the narrowest printer."""


def name_asked(text: object) -> str | None:
    """The name prices are asked to be called by, as it is kept: the words as they were typed, on one line
    (`pos.words.one_line`: a single blank wherever there was room between two of them, none at either
    end). None for no name (nothing, or only room): the prices are then known by their days, as they
    were. Refused (`bad_name`) for what is no words, and for more than `MOST_NAME` letters: a name is
    never cut short by the hub."""
    if text is None:
        return None
    if not isinstance(text, str):
        raise Refused("bad_name", "A name is a few words, like New Year's Eve.")
    name = one_line(text)
    if len(name) > MOST_NAME:
        raise Refused("bad_name", f"Use a name of {MOST_NAME} letters at the most.")
    return name or None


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


def before(defs: Definitions, prices: Iterable[Mapping[str, Any]]) -> list[dict[str, Any]]:
    """What the menu has for each price of these that `applied` would make another, as a set keeps prices
    (`{kind, id, price, names}`, in the order given): the prices that come back after a stretch of days. A
    size or an option that is gone from the menu has none, and neither has one the menu sells at that price
    already: the start changes nothing there, and the end has nothing to put back."""
    out: list[dict[str, Any]] = []
    for price in prices:
        amount = _amount(price.get("price"))
        kind, key = price.get("kind"), price.get("id")
        if amount is None or kind not in ("size", "option") or not isinstance(key, str):
            continue
        has = _has(defs, kind, key)
        if has is None or has == amount:
            continue
        names = defs.variants[key].names if kind == "size" else defs.options[key].names
        out.append({"kind": kind, "id": key, "price": format(has.quantize(CENT), "f"), "names": dict(names)})
    return out


EARLY = "early"
"""In what a set keeps of a change (`Kept.changes`): that change was its start, then and there, at somebody's
press and before its day. Its `day` says the day it was kept for and the day of the press."""


def moves(defs: Definitions, prices: Iterable[Mapping[str, Any]]) -> dict[tuple[str, str], Decimal]:
    """What `applied` would make another on the menu as it stands: the price each size and each option of
    these would have, by what it is (`("size", "GTC:quart")`). One that is gone from the menu is not among
    them, nor an option whose number nobody is charged any more, nor what the menu has at that price
    already: they are the lines a list shows of a set (`listed`)."""
    out: dict[tuple[str, str], Decimal] = {}
    for price in prices:
        amount = _amount(price.get("price"))
        kind, key = price.get("kind"), price.get("id")
        if amount is None or kind not in ("size", "option") or not isinstance(key, str):
            continue
        has = _has(defs, kind, key)
        if has is not None and has != amount:
            out[kind, key] = amount
    return out


def shown_of(prices: object) -> dict[tuple[str, str], Decimal]:
    """What a screen says it showed of a set before a press: a list of `{kind, id, price}` in, each a size
    or an option as the list names it and the price the list said it would have; out, those prices by
    what each is of, as `moves` says them. Refused (`bad_price`) where it is no list, and where a row is of
    neither a size nor an option, has no price or is there twice: what cannot be read was not shown."""
    if not isinstance(prices, Sequence) or isinstance(prices, (str, bytes)):
        raise Refused("bad_price", "No prices were sent.")
    out: dict[tuple[str, str], Decimal] = {}
    for row in prices:
        kind, key = (row.get("kind"), row.get("id")) if isinstance(row, Mapping) else (None, None)
        if kind not in ("size", "option") or not isinstance(key, str):
            raise Refused("bad_price", "A price was sent for neither a size nor an option.")
        amount = _amount(row.get("price"))
        if amount is None:
            raise Refused("bad_price", f"{kind} {key!r}: {row.get('price')!r} is not a price.")
        if (kind, key) in out:
            raise Refused("bad_price", f"{kind} {key!r} was sent twice.")
        out[kind, key] = amount
    return out


def ended(kept: Kept, defs: Definitions, shown: object) -> None:
    """Holds a set that waits and is asked to start now, before its day, against what may: the end of a
    stretch of days at somebody's press. `shown` is what the screen that asks showed of it (`shown_of`).

    Refused (`Refused`) for a set that is no prices that come back (`not_running`: prices that have not
    started end nothing, and are taken back), and for one that would change nothing on the menu as it
    stands (`nothing_new`). `NotAsShown` where what it would put on the menu (`moves`) is not what was
    shown, to the cent and to the last line: nothing is put on the menu that nobody saw."""
    saw = shown_of(shown)
    if kept.back_from is None:
        raise Refused(
            "not_running", "Those prices have not started, so there is nothing to end. To drop them, take them back."
        )
    would = moves(defs, kept.prices)
    if not would:
        raise Refused(
            "nothing_new", "Ending these prices now would change nothing: the menu has the prices from before already."
        )
    if saw != would:
        raise NotAsShown("these prices are not the ones that were shown")


def started_early(kept: Kept, defs: Definitions, shown: object) -> None:
    """Holds a set that waits for its first day and is asked to start now, before that day, against what
    may: new prices put on the menu at somebody's press. `shown` is what the screen that asks showed of it
    (`shown_of`).

    Refused (`Refused`) for a set of prices that come back (`comes_back`: they end a stretch, and that is
    asked for as an end: `ended`), and for one that would change nothing on the menu as it stands
    (`nothing_new`). `NotAsShown` where what it would put on the menu (`moves`) is not what was shown, to
    the cent and to the last line: nothing is put on the menu that nobody saw."""
    saw = shown_of(shown)
    if kept.back_from is not None:
        raise Refused(
            "comes_back", "Those prices come back after a stretch of days. To have them back now, end that stretch."
        )
    would = moves(defs, kept.prices)
    if not would:
        raise Refused("nothing_new", "Starting these prices now would change nothing: the menu has them already.")
    if saw != would:
        raise NotAsShown("these prices are not the ones that were shown")


def added(
    kept: Kept,
    rows: Sequence[Mapping[str, Any]],
    waiting: Iterable[Kept],
    defs: Definitions,
    today: date,
    *,
    day: object,
    last: object = None,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """A set that waits with new prices added to it: `rows` are the new prices as `asked` gives them, and
    what comes back is the set's prices from now on (its own, then the new ones) and what its row keeps
    of the change (`{prices: [{kind, id, was: None, now}]}`: each had no price in the set before).

    `day` and `last` are the set's first and last day as the screen that asks showed them ("2026-12-31";
    None for no last day). Refused (`changed`) where the set has another of either by now: the new prices
    would start, or end, on a day nobody was shown. Refused (`comes_back`) for a set of prices that come
    back: they are what the menu had before a stretch, and nothing new is among them. And refused
    (`already_waits`) where a size or an option of `rows` waits for a new price already, in this set or in
    another of `waiting` (every set that waits; this one may be among them): it waits for one at a time
    (`free_of`), and one that is in this set is changed there."""
    if kept.back_from is not None:
        raise Refused(
            "comes_back",
            "Those prices come back after a stretch of days: no new price is added to them. "
            "Keep the new prices for a day of their own.",
        )
    if day != kept.day.isoformat() or last != (kept.last.isoformat() if kept.last is not None else None):
        raise Refused(
            "changed",
            "The days of those prices were changed since this list was read, here or at another terminal. "
            "Nothing was added: look at the list, then keep the new prices again.",
        )
    has = {(price.get("kind"), price.get("id")) for price in kept.prices}
    here = [row for row in rows if (row["kind"], row["id"]) in has]
    if here:
        others = len(here) - 1
        who = _what(defs, here[0]["kind"], here[0]["id"])
        have = "already has a new price" if not others else f"and {others} more already have a new price"
        raise Refused("already_waits", f"{who} {have} among these prices. To change one, press it in the list.")
    free_of(rows, (one for one in waiting if one.id != kept.id), defs, today)
    new = [*(dict(price) for price in kept.prices), *(dict(row) for row in rows)]
    entry = {"prices": [{"kind": row["kind"], "id": row["id"], "was": None, "now": row["price"]} for row in rows]}
    return new, entry


def _called(defs: Definitions, price: Mapping[str, Any], locale: str = "en") -> str:
    """What a sentence calls a price of a set: as the menu names the size or the option now (`_what`), and
    for one that is gone from the menu the name it had when it was kept."""
    kind, key = price.get("kind"), price.get("id")
    if isinstance(key, str) and (key in defs.variants if kind == "size" else key in defs.options):
        return _what(defs, str(kind), key, locale)
    names = price.get("names")
    return defs.localizer.text(names, locale) if isinstance(names, Mapping) and names else str(key)


def _has(defs: Definitions, kind: object, key: str) -> Decimal | None:
    """What the menu has now for a size or an option of a set; None for one that is gone from it, and for an
    option whose number nobody is charged any more."""
    if kind == "size":
        variant = defs.variants.get(key)
        return variant.base_price if variant is not None else None
    option = defs.options.get(key)
    return option.price if option is not None and charged(option) else None


def changed(
    kept: Kept, defs: Definitions, today: date, *, day: object = None, last: object = None, prices: object = None
) -> tuple[date, list[dict[str, Any]], dict[str, Any] | None]:
    """A set that waits as it is asked to be from now on: its day, its prices, and what is another, as the
    set's row keeps it (`{day: {was, now}, last: {was, now}, prices: [{kind, id, was, now}]}`, each part
    only where it is another; None where nothing is, and then nothing is written).

    `day` is the day asked for ("2027-01-02"), held to what a day kept for is held to (`day_asked`); None
    leaves the day. `last` is the last day asked for (`last_asked`), or `NO_LAST` to drop the one the set
    has, so that its prices stay; None leaves it. A day past a last day that stays is refused (`bad_day`),
    and so is a last day for prices that come back: they end nothing of their own.

    `prices` is a list of `{kind, id, price}`: the new price that is to wait for a size or an option the set
    has a price for, or no price (None) to take it out of the set. A price the menu has already is no new
    price, and takes it out as well. Refused (`Refused`) for a price of something the set has none for
    (`bad_price`: another set is kept for that), one that is there twice or is no price, a new price for
    what is gone from the menu, and a change that would leave the set with no price (`nothing_new`: it is
    taken back whole)."""
    starts = kept.day if day is None else day_asked(day, today)
    entry: dict[str, Any] = {}
    if starts != kept.day:
        entry["day"] = {"was": kept.day.isoformat(), "now": starts.isoformat()}
    ends = kept.last
    if last == NO_LAST:
        ends = None
    elif last is not None:
        if kept.back_from is not None:
            raise Refused("bad_day", "These are prices that come back: they have no last day of their own.")
        ends = last_asked(last, starts, today)
    if ends is not None and ends < starts:
        raise Refused(
            "bad_day",
            f"These prices have a last day, {day_words(ends, today)}: "
            "pick a day on or before it, or change the last day first.",
        )
    if ends != kept.last:
        entry["last"] = {
            "was": kept.last.isoformat() if kept.last is not None else None,
            "now": ends.isoformat() if ends is not None else None,
        }
    if prices is None:
        prices = ()
    if not isinstance(prices, Sequence) or isinstance(prices, (str, bytes)):
        raise Refused("bad_price", "No prices were sent.")
    new = [dict(price) for price in kept.prices]
    place = {(price.get("kind"), price.get("id")): n for n, price in enumerate(new)}
    out: set[int] = set()
    moved: list[dict[str, Any]] = []
    seen: set[tuple[str, str]] = set()
    for row in prices:
        kind, key = (row.get("kind"), row.get("id")) if isinstance(row, Mapping) else (None, None)
        if kind not in ("size", "option") or not isinstance(key, str):
            raise Refused("bad_price", "A price was sent for neither a size nor an option.")
        n = place.get((kind, key))
        if n is None:
            raise Refused("bad_price", f"These prices have none for {kind} {key!r}. Read the list again.")
        who = _called(defs, new[n])
        if (kind, key) in seen:
            raise Refused("bad_price", f"{who} was sent twice.")
        seen.add((kind, key))
        was = new[n].get("price")
        amount: Decimal | None = None
        if row.get("price") is not None:
            amount = _amount(row.get("price"))
            if amount is None:
                raise Refused("bad_price", f"{who}: {row.get('price')!r} is not a price.")
            has = _has(defs, kind, key)
            if has is None:
                raise Refused("bad_price", f"{who} is not on the menu any more: its price can only be taken out.")
            if amount == has:
                amount = None  # what the menu has already is no new price: it waits for nothing
        if amount is None:
            out.add(n)
            moved.append({"kind": kind, "id": key, "was": was, "now": None})
        elif amount != _amount(was):
            new[n]["price"] = format(amount, "f")
            moved.append({"kind": kind, "id": key, "was": was, "now": new[n]["price"]})
    left = [price for n, price in enumerate(new) if n not in out]
    if not left:
        raise Refused("nothing_new", "That would leave no new price in this set. Take the set back instead.")
    if moved:
        entry["prices"] = moved
    return starts, left, entry or None


def listed(sets: Iterable[Kept], defs: Definitions, locale: str = "en") -> list[dict[str, Any]]:
    """The sets as a screen and a paper say them, in the order given. Each says its day, when and by whom it
    was kept, and its prices as "the prices that changed" lists a save's (`price_changes.saves`): the sizes
    in the order of the menu, then the options, each with what the menu has now (`was`) and what it will be
    from the day (`now`), and how many go up and how many down.

    It is what the day would do to the menu as it stands: a size or an option that is gone is not listed,
    and neither is one the menu has at that price already. A set of which nothing is left lists nothing.

    Each price says what it is asked for by where it is to be changed (`id`: the size or the option as the
    menu engine names it), and a set that was changed while it waited says when it last was and by whom
    (`changed_at`, `changed_by`; both None for one nobody changed). A set kept with a last day says it
    (`last`), and one of prices that come back says the day the prices it ends were kept for (`back_from`);
    both None for every other set. A set that was given a name says it (`name`), and so do the prices that
    come back after it; None where nobody named it."""
    out = []
    for one in sets:
        rows = []
        for n, price in enumerate(one.prices):
            amount = _amount(price.get("price"))
            key = price.get("id")
            if amount is None or not isinstance(key, str):
                continue
            row = {"id": n, "key": key, "at": one.saved_at, "actor": one.saved_by, "now": amount}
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
        last = one.changes[-1] if one.changes else None
        out.append(
            {
                "id": one.id,
                "day": one.day.isoformat(),
                "saved_at": one.saved_at.isoformat(),
                "by": price_changes.by_whom(one.saved_by),
                "changed_at": last.get("at") if last is not None else None,
                "changed_by": price_changes.by_whom(last.get("by")) if last is not None else None,
                "last": one.last.isoformat() if one.last is not None else None,
                "back_from": one.back_from.isoformat() if one.back_from is not None else None,
                "name": one.name,
                "up": lines["up"],
                "down": lines["down"],
                "sizes": lines["sizes"],
                "options": lines["options"],
            }
        )
    return out


RAN_MOST = 12
"""How many stretches of days that are over are listed to be kept again: the latest ones."""


def ran(sets: Iterable[Kept], defs: Definitions, locale: str = "en") -> list[dict[str, Any]]:
    """The sets kept for a stretch of days whose days are over, as the list says a set (`listed`): what
    keeping each again would do to the menu as it stands, `was` what the menu has now and `now` the price
    of those days. A size or an option that is gone from the menu is not in it, nor one the menu has at
    that price already; `of` says how many prices the set had, so that a screen can say what is left of
    them. One of which nothing is left is listed all the same, with no price: it ran."""
    kept = list(sets)
    return [{**one, "of": len(was.prices)} for one, was in zip(listed(kept, defs, locale), kept, strict=True)]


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
    back_of: int | None = None  # on prices that come back: the set whose prices they end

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
        self,
        day: date,
        by: str | None,
        rows: Sequence[Mapping[str, Any]],
        at: datetime,
        check: Check,
        last: date | None = None,
        name: str | None = None,
    ) -> Kept:
        with self._lock:
            check([row.kept for row in self._rows if row.waits])
            kept = Kept(len(self._rows) + 1, day, at, by, tuple(dict(row) for row in rows), last=last, name=name)
            self._rows.append(_Row(kept))
            return kept

    def ahead_waiting(self) -> list[Kept]:
        with self._lock:
            return sorted((row.kept for row in self._rows if row.waits), key=lambda kept: (kept.day, kept.id))

    def ahead_due(self, day: date) -> list[Kept]:
        """The sets whose day has come, the earliest day first."""
        return [kept for kept in self.ahead_waiting() if kept.day <= day]

    def ahead_ran(self, today: date, most: int) -> list[Kept]:
        """The sets kept for a stretch of days that started and whose last day is before `today`, and the
        one whose last day is `today` because its prices were ended at a press (`ahead_now`): the latest
        first, `most` at the most, as `MenuStore.ahead_ran` answers."""
        with self._lock:
            back = {row.back_of for row in self._rows if row.back_of is not None and row.started_at is not None}
            over = [
                row.kept
                for row in self._rows
                if row.started_at is not None
                and row.kept.last is not None
                # (its last day is over; or it is today, and its prices were ended at a press: `ahead_now`)
                and (row.kept.last < today or (row.kept.last == today and row.kept.id in back))
            ]
        return sorted(over, key=lambda kept: (kept.day, kept.id), reverse=True)[:most]

    def ahead_started(
        self, set_id: int, at: datetime, save: int | None, back: Sequence[Mapping[str, Any]] = ()
    ) -> None:
        """A set is on the menu. Where it was kept with a last day, the prices the menu had before (`back`,
        as `before` gave them ahead of the save) are kept for the day after it, under the name of the set
        they end, as `MenuStore.ahead_start` keeps them."""
        with self._lock:
            for row in list(self._rows):
                if row.kept.id == set_id and row.waits:
                    row.started_at, row.started_save = at, save
                    self._ends(row.kept, back)

    def _ends(self, one: Kept, back: Sequence[Mapping[str, Any]]) -> None:
        """Keeps the end of a stretch that just started (held under the lock): the prices the menu had
        before it (`back`), for the day after its last, under its name, saying the day it began."""
        if one.last is not None and back:
            ends = Kept(
                len(self._rows) + 1,
                one.last + timedelta(days=1),
                one.saved_at,
                one.saved_by,
                tuple(dict(price) for price in back),
                back_from=one.day,
                name=one.name,
            )
            self._rows.append(_Row(ends, back_of=one.id))

    def ahead_name(self, set_id: int, name: str | None) -> bool:
        """Names a set (None: it has no name any more), and with it the prices that come back after it and
        the set whose prices it ends, as `MenuStore.ahead_name` does; whether there is such a set. One that
        was taken back is none."""
        with self._lock:
            row = next((row for row in self._rows if row.kept.id == set_id), None)
            if row is None or row.back_at is not None:
                return False
            family = {set_id, row.back_of}
            for one in self._rows:
                if one.kept.id in family or one.back_of == set_id:
                    one.kept = replace(one.kept, name=name)
            return True

    def ahead_change(self, set_id: int, by: str | None, at: datetime, change: Change) -> Kept | str:
        """The set after `change`, or `STARTED` for one that is on the menu already and `UNKNOWN` for one
        that waits no longer or never did."""
        with self._lock:
            row = next((row for row in self._rows if row.kept.id == set_id), None)
            if row is None or row.back_at is not None:
                return UNKNOWN
            if row.started_at is not None:
                return STARTED
            day, prices, entry = change(row.kept)
            if entry is not None:
                last = last_after(row.kept, entry)
                entry = {"at": at.isoformat(), "by": by, **entry}
                row.kept = replace(
                    row.kept, day=day, last=last, prices=tuple(prices), changes=(*row.kept.changes, entry)
                )
            return row.kept

    def ahead_add(self, set_id: int, by: str | None, at: datetime, add: Add) -> Kept | str:
        """The set with new prices added to it, as `MenuStore.ahead_add` does: `add` is handed the set and
        every set that waits, and says its prices from now on and what its changes keep (what it raises
        leaves everything as it was). `STARTED` for one that is on the menu already and `UNKNOWN` for one
        that waits no longer or never did."""
        with self._lock:
            row = next((row for row in self._rows if row.kept.id == set_id), None)
            if row is None or row.back_at is not None:
                return UNKNOWN
            if row.started_at is not None:
                return STARTED
            prices, entry = add(row.kept, [one.kept for one in self._rows if one.waits])
            entry = {"at": at.isoformat(), "by": by, **entry}
            row.kept = replace(row.kept, prices=tuple(prices), changes=(*row.kept.changes, entry))
            return row.kept

    def ahead_now(
        self,
        set_id: int,
        by: str | None,
        at: datetime,
        today: date,
        put: Callable[[Kept], int | None],
        before: Callable[[Kept], Sequence[Mapping[str, Any]]] | None = None,
    ) -> Kept | str:
        """Starts a set that waits now, at a press, in place of on its day, as `MenuStore.ahead_now` does:
        `put` holds it against what may and puts its prices on the menu, and answers the number of that
        save (what it raises leaves everything as it was). The set is then started as of `today`, and says
        in its changes that it was early and whose press it was.

        Of prices that come back, the stretch they end has `today` as its last day where that is before
        the one it had. Of a set that waited for its first day and has a last day, the prices that come
        back after it are kept as the day's own start keeps them (`ahead_started`): `before` says what the
        menu has for them, and is asked ahead of `put`.

        The set as it stands, or `STARTED` for one that is on the menu already and `UNKNOWN` for one that
        waits no longer or never did."""
        with self._lock:
            row = next((row for row in self._rows if row.kept.id == set_id), None)
            if row is None or row.back_at is not None:
                return UNKNOWN
            if row.started_at is not None:
                return STARTED
            # (only a set that waits for its first day has a last day: prices that come back have none)
            back = before(row.kept) if before is not None and row.kept.last is not None else ()
            save = put(row.kept)
            moved = {"was": row.kept.day.isoformat(), "now": today.isoformat()}
            entry = {"at": at.isoformat(), "by": by, "day": moved, EARLY: True}
            row.kept = replace(row.kept, day=today, changes=(*row.kept.changes, entry))
            row.started_at, row.started_save = at, save
            self._ends(row.kept, back)
            for one in self._rows:
                if one.kept.id == row.back_of and one.kept.last is not None and one.kept.last > today:
                    one.kept = replace(one.kept, last=today)
            return row.kept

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
