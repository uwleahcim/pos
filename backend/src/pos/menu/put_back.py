"""Putting the old prices of a save back (docs/price-changes.md, "Put the old prices back").

"The prices that changed" lists each save of the menu that changed a price, with every such price before and
after (`pos.menu.price_changes`). Whoever regrets one, a raise started by mistake or a day too early, puts
its old prices back at one press, after a box showed every one of them. These are the rules of that press;
`MenuService.put_back` runs them under the menu's lock, and `pos.api.price_changes` is the call.

- **A price goes back only where the menu still has what the save left.** A size or an option that a later
  save priced again stays as it is, and the list says so. So does one that is gone from the menu, an option
  that is priced another way than it was then, and a price of a menu's own where that menu has none any
  more. Nobody's later work is undone by the way.
- **What goes back is one save**, in the name of whoever pressed, and is listed like any save.
- **Exactly what the box showed goes back**, to the cent and to the last line, or nothing does
  (`NotAsShown`): nothing is put on the menu that nobody saw.
- **The save that began a stretch of days whose end still waits is not put back here.** Its prices end by
  themselves, and before their day they are ended where the stretches are listed ("End now"), which also
  writes down that the stretch is over.

Nothing here reads a database or writes one: the rows are the log's (`MenuStore.price_rows`), the menu is
the one handed in.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from datetime import date
from decimal import Decimal
from typing import Any

from .ahead import CENT, MOST_PRICE, NotAsShown, Refused, day_words, shown_of
from .defs import Definitions
from .priced import MENU, OPTION, Priced, own_key, read


def of_save(rows: Iterable[Mapping[str, Any]], save: int) -> list[Mapping[str, Any]]:
    """The rows of the save that the list names `save`: every row of one save was written at one moment,
    and the largest number the log gave one of them names the save (`price_changes.saves`). None where no
    save among the rows is called that."""
    by_moment: dict[Any, list[Mapping[str, Any]]] = {}
    for row in rows:
        by_moment.setdefault(row["at"], []).append(row)
    for of_one in by_moment.values():
        if max(row["id"] for row in of_one) == save:
            return of_one
    return []


def stands(row: Mapping[str, Any], menu: Definitions | Priced) -> tuple[str | None, Decimal | None, Decimal | None]:
    """How the menu stands to one price a save changed: what the menu engine calls its size or its option
    now, the price the menu has for it, and the price it would be put back to.

    All three are None for a size or an option that is gone from the menu, and for an option whose number
    nobody is charged any more or that is priced another way than in that save (it added to the price then
    and sets it now), and for a price a menu has no more of its own: there is no price of it to hold against
    the save's. The price to go back to is None where the menu has another price than the save left (a later
    save priced it again, or it is back already), and where what it was is no price a box of the app takes:
    such a line stays as it is."""
    if row["owner"] is None:
        return None, None, None
    key = f"{row['owner']}:{row['code']}"
    if row["kind"] == MENU:
        key = own_key(row["entry"], key)
    priced = read(menu)
    has = priced.has(row["kind"], key)
    if has is None or (row["kind"] == OPTION and row.get("mode") not in (None, priced.defs.options[key].price_mode)):
        return None, None, None
    was = Decimal(row["was"])
    a_price = Decimal(0) <= was <= MOST_PRICE and was == was.quantize(CENT)
    return key, has, was.quantize(CENT) if a_price and has == row["now"] else None


def line(row: Mapping[str, Any], menu: Definitions | Priced) -> dict[str, Any]:
    """What a line of the list says of putting its price back (`stands`): `id`, the price the menu `has`
    now, and the price it would go `back` to; each None where there is none."""
    key, has, back = stands(row, menu)
    return {
        "id": key,
        "has": format(has.quantize(CENT), "f") if has is not None else None,
        "back": format(back, "f") if back is not None else None,
    }


def would(rows: Iterable[Mapping[str, Any]], defs: Definitions) -> dict[tuple[str, str], Decimal]:
    """What putting a save back would put on the menu as it stands: the price each size and each option of
    its rows goes back to, by what it is (`("size", "GTC:quart")`), as `ahead.shown_of` says what a screen
    showed. Only the lines that go back are among them (`stands`)."""
    menu = Priced(defs)
    out: dict[tuple[str, str], Decimal] = {}
    for row in rows:
        key, _, back = stands(row, menu)
        if key is not None and back is not None:
            out[row["kind"], key] = back
    return out


def held(
    rows: Iterable[Mapping[str, Any]],
    defs: Definitions,
    shown: object,
    ends: date | None,
    today: date | None = None,
) -> list[dict[str, Any]]:
    """Holds the press that puts a save's old prices back against what may, and says what goes on the menu
    (`{kind, id, price}`, as `ahead.applied` takes them). `rows` are the save's, `defs` the menu as it
    stands, `shown` what the screen that asks showed (`ahead.shown_of`), and `ends` the day the prices from
    before come back by themselves, for the start of a stretch of days whose end still waits.

    Refused (`Refused`): `bad_price` where what was shown cannot be read, `ends_by_itself` for such a
    start, `nothing_new` where no price would go back. `NotAsShown` where what would go back is not what
    was shown."""
    saw = shown_of(shown)
    if ends is not None:
        raise Refused(
            "ends_by_itself",
            f"These prices end by themselves: the prices from before come back on {day_words(ends, today)}. "
            'To have them back now, press End now under "Prices come back" on "Start on a day".',
        )
    back = would(rows, defs)
    if not back:
        raise Refused(
            "nothing_new",
            "There is nothing to put back: the menu has none of these prices as that change left them.",
        )
    if saw != back:
        raise NotAsShown("these prices are not the ones that were shown")
    return [{"kind": kind, "id": key, "price": format(amount, "f")} for (kind, key), amount in back.items()]
