"""The prices one save of the menu changed, on paper (docs/price-changes.md): what `pos.menu.price_changes`
makes of a save, category by category, each price before and after, for whoever has to say the same on the
website's menu and on a printed one.

It is a paper of blocks like the day's report (`DayPaper`), under a title of its own and filed in the print
log under a sort of its own (`prices`): a block for each category the save touched, in menu order, a row for
each price ("Chicken Wings, 6 pieces" and "9.95 to 10.95"), then a block for each menu of whose own prices it
changed ("ON LUNCH"), then the options by their group. The same renderer prints it.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from datetime import date, datetime
from itertools import groupby
from typing import Any

from .. import localtime
from ..localtime import clock_words
from .day import Block, DayPaper, long_day

TITLE = "PRICES CHANGED"
SORT = "prices"
GONE = "NO LONGER ON THE MENU"
OPTIONS = "OPTIONS"


def went(up: int, down: int) -> str:
    """How many prices a save took up and how many down, as a paper says it: "12 prices went up, 1 went
    down", "1 price went up", "3 prices went down"."""

    def many(count: int) -> str:
        return f"{count} price{'' if count == 1 else 's'}"

    if up and down:
        return f"{many(up)} went up, {down} went down"
    return f"{many(up)} went up" if up else f"{many(down)} went down"


def _dish(line: Mapping[str, Any]) -> str:
    """A price's row: the dish, and its size where the dish has more than one. A dish that is gone from the
    menu is the size the log has of it, under the block that says so; and there, where no block says which
    menu's own price it was, the row does ("..., on Lunch")."""
    if line["dish"] is None:
        dish = str(line["size"] or "A dish")
    else:
        dish = f"{line['dish']}, {line['size']}" if line["size"] else str(line["dish"])
    return f"{dish}, on {line['menu']}" if line["category"] is None and line.get("menu") else dish


def _rows(lines: Sequence[Mapping[str, Any]], *, options: bool = False) -> tuple[tuple[str, str], ...]:
    """A row a price: what it is the price of, and "9.95 to 10.95"."""
    return tuple((str(line["option"]) if options else _dish(line), f"{line['was']} to {line['now']}") for line in lines)


def _blocks(prices: Mapping[str, Any]) -> list[Block]:
    """A block for each category, in the order the sizes come, then one for each group of options."""
    blocks = [
        Block((category or GONE).upper(), _rows(list(lines)))
        for category, lines in groupby(prices["sizes"], key=lambda line: line["category"])
    ]
    blocks += [
        Block(f"{OPTIONS}: {group.upper()}" if group else f"{OPTIONS} {GONE}", _rows(list(lines), options=True))
        for group, lines in groupby(prices["options"], key=lambda line: line["group"])
    ]
    return blocks


def price_paper(
    save: Mapping[str, Any], *, head: tuple[str, ...] = (), at: datetime | None = None, by: str = ""
) -> DayPaper:
    """The paper of one save (`pos.menu.price_changes.saves` gives them). `at` and `by` are when it is
    printed and for whom; when the prices were saved, and by whom, is the save's own."""
    at = at or localtime.now()
    saved = datetime.fromisoformat(save["at"]).astimezone(localtime.zone())
    blocks = _blocks(save)
    # printed another day than saved, the paper says which: the day at its top is the save's
    printed = clock_words(at) if at.date() == saved.date() else f"{at:%B} {at.day} at {clock_words(at)}"
    return DayPaper(
        day=long_day(saved.date()),
        blocks=tuple(blocks),
        head=head,
        notes=(
            f"Saved {clock_words(saved)} by {save['by']}",
            went(save["up"], save["down"]),
            f"Printed {printed}{' by ' + by if by else ''}",
        ),
        at=at,
        title=TITLE,
        sort=SORT,
    )


AHEAD_TITLE = "PRICES TO START"
BACK_TITLE = "PRICES TO COME BACK"


def will(up: int, down: int) -> str:
    """How many prices a day takes up and how many down, before it has come: "12 prices go up, 1 goes
    down", "1 price goes up", "3 prices go down"; and of a day that changes nothing any more, that."""

    def many(count: int) -> str:
        return f"{count} price{' goes' if count == 1 else 's go'}"

    if up and down:
        return f"{many(up)} up, {down} {'goes' if down == 1 else 'go'} down"
    if not up and not down:
        return "No price changes: the menu has these prices already"
    return f"{many(up)} up" if up else f"{many(down)} down"


def ahead_paper(
    kept: Mapping[str, Any], *, head: tuple[str, ...] = (), at: datetime | None = None, by: str = ""
) -> DayPaper:
    """The paper of new prices that wait for their day (`pos.menu.ahead.listed` gives the sets), for
    whoever changes the website's menu and the printed one before that day: each price as the menu has it
    now and as it will be. The day at its top is the day they start, and a set that was changed while it
    waited says when it last was and by whom. `at` and `by` are when it is printed and for whom.

    A set kept with a last day says that day, and that the prices from before come back after it. The set
    of those prices, which the hub keeps as the stretch starts, is a paper under a title of its own: the
    day at its top is the day they come back, and it says the day of the prices they end.

    A set that was given a name says it first, under the day, on a line of its own ("New Year's Eve"): a
    name is no longer than the narrowest printer's line. The prices that come back say the name of the
    stretch they end there, as every list of them does."""
    at = at or localtime.now()
    kept_at = datetime.fromisoformat(kept["saved_at"]).astimezone(localtime.zone())
    changed: tuple[str, ...] = ()
    if kept.get("changed_at"):  # somebody changed a price of it, or its day, while it waited
        changed_at = datetime.fromisoformat(kept["changed_at"]).astimezone(localtime.zone())
        who = f" by {kept['changed_by']}" if kept.get("changed_by") else ""
        changed = (f"Changed {changed_at:%B} {changed_at.day} at {clock_words(changed_at)}{who}",)
    starts: tuple[str, ...] = ("The prices start that day by themselves",)
    if kept.get("back_from"):  # the end of a stretch of days: what the menu had before it
        began = date.fromisoformat(kept["back_from"])
        starts = ("The prices from before come back that day", f"They end the prices of {began:%B} {began.day}")
    elif kept.get("last"):
        last = long_day(date.fromisoformat(kept["last"]))
        starts = (*starts, f"Last day: {last}", "After it the prices from before come back")
    return DayPaper(
        day=long_day(date.fromisoformat(kept["day"])),
        blocks=tuple(_blocks(kept)),
        head=head,
        notes=(
            *((kept["name"],) if kept.get("name") else ()),
            *starts,
            f"Kept {kept_at:%B} {kept_at.day} at {clock_words(kept_at)} by {kept['by']}",
            *changed,
            will(kept["up"], kept["down"]),
            f"Printed {at:%B} {at.day} at {clock_words(at)}{' by ' + by if by else ''}",
        ),
        at=at,
        title=BACK_TITLE if kept.get("back_from") else AHEAD_TITLE,
        sort=SORT,
    )
