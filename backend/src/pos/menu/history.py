"""The menu's history in words (docs/menu-editor-look.md, "The history says what was changed"): every save, newest
first, with when it was, whose, and a line for each dish, category, option group and menu it touched.

The audit log keeps every row a save changed, before and after, as the tables have them (`MenuStore.save`): a dish
is one row, each of its sizes another, and so is its place on every menu, all of them under ids. `told` puts the
rows of a save together under the thing a person knows them by, and says each change in the words the menu editor
has for it. Nothing here reads the database (`pos.menu.history_rows` does), and nothing is changed.
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Iterable, Iterator, Mapping
from dataclasses import dataclass, field
from decimal import Decimal
from typing import Any

from .defs import STANDING_FACTORS, Localizer
from .kitchen_names import apart
from .price_changes import headed

Row = Mapping[str, Any]

LINES_MOST = 40
"""How many things one save says at the most: the menu's files read in change every dish there is. `more` says how
many more there were."""

NAMES_MOST = 8
"""How many sizes, options or menus one line names at the most."""

GONE = "something gone since"
"""What is called so has left the menu, and the log does not go back to it."""

OTHER = "Other details"
"""A change no screen of the editor makes: the menu's files name it, and a person has no word for it."""

_OWNER = {"category": "parent_id", "item": "category_id", "item_variant": "item_id", "modifier_option": "group_id"}
_OWNER |= {"menu_section": "menu_id", "menu_entry": "menu_id", "recipe": "owner_id"}
"""By table, the column that says whose a row is."""


def named_row(table: str, row: Row, *, gone: bool = False) -> dict[str, Any]:
    """What it takes to name one row of the menu: its names, whose it is and, for an option that is a dish, which.
    `gone` for a row that has left the menu, as the log had it last."""
    return {
        "table": table,
        "code": row.get("code"),
        "names": row.get("names") or {},
        "owner": row.get(_OWNER.get(table, "")),
        "dish": row.get("linked_variant_id"),
        "sort": row.get("sort") or 0,
        "gone": gone,
    }


def points_at(row: Row) -> set[str]:
    """The ids of the rows one row of the log, or what names one (`named_row`), is said by."""
    found: list[Any] = [row.get("owner"), row.get("dish")]
    for column, value in row.items():
        if column.endswith("_id"):
            found.append(value)
        elif column.endswith("_ids"):
            found.extend(value or ())
    found.extend(row.get("price_overrides") or ())
    return {one for one in found if isinstance(one, str)}


def told(
    rows: Iterable[Row],
    called: Mapping[str, Row],
    saves: int,
    *,
    localizer: Localizer | None = None,
    **starts: Any,
) -> dict[str, Any]:
    """The newest `saves` saves the `rows` are of, and whether there is an `older` one among them. Each is headed as
    on the page of price changes (`price_changes.headed`, which takes `starts`: the saves that were prices kept for a
    day), and says its `lines`: what was touched, whether that was `added`, `removed` or `changed`, and what is to
    say of it. A thing is called what the menu calls it now, and one that is gone what it was called last: `called`
    has both, by id."""
    grouped: dict[Any, list[Row]] = {}
    for row in rows:
        grouped.setdefault(row["at"], []).append(row)
    numbered = sorted(((max(row["id"] for row in save), save) for save in grouped.values()), key=lambda one: -one[0])
    names = _Names(called, localizer or Localizer())
    out = []
    for number, save in numbered[:saves]:
        lines = _Save(save, names).lines()
        more = max(0, len(lines) - LINES_MOST)
        out.append({**headed(number, save[0], **starts), "lines": lines[:LINES_MOST], "more": more})
    return {"saves": out, "older": len(numbered) > saves}


# --- what a change is called ---------------------------------------------------------------------------


def _dollars(amount: Any) -> str | None:
    if amount is None:
        return None
    value = Decimal(str(amount))
    return f"{'-' if value < 0 else ''}${abs(value):,.2f}"


def _change(label: str, was: Any, now: Any, none: str = "none") -> str:
    """ "Name: Soup to Miso Soup"; where there was nothing before, or is nothing now, `none` says so."""
    if was in (None, ""):
        return f"{label}: {now}, {none} before"
    if now in (None, ""):
        return f"{label}: {none}, {was} before"
    return f"{label}: {was} to {now}"


def _some(words: Iterable[str]) -> str:
    every = list(words)
    left = len(every) - NAMES_MOST
    return ", ".join(every) if left <= 0 else f"{', '.join(every[:NAMES_MOST])} and {left} more"


_WORDS = {"extra": "Extra", "side": "On the side", "light": "Light"}
_FACTORS = {Decimal("0.5"): "½×", Decimal(1): "1×", Decimal("1.5"): "1½×", Decimal(2): "2×"}


def _factor(value: Any) -> str | None:
    """How many times an option's price a word charges, as the editor's buttons have it."""
    if value is None:
        return None
    factor = Decimal(str(value))
    return _FACTORS.get(factor) or f"{factor.normalize():f}×"


def _adds(option: Row) -> str:
    """What an option costs a guest."""
    if option["price_mode"] == "free":
        return "free"
    if option["price_mode"] == "linked":
        return "at the dish's price"
    price = str(_dollars(option["price"]))
    price = price if price.startswith("-") else f"+{price}"
    return f"{price}, never a free pick" if option["price_mode"] == "absolute" else price


_DAYS = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")


def _clock(time: Any) -> str:
    """ "11 AM", "2:30 PM", "midnight": an hour of a menu, as its page in the editor says it."""
    parts = [int(part) for part in str(time).split(".")[0].split(":")]
    hour, minute = parts[0], parts[1]
    if (hour, minute) in ((0, 0), (24, 0)) or parts == [23, 59, 59]:
        return "midnight"
    return f"{hour % 12 or 12}{f':{minute:02}' if minute else ''} {'AM' if hour < 12 else 'PM'}"


def _hours(schedule: Row | None) -> str:
    """ "always"; "Mon to Sat, 11 AM to 3 PM"."""
    said = []
    for opening in (schedule or {}).get("weekly") or ():
        days = sorted(opening.get("days") or range(1, 8))
        names = [_DAYS[day - 1] for day in days]
        if len(days) == 7:
            when = "every day"
        elif len(days) >= 3 and days[-1] - days[0] == len(days) - 1:
            when = f"{names[0]} to {names[-1]}"
        else:
            when = " and ".join([", ".join(names[:-1]), names[-1]] if len(names) > 1 else names)
        start, end = _clock(opening["from"]), _clock(opening["to"])
        said.append(f"{when}, {'all day' if start == end == 'midnight' else f'{start} to {end}'}")
    dates = [(schedule or {}).get(end) for end in ("from", "to")]
    until = [f"{word} {day}" for word, day in zip(("from", "until"), dates, strict=True) if day]
    return " ".join(["; ".join(said) or "always", *until])


class _Names:
    """What the ids in the log are called."""

    def __init__(self, rows: Mapping[str, Row], localizer: Localizer) -> None:
        self.rows, self.localizer = rows, localizer
        self.dishes = {row["code"]: one for one, row in rows.items() if row["table"] == "item"}
        self._sizes = Counter((row["owner"], row["gone"]) for row in rows.values() if row["table"] == "item_variant")

    def text(self, names: Mapping[str, str] | None) -> str:
        return self.localizer.text(names or {}, "en")

    def of(self, one: Any) -> str:
        row = self.rows.get(one)
        return self.option(row["names"], row["dish"]) if row is not None else GONE

    def option(self, names: Mapping[str, str] | None, dish: str | None) -> str:
        """What a row is called that has these names; an option with none is called what its dish is
        (`Definitions.option_names`)."""
        return self.text(names) or (self.size(dish) if dish else GONE)

    def size(self, one: str) -> str:
        """A dish at one of its sizes; the dish alone where it has only that."""
        size = self.rows.get(one)
        if size is None:
            return GONE
        dish = self.of(size["owner"])
        return dish if self.only_size(size["owner"]) else f"{dish} ({self.text(size['names'])})"

    def only_size(self, dish: Any) -> bool:
        row = self.rows.get(dish)
        return self._sizes[(dish, row is not None and row["gone"])] <= 1

    def place(self, one: Any) -> tuple[Any, ...]:
        """Where a dish, a category or a group stands on the menu."""
        row = self.rows.get(one)
        if row is None:
            return (0, "", 0, "")
        above = self.rows.get(row["owner"]) if row["table"] == "item" else None
        return (*((above["sort"], str(above["code"])) if above else (0, "")), row["sort"], str(row["code"]))


# --- one save ------------------------------------------------------------------------------------------


@dataclass
class _Thing:
    place: tuple[Any, ...]
    kind: str
    name: str | None  # None for what is said of all of a kind together
    did: str = "changed"
    says: list[str] = field(default_factory=list)

    def say(self, *words: str) -> None:
        self.says.extend(one for one in words if one not in self.says)

    @property
    def what(self) -> str:
        if self.name is None:
            return _LISTS[self.kind]
        kind = _CALLED[self.kind]
        if self.did == "added":
            return f"New {kind.lower()}: {self.name}"
        if self.did == "removed":
            return f"{kind} deleted: {self.name}"
        return self.name if self.kind == "item" else f"{kind}: {self.name}"


_KINDS = ("item", "category", "modifier_group", "option_word", "menu", "station", "ingredient", "unit", "allergen", "")
"""The things a save is said of, in the order they are listed: what a manager changes most comes first."""
_CALLED = {
    "item": "Dish",
    "category": "Category",
    "modifier_group": "Option group",
    "menu": "Menu",
    "station": "Station",
    "ingredient": "Ingredient",
}
_LISTS = {
    "category": "The categories",
    "modifier_group": "The option groups",
    "option_word": "What Extra, On the side and Light charge",
    "unit": "The units of the recipes",
    "allergen": "The list of allergens",
    "": "The menu",
}
"""What is said of all of a kind together."""
_NAMES = {"en": "Name", "zh": "Chinese name"}
_NAMES |= {"kitchen": "On the kitchen ticket, English", "kitchen_zh": "On the kitchen ticket, Chinese"}
_ORDERS = {
    "item": "Its dishes stand in another order",
    "item_variant": "Its sizes stand in another order",
    "modifier_option": "Its options stand in another order",
    "modifier_attachment": "What it asks for stands in another order",
}


class _Save:
    """The rows of one save, put together under the things they are of."""

    def __init__(self, rows: list[Row], names: _Names) -> None:
        self.names = names
        self.rows = rows
        self.things: dict[tuple[str, Any], _Thing] = {}
        # what stands in another order, and where something came, went or moved, so that the rest of it moved up or
        # down with nobody having put it so
        self._sorted: dict[tuple[str, str, Any], None] = {}
        self._moved: set[tuple[str, str, Any]] = set()

    def lines(self) -> list[dict[str, Any]]:
        for table in ("item", "category", "modifier_group", "menu", "station", "ingredient"):
            for row in self._of(table):
                if row["action"] != "update":
                    self._whole(table, row)
        for table in dict.fromkeys(row["table_name"] for row in self.rows):
            if table not in _SAYS:
                self._thing("").say(OTHER)
        for table, says in _SAYS.items():
            for row in self._of(table):
                says(self, row["action"], row["before"] or {}, row["after"] or {})
        for table, kind, one in self._sorted:
            if (table, kind, one) not in self._moved:
                thing = self._thing(kind, one)
                every = one is None
                thing.say("They stand in another order" if every else _ORDERS.get(table, "It stands in another order"))
        listed = sorted(self.things.values(), key=lambda thing: thing.place)
        return [{"what": thing.what, "did": thing.did, "says": thing.says} for thing in listed]

    def _of(self, table: str) -> Iterator[Row]:
        return (row for row in self.rows if row["table_name"] == table)

    def _thing(self, kind: str, one: Any = None) -> _Thing:
        found = self.things.get((kind, one))
        if found is None:
            place = (_KINDS.index(kind), one is not None, *self.names.place(one))
            found = self.things[(kind, one)] = _Thing(place, kind, self.names.of(one) if one is not None else None)
        return found

    def _whole(self, kind: str, row: Row) -> None:
        """A thing that is new, or gone: one line, with what it came with or had."""
        added = row["action"] == "insert"
        thing = self._thing(kind, row["row_id"])
        thing.did = "added" if added else "removed"
        of = row["after"] or row["before"]
        if kind == "item":
            thing.say(self.names.of(of["category_id"]))
            sizes = self._with("item_variant", row, "item_id")
            thing.say(_some(f"{self._size(one, sizes)}{_dollars(one['base_price'])}" for one in sizes))
            if added:
                menus = dict.fromkeys(self.names.of(one["menu_id"]) for one in self._with("menu_entry", row, "item_id"))
                asks = [one for one in self._with("modifier_attachment", row, "owner_id") if not one["excluded"]]
                thing.say(*([f"On {_some(menus)}"] if menus else []))
                thing.say(*([f"Asks for {_some(self.names.of(one['group_id']) for one in asks)}"] if asks else []))
        elif kind == "modifier_group":
            options = self._with("modifier_option", row, "group_id")
            thing.say(*([_some(self._choice(one) for one in options)] if options else []))
        elif kind == "menu":
            thing.say(f"Hours: {_hours(of['schedule'])}")

    def _with(self, table: str, whole: Row, column: str) -> list[Row]:
        """The rows of `table` that came or went with a thing."""
        rows = [row["after"] or row["before"] for row in self._of(table) if row["action"] == whole["action"]]
        return sorted((row for row in rows if row[column] == whole["row_id"]), key=lambda row: row["sort"])

    def _size(self, size: Row, of: list[Row]) -> str:
        return f"{self.names.text(size['names'])} " if len(of) > 1 else ""

    def _choice(self, option: Row) -> str:
        """An option with what it adds, where it adds anything."""
        name = self.names.option(option["names"], option["linked_variant_id"])
        costs = option["price_mode"] == "linked" or Decimal(str(option["price"])) and option["price_mode"] != "free"
        return f"{name} {_adds(option)}" if costs else name

    def _order(self, table: str, kind: str, before: Row, after: Row, column: str | None = None) -> None:
        """Where a row stands among its neighbours: under `kind`, the one `column` names."""
        was, now = ((table, kind, row.get(column) if column else None) for row in (before, after))
        if not before or not after or was != now:
            self._moved |= {place for place, row in ((was, before), (now, after)) if row}
        elif before.get("sort") != after.get("sort"):
            self._sorted[now] = None

    def _is_whole(self, kind: str, one: Any) -> bool:
        """Whether a thing is new or gone in this save: its own line has said what came or went with it."""
        thing = self.things.get((kind, one))
        return thing is not None and thing.did != "changed"

    # --- what each table's rows say ----------------------------------------------------------------

    def _named(self, before: Row, after: Row, sub: str = "", kind: str = "") -> Iterator[str]:
        """Every name of a row that is another now. A part of a thing (`sub`, its name now; `kind`, what the editor
        calls such a part) is called what it was called, and what it is called now."""
        was, now = apart(before.get("names") or {}), apart(after.get("names") or {})
        for locale in dict.fromkeys([*(one for one in _NAMES if one in was or one in now), *was, *now]):
            had, has = was.get(locale), now.get(locale)
            if (had or None) == (has or None):
                continue
            label = _NAMES.get(locale, "Another name")
            if sub and locale == "en" and had and has:
                yield f"The {kind} {had} is {has} now"
            else:
                yield _change(f"{sub}, {label if label[:2] != 'On' else f'o{label[1:]}'}" if sub else label, had, has)

    def _rest(self, before: Row, after: Row, told_of: Iterable[str], sub: str = "") -> Iterator[str]:
        """Whether something else about a row is another now, without its name in the tables."""
        known = {"id", "code", "sort", *told_of}
        if any(before.get(column) != after.get(column) for column in {*before, *after} - known):
            yield f"{sub}: other details" if sub else OTHER

    def _item(self, action: str, before: Row, after: Row) -> None:
        self._order("item", "category", before, after, "category_id")
        if action != "update":
            return
        says = [*self._named(before, after), *self._row(before, after, _ITEM)]
        was, now = (row.get("attrs") or {} for row in (before, after))
        for attr, yes, no in (
            ("asks_price", "Its price is typed when it is rung", "Its price is not typed any more"),
            ("asks_name", "Its name is typed too", "Its name is not typed any more"),
        ):
            if bool(was.get(attr)) != bool(now.get(attr)):
                says.append(yes if now.get(attr) else no)
        if was.get("goes_with") != now.get("goes_with"):
            with_was, with_now = (self._dishes(row.get("goes_with")) for row in (was, now))
            says.append(_change("Goes with", with_was, with_now))
        others = [{k: v for k, v in row.items() if k not in _ATTRS} for row in (was, now)]
        says.extend(self._rest({**before, "attrs": others[0]}, {**after, "attrs": others[1]}, _ITEM.keys() | {"names"}))
        self._tell("item", after["id"], says)

    def _dishes(self, codes: Any) -> str | None:
        return _some(self.names.of(self.names.dishes.get(code)) for code in codes) if codes else None

    def _variant(self, action: str, before: Row, after: Row) -> None:
        dish = (after or before)["item_id"]
        self._order("item_variant", "item", before, after, "item_id")
        if self._is_whole("item", dish):
            return
        size = self.names.text((after or before)["names"])
        if action != "update":
            word = "New size" if after else "Size taken away"
            self._thing("item", dish).say(f"{word}: {size}, {_dollars((after or before)['base_price'])}")
            return
        only = self.names.only_size(dish)
        says = [*self._named(before, after, size, "size")]
        if before["base_price"] != after["base_price"]:
            says.append(
                _change("Price" if only else size, _dollars(before["base_price"]), _dollars(after["base_price"]))
            )
        says.extend(self._row(before, after, _PART, size))
        if before.get("cost") != after.get("cost"):
            label = "Cost to make" if only else f"{size}, cost to make"
            says.append(_change(label, _dollars(before.get("cost")), _dollars(after.get("cost"))))
        says.extend(self._rest(before, after, {"names", "base_price", "active", "cost"}, size))
        self._tell("item", dish, says)

    def _category(self, action: str, before: Row, after: Row) -> None:
        self._order("category", "category", before, after)
        if action == "update":
            says = [*self._named(before, after), *self._row(before, after, _CATEGORY)]
            self._tell("category", after["id"], [*says, *self._rest(before, after, {"names", *_CATEGORY})])

    def _group(self, action: str, before: Row, after: Row) -> None:
        self._order("modifier_group", "modifier_group", before, after)
        if action != "update":
            return
        says = [*self._named(before, after), *self._row(before, after, _GROUP)]
        was, now = (row.get("word_factors") or {} for row in (before, after))
        for word, called in _WORDS.items():
            if was.get(word) != now.get(word):
                says.append(_change(f"{called} here", _factor(was.get(word)), _factor(now.get(word)), "as everywhere"))
        says.extend(self._rest(before, after, {"names", "word_factors", *_GROUP}))
        self._tell("modifier_group", after["id"], says)

    def _option(self, action: str, before: Row, after: Row) -> None:
        group = (after or before)["group_id"]
        self._order("modifier_option", "modifier_group", before, after, "group_id")
        if self._is_whole("modifier_group", group):
            return
        of = after or before
        name = self.names.option(of["names"], of["linked_variant_id"])
        if action != "update":
            choice, costs = self._choice(of), len(name)
            word = "New option" if after else "Option taken away"
            self._thing("modifier_group", group).say(
                f"{word}: {name}{f', {choice[costs + 1 :]}' if len(choice) > costs else ''}"
            )
            return
        says = []
        if before["linked_variant_id"] != after["linked_variant_id"]:
            had = self.names.option(before["names"], before["linked_variant_id"])
            is_now = f"the dish {name}" if after["linked_variant_id"] else "no dish any more, only a word"
            says.append(f"The option {had} is {is_now}{' now' if after['linked_variant_id'] else ''}")
        else:
            says.extend(self._named(before, after, name, "option"))
            if (before["kitchen_label"] or None) != (after["kitchen_label"] or None):
                label = f"{name}, on the kitchen ticket"
                says.append(_change(label, before["kitchen_label"], after["kitchen_label"], "its name"))
        if _adds(before) != _adds(after):
            says.append(f"{name}: {_adds(before)} to {_adds(after)}")
        says.extend(self._row(before, after, _OPTION, name))
        told_of = {"names", "linked_variant_id", "kitchen_label", "price", "price_mode", *_OPTION}
        self._tell("modifier_group", group, [*says, *self._rest(before, after, told_of, name)])

    def _word(self, _action: str, before: Row, after: Row) -> None:
        code = (after or before)["code"]
        was, now = (_factor(row["factor"] if row else STANDING_FACTORS.get(code)) for row in (before, after))
        self._thing("option_word").say(_change(_WORDS.get(code, "Another word"), was, now))

    def _attachment(self, action: str, before: Row, after: Row) -> None:
        of = after or before
        kind = "item" if of["owner_kind"] == "item" else "category"
        self._order("modifier_attachment", kind, before, after, "owner_id")
        if self._is_whole(kind, of["owner_id"]):
            return
        group = self.names.of(of["group_id"])
        had, has = (bool(row) and not row["excluded"] for row in (before, after))
        says = []
        if action != "update" or had != has:
            # (one that said "not here" and is gone: the dish asks again what its category does)
            asks = has if after else not had
            every = kind == "category"
            yes, no = (
                ("Every dish asks for", "Its dishes do not ask for") if every else ("Asks for", "Does not ask for")
            )
            says.append(f"{yes} {group}" if asks else f"{no} {group} any more")
        elif (before["overrides"] or {}) != (after["overrides"] or {}):
            says.append(f"{group}: {'rules of its own here' if after['overrides'] else 'its usual rules here again'}")
        self._tell(kind, of["owner_id"], says)

    def _menu(self, action: str, before: Row, after: Row) -> None:
        if action != "update":
            return
        says = [*self._named(before, after)]
        was, now = (_hours(row.get("schedule")) for row in (before, after))
        if was != now:
            says.append(f"Hours: {now}. Before: {was}")
        if before.get("active") != after.get("active"):
            says.append("Turned on again" if after.get("active") else "Turned off")
        told_of = {"names", "active", *({"schedule"} if was != now else ())}
        self._tell("menu", after["id"], [*says, *self._rest(before, after, told_of)])

    def _section(self, action: str, before: Row, after: Row) -> None:
        of = after or before
        self._order("menu_section", "menu", before, after, "menu_id")
        if self._is_whole("menu", of["menu_id"]):
            return
        name = self.names.text(of["names"]) or GONE
        if action != "update":
            says = [f"{'New section' if after else 'Section taken away'}: {name}"]
        else:
            says = [*self._named(before, after, name, "section"), *self._rest(before, after, {"names"}, name)]
        self._tell("menu", of["menu_id"], says)

    def _entry(self, action: str, before: Row, after: Row) -> None:
        of = after or before
        self._order("menu_entry", "menu", before, after, "menu_id")
        dish, menu = of["item_id"], self.names.of(of["menu_id"])
        if self._is_whole("item", dish) or self._is_whole("menu", of["menu_id"]):
            return
        number = f", number {of['number']}" if of["number"] else ""
        if action != "update":
            own = [f"{self._own_size(dish, one)}{_dollars(price)}" for one, price in self._own_prices(of)]
            shown = "" if of["visible"] else ", not shown"
            on = f"On {menu} now{number}{shown}{f': {_some(own)}' if own else ''}"
            self._thing("item", dish).say(on if after else f"Taken off {menu}{number}")
            return
        says = []
        if before["section_id"] != after["section_id"]:
            says.append(
                f"On {menu}: from {self.names.of(before['section_id'])} to {self.names.of(after['section_id'])}"
            )
        if before["number"] != after["number"]:
            says.append(_change(f"Number on {menu}", before["number"], after["number"]))
        if before["visible"] != after["visible"]:
            says.append(f"Shown on {menu} again" if after["visible"] else f"Not shown on {menu} any more")
        if before["variant_ids"] != after["variant_ids"]:
            was, now = (
                None if row["variant_ids"] is None else _some(self._called(one) for one in row["variant_ids"])
                for row in (before, after)
            )
            says.append(_change(f"Sizes on {menu}", was, now, "all of them"))
        was_own, now_own = dict(self._own_prices(before)), dict(self._own_prices(after))
        for one in dict.fromkeys([*was_own, *now_own]):
            if was_own.get(one) != now_own.get(one):
                size = "Price" if self.names.only_size(dish) else self._called(one)
                was, now = (_dollars(own.get(one)) for own in (was_own, now_own))
                says.append(_change(f"{size} on {menu}", was, now, "none of its own"))
        told_of = {"section_id", "number", "visible", "variant_ids", "price_overrides"}
        says.extend(f"{OTHER} on {menu}" for _ in self._rest(before, after, told_of))
        self._tell("item", dish, says)

    def _called(self, size: str) -> str:
        row = self.names.rows.get(size)
        return self.names.text(row["names"]) if row is not None else GONE

    def _own_size(self, dish: str, size: str) -> str:
        return "" if self.names.only_size(dish) else f"{self._called(size)} "

    def _own_prices(self, entry: Row) -> list[tuple[str, str]]:
        return list((entry["price_overrides"] or {}).items())

    def _station(self, action: str, before: Row, after: Row) -> None:
        if action == "update":
            says = [*self._named(before, after)]
            if before["printers"] != after["printers"]:
                was, now = (", ".join(row["printers"]) for row in (before, after))
                says.append(_change("Its printers", was, now))
            self._tell("station", after["id"], [*says, *self._rest(before, after, {"names", "printers"})])

    def _ingredient(self, action: str, before: Row, after: Row) -> None:
        if action == "update":
            says = [*self._named(before, after), *self._rest(before, after, {"names"})]
            self._tell("ingredient", after["id"], says)

    def _contains(self, _action: str, before: Row, after: Row) -> None:
        """An allergen of an ingredient, or what a dish is said to contain whatever its recipe says."""
        of = after or before
        self._about(of.get("owner_id") or of["ingredient_id"], "What it contains was changed")

    def _recipe(self, _action: str, before: Row, after: Row) -> None:
        of = after or before
        recipe = self.names.rows.get(of["recipe_id"]) if "recipe_id" in of else None
        self._about(recipe["owner"] if recipe is not None else of.get("owner_id"), "Its recipe was changed")

    def _about(self, one: Any, says: str) -> None:
        """Said of a dish, of one of its sizes (the dish says it) or of an ingredient."""
        row = self.names.rows.get(one)
        if row is not None and row["table"] == "item_variant":
            one, row = row["owner"], self.names.rows.get(row["owner"])
        kind = "ingredient" if row is not None and row["table"] == "ingredient" else "item"
        if not self._is_whole(kind, one):
            self._tell(kind, one, [says])

    def _list(self, kind: str) -> None:
        self._thing(kind).say("It was changed" if kind == "allergen" else "They were changed")

    def _row(self, before: Row, after: Row, columns: Mapping[str, Any], sub: str = "") -> Iterator[str]:
        """What the plain columns of a row say, each as `columns` has it: a pair of sentences for what is on or off,
        or a label with what stands for none (`_Column`)."""
        for column, how in columns.items():
            was, now = before.get(column), after.get(column)
            if was == now:
                continue
            if isinstance(how, tuple):
                words = how[0] if now else how[1]
                yield f"{sub}: {words[0].lower()}{words[1:]}" if sub else words
            elif isinstance(how, str):
                yield f"{sub}: {how[0].lower()}{how[1:]}" if sub else how
            else:
                label = f"{sub}, {how.label[0].lower()}{how.label[1:]}" if sub else how.label
                yield _change(label, self._value(how, was), self._value(how, now), how.none)

    def _value(self, how: _Column, value: Any) -> Any:
        if value is None or how.of == "count":
            return value
        if how.of == "money":
            return _dollars(value)
        if how.of == "ids":
            return _some(self.names.of(one) for one in value)
        if how.of == "words":
            return _some(str(one) for one in value)
        return f"{how.before}{self.names.of(value)}"

    def _tell(self, kind: str, one: Any, says: Iterable[str]) -> None:
        """`says` said of one thing. A row that only stands elsewhere now has none, and makes no line."""
        words = list(says)
        if words:
            self._thing(kind, one).say(*words)


@dataclass(frozen=True)
class _Column:
    """How a column that holds something is said: the editor's label for it, what its value is (`of`: the id of
    another row, several, a count, an amount, words) and what stands where it holds nothing."""

    label: str
    of: str = "id"
    none: str = "none"
    before: str = ""


_SALE = ("On sale again", "Taken off sale")
_COURSE = "Goes to another course"
_MINUTES = _Column("Minutes to make", "count", "as its category")
_ATTRS = frozenset({"asks_price", "asks_name", "goes_with"})
_ITEM: dict[str, Any] = {
    "category_id": _Column("Category"),
    "station_id": _Column("Prints at", none="as its category"),
    "course": _COURSE,
    "active": _SALE,
    "aliases": _Column("Also called", "words"),
    "description": "Its description was changed",
    "tax_class": "Taxed another way",
    "prep_minutes": _MINUTES,
}
_PART: dict[str, Any] = {"active": _SALE}
_CATEGORY: dict[str, Any] = {
    "station_id": _Column("Its dishes cook at", none="no station"),
    "parent_id": _Column("Under", none="no other category"),
    "course": "Its dishes go to another course",
    "active": _SALE,
    "tax_class": "Taxed another way",
    "prep_minutes": _MINUTES,
}
_GROUP: dict[str, Any] = {
    "min_select": _Column("Pick at least", "count"),
    "max_select": _Column("Pick at most", "count", "any number"),
    "free_count": _Column("Free picks", "count"),
    "allow_quantity": ("Several of the same option now", "Each option only once now"),
    "source_category_id": _Column("Options come from", none="typed here", before="the dishes of "),
    "hidden_station_ids": _Column("Left off the tickets at", "ids"),
}
_OPTION: dict[str, Any] = {
    "is_default": ("The default now", "No longer the default"),
    "max_qty": _Column("At most", "count", "any number"),
    "station_id": _Column("Prints at", none="with its dish"),
    "routes_to_id": _Column("Also prints the dish at", none="nowhere else"),
    "active": _SALE,
    "cost": _Column("Costs you", "money"),
}

_SAYS: dict[str, Any] = {
    "item": _Save._item,
    "item_variant": _Save._variant,
    "category": _Save._category,
    "modifier_group": _Save._group,
    "modifier_option": _Save._option,
    "option_word": _Save._word,
    "modifier_attachment": _Save._attachment,
    "menu": _Save._menu,
    "menu_section": _Save._section,
    "menu_entry": _Save._entry,
    "station": _Save._station,
    "ingredient": _Save._ingredient,
    "ingredient_allergen": _Save._contains,
    "item_allergen_override": _Save._contains,
    "recipe": _Save._recipe,
    "recipe_component": _Save._recipe,
    "unit": lambda save, *_: save._list("unit"),
    "allergen": lambda save, *_: save._list("allergen"),
}
"""What the rows of each table say, in the order the says of one thing stand in: the dish, then its sizes, what it
asks for and where it is on the menus."""
