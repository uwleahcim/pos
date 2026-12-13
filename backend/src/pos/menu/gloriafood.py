"""Import a GloriaFood "Fetch Menu" export (API version 2) into menu definitions.

The restaurant's current online menu is the starting point for the POS menu: categories become categories
and dinner-menu sections, items become items with one variant per size, option groups become modifier
groups attached to the item or the whole category. The format is documented at
https://github.com/GlobalFood/integration_docs/tree/master/fetch_menu.

What the export does not carry is filled from `ImportSettings`: which kitchen station cooks each category,
the tax class behind each GloriaFood tax category, the menus (Food, Lunch with its hours, Drinks) with the
categories each one sells, and which option groups offer dishes rather than words (`groups.json`): the soup
choice on a lunch special is the real Miso Soup, and the maki combination offers the Roll category itself.
Chinese names and kitchen labels are not in the export; they come from the restaurant's original POS
(`legacy_pos.json`, `legacy.py`), with the dishes, prices and modifier groups it had and the export lacks.
"""

from __future__ import annotations

import json
import re
from collections.abc import Mapping
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import Any

from . import kitchen_names, linked
from .bar import add_bar
from .defs import (
    Allergen,
    Attachment,
    Category,
    Definitions,
    Entry,
    Group,
    Item,
    Localizer,
    Menu,
    Option,
    Section,
    Station,
    Variant,
    money,
)
from .legacy import add_legacy

NUMBERED = re.compile(r"^\s*([A-Z]{0,2}\d{1,3}[A-Z]?)\s*:?\s+(.+?)\s*$")
"""'L01:   Sweet & Sour Chicken', '02   Kaniyu', '801: Miso Soup': the menu number, then the name."""

TAGS = {
    "HOT": "spicy",
    "VEGETARIAN": "vegetarian",
    "VEGAN": "vegan",
    "GLUTEN_FREE": "gluten_free",
    "HALAL": "halal",
    "NUT_FREE": "nut_free",
    "DAIRY_FREE": "dairy_free",
    "RAW": "raw",
}

ALLERGENS = {  # GloriaFood allergen name -> allergen code, the nine US majors
    "milk": "milk",
    "eggs": "egg",
    "fish": "fish",
    "crustaceans": "crustacean",
    "shellfish": "crustacean",
    "tree nuts": "tree_nut",
    "nuts": "tree_nut",
    "peanuts": "peanut",
    "wheat": "wheat",
    "gluten": "wheat",
    "soybeans": "soy",
    "soy": "soy",
    "sesame": "sesame",
}


LUNCH_HOURS = {"days": [1, 2, 3, 4, 5, 6], "from": "11:00", "to": "15:00"}
CHANNELS = ("pos", "phone")


@dataclass(frozen=True)
class MenuSpec:
    """One menu the order screen shows as a tab, and the export's categories (by name) it sells. A category
    named by two menus is on both; a category named by none is on the default menu."""

    code: str
    names: Mapping[str, str]
    priority: int = 0
    hours: Mapping[str, Any] | None = None  # a weekly window, e.g. LUNCH_HOURS; None = open all day
    categories: tuple[str, ...] = ()
    default: bool = False
    channels: tuple[str, ...] = CHANNELS

    @classmethod
    def from_json(cls, data: Mapping[str, Any]) -> MenuSpec:
        return cls(
            code=str(data["code"]),
            names=dict(data.get("names") or {"en": str(data["code"]).title()}),
            priority=int(data.get("priority") or 0),
            hours=dict(data["hours"]) if data.get("hours") else None,
            categories=tuple(str(c) for c in data.get("categories") or ()),
            default=bool(data.get("default", False)),
            channels=tuple(data.get("channels") or CHANNELS),
        )

    def menu(self) -> Menu:
        schedule = {"weekly": [dict(self.hours)]} if self.hours else {}
        return Menu(self.code, dict(self.names), self.channels, schedule, self.priority)


DEFAULT_MENUS = (
    MenuSpec("dinner", {"en": "Menu", "zh": "菜单"}, default=True),
    MenuSpec("lunch", {"en": "Lunch", "zh": "午餐"}, 10, LUNCH_HOURS, ("Lunch Specials",)),
)
"""Settings that name no menus get the two the export implies: everything, and the lunch specials at lunch."""


@dataclass
class ImportSettings:
    tax_classes: Mapping[int, str] = field(default_factory=dict)  # GloriaFood tax_category_id -> tax class
    stations: Mapping[str, Mapping[str, str]] = field(default_factory=dict)  # code -> names
    category_stations: Mapping[str, str | None] = field(default_factory=dict)  # category name -> station
    default_station: str | None = None
    menus: tuple[MenuSpec, ...] = DEFAULT_MENUS
    linked_groups: Mapping[str, Mapping[str, str]] = field(default_factory=dict)
    """By the export's group name: `{"items_from": <category name>}` links each option to the dish of that
    name in the category (an option with no such dish, "No Soup", stays a plain option); `{"category":
    <category name>}` makes the group offer the whole category instead of the export's copies of its dishes."""
    hidden_groups: Mapping[str, tuple[str, ...]] = field(default_factory=dict)
    """By the export's group name: the stations whose tickets leave the group's choices off (`Group.hidden_at`):
    the cooks do not read the rice or the soup a dish comes with."""
    include_inactive_categories: bool = True
    """Online-only switches: the export marks beer and wine inactive because they are not sold online, but
    the bar sells them at the table. Items marked inactive stay out either way."""

    def menus_for(self, category_name: str) -> list[MenuSpec]:
        """The menus a category is sold from: every menu that names it, else the default menu."""
        named = [m for m in self.menus if category_name in m.categories]
        if named:
            return named
        return [next((m for m in self.menus if m.default), self.menus[0])]


@dataclass
class ImportReport:
    categories: int = 0
    items: int = 0
    variants: int = 0
    groups: int = 0
    linked: int = 0  # options that are dishes
    notes: list[str] = field(default_factory=list)

    def summary(self) -> str:
        return (
            f"{self.categories} categories, {self.items} items, {self.variants} variants, "
            f"{self.groups} modifier groups ({self.linked} options are dishes); {len(self.notes)} notes"
        )


def guess_tax_classes(data: Mapping[str, Any]) -> dict[int, str]:
    """GloriaFood tax categories are ids without names: the one under alcohol categories is alcohol, the one
    under gift certificates is a gift card, and everything else is prepared food."""
    seen: dict[int, set[str]] = {}
    for cat in data.get("categories", ()):
        for item in cat.get("items", ()):
            if item.get("tax_category_id") is not None:
                seen.setdefault(item["tax_category_id"], set()).add(cat["name"].lower())
    out = {}
    for tax_id, names in seen.items():
        if all("gift" in n for n in names):
            out[tax_id] = "gift_card"
        elif all(any(w in n for w in ("beer", "wine", "mixed drink", "cocktail", "liquor")) for n in names):
            out[tax_id] = "alcohol"
        else:
            out[tax_id] = "prepared_food"
    return out


def split_number(name: str) -> tuple[str | None, str]:
    match = NUMBERED.match(name or "")
    if match:
        return match.group(1), match.group(2)
    return None, (name or "").strip()


def _slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", text.lower()).strip("_") or "x"


def _norm(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", text.lower()).strip()


def _link_groups(defs: Definitions, settings: ImportSettings, codes: Mapping[str, str], report: ImportReport) -> None:
    """Turn the groups `settings.linked_groups` names into groups of dishes (see `ImportSettings`)."""
    categories = {cat.names.get("en", ""): cat.code for cat in defs.categories.values()}
    for name, spec in settings.linked_groups.items():
        code = codes.get(name)
        if code is None:
            report.notes.append(f"groups.json names a group {name!r} the export does not have")
            continue
        category = categories.get(spec.get("category") or spec.get("items_from") or "")
        if category is None:
            report.notes.append(f"group {name!r}: no category {spec.get('category') or spec.get('items_from')!r}")
            continue
        if spec.get("category"):
            # the whole category: the export's copies of its dishes go, the dishes themselves come (linked.sync)
            for opt in defs.options_of(code):
                del defs.options[opt.id]
            defs.groups[code] = replace(defs.groups[code], source_category=category)
            report.linked += len(linked.wanted_options(defs, defs.groups[code]))
            continue
        dishes: dict[str, list[Item]] = {}
        for item in defs.items_in(category):
            dishes.setdefault(_norm(item.names.get("en", "")), []).append(item)
        for opt in defs.options_of(code):
            found = dishes.get(_norm(opt.names.get("en", "")), [])
            variants = [v for v in defs.variants_of(found[0].code) if v.active] if len(found) == 1 else []
            if len(variants) != 1:
                report.notes.append(
                    f"group {name!r}: option {opt.names.get('en')!r} is not a dish of {category}; kept as a word"
                )
                continue
            defs.options[opt.id] = replace(opt, linked_variant=variants[0].id, names={}, kitchen_label=None)
            report.linked += 1
    linked.sync(defs)


def import_gloriafood(
    data: Mapping[str, Any], settings: ImportSettings | None = None
) -> tuple[Definitions, ImportReport]:
    settings = settings or ImportSettings()
    report = ImportReport()
    taxes = {**guess_tax_classes(data), **settings.tax_classes}
    defs = Definitions(Localizer({"kitchen": ("kitchen", "zh", "en")}))
    for code, names in settings.stations.items():
        defs.add(Station(code, dict(names), (code,)))
    for sort, (code, en) in enumerate(
        [
            ("milk", "Milk"),
            ("egg", "Eggs"),
            ("fish", "Fish"),
            ("crustacean", "Crustacean shellfish"),
            ("tree_nut", "Tree nuts"),
            ("peanut", "Peanuts"),
            ("wheat", "Wheat"),
            ("soy", "Soybeans"),
            ("sesame", "Sesame"),
        ]
    ):
        defs.add(Allergen(code, {"en": en}, True, sort))
    if not settings.menus:
        raise ValueError("import settings name no menu")
    for spec in settings.menus:
        defs.add(spec.menu())

    groups: dict[int, str] = {}
    group_names: dict[str, str] = {}  # the export's group name -> code, for groups.json

    def group_code(g: Mapping[str, Any]) -> str:
        if g["id"] in groups:
            return groups[g["id"]]
        code = f"{_slug(g['name'])}_{g['id']}"
        groups[g["id"]] = code
        group_names.setdefault(g["name"], code)
        required = bool(g.get("required"))
        max_select = g.get("force_max") or None
        defs.add(
            Group(
                code,
                {"en": g["name"]},
                min_select=max(int(g.get("force_min") or 0), 1) if required else 0,
                max_select=max_select,
                allow_quantity=bool(g.get("allow_quantity")),
                sort=int(g.get("sort") or 0),
            )
        )
        for o in g.get("options", ()):
            number, name = split_number(o["name"])
            kitchen = (o.get("extras") or {}).get("menu_option_kitchen_internal_name") or name
            defs.add(
                Option(
                    f"{code}:{o['id']}",
                    code,
                    str(o["id"]),
                    {"en": name},
                    kitchen_label=kitchen,
                    price_mode="delta",
                    price=money(o.get("price") or 0),
                    is_default=bool(o.get("default")),
                    sort=int(o.get("sort") or 0),
                    active=not o.get("is_out_of_stock", False),
                )
            )
        report.groups += 1
        return code

    for cat in sorted(data.get("categories", ()), key=lambda c: c.get("sort", 0)):
        if not cat.get("active", True) and not settings.include_inactive_categories:
            continue
        if not cat.get("items"):
            report.notes.append(f"category {cat['name']!r} is empty and was skipped")
            continue
        cat_code = _slug(cat["name"])
        if cat["name"] in settings.category_stations:
            station = settings.category_stations[cat["name"]]
        else:
            station = settings.default_station
            report.notes.append(f"category {cat['name']!r} has no station set; it goes to {station}")
        if station is not None and station not in settings.stations:
            report.notes.append(f"category {cat['name']!r}: unknown station {station!r}")
        menus = [m.code for m in settings.menus_for(cat["name"])]
        defs.add(Category(cat_code, {"en": cat["name"]}, station=station, sort=int(cat.get("sort") or 0)))
        for menu in menus:
            defs.add(
                Section(
                    f"{menu}/{cat_code}",
                    menu,
                    {"en": cat["name"]},
                    display={"description": cat.get("description")} if cat.get("description") else {},
                    sort=int(cat.get("sort") or 0),
                )
            )
        report.categories += 1
        if not cat.get("active", True):
            report.notes.append(f"category {cat['name']!r} is off online; kept for the POS")
        for g in cat.get("groups") or ():
            defs.add(Attachment("category", cat_code, group_code(g), sort=int(g.get("sort") or 0)))

        for item in sorted(cat["items"], key=lambda i: i.get("sort", 0)):
            if not item.get("active", True):
                report.notes.append(f"item {item['name'].strip()!r} is inactive and was skipped")
                continue
            number, name = split_number(item["name"])
            code = number or f"GF{item['id']}"
            if code in defs.items:
                code = f"{code}_{item['id']}"
            if name == "Gift Certificate":
                name = f"Gift Certificate ${money(item.get('price') or 0):.0f}"
            extras = item.get("extras") or {}
            allergens = sorted(
                {
                    ALLERGENS[a["name"].lower()]
                    for a in extras.get("menu_item_allergens_values") or ()
                    if a.get("name", "").lower() in ALLERGENS
                }
            )
            called = {"en": name}
            if extras.get("menu_item_kitchen_internal_name"):
                # (one box on the website: whatever Chinese it holds is the ticket's Chinese name)
                called = dict(kitchen_names.apart({**called, "kitchen": extras["menu_item_kitchen_internal_name"]}))
            defs.add(
                Item(
                    code,
                    cat_code,
                    called,
                    aliases=(number,) if number else (),
                    description={"en": item["description"]} if item.get("description") else {},
                    tax_class=taxes.get(item.get("tax_category_id"), "prepared_food"),
                    tags=tuple(TAGS.get(t, t.lower()) for t in item.get("tags") or ()),
                    attrs={"gloriafood_id": item["id"], "allergens": allergens},
                    sort=int(item.get("sort") or 0),
                )
            )
            report.items += 1
            sizes = item.get("sizes") or []
            if sizes:
                for s_sort, size in enumerate(sorted(sizes, key=lambda s: (not s.get("default"), s.get("sort", 0)))):
                    defs.add(
                        Variant(
                            f"{code}:{size['id']}",
                            code,
                            str(size["id"]),
                            {"en": size["name"]},
                            money(size.get("price") or 0),
                            sort=s_sort,
                        )
                    )
                    for g in size.get("groups") or ():
                        report.notes.append(f"{code}: group {g['name']!r} on size {size['name']!r} is on every size")
                        defs.add(Attachment("item", code, group_code(g)))
                    report.variants += 1
            else:
                defs.add(Variant(f"{code}:regular", code, "regular", {"en": "Regular"}, money(item.get("price") or 0)))
                report.variants += 1
            for g in item.get("groups") or ():
                defs.add(Attachment("item", code, group_code(g), sort=int(g.get("sort") or 0)))
            for menu in menus:
                defs.add(
                    Entry(
                        f"{menu}:{code}",
                        menu,
                        f"{menu}/{cat_code}",
                        code,
                        number,
                        sort=int(cat.get("sort") or 0) * 1000 + int(item.get("sort") or 0),
                    )
                )
            if re.search(r"\d+\.\d\d?$", name):
                report.notes.append(f"{code}: name {name!r} ends in what looks like a price")
    _link_groups(defs, settings, group_names, report)
    for name, stations in settings.hidden_groups.items():
        group = group_names.get(name)
        if group is None:
            report.notes.append(f"groups.json hides a group {name!r} the export does not have")
            continue
        unknown = [station for station in stations if station not in defs.stations]
        if unknown:
            report.notes.append(f"group {name!r}: hidden at unknown station {', '.join(unknown)}")
        defs.groups[group] = replace(defs.groups[group], hidden_at=tuple(s for s in stations if s in defs.stations))
    if data.get("currency", "USD") != "USD":
        report.notes.append(f"currency {data.get('currency')} is not USD")
    return defs, report


def load_gloriafood(path: Path | str, settings: ImportSettings | None = None) -> tuple[Definitions, ImportReport]:
    return import_gloriafood(json.loads(Path(path).read_text(encoding="utf-8")), settings)


DATA = Path(__file__).with_name("data")
BUNDLED = DATA / "gloriafood_menu.json"
"""The restaurant's online menu as exported on 2026-10-27; the POS menu until the real one is curated."""
STATIONS = DATA / "stations.json"
MENUS = DATA / "menus.json"
GROUPS = DATA / "groups.json"


def menus_from(path: Path | str = MENUS) -> tuple[MenuSpec, ...]:
    """The menus (Food, Lunch, Drinks) and the categories each sells, from a JSON file like `data/menus.json`."""
    config = json.loads(Path(path).read_text(encoding="utf-8"))
    menus = tuple(MenuSpec.from_json(m) for m in config.get("menus") or ())
    if not menus:
        raise ValueError(f"{path}: no menus")
    if sum(m.default for m in menus) != 1:
        raise ValueError(f"{path}: exactly one menu must be the default")
    return menus


def linked_groups_from(path: Path | str = GROUPS) -> dict[str, dict[str, str]]:
    """Which of the export's option groups offer dishes, from a JSON file like `data/groups.json`."""
    config = json.loads(Path(path).read_text(encoding="utf-8"))
    out: dict[str, dict[str, str]] = {}
    for name, spec in (config.get("linked") or {}).items():
        if not isinstance(spec, Mapping) or not (spec.get("category") or spec.get("items_from")):
            raise ValueError(f'{path}: group {name!r} needs "category" or "items_from"')
        out[str(name)] = {str(k): str(v) for k, v in spec.items()}
    return out


def hidden_groups_from(path: Path | str = GROUPS) -> dict[str, tuple[str, ...]]:
    """Which of the export's option groups are left off which stations' tickets, from a JSON file like
    `data/groups.json`."""
    config = json.loads(Path(path).read_text(encoding="utf-8"))
    out: dict[str, tuple[str, ...]] = {}
    for name, stations in (config.get("hidden_at") or {}).items():
        if not isinstance(stations, list) or not all(isinstance(station, str) for station in stations):
            raise ValueError(f"{path}: hidden_at {name!r} needs a list of station codes")
        out[str(name)] = tuple(stations)
    return out


def settings_from(
    path: Path | str = STATIONS, menus: Path | str = MENUS, groups: Path | str = GROUPS
) -> ImportSettings:
    """Stations and the category-to-station map from a JSON file like `data/stations.json`, the menus from
    one like `data/menus.json`, and the groups that offer dishes, with the stations that do not read a group's
    choices, from one like `data/groups.json`."""
    config = json.loads(Path(path).read_text(encoding="utf-8"))
    return ImportSettings(
        stations=config.get("stations", {}),
        category_stations=config.get("categories", {}),
        default_station=config.get("default_station"),
        menus=menus_from(menus),
        linked_groups=linked_groups_from(groups),
        hidden_groups=hidden_groups_from(groups),
    )


def load_restaurant_menu() -> tuple[Definitions, ImportReport]:
    """The bundled export with the bundled stations, then the bar's bottles (`bar.py`), then what the
    restaurant's original POS knew (`legacy.py`): what a hub serves by default."""
    defs, report = load_gloriafood(BUNDLED, settings_from(STATIONS))
    report.notes.append(add_bar(defs).summary())
    report.notes.append(add_legacy(defs).summary())
    return defs, report
