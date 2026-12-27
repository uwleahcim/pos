"""Editing the menu: the whole catalog as JSON, and a list of changes checked before anything is saved.

The menu editor reads `catalog()`, sends back changes such as `{"kind": "variant", "op": "put", "data": {...}}`
or `{"kind": "entry", "op": "delete", "key": "dinner:2"}`, and `apply()` makes a new `Definitions` from them.
`problems()` then runs the engine's own `menu check` plus the reference checks the database would make, so
a change that would break the menu is refused with its reasons before it reaches the store.
"""

from __future__ import annotations

import types
import typing
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, fields, is_dataclass, replace
from datetime import datetime, time
from decimal import Decimal
from typing import Any, Protocol

from ..cleaning import COURSE_ID
from ..localtime import FIRST_DAY, LAST_DAY, a_day
from ..money import money, number
from . import defs as d
from . import kitchen_names, linked
from .allergens import LEVELS
from .defs import Definitions
from .engine import MenuEngine
from .request import LineRequest
from .resolved import Problem


@dataclass(frozen=True)
class Kind:
    """One kind of definition: its class, where `Definitions` keeps it, and the key a change names it by."""

    name: str
    cls: type
    attr: str
    key: Callable[[Any], str]


class _Coded(Protocol):
    """A definition a change names by its code."""

    @property
    def code(self) -> str: ...


class _Numbered(Protocol):
    """A definition a change names by its id (`GTC:quart`, `dinner:2`)."""

    @property
    def id(self) -> str: ...


def _code(obj: _Coded) -> str:
    return obj.code


def _id(obj: _Numbered) -> str:
    return obj.id


KINDS: dict[str, Kind] = {
    k.name: k
    for k in (
        Kind("unit", d.Unit, "units", _code),
        Kind("allergen", d.Allergen, "allergens", _code),
        Kind("station", d.Station, "stations", _code),
        Kind("category", d.Category, "categories", _code),
        Kind("item", d.Item, "items", _code),
        Kind("variant", d.Variant, "variants", _id),
        Kind("group", d.Group, "groups", _code),
        Kind("word", d.Word, "words", _code),
        Kind("option", d.Option, "options", _id),
        Kind("attachment", d.Attachment, "attachments", lambda a: f"{a.owner_kind}:{a.owner}/{a.group}"),
        Kind("menu", d.Menu, "menus", _code),
        Kind("section", d.Section, "sections", _id),
        Kind("entry", d.Entry, "entries", _id),
        Kind("ingredient", d.Ingredient, "ingredients", _code),
        Kind("override", d.AllergenOverride, "overrides", lambda o: f"{o.owner_kind}:{o.owner}/{o.allergen}"),
        Kind("recipe", d.Recipe, "recipes", _id),
    )
}


class ChangeError(ValueError):
    """A change that cannot even be applied: an unknown kind, a missing field, a value of the wrong type."""


# --- JSON <-> definitions --------------------------------------------------------------------------------


def encode(value: Any) -> Any:
    """A definition as plain JSON: decimals as strings, so a price never passes through a float, and in
    plain digits whatever way the number was sent (`1E+1` is kept as a number and written `10`), as the
    editor's answer declares them (`pos.api.answers.Number`)."""
    if is_dataclass(value) and not isinstance(value, type):
        return {f.name: encode(getattr(value, f.name)) for f in fields(value)}
    if isinstance(value, Decimal):
        return format(value, "f")
    if isinstance(value, datetime):
        return value.isoformat()
    if isinstance(value, Mapping):
        return {k: encode(v) for k, v in value.items()}
    if isinstance(value, frozenset | set):
        return sorted(encode(v) for v in value)
    if isinstance(value, list | tuple):
        return [encode(v) for v in value]
    return value


def decode(cls: type, data: Mapping[str, Any]) -> Any:
    """A definition from JSON. Fields left out take their defaults; unknown fields are refused."""
    if not isinstance(data, Mapping):
        raise ChangeError(f"{cls.__name__}: expected an object")
    hints = typing.get_type_hints(cls)
    known = {f.name for f in fields(cls)}
    extra = set(data) - known
    if extra:
        raise ChangeError(f"{cls.__name__}: unknown fields {', '.join(sorted(extra))}")
    values = {name: _value(hints[name], value, f"{cls.__name__}.{name}") for name, value in data.items()}
    if cls is d.Attachment and "prices" in values.get("overrides", {}):
        # the one free-form field holding money: option prices on this attachment
        prices = values["overrides"]["prices"]
        if not isinstance(prices, Mapping):
            raise ChangeError("Attachment.overrides.prices: expected an object")
        hint = Mapping[str, Decimal]
        values["overrides"] = {**values["overrides"], "prices": _value(hint, prices, "Attachment.overrides.prices")}
    if cls is d.Attachment:
        _read_overrides(values.get("overrides") or {})
    if cls is d.Menu:
        _read_schedule(values.get("schedule") or {})
    if cls is d.Item and isinstance(values.get("names"), Mapping):
        # a ticket name typed into the one box there was (a screen not rebuilt yet, a sheet from before)
        # is the two it is read as from then on (`kitchen_names.apart`)
        values["names"] = dict(kitchen_names.apart(values["names"]))
    try:
        return cls(**values)
    except TypeError as err:  # a required field missing
        raise ChangeError(f"{cls.__name__}: {err}") from None


PRICES = {
    "Variant.base_price": False,
    "Variant.cost": False,
    "Entry.price_overrides": False,
    "Option.price": True,
    "Option.cost": False,
    "Attachment.overrides.prices": True,
}
"""The fields that hold money, and whether one may be below zero (a choice may take money off a dish). They
are dollars and cents (`pos.money`); every other number of the menu's is a measure (a factor, a weight, a
yield), which may have more places but is finite all the same."""


BELOW_ZERO = frozenset({"Option.price", "Attachment.overrides.prices", "Word.factor", "Group.word_factors"})
"""The numbers that may come below zero as far as this door goes: a choice's price (`PRICES`), and what a
one-tap word charges, which the engine's check holds between nothing and ten times the option in words of its
own (`bad_factor`). No other number of the menu's is below zero: an amount in a recipe, a yield, a scale."""

SMALLEST = Decimal("0.000001")
"""The least a measure may be when it is not nothing. An amount is divided by a yield, by a unit and by what
a piece or a millilitre weighs; one of those at next to nothing (the sweep sent a yield of 5e-324 percent)
made a cost of more digits than the hub counts with, and neither the menu nor a dish with that choice could
be priced (the audit of 2026-12-24, third batch). The database keeps no measure to more than six places."""

DIVIDED_BY = {"Unit.to_base": SMALLEST}
"""The measures that cannot be nothing, and the least each may be: how much of its base a unit is, which
every amount measured in it is divided by. The menu's database keeps a unit to six places (`unit.to_base`),
so a smaller one was kept there as nothing."""

RECIPE_OWNERS = ("item", "variant", "ingredient")

COUNTS = frozenset(
    {
        "Group.min_select",
        "Group.max_select",
        "Group.free_count",
        "Option.max_qty",
        "Category.prep_minutes",
        "Item.prep_minutes",
    }
)
"""The whole numbers that count something (choices, minutes) and are never below zero. The others only put
things in order (`sort`, a menu's `priority`, a recipe's `version`) and may be."""


def _parsed(parse: Callable[[str], Any], said: Any) -> Any:
    """What a day or a time of day in text says, or None where it says none."""
    try:
        return parse(said) if isinstance(said, str) else None
    except ValueError:
        return None


def _read_schedule(schedule: Mapping[str, Any]) -> None:
    """Refuse a menu's schedule that is no schedule. The field is free in form, and `defs.menu_open` reads it
    each time a screen asks for the menu: `from` and `to` as days, `weekly` as a list of opening times, each
    with `from` and `to` as times of day and the `days` it holds on (all seven when it names none). One it
    could not read was saved all the same, and from then on no screen got its menu (the audit of 2026-12-24,
    third batch). What a schedule says besides is kept as it came."""
    where = "Menu.schedule"
    for end in ("from", "to"):
        if schedule.get(end) not in (None, "") and _parsed(a_day, schedule[end]) is None:
            raise ChangeError(f"{where}.{end}: expected a day like 2026-11-21")
    weekly = schedule.get("weekly")
    if weekly is None:
        return
    if not isinstance(weekly, list | tuple):
        raise ChangeError(f"{where}.weekly: expected a list of opening times")
    for window in weekly:
        if not isinstance(window, Mapping):
            raise ChangeError(f"{where}.weekly: an opening time is an object with from and to")
        days = window.get("days", ())
        if not isinstance(days, list | tuple) or not all(type(day) is int and 1 <= day <= 7 for day in days):
            raise ChangeError(f"{where}.weekly.days: expected a list of days, 1 (Monday) to 7 (Sunday)")
        for end in ("from", "to"):
            at = _parsed(time.fromisoformat, window.get(end))
            if at is None or at.tzinfo is not None:  # the restaurant's clock names no zone to hold one against
                raise ChangeError(f"{where}.weekly.{end}: expected a time of day like 11:00")


def _read_overrides(overrides: Mapping[str, Any]) -> None:
    """Refuse what an attachment overrides of its group where the engine could not read it: `hidden` a list
    of choices, `min` and `max` whole numbers (`max` may be none: no limit), `default` a choice, and for a
    combo's slot which of the dish's own groups are asked (`expose_linked_groups`: all, none or a list) and
    what they start at (`child_defaults`). Each was read as if well made every time a screen asked for the
    menu; one that was not stopped the save with a 500 or, worse, was saved and stopped the menu (the audit
    of 2026-12-24, third batch). `prices` is read with the other money (`decode`); the rest is kept as it came."""
    where = "Attachment.overrides"

    def codes(value: Any) -> bool:
        return isinstance(value, list | tuple) and all(isinstance(code, str) for code in value)

    def count(value: Any) -> bool:
        return type(value) is int and value >= 0

    if "hidden" in overrides and not codes(overrides["hidden"]):
        raise ChangeError(f"{where}.hidden: expected a list of choices")
    if "min" in overrides and not count(overrides["min"]):
        raise ChangeError(f"{where}.min: expected a whole number, 0 or more")
    if overrides.get("max") is not None and not count(overrides["max"]):
        raise ChangeError(f"{where}.max: expected a whole number, 0 or more, or none")
    if overrides.get("default") is not None and not isinstance(overrides["default"], str):
        raise ChangeError(f"{where}.default: expected a choice")
    asked = overrides.get("expose_linked_groups", "all")
    if not (isinstance(asked, str) and asked in ("all", "none")) and not codes(asked):
        raise ChangeError(f"{where}.expose_linked_groups: expected all, none or a list of groups")
    starts = overrides.get("child_defaults")
    if starts is not None and not (isinstance(starts, Mapping) and codes(list(starts.values()))):
        raise ChangeError(f"{where}.child_defaults: expected an object of group and choice")


def _value(tp: Any, value: Any, where: str) -> Any:
    origin, args = typing.get_origin(tp), typing.get_args(tp)
    if origin in (types.UnionType, typing.Union):
        if value is None and type(None) in args:
            return None
        (inner,) = [a for a in args if a is not type(None)]
        return _value(inner, value, where)
    if tp is Any:
        return value
    if tp is Decimal:
        got = number(value)
        if got is None:
            raise ChangeError(f"{where}: {value!r} is not a number")
        if where in PRICES and money(value, signed=PRICES[where]) is None:
            raise ChangeError(f"{where}: {value!r} is not an amount in dollars and cents")
        if got < 0 and where not in BELOW_ZERO:
            raise ChangeError(f"{where}: {value!r} is below zero")
        if where in DIVIDED_BY and got < DIVIDED_BY[where]:
            raise ChangeError(f"{where}: expected {DIVIDED_BY[where]} or more")
        if got and abs(got) < SMALLEST and where not in PRICES:
            raise ChangeError(f"{where}: {value!r} is too small to count with: {SMALLEST} or more, or 0")
        return got
    if tp is datetime:
        at = _parsed(datetime.fromisoformat, str(value))
        if at is None or not FIRST_DAY <= at.date() <= LAST_DAY:
            # the calendar's first and last days are no hour at all in most zones, and the store writes a
            # time as the hour it is in London: a time is from 1900 to 2999, as a day is (`localtime.a_day`)
            raise ChangeError(f"{where}: {value!r} is not a time")
        return at
    if tp is bool:
        if not isinstance(value, bool):
            raise ChangeError(f"{where}: expected true or false")
        return value
    if tp is int:
        if isinstance(value, bool) or not isinstance(value, int):
            raise ChangeError(f"{where}: expected a whole number")
        if value < 0 and where in COUNTS:
            raise ChangeError(f"{where}: expected 0 or more")
        return value
    if tp is str:
        if not isinstance(value, str):
            raise ChangeError(f"{where}: expected text")
        return value
    if origin in (tuple, frozenset):
        if not isinstance(value, list | tuple):
            raise ChangeError(f"{where}: expected a list")
        return origin(_value(args[0], v, where) for v in value)
    if origin is Mapping:
        if not isinstance(value, Mapping):
            raise ChangeError(f"{where}: expected an object")
        return {str(k): _value(args[1], v, where) for k, v in value.items()}
    if isinstance(tp, type) and is_dataclass(tp):
        return decode(tp, value)
    raise ChangeError(f"{where}: cannot read {tp}")  # pragma: no cover - a new field type in defs.py


def catalog(defs: Definitions) -> dict[str, list[dict[str, Any]]]:
    """Every definition, by kind, in the order the editor shows them."""
    out: dict[str, list[dict[str, Any]]] = {}
    for kind in KINDS.values():
        held = getattr(defs, kind.attr)
        values = held.values() if isinstance(held, dict) else held
        out[kind.name] = [{"key": kind.key(v), **encode(v)} for v in values]
    return out


# --- changes ---------------------------------------------------------------------------------------------


def copy_of(defs: Definitions) -> Definitions:
    """A copy whose collections can change without touching the menu being sold from."""
    new = Definitions(defs.localizer)
    for kind in KINDS.values():
        held = getattr(defs, kind.attr)
        setattr(new, kind.attr, dict(held) if isinstance(held, dict) else list(held))
    return new


def _with_ids(kind: str, data: Mapping[str, Any]) -> dict[str, Any]:
    """Fill the ids that follow from codes, so the editor can send a new size as {item, code, ...}."""
    data = dict(data)
    if kind == "variant" and "id" not in data and {"item", "code"} <= data.keys():
        data["id"] = f"{data['item']}:{data['code']}"
    if kind == "option" and "id" not in data and {"group", "code"} <= data.keys():
        data["id"] = f"{data['group']}:{data['code']}"
    if kind == "recipe" and "id" not in data and {"owner", "version"} <= data.keys():
        data["id"] = f"{data['owner']}@{data['version']}"
    return data


def apply(defs: Definitions, changes: Sequence[Mapping[str, Any]]) -> Definitions:
    """A new `Definitions` with the changes made in order. `put` adds or replaces a definition by its key;
    `delete` removes one, and with `"cascade": true` an item takes its sizes, menu entries, modifier
    attachments, allergen overrides and recipes with it, and a modifier group its options and attachments.
    A group whose options come from a category then gets the options the category's dishes call for
    (`linked.sync`), so a dish added to the category is offered where the category is."""
    new = copy_of(defs)
    for n, change in enumerate(changes, 1):
        if not isinstance(change, Mapping):
            raise ChangeError(f"change {n}: expected an object")
        kind = KINDS.get(str(change.get("kind")))
        if kind is None:
            raise ChangeError(f"change {n}: unknown kind {change.get('kind')!r}; one of {', '.join(KINDS)}")
        held = getattr(new, kind.attr)
        op = change.get("op")
        if op == "put":
            data = change.get("data")
            if data is not None and not isinstance(data, Mapping):
                # it was made into an object whatever it was, which a truth value or a number stopped with
                # a 500, and a list of pairs was read as one (the audit of 2026-12-24, third batch)
                raise ChangeError(f"change {n}: data: expected an object")
            try:
                obj = decode(kind.cls, _with_ids(kind.name, data or {}))
            except ChangeError as err:
                raise ChangeError(f"change {n}: {err}") from None
            key = kind.key(obj)
            if isinstance(held, dict):
                held[key] = obj
            else:
                held[:] = [v for v in held if kind.key(v) != key]
                held.append(obj)
        elif op == "delete":
            key = str(change.get("key", ""))
            if isinstance(held, dict):
                found = held.pop(key, None) is not None
            else:
                kept = [v for v in held if kind.key(v) != key]
                found, held[:] = len(kept) != len(held), kept
            if not found:
                raise ChangeError(f"change {n}: no {kind.name} {key!r}")
            if change.get("cascade"):
                _cascade(new, kind.name, key)
        else:
            raise ChangeError(f"change {n}: op must be put or delete")
    linked.sync(new)
    _forget_gone_dishes(new)
    return new


def _forget_gone_dishes(defs: Definitions) -> None:
    """A dish that was deleted is no longer suggested by the others (`Item.goes_with`): whoever deletes it,
    with whatever app, the menu keeps no name of a dish that is not there. A dish taken off sale keeps its
    place in the lists (it is suggested again once it is back on); the menu the screens read leaves it out."""
    for code, item in list(defs.items.items()):
        named = item.attrs.get("goes_with")
        if not isinstance(named, (list, tuple)):
            continue  # nothing named, or not a list at all: `problems` says so
        kept = [c for c in named if not isinstance(c, str) or c in defs.items]
        if len(kept) == len(named):
            continue
        attrs = {k: v for k, v in item.attrs.items() if k != "goes_with"}
        defs.items[code] = replace(item, attrs={**attrs, **({"goes_with": kept} if kept else {})})


def _cascade(defs: Definitions, kind: str, key: str) -> None:
    if kind == "item":
        gone = {vid for vid, v in defs.variants.items() if v.item == key}
        for vid in gone:
            del defs.variants[vid]
        defs.entries = [e for e in defs.entries if e.item != key]
        defs.attachments = [a for a in defs.attachments if not (a.owner_kind == "item" and a.owner == key)]
        owners = {key} | gone
        defs.overrides = [o for o in defs.overrides if o.owner not in owners]
        defs.recipes = [r for r in defs.recipes if not (r.owner_kind in ("item", "variant") and r.owner in owners)]
    elif kind == "group":
        for oid in [oid for oid, o in defs.options.items() if o.group == key]:
            del defs.options[oid]
        defs.attachments = [a for a in defs.attachments if a.group != key]


# --- checks ----------------------------------------------------------------------------------------------


def problems(defs: Definitions) -> tuple[list[Problem], list[Problem]]:
    """(errors, warnings) for a whole menu: the engine's `menu check` plus every reference between
    definitions. Errors stop a save; warnings (codes starting with warn_) are shown and allowed."""
    found = _references(defs)
    if not found:  # the engine resolves dishes while checking, which needs the references whole
        found = _reckoned(defs)
    errors = [p for p in found if not p.code.startswith("warn_")]
    warnings = [p for p in found if p.code.startswith("warn_")]
    return errors, warnings


def _reckoned(defs: Definitions) -> list[Problem]:
    """The engine's `menu check`, and then every size resolved the way a screen's menu resolves it. Each
    measure of a recipe is a number the hub takes by itself, of up to twelve digits either side of the point
    and as small as one likes. A dish's cost is several of them multiplied and divided (the amount, the unit,
    the scale, the yield, what the ingredient costs), and one so large it cannot be written as money stopped
    `GET /menu` for every screen: a yield of next to nothing was saved, and no screen got its menu after
    (the audit of 2026-12-24, third batch). So no menu is kept unless every size on it can be costed."""
    engine = MenuEngine(defs)
    try:
        found = engine.check()
    except ArithmeticError:  # the check costs the dishes a free-from claim is on, and divides by the units
        return [Problem("bad_measure", "a measure in a recipe is too large or too small to work a cost out of")]
    if any(not p.code.startswith("warn_") for p in found):
        return found
    for variant in defs.variants.values():
        try:
            engine.resolve(LineRequest(variant.id))
        except ArithmeticError:
            said = "its cost cannot be worked out: a measure in its recipe is too large or too small"
            found.append(Problem("bad_measure", f"size {variant.id}: {said}"))
    return found


def _references(defs: Definitions) -> list[Problem]:
    out: list[Problem] = []

    def need(where: str, what: str, ref: str | None, held: Mapping[str, Any]) -> None:
        if ref is not None and ref not in held:
            out.append(Problem("unknown_reference", f"{where}: {what} {ref!r} does not exist"))

    def course(where: str, named: Any) -> None:
        # The course is one of the location's, which is a setting and no part of the menu: whether there is
        # such a course is not asked here, and a dish sent to one that was taken off the list since goes where
        # a dish with none goes (docs/own-course.md). What is held to is what a course's id may be at all.
        if named is not None and not (isinstance(named, str) and COURSE_ID.match(named)):
            out.append(Problem("bad_course", f"{where}: its course must be one of the location's courses"))

    for c in defs.categories.values():
        need(f"category {c.code}", "parent category", c.parent, defs.categories)
        need(f"category {c.code}", "station", c.station, defs.stations)
        course(f"category {c.code}", c.course)
    for i in defs.items.values():
        need(f"item {i.code}", "category", i.category, defs.categories)
        need(f"item {i.code}", "station", i.station, defs.stations)
        course(f"item {i.code}", i.course)
        named = i.attrs.get("goes_with")
        if named is None:
            continue
        if not isinstance(named, (list, tuple)) or not all(isinstance(c, str) and c for c in named):
            out.append(Problem("bad_goes_with", f"item {i.code}: what it goes with must be a list of dishes"))
        elif len(named) > d.GOES_WITH_MOST:
            out.append(
                Problem(
                    "too_many_goes_with",
                    f"item {i.code}: it goes with {len(named)} dishes; a dish can suggest {d.GOES_WITH_MOST} at most",
                )
            )
        elif i.code in named or len(set(named)) != len(named):
            out.append(Problem("bad_goes_with", f"item {i.code}: it cannot go with itself, or with a dish twice"))
    for v in defs.variants.values():
        need(f"size {v.id}", "item", v.item, defs.items)
        if v.id != f"{v.item}:{v.code}":
            out.append(Problem("bad_id", f"size {v.id}: the id must be {v.item}:{v.code}"))
    for g in defs.groups.values():
        need(f"group {g.code}", "category", g.source_category, defs.categories)
        for station in g.hidden_at or ():
            need(f"group {g.code}", "station", station, defs.stations)
    for o in defs.options.values():
        need(f"option {o.id}", "group", o.group, defs.groups)
        need(f"option {o.id}", "station", o.station, defs.stations)
        need(f"option {o.id}", "station", o.routes_to, defs.stations)
        for asked in o.child_groups:
            need(f"option {o.id}", "group", asked, defs.groups)
        if o.id != f"{o.group}:{o.code}":
            out.append(Problem("bad_id", f"option {o.id}: the id must be {o.group}:{o.code}"))
    out.extend(_endless_questions(defs))
    for a in defs.attachments:
        need(f"attachment on {a.owner}", "group", a.group, defs.groups)
        need(
            f"attachment of {a.group}", a.owner_kind, a.owner, defs.items if a.owner_kind == "item" else defs.categories
        )
    for s in defs.sections.values():
        need(f"section {s.id}", "menu", s.menu, defs.menus)
        need(f"section {s.id}", "parent section", s.parent, defs.sections)
    for e in defs.entries:
        need(f"entry {e.id}", "menu", e.menu, defs.menus)
        need(f"entry {e.id}", "section", e.section, defs.sections)
        need(f"entry {e.id}", "item", e.item, defs.items)
        for vid in (e.variants or ()) + tuple(e.price_overrides):
            need(f"entry {e.id}", "size", vid, defs.variants)
    for ov in defs.overrides:
        need(f"allergen override on {ov.owner}", "allergen", ov.allergen, defs.allergens)
        need("allergen override", ov.owner_kind, ov.owner, defs.items if ov.owner_kind == "item" else defs.variants)
        if ov.level not in LEVELS:
            # in memory the word was saved and no dish it is on could be priced; PostgreSQL's own type for
            # the column refused it, with no words for the editor (the audit of 2026-12-10, fourth pass)
            said = f"it must say {', '.join(LEVELS[:-1])} or {LEVELS[-1]}, not {ov.level!r}"
            out.append(Problem("bad_level", f"allergen override on {ov.owner} for {ov.allergen}: {said}"))
    for r in defs.recipes:
        if r.id != f"{r.owner}@{r.version}":
            out.append(Problem("bad_id", f"recipe {r.id}: the id must be {r.owner}@{r.version}"))
        if r.owner_kind not in RECIPE_OWNERS:
            # in memory it was saved; PostgreSQL's store looks the kind up in these three and fell over
            said = f"a recipe is an item's, a variant's or an ingredient's, not a {r.owner_kind!r}'s"
            out.append(Problem("bad_owner", f"recipe {r.id}: {said}"))
    seen: set[str] = set()
    for kind in ("attachment", "entry", "override", "recipe"):
        k = KINDS[kind]
        for v in getattr(defs, k.attr):
            key = f"{kind}:{k.key(v)}"
            if key in seen:
                out.append(Problem("duplicate", f"{kind} {k.key(v)} appears twice"))
            seen.add(key)
    return out


def _endless_questions(defs: Definitions) -> list[Problem]:
    """A choice can ask a further question (`Option.child_groups`). One that leads back to the question it
    is a choice of has no end: the engine asks a question's default choices their own questions as it
    resolves a dish, so a menu with such a choice could not be read, priced or listed until the choice was
    put back (the audit of 2026-12-10, fourth pass, finding 3). Any way back is refused, by a default or
    not, as the engine refuses a dish that offers itself. A choice that is switched off asks nothing."""
    asks: dict[str, set[str]] = {}
    for option in defs.options.values():
        if option.active:
            asks.setdefault(option.group, set()).update(option.child_groups)
    found: list[Problem] = []
    done: set[str] = set()
    for first in sorted(asks):
        if first in done:
            continue
        path = [first]  # the questions from the first to the one being looked at, and what each has left to ask
        left = [iter(sorted(asks[first]))]
        while path:
            asked = next(left[-1], None)
            if asked is None:
                done.add(path.pop())
                left.pop()
            elif asked in path:
                way = " -> ".join([*path[path.index(asked) :], asked])
                found.append(Problem("cycle", f"a choice asks its own question again: {way}"))
            elif asked not in done:
                path.append(asked)
                left.append(iter(sorted(asks.get(asked, ()))))
    return found


def problem_out(p: Problem) -> dict[str, Any]:
    return {"code": p.code, "message": p.message}
