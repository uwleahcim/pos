"""The menu says which course a dish is served in, and the screens are told (docs/own-course.md).

It is menu data: a category names one of the location's courses for its dishes, a dish may name its own, and
a dish with neither takes that of the nearest category above it. The menu the screens read says it on the
dish's tile, the dish's own page says it, "same again" says it for each dish, and the location's coursing
says whether the menu sends any dish anywhere (`by_dish`). The hub rings nothing by itself and moves no dish:
a screen puts the dish there as it rings it in.

Nothing here is about what a check does with a course (tests/orders/test_coursed.py)."""

from __future__ import annotations

from dataclasses import replace
from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.staff import Directory, Staff
from pos.identity.tokens import Tokens
from pos.menu import admin, sheet
from pos.menu.defs import Category, Definitions, Item
from pos.menu.service import MenuService, load_definitions
from pos.orders.coursed import DEFAULT_COURSING
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore

from ..conftest import T0

DINNER = datetime(2026, 11, 18, 19, 0, tzinfo=UTC)

DRINKS, APPETIZERS, ENTREES, DESSERT = "drinks", "1", "2", "3"
"""The four courses a location starts with, by id (`pos.orders.coursed.STANDARD_COURSES`)."""


def put(defs: Definitions, kind: str, code: str, **changed) -> dict:
    """The category or the dish as the menu editor saves it, with [changed] set."""
    held = defs.items if kind == "item" else defs.categories
    return {"kind": kind, "op": "put", "data": {**admin.encode(held[code]), **changed}}


def served(defs: Definitions, **courses: str | None) -> Definitions:
    """`defs` with these courses set: a dish by its code in capitals (`WINGS="2"`), a category by its own
    (`sides="1"`)."""
    changes = [
        put(defs, "item" if code.isupper() else "category", code, course=course) for code, course in courses.items()
    ]
    return admin.apply(defs, changes)


def tiles(menu: MenuService) -> dict[str, dict]:
    """Every dish on the menus open at dinner, by its code."""
    out: dict[str, dict] = {}

    def walk(sections: list[dict]) -> None:
        for section in sections:
            out.update({e["item"]: e for e in section["entries"]})
            walk(section["sections"])

    for m in menu.menus(at=DINNER):
        walk(m["sections"])
    return out


def courses(defs: Definitions) -> dict[str, str]:
    """The course of every dish on the dinner menus that has one, by the dish's code."""
    said = tiles(MenuService(defs, now=lambda: DINNER))
    return {code: tile["course"] for code, tile in said.items() if "course" in tile}


# The menu ---------------------------------------------------------------------------------------------------


def test_a_category_and_a_dish_name_no_course_until_somebody_says():
    assert Category("sides", {"en": "Sides"}).course is None
    assert Item("WINGS", "sides", {"en": "Wings"}).course is None
    defs = load_definitions("restaurant")
    assert [c.code for c in defs.categories.values() if c.course] == []
    assert [i.code for i in defs.items.values() if i.course] == []
    # and the menu the screens read is the menu it was: no tile says a course
    assert courses(defs) == {}


def test_a_dish_is_served_in_its_category_s_course_unless_it_names_its_own():
    defs = served(load_definitions("restaurant"), sides=APPETIZERS, WINGS=ENTREES)
    assert admin.problems(defs) == admin.problems(load_definitions("restaurant"))  # nothing the check minds
    assert courses(defs) == {"EGGROLL": "1", "SPRINGROLL": "1", "PUPU": "1", "WINGS": "2"}
    # the dish's own is taken back: it goes where its category goes again
    assert courses(served(defs, WINGS=None))["WINGS"] == "1"
    # and the category's: only the dish that names its own still has one
    assert courses(served(defs, sides=None)) == {"WINGS": "2"}


def test_a_category_under_another_takes_the_course_of_the_one_above_it_unless_it_names_its_own():
    """The sushi's rolls and nigiri are categories under Sushi, the beer and the cocktails under Drinks."""
    defs = served(load_definitions("restaurant"), sushi=APPETIZERS, drinks=DRINKS)
    said = courses(defs)
    assert {said[code] for code in ("CALROLL", "SPTUNA", "DRAGON", "SALNIG")} == {"1"}
    assert {said[code] for code in ("TSINGTAO", "DRAFT", "MAITAI", "SAKE", "WHISKY", "TEA", "SODA")} == {"drinks"}
    under = courses(served(defs, nigiri=ENTREES))
    assert under["SALNIG"] == "2" and under["CALROLL"] == "1"  # the nearest category says


def test_the_dish_s_own_page_says_the_course_its_tile_says():
    menu = MenuService(served(load_definitions("restaurant"), sides=APPETIZERS, WINGS=ENTREES), now=lambda: DINNER)
    assert menu.item("WINGS")["course"] == "2" and menu.item("EGGROLL")["course"] == "1"
    assert "course" not in menu.item("GTC")
    assert (menu.course_of("WINGS"), menu.course_of("GTC"), menu.course_of("NOPE"), menu.course_of(None)) == (
        "2",
        None,
        None,
        None,
    )


def test_a_dish_is_served_in_one_course_on_every_menu_it_is_on():
    """General Tso's is number 87 at dinner and L12 at lunch: the course is the dish's, not its place's."""
    defs = served(load_definitions("restaurant"), GTC=ENTREES)
    lunch = datetime(2026, 11, 18, 12, 30, tzinfo=UTC)
    on_menu: dict[str, dict] = {}
    for m in MenuService(defs, now=lambda: lunch).menus(at=lunch):
        for section in m["sections"]:
            on_menu.update({e["entry_id"]: e for e in section["entries"]})
    assert on_menu["dinner:87"]["course"] == "2"
    if "lunch:L12" in on_menu:
        assert on_menu["lunch:L12"]["course"] == "2"


# The menu editor --------------------------------------------------------------------------------------------


def test_a_save_refuses_what_could_be_no_course():
    defs = load_definitions("restaurant")
    for kind, code in (("category", "sides"), ("item", "WINGS")):
        # `*` is what a fire calls every course: no dish is ever sent there
        for bad in ("*", "", "two words", "x" * 33):
            errors, _ = admin.problems(admin.apply(defs, [put(defs, kind, code, course=bad)]))
            assert [p.code for p in errors] == ["bad_course"], (kind, bad)
            assert code in errors[0].message and "one of the location's courses" in errors[0].message
        for fine in ("1", "drinks", "soup-salad", "x" * 32, None):
            assert admin.problems(admin.apply(defs, [put(defs, kind, code, course=fine)]))[0] == [], (kind, fine)
        # and what is no text at all is not even read as a change
        for no_text in (2, True, ["1"], {"id": "1"}):
            with pytest.raises(admin.ChangeError, match="course: expected text"):
                admin.apply(defs, [put(defs, kind, code, course=no_text)])


def test_a_course_the_location_does_not_serve_is_kept_as_it_was_typed():
    """The courses are a setting of the location and no part of the menu: the menu holds the id it was
    given, and the screens, which hold the courses, send the dish where a dish with none goes."""
    defs = served(load_definitions("restaurant"), sides="soup")
    assert admin.problems(defs)[0] == [] and courses(defs)["EGGROLL"] == "soup"
    assert MenuService(defs, now=lambda: DINNER).courses_dishes(["drinks", "1", "2", "3"]) is False
    assert MenuService(defs, now=lambda: DINNER).courses_dishes(["soup", "2"]) is True


def test_the_spreadsheet_leaves_every_course_as_it_is(tmp_path):
    """The workbook has no column for a course: a menu read back from it keeps the ones the editor set."""
    defs = served(load_definitions("restaurant"), sides=APPETIZERS, WINGS=ENTREES)
    book = sheet.export_workbook(defs, tmp_path / "menu.xlsx")
    report, back = sheet.import_workbook(defs, book, dry_run=False)
    assert report.ok
    assert (back.categories["sides"].course, back.items["WINGS"].course, back.items["GTC"].course) == ("1", "2", None)


@pytest.fixture
def client() -> TestClient:
    staff = Directory([Staff.with_pin("s1", "Amy", "server", "1111"), Staff.with_pin("s3", "Mike", "manager", "9999")])
    menu = MenuService(load_definitions("restaurant"), now=lambda: DINNER)
    return TestClient(
        create_app(OpStore(physical=lambda: T0 + 100), staff=staff, menu=menu, tokens=Tokens("test")),
    )


def manager(client: TestClient) -> dict[str, str]:
    token = client.post("/admin/session", json={"device": "mac1", "pin": "9999"}).json()["token"]
    return {"Authorization": f"Bearer {token}"}


def on_the_menu(client: TestClient, item: str) -> dict:
    found: list[dict] = []

    def walk(sections: list[dict]) -> None:
        for section in sections:
            found.extend(e for e in section["entries"] if e["item"] == item)
            walk(section["sections"])

    for m in client.get("/menu").json()["menus"]:
        walk(m["sections"])
    return found[0]


def save(client: TestClient, auth: dict[str, str], kind: str, key: str, **changed) -> int:
    """Sets [changed] on one category or dish as the editor does: the row it read, sent back whole."""
    read = client.get("/admin/menu", headers=auth).json()
    row = next(r for r in read["catalog"][kind] if r["key"] == key)
    data = {k: v for k, v in row.items() if k != "key"} | changed
    change = {"changes": [{"kind": kind, "op": "put", "data": data}], "revision": read["revision"]}
    return client.post("/admin/menu/changes", json=change, headers=auth).status_code


def test_a_menu_import_keeps_the_courses_the_editor_set():
    """`sudo hubctl menu import --apply` adds what the bundled files gained to the stored menu. The files name
    no course, and what a manager set in the editor is the stored menu's: it stays, on a category and on a
    dish."""
    from pos.menu.gloriafood import BUNDLED, STATIONS, load_gloriafood, load_restaurant_menu, settings_from
    from pos.menu.seed import fill, missing, restructure

    stored = load_gloriafood(BUNDLED, settings_from(STATIONS))[0]  # a hub seeded before the bar's menu
    stored.categories["soup"] = replace(stored.categories["soup"], course=APPETIZERS)
    stored.items["C01"] = replace(stored.items["C01"], course=DESSERT)
    bundled, _ = load_restaurant_menu()
    assert all(c.course is None for c in bundled.categories.values())
    assert all(i.course is None for i in bundled.items.values())
    merged, _ = restructure(stored, bundled)
    merged, added = missing(merged, bundled)
    assert added and fill(merged, bundled)  # the import had work to do
    assert merged.categories["soup"].course == APPETIZERS and merged.items["C01"].course == DESSERT
    assert admin.problems(merged) == ([], [])


def test_a_manager_sets_it_in_the_editor_and_every_screen_reads_it(client):
    auth = manager(client)
    read = client.get("/admin/menu", headers=auth).json()
    # the editor is handed the course of every category and every dish, none of which has one
    assert {row["course"] for row in read["catalog"]["category"]} == {None}
    assert {row["course"] for row in read["catalog"]["item"]} == {None}
    assert "course" not in on_the_menu(client, "EGGROLL")

    assert save(client, auth, "category", "sides", course=APPETIZERS) == 200
    assert save(client, auth, "item", "WINGS", course=ENTREES) == 200
    assert on_the_menu(client, "EGGROLL")["course"] == "1" and on_the_menu(client, "WINGS")["course"] == "2"
    assert client.get("/menu/items/WINGS").json()["course"] == "2"
    again = client.get("/admin/menu", headers=auth).json()
    assert next(r for r in again["catalog"]["category"] if r["key"] == "sides")["course"] == "1"
    assert next(r for r in again["catalog"]["item"] if r["key"] == "WINGS")["course"] == "2"

    # what could be no course is refused whole, and says where
    read = client.get("/admin/menu", headers=auth).json()
    row = next(r for r in read["catalog"]["item"] if r["key"] == "WINGS")
    bad = {k: v for k, v in row.items() if k != "key"} | {"course": "*"}
    refused = client.post(
        "/admin/menu/changes",
        json={"changes": [{"kind": "item", "op": "put", "data": bad}], "revision": read["revision"]},
        headers=auth,
    )
    assert refused.status_code == 422
    assert [p["code"] for p in refused.json()["detail"]["errors"]] == ["bad_course"]
    assert on_the_menu(client, "WINGS")["course"] == "2"

    # a server cannot set it: the editor is the manager's
    server = {"Authorization": f"Bearer {Tokens('test').issue('s1', 'Amy', 'server')[0]}"}
    assert client.get("/admin/menu", headers=server).status_code == 403
    good = {k: v for k, v in row.items() if k != "key"} | {"course": DESSERT}
    change = {"changes": [{"kind": "item", "op": "put", "data": good}], "revision": read["revision"]}
    assert client.post("/admin/menu/changes", json=change, headers=server).status_code == 403
    assert on_the_menu(client, "WINGS")["course"] == "2"


def test_a_row_sent_without_a_course_names_none(client):
    """A screen that was not rebuilt yet sends a dish back as it knew it, with no course: the dish has none
    from then on, as any field left out takes what it starts with."""
    auth = manager(client)
    assert save(client, auth, "item", "WINGS", course=ENTREES) == 200
    read = client.get("/admin/menu", headers=auth).json()
    row = next(r for r in read["catalog"]["item"] if r["key"] == "WINGS")
    old = {k: v for k, v in row.items() if k not in ("key", "course")}
    change = {"changes": [{"kind": "item", "op": "put", "data": old}], "revision": read["revision"]}
    assert client.post("/admin/menu/changes", json=change, headers=auth).status_code == 200
    assert "course" not in on_the_menu(client, "WINGS")


# The location's coursing ------------------------------------------------------------------------------------


def test_the_coursing_says_whether_the_menu_sends_a_dish_to_a_course(client):
    auth = manager(client)
    assert client.get("/settings/coursing").json() == {**DEFAULT_COURSING, "by_dish": False}

    assert save(client, auth, "category", "sides", course=APPETIZERS) == 200
    assert client.get("/settings/coursing").json() == {**DEFAULT_COURSING, "by_dish": True}
    # nothing was kept of it: the setting is what it was, and the menu is asked each time
    assert save(client, auth, "category", "sides", course=None) == 200
    assert client.get("/settings/coursing").json()["by_dish"] is False

    # one dish is enough
    assert save(client, auth, "item", "WINGS", course=DESSERT) == 200
    assert client.get("/settings/coursing").json()["by_dish"] is True
    # but not one that is off sale
    assert save(client, auth, "item", "WINGS", active=False) == 200
    assert client.get("/settings/coursing").json()["by_dish"] is False
    assert save(client, auth, "item", "WINGS", active=True) == 200
    assert client.get("/settings/coursing").json()["by_dish"] is True


def test_a_course_off_the_list_and_coursing_turned_off_send_no_dish_anywhere(client):
    auth = manager(client)
    assert save(client, auth, "category", "sides", course=DESSERT) == 200
    assert client.get("/settings/coursing").json()["by_dish"] is True

    # Dessert is taken off the list: the saving's own answer says it, and so does the next read
    fewer = {**DEFAULT_COURSING, "courses": [c for c in DEFAULT_COURSING["courses"] if c["id"] != DESSERT]}
    saved = client.put("/settings/coursing", json=fewer, headers=auth)
    assert saved.status_code == 200 and saved.json() == {**fewer, "by_dish": False}
    assert client.get("/settings/coursing").json() == saved.json()
    # the category still names it: with the course back on the list the dishes go there again
    assert on_the_menu(client, "EGGROLL")["course"] == "3"
    back = client.put("/settings/coursing", json=DEFAULT_COURSING, headers=auth).json()
    assert back == {**DEFAULT_COURSING, "by_dish": True}

    # coursing off: no dish is coursed at all
    off = client.put("/settings/coursing", json={**DEFAULT_COURSING, "enabled": False}, headers=auth).json()
    assert off["enabled"] is False and off["by_dish"] is False


def test_what_a_screen_sends_back_of_it_is_not_kept(client):
    """`by_dish` is the menu's to say. A screen that sends the coursing back as it read it changes nothing
    by it, and the hub keeps no such word."""
    auth = manager(client)
    sent = {**DEFAULT_COURSING, "by_dish": True}
    saved = client.put("/settings/coursing", json=sent, headers=auth)
    assert saved.status_code == 200 and saved.json() == {**DEFAULT_COURSING, "by_dish": False}
    assert "by_dish" not in client.app.state.settings.get("coursing")


# The check --------------------------------------------------------------------------------------------------


def op(order_id: str, op_id: str, kind: str, at: int, **data) -> dict:
    return {
        "op_id": f"{order_id}-{op_id}",
        "order_id": order_id,
        "hlc": str(HLC(T0 + at, 0, "t1")),
        "device": "t1",
        "kind": kind,
        "data": data,
    }


def send(client: TestClient, *ops: dict) -> None:
    answer = client.post(f"/orders/{ops[0]['order_id']}/ops", json=list(ops))
    assert answer.status_code == 202 and answer.json()["refused"] == [], answer.text


def test_the_hub_puts_no_dish_in_a_course_by_itself(client):
    """The course is the screen's to send, as it always was: a dish sent with none has none, whatever the
    menu says of it, and a dish sent with another keeps that one. A screen that was not rebuilt rings in
    as it did."""
    auth = manager(client)
    assert save(client, auth, "category", "sides", course=APPETIZERS) == 200
    wings = {"variant_id": client.get("/menu/items/WINGS").json()["variants"][0]["variant_id"]}
    send(
        client,
        op("o1", "open", "create", 0, table="12", guests=2, order_type="dine_in"),
        op("o1", "l1", "add_line", 1, line_id="L1", item="?", request=wings),
        op("o1", "l2", "add_line", 2, line_id="L2", item="?", request=wings, course=ENTREES),
    )
    lines = client.get("/orders/o1").json()["lines"]
    assert (lines["L1"]["course"], lines["L2"]["course"]) == (None, "2")


def test_same_again_says_the_course_each_dish_is_served_in_today(client):
    auth = manager(client)
    wings = {"variant_id": client.get("/menu/items/WINGS").json()["variants"][0]["variant_id"]}
    quart = {"variant_id": "GTC:quart"}
    send(
        client,
        op("o1", "open", "create", 0, table="12", guests=2, order_type="dine_in"),
        # rung in when the menu named no course, under the one the server had picked
        op("o1", "l1", "add_line", 1, line_id="L1", item="?", request=wings, course=DESSERT),
        op("o1", "l2", "add_line", 2, line_id="L2", item="?", request=quart, course=DESSERT),
    )
    assert ["course" in line for line in client.get("/orders/o1/again").json()["lines"]] == [False, False]

    assert save(client, auth, "category", "sides", course=APPETIZERS) == 200
    first, second = client.get("/orders/o1/again").json()["lines"]
    # today's menu says, not the course the dish was in then; and a dish with none says nothing
    assert first["request"] == wings and first["course"] == "1"
    assert second["request"] == quart and "course" not in second
