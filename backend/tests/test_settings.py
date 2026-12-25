"""Location settings a manager changes from the app and every terminal reads: coursing (on or off, the
courses by name in kitchen order, which one a new dish goes to) and whether a table has seats, beside the
quote times. Stored on the hub like the quote times, under one key each."""

from __future__ import annotations

import pytest

from pos.identity.sign_in import clean_pin_entry
from pos.orders.coursed import clean_coursing
from pos.orders.seated import clean_seats
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import DEFAULTS, PgSettingStore, SettingStore

from . import both
from .orders.test_menu_orders import GTC_QUART, client, payload
from .printing.fake_printer import FakePrinter, decode
from .printing.test_service import wait_for

STANDARD = [("drinks", "Drinks"), ("1", "Appetizers"), ("2", "Entrees"), ("3", "Dessert")]

kept_in = both.versions("setting", hubs={"default_settings": (SettingStore, PgSettingStore)})
"""Every test here is run on both versions of the store, and every hub it builds keeps its settings in the
one the test is about (tests/both.py)."""


def settings() -> SettingStore:
    return both.store(SettingStore, PgSettingStore)


def pairs(data: dict) -> list[tuple[str, str]]:
    return [(c["id"], c["name"]) for c in data["courses"]]


def test_the_standard_courses_are_the_default_and_a_new_dish_goes_to_the_appetizers():
    coursing = settings().get("coursing")
    assert coursing["enabled"] is True and coursing["default"] == "1"
    assert pairs(coursing) == STANDARD
    assert clean_coursing(DEFAULTS["coursing"]) == DEFAULTS["coursing"]


def test_a_manager_names_orders_and_adds_courses_without_limit():
    cleaned = clean_coursing(
        {
            "enabled": True,
            "default": "2",
            "courses": [
                {"id": "drinks", "name": "  Drinks "},
                {"name": "Soup"},  # new from the screen: it gets its id from its name
                {"id": "2", "name": "Mains"},
                {"name": "Soup & Salad"},
            ],
        }
    )
    assert pairs(cleaned) == [("drinks", "Drinks"), ("soup", "Soup"), ("2", "Mains"), ("soup-salad", "Soup & Salad")]
    assert cleaned["default"] == "2" and cleaned["enabled"] is True


def test_new_course_ids_come_from_the_name_and_never_collide():
    many = {"enabled": True, "courses": [{"name": f"Course {i}"} for i in range(1, 101)]}
    cleaned = clean_coursing(many)
    assert len(cleaned["courses"]) == 100 and cleaned["default"] == "course-1"  # the first, when none is named
    assert len({c["id"] for c in cleaned["courses"]}) == 100
    courses = [{"name": "汤"}, {"name": "主菜"}, {"id": "course", "name": "x"}]
    chinese = clean_coursing({"enabled": True, "courses": courses})
    assert [c["id"] for c in chinese["courses"]] == ["course-2", "course-3", "course"]


@pytest.mark.parametrize(
    ("body", "problem"),
    [
        ({"enabled": True, "courses": []}, "at least one course"),
        ({"enabled": "yes", "courses": [{"id": "1", "name": "A"}]}, "enabled"),
        ({"enabled": True, "courses": {"id": "1"}}, "list"),
        ({"enabled": True, "courses": [{"id": "1", "name": "A"}, {"id": "1", "name": "B"}]}, "twice"),
        ({"enabled": True, "courses": [{"id": "1", "name": "Soup"}, {"id": "2", "name": "soup"}]}, "twice"),
        ({"enabled": True, "courses": [{"id": "1", "name": "  "}]}, "name"),
        ({"enabled": True, "courses": [{"id": "1", "name": "x" * 41}]}, "40"),
        ({"enabled": True, "courses": [{"id": "*", "name": "All"}]}, "id"),
        ({"enabled": True, "courses": [{"id": "no spaces", "name": "A"}]}, "id"),
        ({"enabled": True, "default": "9", "courses": [{"id": "1", "name": "A"}]}, "default"),
    ],
)
def test_bad_coursing_is_refused_with_the_reason(body, problem):
    with pytest.raises(ValueError, match=problem):
        clean_coursing(body)


def test_coursing_off_keeps_the_courses_for_when_it_comes_back():
    store = settings()
    saved = store.put("coursing", clean_coursing({**DEFAULTS["coursing"], "enabled": False}))
    assert saved["enabled"] is False and pairs(saved) == STANDARD and saved["default"] == "1"
    # an older row that only said "off" still shows the standard courses once it is on again
    assert pairs(store.put("coursing", {"enabled": False})) == STANDARD


def test_coursing_is_set_by_a_manager_and_read_by_every_terminal():
    c = client()
    # (`by_dish` is the menu's to say, and this menu sends no dish to a course: tests/menu/test_own_course.py)
    assert c.get("/settings/coursing").json() == {**DEFAULTS["coursing"], "by_dish": False}
    assert [x["id"] for x in c.get("/floor").json()["courses"]] == ["drinks", "1", "2", "3"]

    body = {
        "enabled": True,
        "default": "soup",
        "courses": [{"id": "drinks", "name": "Drinks"}, {"name": "Soup"}, {"id": "2", "name": "Mains"}],
    }
    assert c.put("/settings/coursing", json=body).status_code == 401
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    auth = {"authorization": f"Bearer {token}"}
    saved = c.put("/settings/coursing", json=body, headers=auth).json()
    assert pairs(saved) == [("drinks", "Drinks"), ("soup", "Soup"), ("2", "Mains")] and saved["default"] == "soup"
    assert c.get("/settings/coursing").json() == saved
    assert pairs(c.get("/floor").json()) == pairs(saved)  # the floor map and the order screen follow

    r = c.put("/settings/coursing", json={"enabled": True, "courses": []}, headers=auth)
    assert r.status_code == 422 and "at least one course" in r.json()["detail"]["message"]

    off = c.put("/settings/coursing", json={**body, "enabled": False}, headers=auth).json()
    assert off["enabled"] is False and pairs(off) == pairs(saved)
    assert c.get("/floor").json()["courses"] == []  # nothing to course by while it is off


def test_a_table_has_seats_until_a_manager_turns_them_off():
    assert settings().get("seats") == {"enabled": True}  # as it was before a location could say
    assert clean_seats({}) == {"enabled": True}
    assert clean_seats({"enabled": False}) == {"enabled": False}
    with pytest.raises(ValueError, match="enabled"):
        clean_seats({"enabled": "no"})


def test_seats_are_turned_off_by_a_manager_and_a_dish_on_a_seat_keeps_it():
    c = client()
    assert c.get("/settings/seats").json() == {"enabled": True}
    assert c.put("/settings/seats", json={"enabled": False}).status_code == 401
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    auth = {"authorization": f"Bearer {token}"}
    assert c.put("/settings/seats", json={}, headers=auth).status_code == 422  # on or off has to be said
    assert c.put("/settings/seats", json={"enabled": False}, headers=auth).json() == {"enabled": False}
    assert c.get("/settings/seats").json() == {"enabled": False}
    # the courses are their own setting
    assert c.get("/settings/coursing").json() == {**DEFAULTS["coursing"], "by_dish": False}

    # nothing is refused for it: a screen that has not heard yet still rings a dish in on a seat, and the
    # party's size is kept as before
    r = c.post(
        "/orders/o1/ops",
        json=[
            payload("a", "create", 0, table="A7", guests=3),
            payload("b", "add_line", 1, line_id="L1", item="?", seat=2, request=GTC_QUART),
            payload("c", "add_line", 2, line_id="L2", item="?", request=GTC_QUART),
            payload("d", "set_field", 3, guests=4),
        ],
    )
    assert r.status_code == 202
    order = c.get("/orders/o1").json()
    assert {line_id: line["seat"] for line_id, line in order["lines"].items()} == {"L1": 2, "L2": None}
    assert order["fields"]["guests"] == 4

    assert c.put("/settings/seats", json={"enabled": True}, headers=auth).json() == {"enabled": True}


def test_a_pin_is_sent_on_its_last_digit_until_a_manager_says_otherwise():
    assert settings().get("pin_entry") == {"auto_confirm": True}  # as the sign-in pad always did
    assert clean_pin_entry({}) == {"auto_confirm": True}
    assert clean_pin_entry({"auto_confirm": False}) == {"auto_confirm": False}
    with pytest.raises(ValueError, match="auto_confirm"):
        clean_pin_entry({"auto_confirm": "no"})


def test_auto_confirm_is_turned_off_by_a_manager_and_read_by_a_screen_nobody_is_signed_in_at():
    c = client()
    assert c.get("/settings/pin_entry").json() == {"auto_confirm": True}  # no token: the sign-in pad reads it
    assert c.put("/settings/pin_entry", json={"auto_confirm": False}).status_code == 401
    # a server's own sign-in is not a manager's session
    amy = c.post("/admin/session", json={"device": "t1", "pin": "1111"})
    assert amy.status_code == 403
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    auth = {"authorization": f"Bearer {token}"}
    assert c.put("/settings/pin_entry", json={}, headers=auth).status_code == 422  # on or off has to be said
    kept = c.put("/settings/pin_entry", json={"auto_confirm": False}, headers=auth)
    assert kept.json() == {"auto_confirm": False}
    assert c.get("/settings/pin_entry").json() == {"auto_confirm": False}
    assert c.get("/settings/seats").json() == DEFAULTS["seats"]  # its own setting: nothing else moved

    # the hub checks a PIN the same either way: the switch is for the screens
    assert c.post("/signin", json={"device": "t1", "pin": "1111"}).status_code == 200
    assert c.post("/signin", json={"device": "t1", "pin": "111"}).status_code == 401

    assert c.put("/settings/pin_entry", json={"auto_confirm": True}, headers=auth).json() == {"auto_confirm": True}


def test_the_kitchen_ticket_names_the_course_as_the_manager_did():
    printer = FakePrinter()
    try:
        c = client(PrintService([Printer("kitchen", printer.address)]))
        token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
        body = {"enabled": True, "courses": [{"id": "1", "name": "Starters"}, {"id": "2", "name": "Mains"}]}
        assert c.put("/settings/coursing", json=body, headers={"authorization": f"Bearer {token}"}).status_code == 200
        c.post(
            "/orders/o1/ops",
            json=[
                payload("a", "create", 0, table="A7", guests=2),
                payload("b", "add_line", 1, line_id="L1", item="?", seat=1, course="1", request=GTC_QUART),
                payload("c", "add_line", 2, line_id="L2", item="?", seat=1, course="old", request=GTC_QUART),
                payload("d", "fire", 3, course="1"),
            ],
        )
        c.post("/orders/o1/ops", json=[payload("e", "fire", 4, course="old")])
        wait_for(lambda: len(printer.jobs) == 2)
        printed = [line for job in printer.jobs for line in decode(job).text]
        assert "Course: Starters" in printed
        assert "Course: old" in printed  # a course no longer on the list keeps its id on the ticket
    finally:
        printer.close()
