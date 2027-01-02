"""`GET /menu`, the menus open now as the screens show them, and `GET /menu/items/{item_id}`, a dish with
the choices it asks for (`pos.menu.service.MenuService.menus` and `.item`); then what hangs under `/menu`
beside them: the revision, the allergens, every dish in one read, the search and the 86 board
(docs/eighty-six.md). `POST /menu/price` answers a dish as a line of a check carries it: `Priced`, in
`order.py`."""

from __future__ import annotations

from typing import NotRequired, TypedDict

from . import Number


class MenuVariant(TypedDict):
    """A size of a dish, or its one way of being sold."""

    variant_id: str
    name: str
    price: Number
    price_source: str
    status: str  # available | sold_out | ...
    left: int | None  # how many more can be sold, where someone typed a number left
    until: str | None  # when it is on sale again by itself (or its number clears); null: when somebody says so


class MenuEntry(TypedDict):
    """A dish on a menu: a tile."""

    entry_id: str
    number: str | None
    item: str
    name: str
    second_name: str | None
    kitchen_name: str | None
    variants: list[MenuVariant]
    contains: list[str]  # allergens, by code
    tags: list[str]
    has_options: bool
    needs_choice: bool  # it cannot be rung with one tap: something must be chosen
    tax_class: str
    asks_price: NotRequired[bool]  # only on a dish whose price is typed when it is rung
    asks_name: NotRequired[bool]  # only on an off-menu dish, whose name is typed too
    goes_with: NotRequired[list[str]]  # only on a dish that suggests others: their item codes
    course: NotRequired[str]  # only on a dish the menu serves in a course: that course's id (docs/own-course.md)


class MenuSection(TypedDict):
    section_id: str
    name: str
    second_name: str | None
    color: str | None  # the tile colour set on the section (#RRGGBB); null: the app's palette
    entries: list[MenuEntry]
    sections: list[MenuSection]


class OpenMenu(TypedDict):
    menu: str
    name: str
    priority: int
    sections: list[MenuSection]


class WordChoice(TypedDict):
    """A choice that is only a word (brown rice, cucumber) in one of the groups dishes ask: what a screen
    marks sold out where it is picked, and wherever else the same thing stands."""

    option_id: str
    name: str
    group: str  # the group's name: the same rice is in several
    status: str  # available | sold_out | ...
    until: str | None  # as on a size (`MenuVariant.until`)


class Menus(TypedDict):
    """`GET /menu`. `revision` moves whenever the menu is edited."""

    menus: list[OpenMenu]
    choices: list[WordChoice]
    revision: int


class DishOption(TypedDict):
    """A choice in a group. One that is a dish of its own (a combination's entree) names it (`linked_item`,
    `linked_variant`) and brings that dish's groups, asked one level at a time."""

    option_id: str
    name: str
    price: Number
    price_mode: str
    is_default: bool
    linked_variant: str | None
    status: str
    kitchen_label: str | None
    linked_item: str | None
    groups: list[DishGroup]
    max_qty: int | None  # how many of it one dish takes, in a group that takes quantities


class DishGroup(TypedDict):
    group_id: str
    name: str
    min_select: int
    max_select: int | None
    free_count: int
    allow_quantity: bool
    options: list[DishOption]
    words: dict[str, Number]  # what a choice costs with a word on it (extra | side | light), as a multiple


class Dish(TypedDict):
    """`GET /menu/items/{item_id}`: a dish as a screen configures it."""

    item: str
    name: str
    kind: str  # standard | combo
    variants: list[MenuVariant]
    groups: list[DishGroup]
    tax_class: str
    station: str | None
    second_name: str | None
    asks_price: NotRequired[bool]
    asks_name: NotRequired[bool]
    course: NotRequired[str]  # as on its tile (`MenuEntry.course`)


class MenuRevision(TypedDict):
    """`GET /menu/revision`: what a terminal polls to know when to read its menu again."""

    revision: int


class AllergenNamed(TypedDict):
    code: str
    name: str


class AllergensListed(TypedDict):
    """`GET /menu/allergens`: the allergens the menu lists, in its order."""

    allergens: list[AllergenNamed]


class DishOnMenu(Dish):
    entry_id: str


class DishesOnMenu(TypedDict):
    """`GET /menu/items`: every dish on the menus open now, for a terminal to keep (ADR 6)."""

    revision: int
    items: list[DishOnMenu]


class MenuHit(TypedDict):
    """A dish a search found (`pos.menu.engine.Hit`)."""

    item: str
    name: str
    matched_on: str  # number | name | ...
    score: int
    entry_id: str | None
    number: str | None


class MenuHits(TypedDict):
    """`GET /menu/search`."""

    hits: list[MenuHit]


class EightySixed(TypedDict):
    """A size or an option on the 86 board: out (`sold_out`), or a dish with a number left, which stays
    `available` while any is. The same choice marked in several groups is one of these."""

    target_id: str
    name: str
    status: str
    by: str | None
    until: str | None  # when it ends by itself; null: when somebody brings it back
    left: NotRequired[int]  # these two only on a dish with a number left
    total: NotRequired[int | None]  # the number that was typed
    groups: NotRequired[list[str]]  # these two only on a choice: the names of the groups it is out in
    also: NotRequired[list[str]]  # and the same choice's other ids, brought back with `target_id`


class EightySixBoard(TypedDict):
    """`GET` and `POST /menu/86`: what is out first, then the fewest left."""

    items: list[EightySixed]


__all__ = [
    "AllergensListed",
    "Dish",
    "DishesOnMenu",
    "EightySixBoard",
    "MenuHits",
    "MenuRevision",
    "Menus",
]
