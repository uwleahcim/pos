"""A menu's hours as the menu editor sends them (docs/menus.md, "A menu's hours"): what a person picks there
is what the hub opens the menu by. The app's side of the same table is `test/menu_hours_test.dart`."""

from datetime import datetime

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.staff import Directory, Staff
from pos.identity.tokens import Tokens
from pos.menu.defs import Menu, menu_open
from pos.menu.service import MenuService, load_definitions
from pos.sync.oplog import OpStore

from .test_odd_changes import put, row, saved, signed

WEEKDAYS = [1, 2, 3, 4, 5]
FRIDAY, SATURDAY = (2026, 12, 4), (2026, 12, 5)

TYPED = [
    # (the days, from, to as they are sent; the first and the last minute of a Friday it is open, if any)
    (WEEKDAYS, "11:00", "15:00", ("11:00", "14:59")),
    (WEEKDAYS, "11:30", "14:30", ("11:30", "14:29")),
    (WEEKDAYS, "17:00", "23:59:59.999999", ("17:00", "23:59")),  # until midnight
    (WEEKDAYS, "00:00", "23:59:59.999999", ("00:00", "23:59")),  # all day
    ([6, 7], "11:00", "15:00", None),
    ([], "11:00", "15:00", None),  # no day picked
    (WEEKDAYS, "11:00", "11:00", None),  # no time between them
]


@pytest.fixture
def client():
    staff = Directory([Staff.with_pin("s3", "Mike", "manager", "9999")])
    menu = MenuService(load_definitions("example"))
    return TestClient(create_app(OpStore(), staff=staff, menu=menu, tokens=Tokens("test")))


@pytest.fixture
def auth(client):
    return signed(client)


def open_minutes(schedule, day):
    menu = Menu("lunch", {}, ("pos",), schedule)
    return [
        f"{hour:02}:{minute:02}"
        for hour in range(24)
        for minute in range(60)
        if menu_open(menu, datetime(*day, hour, minute))
    ]


@pytest.mark.parametrize(("days", "opens", "closes", "friday"), TYPED)
def test_the_hours_typed_are_the_hours_it_is_open(client, auth, days, opens, closes, friday):
    typed = {"weekly": [{"days": days, "from": opens, "to": closes}]}
    saved(client, auth, put("menu", row(client, auth, "menu", "dinner") | {"schedule": typed}))
    kept = row(client, auth, "menu", "dinner")["schedule"]
    assert kept == typed
    held = open_minutes(kept, FRIDAY)
    assert ((held[0], held[-1]) if held else None) == friday
    if days == WEEKDAYS:
        assert open_minutes(kept, SATURDAY) == []


def test_until_midnight_is_open_to_the_day_s_last_second():
    late = {"weekly": [{"days": [5], "from": "17:00", "to": "23:59:59.999999"}]}
    menu = Menu("bar", {}, ("pos",), late)
    assert menu_open(menu, datetime(2026, 12, 4, 23, 59, 59, 900000))
    assert not menu_open(menu, datetime(2026, 12, 5, 0, 0))


def test_hours_that_end_before_they_start_open_each_day_twice():
    """As the page says it: the days picked, from midnight and again until midnight, and not the night after."""
    around = {"weekly": [{"days": [5], "from": "22:00", "to": "02:00"}]}
    held = open_minutes(around, FRIDAY)
    assert (held[0], held[119], held[120], held[-1]) == ("00:00", "01:59", "22:00", "23:59")
    assert len(held) == 240 and open_minutes(around, SATURDAY) == []


def test_a_price_typed_for_one_menu_rings_from_it_alone_until_it_is_emptied(client, auth):
    """The box on a dish's page is one key of the entry's `price_overrides`; emptied, the key is gone."""

    def rung(entry):
        priced = client.post("/menu/price", json={"variant_id": "GTC:lunch", "entry_id": entry})
        assert priced.status_code == 200, priced.text
        return priced.json()["unit_price"]

    lunch = row(client, auth, "entry", "lunch:L12")
    usual = row(client, auth, "variant", "GTC:lunch")["base_price"]
    others = {k: v for k, v in lunch["price_overrides"].items() if k != "GTC:lunch"}
    saved(client, auth, put("entry", lunch | {"price_overrides": others | {"GTC:lunch": "9.25"}}))
    assert (rung("lunch:L12"), rung(None)) == ("9.25", usual)
    saved(client, auth, put("entry", lunch | {"price_overrides": others}))
    assert rung("lunch:L12") == usual
