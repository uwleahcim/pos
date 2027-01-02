"""The menu's history in words (docs/menu-editor-look.md, "The history says what was changed"): what the hub makes of
the rows its saves left in the audit log. The rows here are the ones a save really writes (`pos.menu.store._write`),
with what goes to the database left out; the reading of the log itself is tried against PostgreSQL at the foot."""

from __future__ import annotations

import os
import re
from dataclasses import fields, is_dataclass, replace
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal as D

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.defs import (
    Attachment,
    Category,
    Definitions,
    Entry,
    Group,
    Item,
    Menu,
    Option,
    Section,
    Station,
    Variant,
    Word,
)
from pos.menu.fixtures.example import build_example
from pos.menu.history import LINES_MOST, named_row, told
from pos.menu.service import MenuService
from pos.menu.store import ORDER, _Ids, _remember, _rows, _write
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from ..conftest import office

NOON = datetime(2026, 12, 8, 17, 30, tzinfo=UTC)


class Paper:
    """The database a save writes to, of which only the log is kept."""

    def __init__(self, book: Book, at: datetime) -> None:
        self.book, self.at = book, at

    def execute(self, sql: str, params=None) -> Paper:
        if sql.startswith("INSERT INTO audit_log"):
            actor, table, row_id, action, before, after = params
            row = {"id": len(self.book.log) + 1, "at": self.at, "actor": actor, "table_name": table, "row_id": row_id}
            self.book.log.append(
                {**row, "action": action, "before": before and before.obj, "after": after and after.obj}
            )
        return self

    def fetchone(self) -> dict[str, int]:
        return {"rev": len(self.book.log)}


class Book:
    """A menu saved again and again, with the log of it."""

    def __init__(self, defs: Definitions) -> None:
        self.log: list[dict] = []
        self.kept: dict[str, list[dict]] = {name: [] for name in ORDER}
        self.saves = 0
        self.write(defs, actor="import")

    def save(self, defs: Definitions, actor: str | None = "Mike (s3)") -> list[dict]:
        """The lines of this save alone."""
        self.write(defs, actor)
        newest = self.all()["saves"][0]
        assert newest["more"] == 0
        return newest["lines"]

    def write(self, defs: Definitions, actor: str | None = "Mike (s3)") -> None:
        self.saves += 1
        start = len(self.log)
        _write(Paper(self, NOON + timedelta(minutes=self.saves)), self.kept, defs, actor)
        # what stands in the database now: the rows as the log wrote them
        for row in self.log[start:]:
            table = self.kept[row["table_name"]]
            at = [i for i, have in enumerate(table) if self._id(have) == row["row_id"]]
            if row["action"] == "insert":
                table.append(row["after"])
            elif row["action"] == "update":
                table[at[0]] = row["after"]
            else:
                del table[at[0]]

    @staticmethod
    def _id(row: dict) -> str:
        return str(row["id"] if "id" in row else row.get("code") or f"{row['ingredient_id']}/{row['allergen_code']}")

    def named(self) -> dict:
        """What the log points at, as `history_rows` finds it: the menu as it stands, and what is gone from the log."""
        gone = {r["row_id"]: named_row(r["table_name"], r["before"]) for r in self.log if r["action"] == "delete"}
        there = {str(row["id"]): named_row(name, row) for name in ORDER for row in self.kept[name] if "id" in row}
        return {**gone, **there}

    def all(self, saves: int = 30, **more) -> dict:
        return told(self.log, self.named(), saves, **more)


def menu(*instead) -> Definitions:
    """A small menu; what is handed in stands in the place of the one of the same code."""
    things = [
        Station("wok1", {"en": "Wok 1"}),
        Station("wok2", {"en": "Wok 2"}),
        Category("apps", {"en": "Appetizers"}, station="wok1", sort=0),
        Category("mains", {"en": "Chef's Specials"}, station="wok1", sort=1),
        Item("EGGROLL", "apps", {"en": "Egg Roll (2)"}, sort=0),
        Item("GTC", "mains", {"en": "General Tso's Chicken"}, sort=0),
        Item("BEEF", "mains", {"en": "Beef with Broccoli"}, sort=1),
        Variant("EGGROLL:regular", "EGGROLL", "regular", {"en": "Regular"}, D("4.95")),
        Variant("GTC:pint", "GTC", "pint", {"en": "Pint"}, D("13.95"), sort=0),
        Variant("GTC:quart", "GTC", "quart", {"en": "Quart"}, D("24.95"), sort=1),
        Variant("BEEF:regular", "BEEF", "regular", {"en": "Regular"}, D("16")),
        Group("rice", {"en": "Rice"}, min_select=1, max_select=1),
        Option("rice:white", "rice", "white", {"en": "White rice"}, is_default=True, sort=0),
        Option("rice:brown", "rice", "brown", {"en": "Brown rice"}, price=D("1.50"), sort=1),
        Attachment("item", "GTC", "rice"),
        Menu("dinner", {"en": "Dinner"}, ("pos",)),
        Menu("lunch", {"en": "Lunch"}, ("pos",), {"weekly": [{"days": [1, 2, 3], "from": "11:00", "to": "15:00"}]}),
        Section("dinner/apps", "dinner", {"en": "Appetizers"}),
        Section("dinner/mains", "dinner", {"en": "Chef's Specials"}, sort=1),
        Section("lunch/specials", "lunch", {"en": "Lunch Specials"}),
        Entry("dinner:1", "dinner", "dinner/apps", "EGGROLL", "1"),
        Entry("dinner:87", "dinner", "dinner/mains", "GTC", "87"),
    ]
    named = {_place(thing): thing for thing in things}
    for thing in instead:
        named[_place(thing)] = thing
    return Definitions().add(*named.values())


def _place(thing) -> tuple:
    if isinstance(thing, Attachment):
        return ("attachment", thing.owner_kind, thing.owner, thing.group)
    return (type(thing).__name__, getattr(thing, "id", None) or thing.code)


def without(defs: Definitions, *codes: str) -> Definitions:
    """`defs` without these dishes and all that is theirs."""
    return Definitions().add(
        *defs.stations.values(),
        *defs.categories.values(),
        *(i for i in defs.items.values() if i.code not in codes),
        *(v for v in defs.variants.values() if v.item not in codes),
        *defs.groups.values(),
        *defs.options.values(),
        *(a for a in defs.attachments if a.owner not in codes),
        *defs.menus.values(),
        *defs.sections.values(),
        *(e for e in defs.entries if e.item not in codes),
    )


def changed(what: str, *says: str) -> dict:
    return {"what": what, "did": "changed", "says": list(says)}


GTC, QUART = "General Tso's Chicken", "GTC:quart"


# --- what a save is said to have changed -----------------------------------------------------------------


@pytest.mark.parametrize(
    ("now", "line"),
    [
        # a price, by its size where the dish has several
        (
            [Variant(QUART, "GTC", "quart", {"en": "Quart"}, D("25.95"), sort=1)],
            changed(GTC, "Quart: $24.95 to $25.95"),
        ),
        (
            [Variant("EGGROLL:regular", "EGGROLL", "regular", {"en": "Regular"}, D("1250"))],
            changed("Egg Roll (2)", "Price: $4.95 to $1,250.00"),
        ),
        # what it costs to make: typed, and nobody had
        (
            [Variant("BEEF:regular", "BEEF", "regular", {"en": "Regular"}, D("16"), cost=D("4.2"))],
            changed("Beef with Broccoli", "Cost to make: $4.20, none before"),
        ),
        # a size that is new, one that is called something else, one nobody can order now
        (
            [Variant("BEEF:lunch", "BEEF", "lunch", {"en": "Lunch size"}, D("9.95"), sort=1)],
            changed("Beef with Broccoli", "New size: Lunch size, $9.95"),
        ),
        (
            [Variant(QUART, "GTC", "quart", {"en": "Large", "zh": "大"}, D("24.95"), sort=1, active=False)],
            changed(
                GTC, "The size Quart is Large now", "Large, Chinese name: 大, none before", "Large: taken off sale"
            ),
        ),
        # the dish itself
        (
            [Item("GTC", "apps", {"en": "General Gao's Chicken", "zh": "左宗雞", "kitchen": "GAO"}, station="wok2")],
            changed(
                "General Gao's Chicken",
                "Name: General Tso's Chicken to General Gao's Chicken",
                "Chinese name: 左宗雞, none before",
                "On the kitchen ticket, English: GAO, none before",
                "Category: Chef's Specials to Appetizers",
                "Prints at: Wok 2, as its category before",
            ),
        ),
        ([Item("GTC", "mains", {"en": GTC}, active=False)], changed(GTC, "Taken off sale")),
        (
            [Item("GTC", "mains", {"en": GTC}, attrs={"goes_with": ["EGGROLL", "BEEF"], "asks_price": True})],
            changed(
                GTC, "Its price is typed when it is rung", "Goes with: Egg Roll (2), Beef with Broccoli, none before"
            ),
        ),
        ([Item("GTC", "mains", {"en": GTC}, course="2")], changed(GTC, "Goes to another course")),
        # what it asks for, and where it stands
        ([Attachment("item", "BEEF", "rice")], changed("Beef with Broccoli", "Asks for Rice")),
        ([Attachment("item", "GTC", "rice", excluded=True)], changed(GTC, "Does not ask for Rice any more")),
        ([Attachment("item", "GTC", "rice", {"min": 0})], changed(GTC, "Rice: rules of its own here")),
        (
            [Entry("dinner:87", "dinner", "dinner/apps", "GTC", "88", visible=False)],
            changed(
                GTC,
                "On Dinner: from Chef's Specials to Appetizers",
                "Number on Dinner: 87 to 88",
                "Not shown on Dinner any more",
            ),
        ),
        (
            [Entry("dinner:87", "dinner", "dinner/mains", "GTC", "87", price_overrides={QUART: D("22")})],
            changed(GTC, "Quart on Dinner: $22.00, none of its own before"),
        ),
        (
            [Entry("lunch:12", "lunch", "lunch/specials", "GTC", "12", price_overrides={"GTC:pint": D("9.95")})],
            changed(GTC, "On Lunch now, number 12: Pint $9.95"),
        ),
        # an option group and its options
        (
            [Option("rice:brown", "rice", "brown", {"en": "Brown rice"}, price=D("2"), sort=1)],
            changed("Option group: Rice", "Brown rice: +$1.50 to +$2.00"),
        ),
        (
            [
                Option("rice:brown", "rice", "brown", {"en": "Brown rice"}, price_mode="free", sort=1, is_default=True),
                Option("rice:white", "rice", "white", {"en": "White rice"}, sort=0, active=False),
            ],
            changed(
                "Option group: Rice",
                "White rice: no longer the default",
                "White rice: taken off sale",
                "Brown rice: +$1.50 to free",
                "Brown rice: the default now",
            ),
        ),
        (
            [Option("rice:fried", "rice", "fried", {"en": "Fried rice"}, price=D("2.5"), sort=2)],
            changed("Option group: Rice", "New option: Fried rice, +$2.50"),
        ),
        (
            [Group("rice", {"en": "Choice of rice"}, min_select=0, max_select=None, free_count=1, hidden_at=("wok1",))],
            changed(
                "Option group: Choice of rice",
                "Name: Rice to Choice of rice",
                "Pick at least: 1 to 0",
                "Pick at most: any number, 1 before",
                "Free picks: 0 to 1",
                "Left off the tickets at: Wok 1, none before",
            ),
        ),
        # a category, a menu, a station, what the words charge
        (
            [Category("apps", {"en": "Starters"}, station="wok2", sort=0)],
            changed("Category: Starters", "Name: Appetizers to Starters", "Its dishes cook at: Wok 1 to Wok 2"),
        ),
        ([Attachment("category", "apps", "rice")], changed("Category: Appetizers", "Every dish asks for Rice")),
        (
            [Menu("lunch", {"en": "Lunch"}, ("pos",))],
            changed("Menu: Lunch", "Hours: always. Before: Mon to Wed, 11 AM to 3 PM"),
        ),
        (
            [Section("lunch/soups", "lunch", {"en": "Soups"}, sort=1)],
            changed("Menu: Lunch", "New section: Soups"),
        ),
        ([Station("wok2", {"en": "Wok 2, back"})], changed("Station: Wok 2, back", "Name: Wok 2 to Wok 2, back")),
        (
            [Word("extra", D("1.5"))],
            {"what": "What Extra, On the side and Light charge", "did": "changed", "says": ["Extra: 2× to 1½×"]},
        ),
    ],
)
def test_a_change_is_said_of_the_thing_it_is_on(now, line):
    assert Book(menu()).save(menu(*now)) == [line]


def test_a_new_dish_is_one_line_with_all_that_came_with_it():
    lines = Book(menu()).save(
        menu(
            Item("CRAB", "apps", {"en": "Crab Rangoon"}, sort=1),
            Variant("CRAB:small", "CRAB", "small", {"en": "Small"}, D("6.95"), sort=0),
            Variant("CRAB:large", "CRAB", "large", {"en": "Large"}, D("11.95"), sort=1),
            Entry("dinner:2", "dinner", "dinner/apps", "CRAB", "2"),
            Entry("lunch:2", "lunch", "lunch/specials", "CRAB", "2"),
            Attachment("item", "CRAB", "rice"),
        )
    )
    assert lines == [
        {
            "what": "New dish: Crab Rangoon",
            "did": "added",
            "says": ["Appetizers", "Small $6.95, Large $11.95", "On Dinner, Lunch", "Asks for Rice"],
        }
    ]


def test_a_dish_that_was_deleted_says_what_it_sold_for():
    lines = Book(menu()).save(without(menu(), "GTC", "EGGROLL"))
    assert lines == [
        {"what": "Dish deleted: Egg Roll (2)", "did": "removed", "says": ["Appetizers", "$4.95"]},
        {"what": f"Dish deleted: {GTC}", "did": "removed", "says": ["Chef's Specials", "Pint $13.95, Quart $24.95"]},
    ]


def test_a_new_group_says_its_options_and_a_new_category_its_place():
    lines = Book(menu()).save(
        menu(
            Category("soups", {"en": "Soups"}, sort=2),
            Group("sauce", {"en": "Sauce"}, sort=1),
            Option("sauce:hot", "sauce", "hot", {"en": "Hot"}, sort=0),
            Option("sauce:duck", "sauce", "duck", {"en": "Duck sauce"}, price=D("0.5"), sort=1),
        )
    )
    assert lines == [
        {"what": "New category: Soups", "did": "added", "says": []},
        {"what": "New option group: Sauce", "did": "added", "says": ["Hot, Duck sauce +$0.50"]},
    ]


def test_another_order_is_said_once_and_not_of_each_dish_it_moved():
    book = Book(menu())
    lines = book.save(
        menu(
            Item("GTC", "mains", {"en": GTC}, sort=5),
            Item("BEEF", "mains", {"en": "Beef with Broccoli"}, sort=2),
            Variant("GTC:pint", "GTC", "pint", {"en": "Pint"}, D("13.95"), sort=2),
            Option("rice:white", "rice", "white", {"en": "White rice"}, is_default=True, sort=3),
            Section("dinner/apps", "dinner", {"en": "Appetizers"}, sort=4),
        )
    )
    assert lines == [
        changed(GTC, "Its sizes stand in another order"),
        changed("Category: Chef's Specials", "Its dishes stand in another order"),
        changed("Option group: Rice", "Its options stand in another order"),
        changed("Menu: Dinner", "It stands in another order"),
    ]
    # a dish that comes in between moves the ones after it, and nobody put those in another order
    lines = book.save(
        menu(
            Item("GTC", "mains", {"en": GTC}, sort=6),
            Item("BEEF", "mains", {"en": "Beef with Broccoli"}, sort=2),
            Item("DUCK", "mains", {"en": "Peking Duck"}, sort=3),
            Variant("GTC:pint", "GTC", "pint", {"en": "Pint"}, D("13.95"), sort=2),
            Variant("DUCK:whole", "DUCK", "whole", {"en": "Whole"}, D("45")),
            Option("rice:white", "rice", "white", {"en": "White rice"}, is_default=True, sort=3),
            Section("dinner/apps", "dinner", {"en": "Appetizers"}, sort=4),
        )
    )
    assert [line["what"] for line in lines] == ["New dish: Peking Duck"]


def test_what_is_gone_since_keeps_the_name_it_had():
    book = Book(menu())
    book.save(menu(Variant(QUART, "GTC", "quart", {"en": "Quart"}, D("25.95"), sort=1)))
    book.save(without(menu(), "GTC"), actor="Holly (s4)")
    deleted, dearer, first = book.all()["saves"]
    assert dearer["lines"] == [changed(GTC, "Quart: $24.95 to $25.95")]
    assert deleted["lines"][0]["what"] == f"Dish deleted: {GTC}"
    assert (deleted["by"], dearer["by"], first["by"]) == ("Holly", "Mike", "an import of the menu")


def test_an_option_that_is_a_dish_is_called_what_the_dish_is():
    linked = Option("rice:egg", "rice", "egg", {}, price_mode="linked", linked_variant="EGGROLL:regular", sort=2)
    assert Book(menu()).save(menu(linked)) == [
        changed("Option group: Rice", "New option: Egg Roll (2), at the dish's price")
    ]


# --- the list ------------------------------------------------------------------------------------------


def test_each_save_says_when_and_by_whom_newest_first():
    book = Book(menu())
    book.save(menu(Item("GTC", "mains", {"en": GTC}, active=False)))
    book.save(menu(), actor=None)
    saves = book.all()["saves"]
    assert [(s["by"], s["lines"][0]["says"]) for s in saves[:2]] == [
        ("nobody named", ["On sale again"]),
        ("Mike", ["Taken off sale"]),
    ]
    assert [s["at"] for s in saves] == [(NOON + timedelta(minutes=n)).isoformat() for n in (3, 2, 1)]
    ids = [s["save"] for s in saves]
    assert ids == sorted(ids, reverse=True) and ids[0] == book.log[-1]["id"]


def test_a_long_save_says_how_many_more_there_were():
    dishes = [Item(f"D{n}", "apps", {"en": f"Dish {n}"}, sort=n + 10) for n in range(LINES_MOST + 7)]
    book = Book(menu())
    book.write(menu(*dishes, *(Variant(f"{d.code}:one", d.code, "one", {"en": "One"}, D(5)) for d in dishes)))
    newest = book.all()["saves"][0]
    assert (len(newest["lines"]), newest["more"]) == (LINES_MOST, 7)


def test_a_page_says_whether_there_is_an_older_one():
    book = Book(menu())
    for sale in (False, True, False):
        book.save(menu(Item("GTC", "mains", {"en": GTC}, active=sale)))
    assert (len(book.all(4)["saves"]), book.all(4)["older"]) == (4, False)
    assert (len(book.all(3)["saves"]), book.all(3)["older"]) == (3, True)


def test_prices_kept_for_a_day_say_that_nobody_saved_them_that_morning():
    """Such a save is headed as the page of price changes heads it (`price_changes.headed`)."""
    book = Book(menu())
    book.save(menu(Variant(QUART, "GTC", "quart", {"en": "Quart"}, D("25.95"), sort=1)))
    newest = book.log[-1]["id"]
    kept, changed = datetime(2026, 12, 1, 15, 0, tzinfo=UTC), datetime(2026, 12, 2, 16, 30, tzinfo=UTC)
    starts = {
        "ahead": {newest: kept},
        "changed": {newest: {"at": changed.isoformat(), "by": "Holly (s4)", "early": True}},
        "back": {newest: date(2026, 12, 31)},
        "named": {newest: "New Year's Eve"},
    }
    then, before = book.all(**starts)["saves"]
    said = ("ahead", "ahead_changed", "ahead_changed_by", "ahead_back_from", "ahead_early", "ahead_name")
    assert [then[one] for one in said] == [
        kept.isoformat(),
        changed.isoformat(),
        "Holly",
        "2026-12-31",
        True,
        "New Year's Eve",
    ]
    assert [before[one] for one in said] == [None, None, None, None, False, None]


# --- the call -------------------------------------------------------------------------------------------


class Kept:
    """What a hub's database keeps of its saves, made up: `Book`'s, in the place of `MenuStore`."""

    def __init__(self, book: Book) -> None:
        self.book = book
        self.asked: list[tuple[int, int | None]] = []
        self.starts: dict[int, datetime] = {}
        self.names: dict[int, str] = {}

    def marks(self) -> tuple[int, str]:
        return 0, ""  # the menu has not moved: nothing is read again

    def availability(self) -> dict:
        return {}

    def ahead_due(self, day) -> bool:
        return False

    def ahead_starts(self) -> dict[int, datetime]:
        return self.starts

    def ahead_changed(self) -> dict[int, dict]:
        return {}

    def ahead_backs(self) -> dict[int, date]:
        return {}

    def ahead_names(self) -> dict[int, str]:
        return self.names

    def history(self, saves: int, before: int | None = None) -> tuple[list[dict], dict]:
        self.asked.append((saves, before))
        last = {row["at"]: row["id"] for row in self.book.log}
        newest = sorted((number for number in last.values() if before is None or number < before), reverse=True)
        return [row for row in self.book.log if last[row["at"]] in newest[:saves]], self.book.named()


def a_hub(book: Book) -> tuple[TestClient, dict[str, str], Kept]:
    """A hub that keeps this log, and a manager's token there."""
    service = MenuService(menu())
    service.store = kept = Kept(book)  # type: ignore[assignment]
    hub = TestClient(create_app(OpStore(), menu=service, settings=SettingStore()))
    return hub, office(hub), kept


def three_saves() -> Book:
    book = Book(menu())
    book.write(menu(Variant(QUART, "GTC", "quart", {"en": "Quart"}, D("25.95"), sort=1)))
    book.write(without(menu(), "EGGROLL"), actor="Holly (s4)")
    return book


def test_the_editor_reads_the_history_a_page_at_a_time():
    book = three_saves()
    hub, auth, kept = a_hub(book)
    page = hub.get("/admin/menu/history", params={"saves": 2}, headers=auth).json()
    assert kept.asked == [(3, None)], "one more is read, to know of an older one"
    assert [(s["by"], [line["what"] for line in s["lines"]]) for s in page["saves"]] == [
        ("Holly", ["Dish deleted: Egg Roll (2)", GTC]),  # (the quart is at its old price again in that save)
        ("Mike", [GTC]),
    ]
    assert page["older"] is True
    next_page = hub.get("/admin/menu/history", params={"before": page["saves"][-1]["save"]}, headers=auth).json()
    assert ([s["by"] for s in next_page["saves"]], next_page["older"]) == (["an import of the menu"], False)
    assert kept.asked[-1] == (31, page["saves"][-1]["save"])


def test_prices_that_started_on_their_day_say_when_they_were_kept():
    hub, auth, kept = a_hub(three_saves())
    morning = datetime(2026, 12, 1, 15, 0, tzinfo=UTC)
    started = hub.get("/admin/menu/history", headers=auth).json()["saves"][1]["save"]
    kept.starts, kept.names = {started: morning}, {started: "New Year's Eve"}
    saves = hub.get("/admin/menu/history", headers=auth).json()["saves"]
    assert [s["ahead"] for s in saves] == [None, morning.isoformat(), None]
    assert [s["ahead_name"] for s in saves] == [None, "New Year's Eve", None]


@pytest.mark.parametrize("asked", [{"saves": 0}, {"saves": 101}, {"before": 0}, {"before": "the last"}])
def test_a_page_that_is_none_is_refused(asked):
    hub, auth, _ = a_hub(three_saves())
    assert hub.get("/admin/menu/history", params=asked, headers=auth).status_code == 422


def test_a_hub_that_logs_no_saves_has_no_history():
    hub = TestClient(create_app(OpStore(), menu=MenuService(menu()), settings=SettingStore()))
    assert hub.get("/admin/menu/history", headers=office(hub)).json() == {"saves": [], "older": False}
    assert hub.get("/admin/menu/history").status_code == 401


# --- whatever a save changes ---------------------------------------------------------------------------


def _another(value):
    """Something else than `value`, of its own sort."""
    if isinstance(value, bool):
        return not value
    if isinstance(value, D):
        return value + 1
    if isinstance(value, int):
        return value + 1
    if isinstance(value, str):
        return f"{value}x"
    return None


def _others(defs: Definitions) -> list[tuple[str, Definitions]]:
    """The menu with one thing of one definition changed, for every plain field of every kind there is."""
    out = []
    kinds = (defs.stations, defs.categories, defs.items, defs.variants, defs.groups, defs.options, defs.menus)
    keyed = {"code", "id", "item", "group", "parent", "category", "menu", "section", "kind", "price_mode"}
    for kind in (*kinds, defs.sections, defs.ingredients):
        key, thing = next(iter(kind.items()))
        assert is_dataclass(thing)
        for field in fields(thing):
            changed_to = _another(getattr(thing, field.name))
            if field.name in keyed or changed_to is None or field.name in {"station", "course", "base_unit"}:
                continue
            other = build_example()
            getattr(other, _attribute(defs, kind))[key] = replace(thing, **{field.name: changed_to})
            out.append((f"{type(thing).__name__}.{field.name}", other))
    return out


def _attribute(defs: Definitions, kind) -> str:
    return next(name for name, value in vars(defs).items() if value is kind)


UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}")


@pytest.mark.parametrize(("field", "other"), [pytest.param(*case, id=case[0]) for case in _others(build_example())])
def test_no_word_of_the_database_is_ever_shown(field, other):
    lines = Book(build_example()).save(other)
    assert lines, "a change is never passed over"
    for line in lines:
        assert line["says"], "and what it was is said"
        for words in (line["what"], *line["says"]):
            assert not UUID.search(words) and not re.search(r"[_{}\[\]]|\bNone\b|\bTrue\b|\bFalse\b", words), words


def test_the_whole_menu_put_in_and_taken_out_is_said_too():
    """Every table's rows new, and every one gone (recipes, allergens and units, which no screen edits)."""
    book = Book(build_example())
    added = book.all()["saves"][0]
    taken = Book(build_example())
    taken.write(Definitions())
    removed = taken.all()["saves"][0]
    for save, did in ((added, "added"), (removed, "removed")):
        assert len(save["lines"]) == LINES_MOST and save["more"] > 0
        assert {line["did"] for line in save["lines"]} == {did}
        for line in save["lines"]:
            assert not UUID.search(" ".join((line["what"], *line["says"])))


def test_the_rows_here_are_the_ones_the_store_would_write():
    """`Book` keeps the rows as the log has them, and a save that changes nothing writes none."""
    book = Book(build_example())
    before = len(book.log)
    _write(Paper(book, NOON), book.kept, build_example(), "Mike (s3)")
    assert len(book.log) == before
    ids = _Ids()
    _remember(book.kept, ids)
    assert {name: len(rows) for name, rows in _rows(build_example(), ids).items()} == {
        name: len(rows) for name, rows in book.kept.items()
    }


# --- against PostgreSQL --------------------------------------------------------------------------------

DSN = os.environ.get("POS_TEST_DATABASE_URL")


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_store_reads_its_log_a_page_at_a_time():
    import psycopg

    from pos.menu.store import MenuStore

    from .test_store import TABLES

    with psycopg.connect(DSN) as conn:
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")
    store = MenuStore(DSN)
    try:
        store.save(menu(), actor="import")
        store.save(menu(Variant(QUART, "GTC", "quart", {"en": "Quart"}, D("25.95"), sort=1)), actor="Mike (s3)")
        store.save(without(menu(), "GTC"), actor="Holly (s4)")

        rows, named = store.history(2)
        page = told(rows, named, 1)
        assert page["older"] is True
        (gone,) = page["saves"]
        assert (gone["by"], [line["what"] for line in gone["lines"]]) == ("Holly", [f"Dish deleted: {GTC}"])

        rows, named = store.history(3, before=gone["save"])
        page = told(rows, named, 2)
        assert page["older"] is False
        # (the dish and its size are gone from the menu since, and are named by the log)
        assert page["saves"][0]["lines"] == [changed(GTC, "Quart: $24.95 to $25.95")]
        assert [s["by"] for s in page["saves"]] == ["Mike", "an import of the menu"]
    finally:
        store.close()
