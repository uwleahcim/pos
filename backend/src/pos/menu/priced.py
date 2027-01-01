"""What has a price on the menu: a size of a dish, an option, and the price a menu has of its own for a size
(docs/menus.md, "A price of its own on a menu").

Where prices are kept for a day (`pos.menu.ahead`), listed as the saves changed them
(`pos.menu.price_changes`) and put back (`pos.menu.put_back`), a price says what it is the price of by its
`kind` and its `id`:

- `size`, "GTC:quart": what the size sells for (`Variant.base_price`).
- `option`, "addons:shrimp": what the option adds, or sets the price to (`Option.price`).
- `menu`, "lunch:GTC@GTC:quart": what the size rings at from that menu's tab in place of its usual price
  (`Entry.price_overrides`): the dish's place on the menu, and the size (`own_key`).

`Priced` reads a menu by those two. With no database and no hub in it.
"""

from __future__ import annotations

from collections.abc import Mapping
from decimal import Decimal
from functools import cached_property
from typing import NamedTuple

from .defs import Definitions, Entry, Option, Variant

SIZE = "size"
OPTION = "option"
MENU = "menu"
KINDS = (SIZE, OPTION, MENU)
"""What a price can be the price of, as a row of prices names it (`kind`)."""

CHARGED = ("delta", "absolute")
"""The ways of pricing in which an option's own number is what the guest is charged (`Option.price_mode`):
an option that is free, or that rings at the price of another dish, has no price to keep ahead."""


def charged(option: Option) -> bool:
    """Whether what an option's own number says is what a guest is charged."""
    return option.price_mode in CHARGED


def own_key(entry: str, size: str) -> str:
    """What a menu's own price for a size is called: the dish's place on the menu, and the size
    ("lunch:GTC@GTC:quart"). It is built and looked up, never taken apart: a code from the workbook may hold
    any sign. The app builds the same (`ownPriceId`, own_prices.dart)."""
    return f"{entry}@{size}"


class Own(NamedTuple):
    """A price a menu has of its own for one size of a dish."""

    place: int  # where the dish's place on the menu stands in `Definitions.entries`
    entry: Entry
    size: Variant
    price: Decimal


class Priced:
    """A menu, read by what its prices are the prices of (`kind` and `id`). It reads the menu it was given
    as that stood when it was asked, and is made anew for a menu that was changed."""

    def __init__(self, defs: Definitions) -> None:
        self.defs = defs

    @cached_property
    def own(self) -> dict[str, Own]:
        """Every price the menus have of their own, by what it is called (`own_key`), in one pass over the
        menu. One for a size of another dish rings nowhere (the workbook can hold one), and is none."""
        sizes = self.defs.variants
        return {
            own_key(entry.id, size): Own(place, entry, sizes[size], price)
            for place, entry in enumerate(self.defs.entries)
            for size, price in entry.price_overrides.items()
            if size in sizes and sizes[size].item == entry.item
        }

    def has(self, kind: object, key: str) -> Decimal | None:
        """What the menu has now for what a row names. None for what is gone from it: a size, an option, a
        dish that menu lists no more, a size that menu rings at its usual price again; and for an option
        whose number nobody is charged any more."""
        if kind == SIZE:
            size = self.defs.variants.get(key)
            return size.base_price if size is not None else None
        if kind == MENU:
            own = self.own.get(key)
            return own.price if own is not None else None
        option = self.defs.options.get(key)
        return option.price if option is not None and charged(option) else None

    def lists(self, kind: str, key: str) -> bool:
        """Whether what a row names is on the menu, priced or not."""
        if kind == OPTION:
            return key in self.defs.options
        return key in (self.own if kind == MENU else self.defs.variants)

    def names(self, kind: str, key: str) -> Mapping[str, str]:
        """What a row keeps of the names of what it is the price of, for once that is gone from the menu: a
        size's and an option's own, and of a menu's own price what a sentence calls it. Asked only of what the
        menu has."""
        if kind == SIZE:
            return self.defs.variants[key].names
        return self.defs.options[key].names if kind == OPTION else {"en": self.what(kind, key)}

    def what(self, kind: str, key: str, locale: str = "en") -> str:
        """What a sentence calls what the menu has: "Chicken Wings, 6 pieces", "Egg Roll (2)" for a dish with
        one size, "Chicken Wings, 6 pieces, on Lunch" for the price a menu has of its own, and an option by
        its own name."""
        text = self.defs.localizer.text
        if kind == OPTION:
            return text(self.defs.option_names(self.defs.options[key]), locale)
        own = self.own[key] if kind == MENU else None
        size = own.size if own is not None else self.defs.variants[key]
        item = self.defs.items.get(size.item)
        dish = text(item.names, locale) if item is not None else size.item
        several = sum(1 for one in self.defs.variants.values() if one.item == size.item) > 1
        called = f"{dish}, {text(size.names, locale)}" if several else dish
        return f"{called}, on {self.menu(own.entry.menu, locale)}" if own is not None else called

    def menu(self, code: str, locale: str = "en") -> str:
        """A menu by its name ("Lunch"), or by its code where it has none."""
        menu = self.defs.menus.get(code)
        return (self.defs.localizer.text(menu.names, locale) if menu is not None else "") or code


def read(menu: Definitions | Priced) -> Priced:
    """`menu` as these rules read it: as it is where it is read already, for whoever asks of many rows."""
    return menu if isinstance(menu, Priced) else Priced(menu)
