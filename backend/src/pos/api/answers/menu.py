"""`GET /menu`, the menus open now as the screens show them, and `GET /menu/items/{item_id}`, a dish with
the choices it asks for (`pos.menu.service.MenuService.menus` and `.item`)."""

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


class Menus(TypedDict):
    """`GET /menu`. `revision` moves whenever the menu is edited."""

    menus: list[OpenMenu]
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


__all__ = ["Dish", "Menus"]
