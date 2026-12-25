"""The prices that saves of the menu changed (docs/price-changes.md): each save that changed what a size
sells for or what an option adds, newest first, with every such price before and after, in menu order.
For whoever has to say the same on the website's menu and on a printed one: the POS changes neither.

The audit log keeps every row a save changed, before and after (`MenuStore.save`), and every row of one
save was written at one moment. `MenuStore.price_rows` picks the rows of sizes and options whose price is
another, each with the code its dish or its group has now; `saves` here makes of them what a screen and a
paper say. Nothing is kept here and nothing is changed: it is the log, read.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Iterable, Mapping
from datetime import date, datetime
from decimal import Decimal
from typing import Any

from .defs import Definitions

IMPORT = "an import of the menu"
NOBODY = "nobody named"

_NUMBER = re.compile(r" \([^()]*\)$")
"""The staff number the editor writes after the name of who saved: "Mike (s3)"."""


def by_whom(actor: str | None) -> str:
    """Who a save is said to be by: the name the log has, without the staff number after it. A save that
    was no person's (the menu's files read in) says so."""
    if not actor:
        return NOBODY
    if actor.startswith("import"):
        return IMPORT
    return _NUMBER.sub("", actor)


def _amount(value: Decimal) -> str:
    """Dollars to the cent, however the log wrote the number ("25" for 25.00)."""
    return format(value.quantize(Decimal("0.01")), "f")


def saves(
    rows: Iterable[Mapping[str, Any]],
    defs: Definitions,
    locale: str = "en",
    *,
    ahead: Mapping[int, datetime] | None = None,
    changed: Mapping[int, Mapping[str, Any]] | None = None,
    back: Mapping[int, date] | None = None,
    named: Mapping[int, str] | None = None,
    ends: Mapping[int, date] | None = None,
    stands: Callable[[Mapping[str, Any]], Mapping[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    """The saves the `rows` are of, newest first. A save says when and by whom, how many prices it took up
    and how many down, the sizes whose price it changed in the order of the menu (category, dish, size)
    and the options likewise (group, option). `save` is the largest number the log gave a row of it, which
    names the save to whoever wants one of them printed. A save that nobody pressed Save for that day, the
    start of prices kept for a day (`pos.menu.ahead`; `ahead` has those saves by their number), says when
    its prices were kept (`ahead`): they were saved then, by the same person, to start the day of `at`.
    Where somebody changed those prices while they waited (`changed` has the last change of such a save,
    `{at, by}`), it says when that was and who (`ahead_changed`, `ahead_changed_by`): the day put on the
    menu what that person left. And where the save put prices back after a stretch of days (`back` has
    those saves, each with the day its stretch began), it says that day (`ahead_back_from`). Where a
    save of either kind was somebody's press before its day, the end of a stretch before its last day or
    prices started before their first (the last change of its prices says `early`:
    `pos.menu.ahead.EARLY`), it says so (`ahead_early`), and is that person's save (`by`). Where the
    prices that started were given a name (`named` has those saves, each with it), it says the name
    (`ahead_name`): "New Year's Eve", on the start of that stretch and on the save that ended it.

    For whoever puts a save's old prices back (`pos.menu.put_back`): where the save began a stretch of days
    whose end still waits (`ends` has those saves, each with the day the prices from before come back), it
    says that day (`ends`): such a save is ended, not put back. And `stands` says of each row how the menu
    stands to it now, which its line says with the rest: `id`, `has` and `back` (`put_back.line`).

    A dish, a size, a group or an option is named as the menu names it now. A dish that has one size has
    no size to name (`size` is None): its price is the dish's. One that is gone from the menu since is still
    listed, after those that are on it, by what the log has of it: the name the size or the option had, with
    no dish and no category (or no group) where the log cannot say.
    """
    text = defs.localizer.text

    def asked_by(row: Mapping[str, Any]) -> dict[str, Any]:
        # A row that says what the menu engine calls its size or its option (`key`) says so on its line
        # (`id`): the prices that wait for a day are asked for by it where one is changed. The log's rows
        # have none, and their lines none but what `stands` says of them.
        said = {"id": row["key"]} if "key" in row else {}
        return {**said, **stands(row)} if stands is not None else said

    grouped: dict[Any, list[Mapping[str, Any]]] = {}
    for row in rows:
        grouped.setdefault(row["at"], []).append(row)
    sizes_of: dict[str, int] = {}
    for size in defs.variants.values():
        sizes_of[size.item] = sizes_of.get(size.item, 0) + 1

    def size_line(row: Mapping[str, Any]) -> tuple[tuple[Any, ...], dict[str, Any]]:
        item = defs.items.get(row["owner"]) if row["owner"] is not None else None
        category = defs.categories.get(item.category) if item is not None else None
        variant = defs.variants.get(f"{row['owner']}:{row['code']}") if item is not None else None
        order = (
            (1, row["id"])
            if item is None
            else (
                0,
                category.sort if category is not None else 0,
                item.category,
                item.sort,
                item.code,
                variant.sort if variant is not None else 0,
                row["code"],
            )
        )
        only = variant is not None and sizes_of.get(variant.item) == 1
        return order, {
            **asked_by(row),
            "category": text(category.names, locale) if category is not None else None,
            "dish": text(item.names, locale) if item is not None else None,
            "size": None if only else text((variant.names if variant is not None else row["names"]) or {}, locale),
            "was": _amount(row["was"]),
            "now": _amount(row["now"]),
        }

    def option_line(row: Mapping[str, Any]) -> tuple[tuple[Any, ...], dict[str, Any]]:
        group = defs.groups.get(row["owner"]) if row["owner"] is not None else None
        option = defs.options.get(f"{row['owner']}:{row['code']}") if group is not None else None
        order = (
            (1, row["id"])
            if group is None
            else (0, group.sort, group.code, option.sort if option is not None else 0, row["code"])
        )
        return order, {
            **asked_by(row),
            "group": text(group.names, locale) if group is not None else None,
            "option": text((option.names if option is not None else row["names"]) or {}, locale),
            "was": _amount(row["was"]),
            "now": _amount(row["now"]),
        }

    out = []
    for at in sorted(grouped, reverse=True):
        of_save = grouped[at]
        sizes = sorted((size_line(row) for row in of_save if row["kind"] == "size"), key=lambda line: line[0])
        options = sorted((option_line(row) for row in of_save if row["kind"] == "option"), key=lambda line: line[0])
        number = max(row["id"] for row in of_save)
        kept = (ahead or {}).get(number)
        last = (changed or {}).get(number) if kept is not None else None
        ended = (back or {}).get(number) if kept is not None else None
        called = (named or {}).get(number) if kept is not None else None
        # (said only to whoever asked for it: the lists of the prices that wait are made here too)
        end = {} if ends is None else {"ends": ends[number].isoformat() if number in ends else None}
        out.append(
            {
                "save": number,
                "at": at.isoformat(),
                "ahead": kept.isoformat() if kept is not None else None,
                "ahead_changed": last.get("at") if last is not None else None,
                "ahead_changed_by": by_whom(last.get("by")) if last is not None else None,
                "ahead_back_from": ended.isoformat() if ended is not None else None,
                "ahead_early": bool(last.get("early")) if last is not None else False,
                "ahead_name": called,
                "by": by_whom(of_save[0]["actor"]),
                "up": sum(1 for row in of_save if row["now"] > row["was"]),
                "down": sum(1 for row in of_save if row["now"] < row["was"]),
                "sizes": [line for _, line in sizes],
                "options": [line for _, line in options],
                **end,
            }
        )
    return out
