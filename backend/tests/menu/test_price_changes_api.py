"""The prices that saves of the menu changed, asked for and printed (docs/price-changes.md): the two calls
and the paper of one save.

The list is made from the log a hub's database keeps of every save. A hub in memory keeps none, so here the
log is made up (`Log`), as `tests/menu/test_price_changes.py` makes up its rows; the same calls are tried
on a database at the foot of the file, after real saves.
"""

from __future__ import annotations

import os
from datetime import UTC, datetime
from typing import Any
from zoneinfo import ZoneInfo

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.staff import Directory, Staff
from pos.identity.tokens import Tokens
from pos.menu.ahead import applied
from pos.menu.defs import StaleMenu
from pos.menu.service import MenuService, load_definitions
from pos.printing.log import called
from pos.printing.prices import price_paper, went
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from ..conftest import office, server
from ..printing.fake_printer import decode
from .test_price_changes import EVENING, MORNING, menu, option, reprice, size, stored  # noqa: F401 - a fixture

DSN = os.environ.get("POS_TEST_DATABASE_URL")
EASTERN = ZoneInfo("America/New_York")


class Log:
    """What a hub's database keeps of its saves, made up: all that the list reads of it."""

    def __init__(self, rows: list[dict[str, Any]]) -> None:
        self.rows = rows
        self.asked: list[int] = []
        self.starts: dict[int, datetime] = {}  # the saves that were the start of prices kept for a day
        self.ends: dict[int, Any] = {}  # the ones that began a stretch of days whose end still waits
        self.menu: MenuService | None = None  # the hub's menu, for a save that puts prices on it (`reprice`)
        self.revision = 0
        self.put: Any = None  # the menu after such a save

    def marks(self) -> tuple[int, str]:
        return self.revision, ""  # the menu has not moved until prices are put on it: nothing is read again

    def load(self, localizer: Any = None) -> Any:
        return self.put

    def availability(self) -> dict[str, Any]:
        return {}

    def reprice(self, by: str | None, localizer: Any, prices: Any, expect: int) -> None:
        """What a database does of prices put on the menu as one save (`MenuStore.reprice`), made up: held
        to the revision, the rows such a save writes are in the log from then on, and the hub reads the
        menu again."""
        assert self.menu is not None
        if expect != self.revision:
            raise StaleMenu(expect, self.revision)
        defs = self.menu.defs
        went = prices(defs)
        at, number = datetime.now(UTC), max(row["id"] for row in self.rows)
        for price in went:
            number += 1
            owner, code = price["id"].split(":")
            sizes = price["kind"] == "size"
            was = defs.variants[price["id"]].base_price if sizes else defs.options[price["id"]].price
            row = (size if sizes else option)(number, at, owner, code, code, str(was), price["price"], actor=by or "")
            self.rows.append(row)
        self.put, self.revision = applied(defs, went), self.revision + 1

    def price_rows(self, saves: int = 20) -> list[dict[str, Any]]:
        self.asked.append(saves)
        kept = sorted({row["at"] for row in self.rows}, reverse=True)[:saves]
        return [row for row in self.rows if row["at"] in kept]

    def ahead_due(self, day: Any) -> bool:
        return False  # no prices wait for a day here: tests/menu/test_prices_ahead_api.py

    def ahead_starts(self) -> dict[int, datetime]:
        return self.starts

    def ahead_changed(self) -> dict[int, dict[str, Any]]:
        return {}  # and nobody changed any of them while they waited

    def ahead_backs(self) -> dict[int, Any]:
        return {}  # and none put prices back after a stretch of days

    def ahead_names(self) -> dict[int, str]:
        return {}  # and none of them was given a name: tests/menu/test_prices_ahead_name.py

    def ahead_ends(self) -> dict[int, Any]:
        return self.ends  # none, unless a test says one: tests/menu/test_put_back.py


RAISE = [
    size(11, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
    size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
    size(13, MORNING, "WINGS", "12pc", "12 pieces", "17.95", "19.75"),
    size(14, MORNING, "GTC", "quart", "Quart", "24.95", "27.45"),
    size(15, MORNING, "TSINGTAO", "bottle", "Bottle", "7.5", "7.15"),
    option(16, MORNING, "addons", "shrimp", "Extra shrimp", "3", "3.5"),
    option(17, MORNING, "rice", "fried", "Fried rice", "2", "2.5"),
]
"""A morning's save: six prices up and one down, in three categories and two groups of options."""

LATER = [size(21, EVENING, "EGGROLL", "regular", "Regular", "5.45", "5.5", actor="Holly (s4)")]


class Hub:
    """A hub whose log of saves holds `rows`, with a printer where the bills print unless told otherwise."""

    def __init__(self, rows: list[dict[str, Any]] | None = None, *, printers: bool = True) -> None:
        self.menu = MenuService(menu())
        self.log = Log(rows if rows is not None else [*RAISE, *LATER])
        self.menu.store = self.log  # type: ignore[assignment]
        self.log.menu = self.menu
        self.printing = PrintService([Printer("takeout", "10.0.0.9", id="front")] if printers else [], direct=False)
        self.c = TestClient(create_app(OpStore(), menu=self.menu, printing=self.printing, settings=SettingStore()))
        self.manager = office(self.c)

    def saves(self, **asked: int) -> list[dict[str, Any]]:
        answer = self.c.get("/admin/menu/price-changes", params=asked, headers=self.manager)
        assert answer.status_code == 200, answer.text
        return answer.json()["saves"]

    def print(self, save: int, **more: Any) -> Any:
        return self.c.post("/admin/menu/price-changes/print", json={"save": save, **more}, headers=self.manager)

    def paper(self, job_id: str) -> list[str]:
        """What came out, line by line, without the empty ones."""
        return [line.strip() for line in decode(self.printing.store.get(job_id).data).text if line.strip()]


# --- the list ------------------------------------------------------------------------------------------------


def test_the_list_is_the_saves_newest_first_each_with_its_prices():
    h = Hub()
    later, morning = h.saves()
    assert (later["save"], later["by"], later["up"], later["down"]) == (21, "Holly", 1, 0)
    assert later["at"] == "2026-12-08T23:00:00+00:00"
    assert later["sizes"] == [
        {
            "category": "Appetizers",
            "dish": "Egg Roll (2)",
            "size": None,
            "was": "5.45",
            "now": "5.50",
            # how the menu stands to it now, for whoever puts the save back (tests/menu/test_put_back.py):
            # this hub's log is made up, and its menu has not the price the log says the save left
            "id": "EGGROLL:regular",
            "has": "5.45",
            "back": None,
        }
    ]
    assert (morning["save"], morning["by"], morning["up"], morning["down"]) == (17, "Mike", 6, 1)
    assert [(line["dish"], line["size"], line["was"], line["now"]) for line in morning["sizes"]] == [
        ("Egg Roll (2)", None, "4.95", "5.45"),
        ("Chicken Wings", "6 pieces", "9.95", "10.95"),
        ("Chicken Wings", "12 pieces", "17.95", "19.75"),
        ("General Tso's Chicken", "Quart", "24.95", "27.45"),
        ("Tsingtao", None, "7.50", "7.15"),
    ]
    # (the menu still has what the morning's save left: each line says what it would go back to)
    shrimp = {"id": "addons:shrimp", "has": "3.50", "back": "3.00"}
    fried = {"id": "rice:fried", "has": "2.50", "back": "2.00"}
    assert morning["options"] == [
        {"group": "Add-ons", "option": "Extra shrimp", "was": "3.00", "now": "3.50", **shrimp},
        {"group": "Rice", "option": "Fried rice", "was": "2.00", "now": "2.50", **fried},
    ]
    assert h.log.asked == [20]  # the last twenty saves, unless asked for another number


def test_only_as_many_saves_as_asked_for():
    h = Hub()
    assert [save["save"] for save in h.saves(saves=1)] == [21]
    assert h.log.asked == [1]
    for bad in (0, 101, -1):
        assert h.c.get("/admin/menu/price-changes", params={"saves": bad}, headers=h.manager).status_code == 422


def test_a_hub_with_no_log_of_its_saves_has_no_saves_to_list():
    """A hub that keeps its menu in no database: a save there is not logged, and the list says nothing
    rather than fail."""
    c = TestClient(create_app(OpStore(), menu=MenuService(menu()), settings=SettingStore()))
    assert c.get("/admin/menu/price-changes", headers=office(c)).json() == {"saves": [], "revision": 0}


def test_only_whoever_may_change_the_menu_reads_the_list_or_prints_it():
    h = Hub()
    assert h.c.get("/admin/menu/price-changes").status_code == 401
    assert h.c.post("/admin/menu/price-changes/print", json={"save": 17}).status_code == 401
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    assert h.c.get("/admin/menu/price-changes", headers=amy).status_code == 401
    assert h.c.post("/admin/menu/price-changes/print", json={"save": 17}, headers=amy).status_code == 401
    assert h.printing.store.all() == []


# --- one save on paper ---------------------------------------------------------------------------------------


def test_a_save_prints_where_the_bills_print():
    h = Hub()
    answer = h.print(17)
    assert answer.status_code == 202, answer.text
    assert answer.json()["save"] == 17
    assert answer.json()["printed_at"] == {"id": "front", "name": "takeout"}
    text = h.paper(answer.json()["job_id"])
    assert text[:2] == ["PRICES CHANGED", "Tuesday, December 8, 2026"]
    assert text[2:4] == ["Saved 9:05 AM by Mike", "6 prices went up, 1 went down"]
    assert text[4].startswith("Printed ") and text[4].endswith(" by Mike")

    def row(words: str) -> str:
        (found,) = [line for line in text if line.startswith(words + "  ")]
        return found.removeprefix(words).strip()

    assert row("Egg Roll (2)") == "4.95 to 5.45"
    assert row("Chicken Wings, 6 pieces") == "9.95 to 10.95"
    assert row("Chicken Wings, 12 pieces") == "17.95 to 19.75"
    assert row("General Tso's Chicken, Quart") == "24.95 to 27.45"
    assert row("Tsingtao") == "7.50 to 7.15"
    assert row("Extra shrimp") == "3.00 to 3.50"
    assert row("Fried rice") == "2.00 to 2.50"
    # a block a category, in menu order, then the options by their group
    heads = ["APPETIZERS", "CHEF'S SPECIALS", "DRINKS", "OPTIONS: ADD-ONS", "OPTIONS: RICE"]
    assert [line for line in text if line in heads] == heads
    assert [text.index(head) for head in heads] == sorted(text.index(head) for head in heads)
    # the other save is no part of this paper
    assert not any("5.50" in line for line in text)


def test_the_print_log_files_the_paper_as_a_price_list():
    h = Hub()
    job_id = h.print(21).json()["job_id"]
    entry, _ = h.printing.log.get(job_id)
    assert (entry.sort, entry.title) == ("prices", "Tuesday, December 8, 2026")
    listed = h.c.get("/print/log", headers=h.manager).json()
    assert [(row["sort"], row["title"]) for row in listed["prints"]] == [("prices", "Tuesday, December 8, 2026")]
    # the log calls it a price list, and is found by that
    assert called(entry) == "Price list"
    found = h.c.get("/print/log", params={"q": "price list"}, headers=h.manager).json()["prints"]
    assert [row["job_id"] for row in found] == [job_id]
    # and a day's report is still a day's report
    day = h.c.post("/reports/day/print", json={}, headers=h.manager).json()["job_id"]
    entry, _ = h.printing.log.get(day)
    assert (entry.sort, called(entry)) == ("day", "Day report")
    assert h.paper(day)[0] == "THE DAY"


def test_the_paper_is_headed_with_the_restaurants_name_once_it_has_one():
    h = Hub()
    assert h.paper(h.print(17).json()["job_id"])[0] == "PRICES CHANGED"  # no name yet: nothing above the title
    named = h.c.put("/settings/restaurant", json={"name": "China Sky"}, headers=h.manager)
    assert named.status_code == 200, named.text
    assert h.paper(h.print(17).json()["job_id"])[:2] == ["China Sky", "PRICES CHANGED"]


def test_a_save_prints_at_the_printer_asked_for():
    h = Hub()
    h.printing.printers = [*h.printing.printers, Printer("bar", "10.0.0.8", id="bar")]
    assert h.print(17, printer="bar").json()["printed_at"] == {"id": "bar", "name": "bar"}
    assert h.print(17, printer="gone").json()["printed_at"]["id"] == "front"  # a stale choice refuses nothing


def test_no_printer_no_paper():
    h = Hub(printers=False)
    answer = h.print(17)
    assert answer.status_code == 409 and answer.json()["detail"]["error"] == "no_printer"


def test_a_save_that_is_not_in_the_list_is_not_printed():
    h = Hub()
    for save in (16, 99, 0):  # 16 is a row of the morning's save, not what names it
        answer = h.print(save)
        assert answer.status_code == 404 and answer.json()["detail"]["error"] == "no_such_save", save
    assert h.printing.store.all() == []
    assert h.c.post("/admin/menu/price-changes/print", json={}, headers=h.manager).status_code == 422


# --- the paper itself ----------------------------------------------------------------------------------------


def a_save(**more: Any) -> dict[str, Any]:
    return {
        "save": 5,
        "at": "2026-12-08T14:05:00.123456+00:00",
        "by": "Mike",
        "up": 1,
        "down": 0,
        "sizes": [{"category": "Appetizers", "dish": "Egg Roll (2)", "size": None, "was": "4.95", "now": "5.45"}],
        "options": [],
        **more,
    }


def test_the_paper_says_when_it_was_saved_and_when_printed():
    same_day = price_paper(a_save(), at=datetime(2026, 12, 8, 16, 30, tzinfo=EASTERN), by="Holly")
    assert (same_day.title, same_day.sort, same_day.day) == ("PRICES CHANGED", "prices", "Tuesday, December 8, 2026")
    assert same_day.notes == ("Saved 9:05 AM by Mike", "1 price went up", "Printed 4:30 PM by Holly")
    # printed another day, it says which: the day at its top is the save's
    next_day = price_paper(a_save(), at=datetime(2026, 12, 9, 8, 0, tzinfo=EASTERN))
    assert next_day.notes[2] == "Printed December 9 at 8:00 AM"
    # a save late in the evening is of that evening's day, wherever the hub's own clock stands
    late = price_paper(a_save(at="2026-12-09T03:30:00+00:00", by="an import of the menu"), at=datetime.now(UTC))
    assert (late.day, late.notes[0]) == ("Tuesday, December 8, 2026", "Saved 10:30 PM by an import of the menu")


def test_what_is_gone_from_the_menu_has_a_block_of_its_own():
    paper = price_paper(
        a_save(
            sizes=[
                {"category": "Appetizers", "dish": "Egg Roll (2)", "size": None, "was": "4.95", "now": "5.45"},
                {"category": "Appetizers", "dish": "Chicken Wings", "size": "6 pieces", "was": "9.95", "now": "10.95"},
                {"category": None, "dish": None, "size": "Half", "was": "21.95", "now": "23.95"},
                {"category": None, "dish": None, "size": "", "was": "8.00", "now": "9.00"},
            ],
            options=[
                {"group": "Add-ons", "option": "Extra sauce", "was": "0.50", "now": "0.75"},
                {"group": None, "option": "Add tofu", "was": "2.00", "now": "2.50"},
            ],
        )
    )
    assert [(block.title, block.rows) for block in paper.blocks] == [
        ("APPETIZERS", (("Egg Roll (2)", "4.95 to 5.45"), ("Chicken Wings, 6 pieces", "9.95 to 10.95"))),
        ("NO LONGER ON THE MENU", (("Half", "21.95 to 23.95"), ("A dish", "8.00 to 9.00"))),
        ("OPTIONS: ADD-ONS", (("Extra sauce", "0.50 to 0.75"),)),
        ("OPTIONS NO LONGER ON THE MENU", (("Add tofu", "2.00 to 2.50"),)),
    ]


def test_a_save_of_options_alone_is_a_paper_of_options():
    paper = price_paper(a_save(sizes=[], options=[{"group": "Rice", "option": "Fried", "was": "2.00", "now": "1.50"}]))
    assert [block.title for block in paper.blocks] == ["OPTIONS: RICE"]


@pytest.mark.parametrize(
    ("up", "down", "words"),
    [
        (12, 1, "12 prices went up, 1 went down"),
        (1, 0, "1 price went up"),
        (2, 0, "2 prices went up"),
        (0, 1, "1 price went down"),
        (0, 3, "3 prices went down"),
        (1, 1, "1 price went up, 1 went down"),
    ],
)
def test_how_many_went_up_and_down_in_words(up: int, down: int, words: str):
    assert went(up, down) == words


# --- on a database, after real saves -------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_calls_answer_what_real_saves_changed(stored: MenuService):  # noqa: F811
    staff = Directory([Staff.with_pin("s3", "Mike", "manager", "9999")])
    printing = PrintService([Printer("takeout", "10.0.0.9", id="front")], direct=False)
    c = TestClient(
        create_app(
            OpStore(), staff=staff, menu=stored, tokens=Tokens("test"), printing=printing, settings=SettingStore()
        )
    )
    auth = office(c)
    read = c.get("/admin/menu", headers=auth).json()
    assert c.get("/admin/menu/price-changes", headers=auth).json() == {"saves": [], "revision": read["revision"]}
    # a save through the editor's own call, by whoever is signed in
    quart = next(v for v in read["catalog"]["variant"] if v["key"] == "GTC:quart")
    roll = next(v for v in read["catalog"]["variant"] if v["key"] == "EGGROLL:regular")
    changes = [
        {
            "kind": "variant",
            "op": "put",
            "data": {k: v for k, v in quart.items() if k != "key"} | {"base_price": "27.45"},
        },
        {"kind": "variant", "op": "put", "data": {k: v for k, v in roll.items() if k != "key"} | {"base_price": "1.5"}},
    ]
    saved = c.post("/admin/menu/changes", json={"changes": changes, "revision": read["revision"]}, headers=auth)
    assert saved.status_code == 200, saved.text
    reprice(stored, "import", ("option", "addons:shrimp", {"price": "3.25"}))
    by_import, by_mike = c.get("/admin/menu/price-changes", headers=auth).json()["saves"]
    assert (by_import["by"], by_import["up"], by_import["sizes"]) == ("an import of the menu", 1, [])
    assert by_import["options"] == [
        {
            "group": "Add-ons",
            "option": "Add shrimp",
            "was": "3.00",
            "now": "3.25",
            # (the menu still has what that save left, so putting it back would make it 3.00 again)
            "id": "addons:shrimp",
            "has": "3.25",
            "back": "3.00",
        }
    ]
    assert (by_mike["by"], by_mike["up"] + by_mike["down"]) == ("Mike", 2)
    assert {(line["dish"], line["size"], line["now"]) for line in by_mike["sizes"]} == {
        ("General Tso's Chicken", "Quart", "27.45"),
        ("Egg roll", None, "1.50"),
    }
    assert datetime.fromisoformat(by_import["at"]) > datetime.fromisoformat(by_mike["at"])
    answer = c.post("/admin/menu/price-changes/print", json={"save": by_mike["save"]}, headers=auth)
    assert answer.status_code == 202, answer.text
    text = [line.strip() for line in decode(printing.store.get(answer.json()["job_id"]).data).text if line.strip()]
    assert text[0] == "PRICES CHANGED" and any(line.startswith("General Tso's Chicken, Quart  ") for line in text)
    assert not any(line.startswith("Add shrimp") for line in text)


def test_the_example_menu_is_what_these_tests_take_it_for():
    """The database's test names a dish with one size and one with several by their names in the example
    menu; if the example moves, this says so before that one does."""
    defs = load_definitions("example")
    assert len(defs.variants_of("EGGROLL")) == 1 and len(defs.variants_of("GTC")) > 1
    assert defs.localizer.text(defs.items["EGGROLL"].names, "en") == "Egg roll"
