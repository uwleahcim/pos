"""What a call answers, written down and held (deep review of 2026-12-06, "The API contract: held by hand";
docs/answers.md).

A route declares its answer with `responses=gives(...)` (`pos/api/answers/`), and every answer the hub gives
in any test is read against that (`tests/answers.py`, on from `tests/conftest.py`). Here is what holds the
arrangement itself:

- the reading finds what it is there to find, and leaves alone what no declaration speaks of;
- every declared answer is asked for here, with as much in it as a busy table has, so no declaration is one
  that no test happens to read;
- every call says what it answers: a new one declares it, or says here that it answers no JSON. (A list,
  `undeclared.txt`, named the calls from before the declarations that still said nothing. It only got
  shorter, and on 2026-12-08 it was empty and went.)
- a declared answer stands in `/openapi.json` under its own name, with the keys it always has;
- the app has the declared answers in a file of its own (`apps/pos_app/test/answers.json`), written
  from here, and its models are tried against it there (`apps/pos_app/test/answers_test.dart`). A declared
  answer that changes changes that file, so the app's tests run and say whether the app can still read it.
"""

from __future__ import annotations

import base64
import io
import json
import os
import tempfile
import time
from collections.abc import Callable
from pathlib import Path
from typing import Any, NotRequired, TypedDict, get_origin, get_type_hints

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.responses import PlainTextResponse
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient
from openpyxl import load_workbook
from PIL import Image

from pos.api.answers import Money, declared, gives
from pos.api.answers.order import OrderFields
from pos.api.app import create_app
from pos.online.accounts import Account
from pos.online.gloriafood import FetchFailed
from pos.printing.discover import Identity
from pos.printing.printers import Printer, printers_from_setting
from pos.printing.screen import PASS
from pos.push.devices import PushDevices
from pos.push.relay import PushRelay
from pos.settings import SettingStore
from pos.sync.oplog import ORDER_FIELDS, OpStore
from pos.waste import WasteStore

from .. import test_floor_plan as floor_plan
from .. import test_keys as hub_keys
from .. import test_notes as shift_notes
from .. import test_screens as screens
from .. import test_staff_api as staff_list
from .. import test_table_text as table_text
from .. import test_text_attachments as text_files
from .. import test_text_inbox as inbox
from .. import test_text_way as texts_way
from .. import test_texts as texts
from .. import test_timeclock as time_clock
from .. import test_wait_suggest as wait_list
from ..answers import READ, wrong
from ..conftest import T0, managers_pin, office, own_dishes, server
from ..hub.rig import REPO
from ..identity import test_faces as faces
from ..menu import test_history as history
from ..menu import test_prices_ahead_api as prices_ahead
from ..menu.test_price_changes import NOON, option, size
from ..menu.test_price_changes_api import LATER as A_LATER_RAISE
from ..menu.test_price_changes_api import RAISE as A_RAISE
from ..menu.test_price_changes_api import Hub as PricesHub
from ..online import hub as website
from ..online import orders as website_orders
from ..online import test_service as online_service
from ..online import test_wayin as way_in
from ..orders import test_address_list as address_list
from ..orders import test_drive_lookups as drive_lookups
from ..orders.test_adjustments import approval, payload
from ..orders.test_ahead import week
from ..orders.test_contests import board as a_contests_board
from ..orders.test_contests import contest
from ..orders.test_contests import mine as my_contests
from ..orders.test_contests import saved as contests_saved
from ..orders.test_cost_per_dish import hub as costed
from ..orders.test_cost_per_dish import type_costs
from ..orders.test_counter import HOUR, takeout
from ..orders.test_counter import client as counter
from ..orders.test_customers import ROLL as A_ROLL
from ..orders.test_customers import card as customers_card
from ..orders.test_customers import client as taking_calls
from ..orders.test_customers import order as phoned_in
from ..orders.test_day import Hub, at, evening
from ..orders.test_dishes import chicken_night
from ..orders.test_dishes import dishes as dishes_sold
from ..orders.test_exempt import exempt, supper
from ..orders.test_food_cost_aim import BAR, aiming, tuesday
from ..orders.test_guest_tags import HOLLY, MONDAY, at_table, book_table, host_stand, kept, seat, tag_box
from ..orders.test_guests import LINDA, TODAY, guests
from ..orders.test_guests import one as one_guest
from ..orders.test_history import dinner
from ..orders.test_history import steps as history_steps
from ..orders.test_menu_orders import GTC_QUART, client
from ..orders.test_phone_list import answer as numbers_like
from ..orders.test_phone_list import evening as an_evening_of_calls
from ..orders.test_points import a_year_of_points
from ..orders.test_points import rules as points_rules
from ..orders.test_points import save as save_points
from ..orders.test_points_by_hand import change as change_points
from ..orders.test_points_by_hand import every_change
from ..orders.test_push_or_fix import APPS, night
from ..orders.test_rewards import A_QUART, ROLLS
from ..orders.test_runs import bag, came_back, delivered, leaves, runs
from ..orders.test_sales import sales, sheet
from ..orders.test_sales_by_server import two_mondays
from ..orders.test_spend_points import can as can_spend
from ..orders.test_spend_points import lindas, spend, spending
from ..orders.test_suggested import night as a_night_of_suggestions
from ..orders.test_suggested import report as suggestions
from ..orders.test_today import today
from ..orders.test_typed import LOBSTER, OPEN, WINGS
from ..orders.test_typed import client as typing_prices
from ..orders.test_typed import ring as ring_in
from ..orders.test_typed import table as a_table
from ..orders.test_voids import approval as to_void
from ..orders.test_who_paid_after import said_after, the_check, waiting
from ..orders.test_who_pays import said as says_who_pays
from ..orders.test_who_pays import two_at, who_sits
from ..phones import test_deskphones as desk_phones
from ..phones import test_recordings as recordings
from ..printing import test_search_targets as search
from ..printing.test_other_stations import BEER, CHICKEN, ROLL
from ..printing.test_other_stations import kitchen as cooking
from ..printing.test_other_stations import send as send_to_kitchen
from ..printing.test_screen import PHONE
from ..printing.test_ticket_skips import op as rung
from ..printing.test_took import evening as a_kitchens_evening
from ..printing.test_took import times as kitchen_times
from ..push import test_relay as push
from ..shipday import test_api as shipday
from ..test_guest_display import hub as showing_guests
from ..test_guest_display import says as screen_says
from ..test_guest_display import shown as display_shows
from ..test_guest_display import tap, tapping
from ..test_guest_display import to_go as a_to_go_order
from ..test_plain_http import TlsHub
from ..test_turn import hub as host_stand_at_five
from ..test_turn import word as hosts_word
from ..test_waste import Hub as WasteHub
from ..test_waste import week as a_week_of_waste
from .test_routes import hub

NO_JSON = {
    "GET /live": "the stream of what changed, held open",
    "GET /events/photos/{photo_id}": "a photo",
    "GET /admin/menu/workbook": "the menu as a workbook",
    "GET /orders/{order_id}/calls/{call_id}/audio": "a recorded call",
    "GET /texts/picture/{text_id}/{n}": "a picture a customer sent",
    "GET /texts/link/{text_id}/{n}/image": "the picture of a link",
    "GET /dashboard": "the web dashboard's page",
    "GET /dashboard/{name}": "a file of the web dashboard: a style sheet, a script, a picture",
}
"""The calls that answer with something other than JSON, and what: there is no shape to declare."""


def calls(app: FastAPI) -> dict[str, APIRoute]:
    """Every call `app` describes in `/openapi.json`, by `METHOD /path`, in the order of `routes.txt`."""
    found = [
        (route.path, method, route)
        for route in app.routes
        if isinstance(route, APIRoute) and route.include_in_schema
        for method in route.methods or ()
    ]
    return {f"{method} {path}": route for path, method, route in sorted(found, key=lambda row: row[:2])}


# --- the reading -----------------------------------------------------------------------------------------


class Side(TypedDict):
    name: str


class Dish(TypedDict):
    name: str
    price: Money
    sides: list[Side]
    note: NotRequired[str | None]


DUCK = {"name": "Duck", "price": "20.00", "sides": [{"name": "Rice"}]}


def kitchen(say: dict[str, Any]) -> TestClient:
    """A hub of three calls: a dish (declared), today's special (not declared), and a dish by name
    (declared, for when it is made: 201). Each answers `say["body"]`, or as `say` says otherwise."""
    app = FastAPI()

    def answer() -> Any:
        if "refuse" in say:
            raise HTTPException(say["refuse"], "no such dish")
        if "plain" in say:
            return PlainTextResponse(say["plain"])
        return say["body"]

    app.get("/dish", responses=gives(Dish))(answer)
    app.get("/dishes/special")(answer)
    app.get("/dishes/{name}", responses=gives(Dish, 201))(answer)
    return TestClient(app)


def test_an_answer_that_fits_its_declaration_is_let_through():
    say: dict[str, Any] = {"body": DUCK}
    c = kitchen(say)
    before = READ.get("GET /dish", 0)
    assert c.get("/dish").json() == DUCK
    # a key that is not always there may be there, and may be null where the declaration says so
    say["body"] = {**DUCK, "note": None, "sides": []}
    assert c.get("/dish").status_code == 200
    say["body"] = {**DUCK, "note": "crispy"}
    assert c.get("/dish").status_code == 200
    assert READ["GET /dish"] == before + 3


@pytest.mark.parametrize(
    ("body", "said"),
    [
        ({**DUCK, "colour": "red"}, "colour"),  # a key the declaration does not name
        ({**DUCK, "sides": [{"name": "Rice", "hot": True}]}, "sides.0.hot"),  # at any depth
        ({"name": "Duck", "sides": []}, "price"),  # a key it names that is not there
        ({**DUCK, "sides": [{}]}, "sides.0.name"),
        ({**DUCK, "price": 20}, "price"),  # a number where a string is declared
        ({**DUCK, "name": None}, "name"),  # null where it is not allowed
        ({**DUCK, "sides": None}, "sides"),
        ({**DUCK, "price": "20.5"}, "price"),  # an amount that is not dollars to the cent
        ({**DUCK, "price": "$20.00"}, "price"),
        ([DUCK], "(the answer)"),  # not the thing at all
    ],
)
def test_an_answer_that_does_not_fit_fails_the_test_that_asked(body: Any, said: str):
    c = kitchen({"body": body})
    with pytest.raises(AssertionError) as failed:
        c.get("/dish")
    words = str(failed.value)
    assert "GET /dish answered what GET /dish does not declare (Dish)" in words
    assert f"\n  {said}: " in words, words
    assert "pos/api/answers/" in words  # and where to say so, if the answer is right


def test_only_what_is_declared_is_read():
    bad = {"anything": 1}
    c = kitchen({"body": bad})
    # a call that declares nothing answers what it likes
    assert c.get("/dishes/special").json() == bad
    # and is not taken for the declared call its path also fits: the hub picks the first route, and so does this
    assert c.get("/dishes/duck").json() == bad  # declared for 201, answered 200: nothing is said of a 200
    assert "GET /dishes/special" not in READ and "GET /dishes/{name}" not in READ
    # a refusal is no answer of the declared kind
    assert kitchen({"refuse": 404}).get("/dish").status_code == 404
    # nor is anything that is not JSON
    assert kitchen({"plain": "duck"}).get("/dish").text == "duck"


def test_every_problem_is_said_with_where_it_is_and_what_is_there():
    assert wrong(Dish, DUCK) == []
    problems = wrong(Dish, {"name": 7, "price": "1", "sides": [{"name": "Rice"}, {"nam": "Peas"}]})
    assert [line.split(":")[0] for line in problems] == ["name", "price", "sides.1.name", "sides.1.nam"]
    assert problems[0].endswith("(it is '7')")


# --- every declared answer, asked for here ---------------------------------------------------------------


def table(*more: dict[str, Any]) -> tuple[TestClient, dict[str, Any]]:
    """A table for two with as much on its check as a check can hold from a screen's own taps: a dish with
    choices on seat 1, two beers on seat 2, a roll for the table, a dish the menu does not know (refused), a
    discount, a gratuity, the check split by seat and ten dollars paid on the first. The hub and what it
    answered to the lot."""
    c = client()
    ops = [
        payload("a", "create", 0, table="12", guests=2, server="Amy", order_type="dine_in"),
        payload("b", "add_line", 1, line_id="L1", item="?", qty=1, seat=1, course="1", request=GTC_QUART),
        payload("c", "add_line", 2, line_id="L2", item="?", qty=2, seat=2, request={"variant_id": "TSINGTAO:bottle"}),
        payload("d", "add_line", 3, line_id="L3", item="?", qty=1, request={"variant_id": "CALROLL:roll"}),
        payload("e", "add_line", 4, line_id="L4", item="?", request={"variant_id": "NOPE:x"}),
        payload("f", "discount", 5, discount_id="D1", reason="loyalty", kind="percent", value="10", applied_by="Amy"),
        payload("g", "charge", 6, charge_id="C1", code="auto_gratuity", applied_by="Amy"),
        payload("h", "set_field", 7, split={"by": "seat"}),
        payload("i", "pay", 8, payment_id="P1", method="cash", amount="10.00", tendered="20.00", by="Amy", check=1),
        *more,
    ]
    answer = c.post("/orders/o1/ops", json=ops)
    assert answer.status_code == 202, answer.text
    return c, answer.json()


def a_batch() -> None:
    _, took = table()
    assert took["accepted"] == ["a", "b", "c", "d", "f", "g", "h", "i"] and took["cursor"] == 8
    (refused,) = took["refused"]
    assert (refused["op_id"], refused["error"]) == ("e", "invalid_line")
    assert refused["problems"][0]["code"] == "unknown_variant"  # why, in the menu's own words


def a_check() -> None:
    c, _ = table()
    check = c.get("/orders/o1/check").json()
    assert (check["subtotal"], check["discount_total"], check["charge_total"]) == ("47.45", "4.75", "7.69")
    assert (check["tax"], check["total"], check["paid"], check["due"]) == ("2.99", "53.38", "10.00", "43.38")
    assert [m["label"] for m in check["lines"][0]["modifiers"]] == ["Extra spicy", "Brown rice"]
    assert check["charges"][0]["applied_by"] == "Amy" and check["tax_table"]["rounding"] == "check"
    # the table's checks: each with its dishes (a shared one says with whom), its part of everything, and
    # what was paid on it
    assert check["split"] == {"by": "seat"} and [part["check"] for part in check["checks"]] == [1, 2]
    first, second = check["checks"]
    assert [m["label"] for m in first["lines"][0]["modifiers"]] == ["Extra spicy", "Brown rice"]
    assert (first["lines"][1]["shared"], second["lines"][1]["shared"]) == ([2], [1])
    assert check["payments"][0]["check"] == 1 and first["paid"] == "10.00" and second["payments"] == []
    # in equal parts instead: the checks say only what each owes
    c.post("/orders/o1/ops", json=[payload("j", "set_field", 9, split={"by": "even", "ways": 3})])
    check = c.get("/orders/o1/check").json()
    assert check["split"] == {"by": "even", "ways": 3}
    assert all("subtotal" not in part for part in check["checks"]) and len(check["checks"]) == 3


def an_order() -> None:
    c, _ = table()
    order = c.get("/orders/o1").json()
    assert (order["status"], order["fields"]["table"], order["fields"]["split"]) == ("open", "12", {"by": "seat"})
    assert list(order["lines"]) == ["L1", "L2", "L3"]  # in check order; the dish the menu refused never came on
    dish = order["lines"]["L1"]
    assert dish["request"] == GTC_QUART and (dish["seat"], dish["course"], dish["by"]) == (1, "1", "")
    # the menu's own snapshot of the dish as it was sold, with nothing of what it costs to make
    assert (dish["priced"]["item"], dish["priced"]["unit_price"]) == ("GTC", "25.95")
    assert [m["label"] for m in dish["priced"]["modifiers"]] == ["Extra spicy", "Brown rice"]
    assert dish["priced"]["kitchen"][0]["station"] == "wok" and "cost" not in dish["priced"]
    # what was put on the check and taken on it, each under its id
    assert order["discounts"]["D1"]["active"] and order["charges"]["C1"]["code"] == "auto_gratuity"
    assert order["payments"]["P1"] == {
        "method": "cash",
        "amount": "10.00",
        "tendered": "20.00",
        "note": "",
        "by": "Amy",
        "check": 1,
    }


def the_orders() -> None:
    c, _ = table()
    (whole,) = c.get("/orders", params={"hours": 24}).json()["orders"]
    assert whole == c.get("/orders/o1").json()  # the same order, when the kitchen has said nothing of it
    # brief: no dish says what it was configured as or priced at, and the order says when it was opened
    answer = c.get("/orders", params={"brief": True, "hours": 24}).json()
    (brief,) = answer["orders"]
    assert answer["cursor"] == 8 and brief["opened_ms"] == T0
    assert {"request", "priced"} & set(brief["lines"]["L1"]) == set()
    assert {name: line for name, line in brief.items() if name not in ("lines", "opened_ms")} == {
        name: line for name, line in whole.items() if name != "lines"
    }


def the_last_order() -> None:
    c = counter()
    takeout(c, "o1", -2 * HOUR, channel="phone", phone="781 555 1234")
    answer = c.get("/orders/last", params={"phone": "+1 (781) 555-1234"}).json()
    assert (answer["phone"], answer["order"]["order_id"]) == ("7815551234", "o1")
    assert answer["order"]["fields"]["channel"] == "phone"
    assert c.get("/orders/last", params={"phone": "781 555 9999"}).json()["order"] is None


def the_floor() -> None:
    c, _ = table()
    floor = c.get("/floor").json()
    assert {t["room"] for t in floor["tables"]} == {room["id"] for room in floor["rooms"]}
    assert floor["timers"]["stages"]["unsent"] == {"warn": 5, "late": 10} and floor["moves"] is True
    # the table's open check: what it comes to, and what it is waiting on since when
    (check,) = floor["status"]["12"]
    assert (check["order_id"], check["guests"], check["server"], check["items"]) == ("o1", 2, "Amy", 4)
    assert (check["total"], check["timer"]) == ("53.38", {"stage": "unsent", "since_ms": T0 + 1})
    assert "ready" not in check  # the kitchen marked nothing made


def the_food_cost() -> None:
    """The four calls that say what food cost is aimed for: Location's page reads and writes all of it, and
    Dishes sold gives one category or one dish its own. Each answers all that is kept."""
    h = costed()
    manager = h.manager()
    asked = {"aim_percent": 30, "categories": {"beer": 22}, "dishes": {"DRAFT": 45}}
    assert h.c.put("/settings/food_cost", json=asked, headers=manager).json() == asked
    one = h.c.put("/settings/food_cost/category", json={"category": "sides", "aim_percent": 28}, headers=manager)
    assert one.json() == asked | {"categories": {"beer": 22, "sides": 28}}
    dish = h.c.put("/settings/food_cost/dish", json={"dish": "WINGS", "aim_percent": 40}, headers=manager)
    assert dish.json() == one.json() | {"dishes": {"DRAFT": 45, "WINGS": 40}}
    assert h.c.get("/settings/food_cost", headers=manager).json() == dish.json()


def the_menu() -> None:
    answer = client().get("/menu").json()
    (dinner,) = answer["menus"]
    sections = {section["section_id"]: section for section in dinner["sections"]}
    tile = next(entry for entry in sections["dinner/chefs"]["entries"] if entry["item"] == "GTC")
    assert [(v["variant_id"], v["price"], v["status"]) for v in tile["variants"]] == [
        ("GTC:pint", "13.95", "available"),
        ("GTC:quart", "24.95", "available"),
    ]
    assert (tile["number"], tile["has_options"], tile["needs_choice"], tile["tax_class"]) == (
        "87",
        True,
        True,
        "prepared_food",
    )
    assert "asks_price" not in tile  # said only of a dish whose price is typed


def a_dish() -> None:
    c = client()
    dish = c.get("/menu/items/GTC", params={"entry": "dinner:87"}).json()
    assert (dish["kind"], dish["station"], dish["tax_class"]) == ("standard", "wok", "prepared_food")
    assert [(g["group_id"], g["min_select"], g["max_select"]) for g in dish["groups"]] == [
        ("spice", 0, 1),
        ("rice", 1, 1),
        ("addons", 0, None),
    ]
    assert dish["groups"][0]["words"] == {"extra": "2", "side": "1", "light": "1"}
    # a combination: a choice that is a dish of its own names it and brings that dish's choices
    combo = c.get("/menu/items/C5", params={"entry": "dinner:C5"}).json()
    entree = combo["groups"][0]["options"][0]
    assert (combo["kind"], entree["linked_item"]) == ("combo", "GTC")
    assert [g["group_id"] for g in entree["groups"]] == ["spice", "rice", "addons"]


def a_service() -> TestClient:
    """A kitchen in the middle of a service. Table 12: chicken with choices for seat 1, who told of an
    allergy, a roll for seat 2 and a beer; the wok has made the chicken and the beer went out. And a phone
    order in two bags, one of them named, that the pass sent out whole."""
    c = cooking("wok", "sushi", "bar", "takeout")

    def ring(order_id: str, *steps: tuple[str, dict[str, Any]], device: str = "t1", at: int = 0) -> None:
        ops = [
            {**rung(device, f"{order_id}-{at + n}", kind, at + n, **data), "order_id": order_id}
            for n, (kind, data) in enumerate(steps)
        ]
        answer = c.post(f"/orders/{order_id}/ops", json=ops)
        assert answer.status_code == 202 and answer.json()["refused"] == [], answer.text

    ring(
        "o1",
        ("create", {"table": "12", "order_type": "dine_in", "server": "Amy", "guests": 4}),
        ("add_line", {"line_id": "L1", "item": "?", "request": GTC_QUART, "seat": 1, "note": "no onion"}),
        ("add_line", {"line_id": "L2", "item": "?", "request": ROLL, "seat": 2}),
        ("add_line", {"line_id": "L3", "item": "?", "request": BEER}),
        ("allergy", {"seat": 1, "allergens": ["peanut"], "note": "carries a pen"}),
        ("fire", {"course": "*"}),
    )
    ring("o1", ("done", {"station": "wok", "line_ids": ["L1"]}), device="k1", at=60)
    ring("o1", ("done", {"station": PASS, "line_ids": ["L3"]}), device="p1", at=70)
    ring(
        "o2",
        ("create", {**PHONE, "bag_names": {"1": "Mom"}, "note": "ring the bell"}),
        ("add_line", {"line_id": "L1", "item": "?", "request": CHICKEN, "seat": 1}),
        ("add_line", {"line_id": "L2", "item": "?", "request": ROLL, "seat": 2}),
        ("fire", {"course": "*"}),
    )
    ring("o2", ("done", {"station": "wok", "line_ids": ["L1"]}), device="k1", at=60)
    ring("o2", ("done", {"station": PASS, "line_ids": ["L1", "L2"]}), device="p1", at=80)
    return c


def a_stations_screen() -> None:
    c = a_service()
    wok = c.get("/kitchen/screen", params={"stations": "wok"}).json()
    assert wok["stations"] == [{"code": "wok", "name": "Wok"}] and (wok["warn"], wok["late"]) == (10, 20)
    assert "pass" not in wok and wok["tickets"] == []  # the wok has made all it had
    table, phone = wok["recent"]
    assert (table["order_id"], table["table"], table["server"], table["guests"]) == ("o1", "12", "Amy", 4)
    assert table["allergies"] == ["Seat 1: Peanuts - carries a pen"] and table["also_at"] == ["Sushi bar", "Bar"]
    (chicken,) = table["lines"]
    assert (chicken["modifiers"], chicken["depths"], chicken["note"]) == (["加辣", "糙米"], [0, 0], "no onion")
    assert (chicken["seat"], chicken["allergy"], chicken["made"]) == (1, "Peanuts - carries a pen", ["wok"])
    assert chicken["done"] and chicken["done_ms"] == table["done_ms"] == T0 + 60 and "cooks" not in chicken
    # the phone order: whose it is, and its dishes by the bag where a table's say the seat
    assert (phone["order_no"], phone["customer"], phone["channel"], phone["to_go"]) == (1, "Linda", "phone", True)
    assert phone["note"] == "ring the bell" and phone["bag_names"] == {"1": "Mom"}
    assert (phone["lines"][0]["seat"], phone["lines"][0]["bag"]) == (None, 1)
    # the screen of two stations: a ticket with dishes still to make, and who else cooks for it
    two = c.get("/kitchen/screen", params={"stations": "sushi,takeout"}).json()
    assert [station["code"] for station in two["stations"]] == ["sushi", "takeout"]
    (waiting,) = two["tickets"]
    assert [(line["stations"], line["done"], line["done_ms"]) for line in waiting["lines"]] == [
        (["takeout"], False, None),
        (["sushi"], False, None),
    ]
    assert "done_ms" not in waiting and "bag_names" not in waiting and "bag" not in waiting["lines"][0]
    assert "readies" not in waiting
    assert [line["stations"] for line in two["recent"][0]["lines"]] == [["takeout"], ["sushi", "takeout"]]
    # where the location has the kitchen mark to-go orders Ready, the ticket whose last marks do it says so
    saved_by_a_manager(c, "kitchen_screens", marks_ready=True)
    roll = {"line_id": "L1", "item": "?", "request": ROLL}
    steps = [("create", PHONE), ("add_line", roll), ("fire", {"course": "*"})]
    ops = [{**rung("t1", f"o3-{n}", kind, n, **data), "order_id": "o3"} for n, (kind, data) in enumerate(steps)]
    assert c.post("/orders/o3/ops", json=ops).json()["refused"] == []
    bags = c.get("/kitchen/screen", params={"stations": "takeout"}).json()["tickets"]
    # (table 12's chicken was asked for to go: on the packer's screen too, and no table's ticket ever says it)
    assert [(bag["order_id"], bag.get("readies")) for bag in bags] == [("o3", True), ("o1", None)]


def the_pass() -> None:
    answer = a_service().get("/kitchen/pass").json()
    assert answer["pass"] is True and answer["stations"] == []  # none named: every station
    (table,) = answer["tickets"]
    chicken, roll, beer = table["lines"]
    assert [line["stations"] for line in table["lines"]] == [[PASS]] * 3
    assert chicken["cooks"] == [
        {"code": "wok", "name": "Wok", "made": True},
        {"code": "takeout", "name": "Takeout", "made": False},
    ]
    assert (chicken["done"], roll["done"], beer["done"], beer["done_ms"]) == (False, False, True, T0 + 70)
    assert (beer["made"], beer["cooks"]) == ([PASS], [{"code": "bar", "name": "Bar", "made": False}])
    # the phone order went out whole
    (phone,) = answer["recent"]
    assert (phone["order_id"], phone["done_ms"], phone["bag_names"]) == ("o2", T0 + 80, {"1": "Mom"})
    assert [(line["bag"], line["done"]) for line in phone["lines"]] == [(1, True), (2, True)]
    # told its stations, it watches those alone
    wok = a_service().get("/kitchen/pass", params={"stations": "wok"}).json()
    assert wok["stations"] == [{"code": "wok", "name": "Wok"}]
    assert [line["line_id"] for line in wok["tickets"][0]["lines"]] == ["L1"]


def the_orders_ahead() -> None:
    answer = week().c.get("/orders/ahead").json()
    tonight, saturday = answer["days"]
    assert (answer["today"], tonight["day"], saturday["day"]) == ("2026-11-16", "2026-11-16", "2026-11-21")
    # a catering order for Saturday noon: who, how it leaves, what is on it and what is still to collect
    chen, park = saturday["orders"]
    assert (chen["customer_name"], chen["phone"], chen["channel"]) == ("Chen", "781 555 0101", "catering")
    assert (chen["handover"], chen["address"], chen["guests"]) == ("delivery", "12 Main St, Winchester", 30)
    assert chen["items"] == [{"name": "Pu Pu Platter", "qty": 2}, {"name": "Chicken wings", "qty": 3}]
    assert (chen["total"], chen["paid"], chen["due"], chen["unsent"]) == ("65.01", "20.00", "45.01", 0)
    # one paid in full and closed is still Saturday's food
    assert (park["status"], park["handover"], park["due"]) == ("closed", "pickup", "0.00")
    assert (saturday["count"], saturday["guests"]) == (2, 38)
    assert (saturday["total"], saturday["paid"], saturday["due"]) == ("83.15", "38.14", "45.01")
    # and tonight's phone order, which nobody sent yet and no event goes with
    (lee,) = tonight["orders"]
    assert (lee["order_no"], lee["guests"], lee["handover"], lee["unsent"], tonight["unsent"]) == (3, None, None, 1, 1)


def what_was_left_open() -> None:
    """The same hub nine days later: nobody closed Chen's order, Lee's, Ann's or the table. The lists leave them
    out and say how many they are, a list of their own says which, and a manager closes them."""
    h = week()
    h.now = at(21, day=25)
    for ask in ("status=open&brief=true", "status=open"):
        answer = h.c.get(f"/orders?{ask}&recent=true").json()
        assert (answer["orders"], answer["left_open"]) == ([], 4)
    ahead = h.c.get("/orders/ahead", params={"recent": True}).json()
    assert (ahead["days"], ahead["left_open"]) == ([], 4)
    day = h.c.get("/reports/day", params={"recent": True}, headers=h.manager()).json()
    today = h.c.get("/reports/today", params={"recent": True}, headers=h.manager()).json()
    assert (day["earlier"], day["left_open"], today["open"]["count"], today["day"]["left_open"]) == ([], 4, 0, 4)
    answer = h.c.get("/orders/left-open").json()
    assert (answer["since"], answer["count"], answer["unpaid"]) == ("2026-11-23", 4, 4)
    saturday, monday = answer["days"]
    (chen,), (lee, ann, table) = saturday["orders"], monday["orders"]
    assert (saturday["day"], chen["customer_name"], chen["due"], chen["unsent"]) == ("2026-11-21", "Chen", "45.01", 0)
    assert (monday["day"], monday["count"], lee["order_no"], lee["unsent"]) == ("2026-11-16", 3, 3, 1)
    assert (ann["customer_name"], table["table"], table["order_type"]) == ("Ann", "12", "dine_in")
    approval = managers_pin(h.c, "left-open")
    closing = "/orders/left-open/close"
    assert h.c.post(closing, json={**approval, "day": "2026-11-16"}).json() == {"closed": 3, "left": 0}
    assert h.c.post(closing, json=approval).json() == {"closed": 1, "left": 0}
    assert h.c.get("/orders/left-open").json()["days"] == []


def the_prep_list() -> None:
    h = week()
    h.ring("c1", "L3", GTC_QUART, at(17, 24), qty=2)  # extra spicy, brown rice: not the plain dish, and not sent
    saturday = h.c.get("/orders/ahead/prep", params={"day": "2026-11-21"}).json()
    assert (saturday["day"], saturday["today"]) == ("2026-11-21", "2026-11-16")
    chen, park = saturday["orders"]
    assert (chen["customer_name"], chen["guests"], chen["handover"], chen["dishes"], chen["unsent"]) == (
        "Chen",
        30,
        "delivery",
        7,
        2,
    )
    assert (saturday["count"], saturday["guests"], saturday["dishes"], saturday["unsent"]) == (2, 38, 8, 2)
    # a station a dish it makes: the chicken both ways it is wanted, the platters with their parts
    wok, fryer = saturday["stations"]
    assert (wok["station"], wok["name"], fryer["station"]) == ("wok", "Wok", "fryer")
    (chicken,) = wok["rows"]
    assert chicken["ways"] == [{"qty": 2, "choices": ["加辣", "糙米"], "depths": [0, 0], "note": ""}]
    assert [(row["qty"], row["label"], row["header"]) for row in fryer["rows"]] == [
        (3, "宝宝盘", ""),
        (3, "蛋卷", "4 宝宝盘"),
        (3, "鸡翅", ""),
        (3, "鸡翅", "4 宝宝盘"),
    ]
    assert {row["first_ms"] for row in fryer["rows"]} == {chen["promised_ms"]}  # by when the first of each
    on_paper = h.c.post("/orders/ahead/prep/print", json={"day": "2026-11-21"}).json()
    assert (on_paper["day"], on_paper["printed_at"]) == ("2026-11-21", {"id": "front", "name": "takeout"})


def the_days_report() -> None:
    """Monday's evening as `tests/orders/test_day.py` rings it, with a table for the PTA charged no tax, a
    dollar taken for Lee's order once more while no hub answered, and Amy on the clock since nine."""
    h = evening(Hub(now=at(19, day=15), clock_on=True))
    h.op("o2", "pay", at(21, 1), payment_id="again", method="cash", amount="1.00", by="Ben", offline=True)
    supper(h, "o7", table="9")
    assert exempt(h, "o7", at(21, 5))["refused"] == []
    assert h.c.post("/timeclock/punch", json={"device": "t1", "pin": "1111", "action": "in"}).status_code == 200
    h.now = at(21, 30)
    report = h.report()
    assert (report["day"], report["today"], report["checks"], report["guests"]) == ("2026-11-16", True, 5, 10)
    assert (report["sales"]["gross"], report["sales"]["net"], report["sales"]["total"]) == ("74.55", "72.55", "76.51")
    # every split of the dishes sold has rows in it, and what came off is counted
    rows = {name: len(report[name]) for name in ("menus", "categories", "kinds", "staff", "hours", "discounts")}
    assert rows == {"menus": 1, "categories": 3, "kinds": 2, "staff": 2, "hours": 4, "discounts": 1}
    assert [report[name]["count"] for name in ("voids", "voided_checks", "later")] == [1, 1, 1]
    # the money by how it was paid, and what of it was for a check of another day
    assert [(row["method"], row["amount"]) for row in report["money"]["taken"]] == [
        ("cash", "26.00"),
        ("card", "8.84"),
        ("elsewhere", "18.14"),
    ]
    assert (report["money"]["for_other_days"], report["money"]["due"]) == ("11.96", "36.49")
    # the checks still to be settled, each list the oldest first: open, closed and not paid, left from Sunday
    assert [[row["order_id"] for row in report[name]] for name in ("open", "unpaid", "earlier")] == [
        ["o7", "o3"],
        ["o4"],
        ["y1"],
    ]
    # and the one with money to give back
    (lee,) = report["paid_over"]
    assert (lee["order_id"], lee["customer_name"], lee["due"], lee["over"]) == ("o2", "Lee", "0.00", "1.00")
    assert report["money"]["over"] == "1.00"
    assert (report["earlier"][0]["day"], report["unsent"]) == ("2026-11-15", 2)
    # the check charged no tax, with for whom and the tax that was not charged
    (pta,) = report["tax_exempt"]["checks"]
    assert (pta["order_id"], pta["organisation"], pta["approved_by"]) == ("o7", "Winchester PTA", "Mike")
    assert (pta["by"], pta["tax"], pta["total"]) == ("Amy", "1.12", "15.95")
    assert (report["tax_exempt"]["count"], report["tax_exempt"]["sales"]) == (1, "15.95")
    clock = report["clock"]
    assert (clock["people"], clock["worked_ms"], [who["name"] for who in clock["on_now"]]) == (1, 25 * 60_000, ["Amy"])
    on_paper = h.c.post("/reports/day/print", json={}, headers=h.manager()).json()
    assert (on_paper["day"], on_paper["printed_at"]) == ("2026-11-16", {"id": "front", "name": "takeout"})


def a_week_held_to_a_food_cost() -> Hub:
    """A week read on Tuesday the 17th at nine, on a hub that knows what its dishes cost to make. On Monday
    a table of appetizers and beer (`tests/orders/test_food_cost_aim.py`) and the chicken of
    `tests/orders/test_dishes.py`, in two sizes with their choices; four pints the Tuesday before. The
    location aims for a food cost of 30, the appetizers for 20, the beer for 31, and the spring roll, kept
    cheap on purpose, for 90 of its own."""
    sold = {"eggroll": 10, "spring": 3, "wings": 6, "pupu": 1, "draft": 4, "beer": 4}
    costs = APPS | BAR | {"GTC:quart": "9.00", "GTC:pint": "5.00"}
    h = chicken_night(night(type_costs(costed(clock_on=True), costs), **sold))
    aiming(h, 30, {"sides": 20, "beer": 31}, {"SPRINGROLL": 90})
    night(h, "w1", day=10, draft=4)
    return tuesday(h, 21)


def the_dishes_sold() -> None:
    answer = dishes_sold(a_week_held_to_a_food_cost(), "2026-11-10", "2026-11-16")
    span, sold = answer["span"], {row["item"]: row for row in answer["dishes"]}
    assert (answer["aim_percent"], span["count"], span["amount"], span["cost_percent"]) == (30, 36, "285.70", "31.2")
    assert (answer["before"]["first"], answer["before"]["count"]) == ("2026-11-03", 0)
    # a dish in two sizes with every choice made on it, over the 30 as a whole and in its quarts
    chicken = sold["GTC"]
    assert (chicken["count"], chicken["amount"], chicken["cost_percent"]) == (4, "88.30", "31.7")
    assert (chicken["over_aim"], chicken["aim_each"], chicken["sold_each"]) == (True, "23.34", "22.08")
    assert [(size["name"], size["count"], size.get("over_aim")) for size in chicken["sizes"]] == [
        ("Pint", 2, None),
        ("Quart", 2, True),
    ]
    assert [(row["group"], row["name"], row["count"]) for row in chicken["options"]][-2:] == [
        ("Add-ons", "EXTRA Add shrimp", 1),
        ("Add-ons", "SIDE Extra sauce", 1),
    ]
    assert chicken["advice_why"] == "nothing_beside"  # the only dish of its category
    # which of the four each appetizer is, and the one that aims for a food cost of its own
    advice = {code: sold[code]["advice"] for code in ("EGGROLL", "WINGS", "PUPU", "SPRINGROLL")}
    assert advice == {"EGGROLL": "raise_price", "WINGS": "keep", "PUPU": "promote", "SPRINGROLL": "rethink"}
    assert (sold["SPRINGROLL"]["aim_own"], sold["WINGS"]["aim_percent"]) == (90, 20)
    assert "cost" not in sold["TEA"] and sold["TEA"]["count"] == 0  # on the menu, and nobody ordered it
    # the appetizers together, without the spring roll: over their 20, and by which dishes
    sides = next(row for row in answer["categories"] if row["code"] == "sides")
    assert (sides["aim_own"], sides["apart"], sides["rest"]["cost_percent"]) == (20, 1, "22.7")
    assert sides["whole"] == {
        "aim_percent": 20,
        "over_by": "2.87",
        "place": 2,
        "over_from": [
            {"item": "WINGS", "name": "Chicken wings", "over_by": "4.26"},
            {"item": "PUPU", "name": "Pu Pu Platter", "over_by": "0.61"},
        ],
    }
    assert (sides["dishes"], sides["often_from"], sides["left_each_from"]) == (4, 4, "4.16")


def the_food_cost_by_week() -> None:
    h = a_week_held_to_a_food_cost()
    answer = h.c.get("/reports/dishes/weeks", params={"dish": "GTC"}, headers=h.manager()).json()
    assert answer["dish"] == "GTC"
    assert answer["sizes"] == [
        {"variant": "GTC:pint", "name": "Pint"},
        {"variant": "GTC:quart", "name": "Quart"},
        {"variant": "GTC:lunch", "name": "Lunch"},
    ]
    last, earlier = answer["weeks"][0], answer["weeks"][1]
    assert len(answer["weeks"]) == 8 and (last["span"]["first"], last["span"]["last"]) == ("2026-11-10", "2026-11-16")
    assert (last["aim_percent"], last["span"]["cost_percent"]) == (30, "31.2")
    # the dish in that week, with what one sold for, and each size by itself, also the one nobody ordered
    (chicken,) = last["dishes"]
    assert (chicken["count"], chicken["each"]) == (4, "22.08")
    assert [(size["variant"], size["count"], size.get("each")) for size in chicken["sizes"]] == [
        ("GTC:pint", 2, "18.20"),
        ("GTC:quart", 2, "25.95"),
        ("GTC:lunch", 0, None),
    ]
    assert [row["code"] for row in last["categories"] if "whole" in row] == ["sides", "beer", "chefs"]
    # and a week it did not sell in: its row all the same, with no price to say
    (unsold,) = earlier["dishes"]
    assert (unsold["count"], "each" in unsold, earlier["span"]["count"]) == (0, False, 0)
    # without a dish, the weeks say none
    weeks = h.c.get("/reports/dishes/weeks", headers=h.manager()).json()
    assert "dish" not in weeks and "sizes" not in weeks and "dishes" not in weeks["weeks"][0]


def the_day_so_far() -> None:
    """Tuesday at nine: forty pints tonight and four the Tuesday before, Amy on the clock since five, and
    the week between held to a food cost (`tests/orders/test_food_cost_aim.py`)."""
    sold = {"eggroll": 10, "spring": 3, "wings": 6, "pupu": 1, "draft": 4, "beer": 4}
    h = aiming(night(type_costs(costed(clock_on=True), APPS | BAR), **sold), 30, {"sides": 20, "beer": 31})
    night(h, "w1", day=10, draft=4)
    h.now = at(17, day=17)
    assert h.c.post("/timeclock/punch", json={"device": "t1", "pin": "1111", "action": "in"}).status_code == 200
    night(h, "t1", day=17, draft=40)
    answer = today(tuesday(h, 21))
    tonight = answer["day"]
    assert (tonight["day"], tonight["sales"]["net"], answer["per_check"]) == ("2026-11-17", "280.00", "280.00")
    assert tonight["clock"]["net_per_hour"] == "70.00"  # four hours worked
    assert (answer["before"]["first"], answer["before"]["sales"]["net"]) == ("2026-11-10", "28.00")
    assert answer["hours"] == [{"hour": 18, "now": "280.00", "before": "28.00"}]
    assert answer["pace"] == {"now": "280.00", "before": "28.00", "before_ms": at(21, day=10)}
    assert answer["open"] == {"count": 3, "total": "510.82", "due": "510.82"}  # nobody paid on any night
    # the food cost of the seven days before, and the categories over the number they are held to
    week = answer["food_cost"]
    assert (week["first"], week["last"], week["cost_percent"], week["held"], week["over_count"]) == (
        "2026-11-10",
        "2026-11-16",
        "31.0",
        2,
        2,
    )
    assert [(row["code"], row["over_by"], row["aim_percent"], row["cost_percent"]) for row in week["over"]] == [
        ("sides", "9.17", 20, "27.9"),
        ("beer", "3.58", 31, "35.4"),
    ]


def two_mondays_with_a_clock() -> Hub:
    """The two Mondays of `tests/orders/test_sales_by_server.py`, each table its server's, on a hub that
    knows what an appetizer costs to make and uses the time clock: Amy on it since five on the 16th, and
    two of that night's checks paid."""
    h = costed(clock_on=True)
    h.now = at(17)
    assert h.c.post("/timeclock/punch", json={"device": "t1", "pin": "1111", "action": "in"}).status_code == 200
    two_mondays(type_costs(h, APPS))
    h.pay("a1", at(17, 45), "10.00", "card")
    h.pay("n1", at(19, 15), "21.61", "cash")
    h.now = at(21)
    return h


def the_sales() -> None:
    answer = sales(two_mondays_with_a_clock(), "2026-11-16")
    span, before = answer["span"], answer["before"]
    assert (span["first"], span["running"], span["checks"], span["guests"]) == ("2026-11-16", True, 5, 8)
    assert (span["sales"]["net"], span["per_check"], span["per_guest"]) == ("77.05", "15.41", "7.08")
    assert span["turn"] == {"tables": 3, "minutes": 50}
    # what the appetizers cost to make, on the span and on its one day
    assert (span["food_cost"]["cost"], span["food_cost"]["cost_percent"]) == ("14.75", "26.1")
    assert span["days"][0]["food_cost"] == span["food_cost"]
    rows = {name: len(span[name]) for name in ("days", "hours", "menus", "categories", "kinds", "discounts")}
    assert rows == {"days": 1, "hours": 3, "menus": 1, "categories": 3, "kinds": 2, "discounts": 1}
    # by whose check it was and what each rang in, the website's order under no name
    assert [(row["name"], row["checks"], row["net"], row["rang"]["amount"]) for row in span["servers"]] == [
        ("Amy", 3, "53.35", "48.85"),
        ("Ben", 1, "20.20", "23.45"),
        ("Mike", 0, "0.00", "3.25"),
        ("", 1, "3.50", "3.50"),
    ]
    assert [(row["method"], row["amount"]) for row in span["money"]["taken"]] == [("cash", "21.61"), ("card", "10.00")]
    assert span["clock"] == {"worked_ms": 4 * HOUR, "people": 1, "unended": 0, "net_per_hour": "19.26"}
    # and the Monday before to hold beside it, when nobody was on the clock
    assert (before["first"], before["checks"], before["sales"]["net"]) == ("2026-11-09", 1, "24.40")
    assert before["clock"]["net_per_hour"] is None
    assert answer["max_days"] == 92


def the_sales_sheet() -> None:
    answer = sheet(two_mondays_with_a_clock(), "2026-11-09", "2026-11-16")
    assert (answer["first"], answer["last"], answer["running"]) == ("2026-11-09", "2026-11-16", True)
    # a line for each of the eight days and one of totals, each as wide as the names of the columns
    assert len(answer["rows"]) == 8
    assert {len(line) for line in (answer["columns"], answer["total"], *answer["rows"])} == {29}
    monday = dict(zip(answer["columns"], answer["rows"][-1], strict=True))
    assert (monday["Day"], monday["Checks"], monday["Net sales"]) == ("2026-11-16", "5", "77.05")
    assert (monday["Cash"], monday["Card"], monday["Money taken"]) == ("21.61", "10.00", "31.61")
    # and what stands between the day's total and that money: here only what is still owed
    between = ["Still owed", "Paid over", "Paid on other days", "Taken for other days", "Taken on voided checks"]
    assert answer["columns"][-5:] == between
    assert [monday[name] for name in between] == ["50.84", "0.00", "0.00", "0.00", "0.00"]
    assert answer["total"][:3] == ["Total", "6", "11"]


def the_adjustments() -> None:
    """A table with something on every list. Two dishes are sold at a typed price: one is voided after the
    kitchen had it, with a reason and a manager's PIN, and the other is comped with one. A third typed dish
    and one of two orders of wings come off before anything was sent. A loyalty discount is put on and taken
    off again, and a gratuity is added by hand."""
    c = typing_prices()
    a_table(c)
    ring_in(c, "L1", {**OPEN, "price": "18.50", "name": "Lobster ginger scallion"}, 1000)
    ring_in(c, "L2", {**OPEN, "price": "9", "name": "Side of greens"}, 2000)
    ring_in(c, "L3", {**LOBSTER, "price": "42"}, 3000, by="Ben", by_id="s2")
    ring_in(c, "L4", WINGS, 3500, qty=2)
    ops = [
        payload("fewer", "set_line", 3800, line_id="L4", qty=1, by="Ben", by_id="s2"),
        payload("off", "void_line", 4000, line_id="L1", by="Amy", by_id="s1"),
        payload("fire", "fire", 5000, course="*"),
        payload("void", "void_line", 6000, line_id="L2", reason="kitchen-error", by="Amy", approval=to_void(c)),
        payload("loyal", "discount", 7000, discount_id="D2", reason="loyalty", kind="percent", value="10"),
        payload("gone", "remove_discount", 7100, discount_id="D2"),
        payload("comp", "discount", 7200, discount_id="D1", reason="comp", kind="comp", line_id="L3", applied_by="Amy"),
        payload("tip", "charge", 8000, charge_id="C1", code="auto_gratuity", applied_by="Amy"),
    ]
    ops[-2]["data"]["approval"] = approval(c)
    for one in ops:
        assert c.post("/orders/o1/ops", json=[one]).json()["refused"] == [], one
    answer = c.get("/reports/adjustments", headers=office(c)).json()
    mike = {"staff_id": "s3", "name": "Mike"}
    # the dishes sold at a typed price: the one voided since is listed and counts for nothing
    assert [
        (t["line_id"], t["item"], t["menu_name"], t["named"], t["voided"], t["amount"]) for t in answer["typed"]
    ] == [
        ("L2", "Side of greens", "Open Food", True, True, "0.00"),
        ("L3", "Twin Lobsters", "Twin Lobsters", False, False, "42.00"),
    ]
    assert (answer["typed_total"], answer["typed_count"]) == ("42.00", 1)
    assert answer["typed_by_staff"] == [{"key": "Ben", "amount": "42.00", "count": 1}]
    # what came off before it was sent: one of the two wings, and the dish taken off whole
    assert [
        (t["line_id"], t["item"], t["qty"], t["amount"], t["by"], t["rung_by"], t["on_check_ms"])
        for t in answer["taken_off"]
    ] == [
        ("L4", "Chicken wings", 1, "8.95", "Ben", "Amy", 300),
        ("L1", "Lobster ginger scallion", 1, "18.50", "Amy", "Amy", 3000),
    ]
    assert (answer["taken_off_total"], answer["taken_off_count"]) == ("27.45", 2)
    assert [(row["key"], row["amount"]) for row in answer["taken_off_by_staff"]] == [("Amy", "18.50"), ("Ben", "8.95")]
    called = {"order_id": "o1", "table": "12", "order_no": None, "customer_name": None}
    assert answer["taken_off_by_check"] == [{**called, "amount": "27.45", "count": 2}]
    # the void, with why and who approved it
    (void,) = answer["voids"]
    assert (void["line_id"], void["item"], void["amount"], void["status"]) == ("L2", "Side of greens", "9.00", "open")
    assert (void["reason"], void["reason_name"], void["by"], void["approved_by"]) == (
        "kitchen-error",
        "Kitchen error",
        "Amy",
        mike,
    )
    assert (answer["void_total"], answer["void_count"]) == ("9.00", 1)
    assert answer["voids_by_approver"] == [{"key": "Mike", "amount": "9.00", "count": 1}]
    # the comp as the check says it, with the check it is on; the discount taken off again is only counted
    (comp,) = answer["discounts"]
    assert (comp["order_id"], comp["table"], comp["discount_id"], comp["line_id"]) == ("o1", "12", "D1", "L3")
    assert (comp["amount"], comp["applied_by"], comp["approved_by"]) == ("42.00", "Amy", mike)
    assert (answer["discount_total"], answer["removed"]) == ("42.00", 1)
    assert answer["by_approver"] == [{"key": "Mike", "amount": "42.00"}]
    (tip,) = answer["charges"]
    assert (tip["charge_id"], tip["amount"], tip["gratuity"], tip["applied_by"]) == ("C1", "1.61", True, "Amy")
    assert answer["charge_total"] == "1.61"


def the_kitchens_times() -> None:
    """Monday's two tables of `tests/printing/test_took.py`, read at nine: the fryer and the wok marked
    their dishes, the bar has no screen, and nobody marked anything gone out."""
    answer = kitchen_times(a_kitchens_evening())
    span, minute = answer["span"], 60_000
    made = span["made"]
    assert (made["tickets"], made["avg_ms"], made["longest_ms"], made["late"]) == (4, 765_000, 22 * minute, 1)
    assert (span["out"]["tickets"], span["out"]["avg_ms"], span["out"]["open"]) == (0, None, 2)
    assert [(row["name"], row["tickets"], row["median_ms"]) for row in span["stations"]] == [
        ("Fryer", 2, 450_000),
        ("Wok", 2, 18 * minute),
    ]
    assert span["silent"] == [{"code": "bar", "name": "Bar", "open": 1}]
    assert [(row["hour"], row["tickets"]) for row in span["hours"]] == [(18, 4)]
    assert [(row["day"], row["tickets"]) for row in span["days"]] == [("2026-11-16", 4)]
    assert [(row["name"], row["count"]) for row in span["dishes"]] == [
        ("General Tso's Chicken", 2),
        ("Egg roll", 1),
        ("Chicken wings", 2),
    ]
    slowest = span["slowest"][0]
    assert (slowest["order_id"], slowest["table"], slowest["station_name"]) == ("o2", "7", "Wok")
    assert (slowest["took_ms"], slowest["to_go"], slowest["order_no"]) == (22 * minute, False, None)
    before = answer["before"]
    assert (before["first"], before["made"]["tickets"], before["made"]["avg_ms"]) == ("2026-11-09", 0, None)
    assert (answer["late_min"], span["running"]) == (20, True)


def the_suggestions_taken() -> None:
    """Monday's night of `tests/orders/test_suggested.py`: three beers taken with a pu pu platter and a
    soda with wings, by two people."""
    answer = suggestions(a_night_of_suggestions())
    assert (answer["from"], answer["to"], answer["days"], answer["running"]) == ("2026-11-16", "2026-11-16", 1, True)
    assert (answer["taken"], answer["amount"]) == (4, "22.45")
    assert answer["dishes"] == [
        {
            "item": "PUPU",
            "name": "Pu Pu Platter",
            "sold": 2,
            "taken": 3,
            "amount": "19.50",
            "added": [{"item": "TSINGTAO", "name": "Tsingtao", "taken": 3, "amount": "19.50"}],
        },
        {
            "item": "WINGS",
            "name": "Chicken wings",
            "sold": 1,
            "taken": 1,
            "amount": "2.95",
            "added": [{"item": "SODA", "name": "Soda", "taken": 1, "amount": "2.95"}],
        },
    ]
    assert answer["staff"] == [
        {"staff_id": "s1", "name": "Amy", "taken": 3, "amount": "19.50"},
        {"staff_id": "s2", "name": "Ben", "taken": 1, "amount": "2.95"},
    ]


def the_waste_of_a_week() -> None:
    """The three days of `tests/test_waste.py` and the day before them: dishes of the menu and a tray of
    rice somebody typed, with one entry struck out."""
    answer = a_week_of_waste(WasteHub(store=WasteStore())).report("2026-11-13", "2026-11-16")
    assert (answer["from"], answer["to"], answer["struck"]) == ("2026-11-13", "2026-11-16", 1)
    assert answer["total"] == {"entries": 7, "count": 11, "value": "124.60", "unpriced": 3}
    assert [(row["day"], row["entries"], row["value"]) for row in answer["days"]] == [
        ("2026-11-13", 0, "0.00"),
        ("2026-11-14", 3, "58.85"),
        ("2026-11-15", 3, "38.90"),
        ("2026-11-16", 1, "26.85"),
    ]
    assert answer["reasons"][0] == {"name": "Burnt", "entries": 2, "count": 3, "value": "63.85", "unpriced": 0}
    assert [(row["name"], row["item"], row["typed"], row["unpriced"]) for row in answer["dishes"]] == [
        ("General Tso's Chicken (Quart)", "GTC", False, 0),
        ("Chicken wings", "WINGS", False, 0),
        ("General Tso's Chicken (Pint)", "GTC", False, 0),
        ("tray of white rice", None, True, 3),
    ]


def a_checks_history() -> None:
    """The dinner of `tests/orders/test_history.py`: table 12 opened, rung, sent, a dish voided, a discount,
    moved to table 14, handed over, paid twice and closed."""
    h = dinner()
    answer = h.c.get("/orders/o1/history", headers=h.manager()).json()
    assert answer["order"]["table"] == "14" and answer["order"]["status"] == "closed"
    assert answer["order"]["opened_ms"] == at(17) and answer["order"]["merged_into"] is None
    kinds = [step["what"] for step in history_steps(h)]
    assert kinds[0] == "opened" and kinds[-1] == "closed"
    assert {"added", "sent", "changed", "voided", "discount", "table", "server", "paid"} <= set(kinds)


def the_drivers_runs() -> None:
    """Tom takes two bags out and brings one back; Wei's is still out."""
    h = Hub(now=at(19))
    tom, wei = ({"driver": "Tom", "driver_id": "d1"}, {"driver": "Wei", "driver_id": "d2"})
    for order_id, name in (("b1", "Linda"), ("b2", "Omar"), ("b3", "Priya")):
        bag(h, order_id, at(18), name=name)
    leaves(h, "b1", at(18, 20), tom)
    leaves(h, "b2", at(18, 20), tom)
    leaves(h, "b3", at(18, 40), wei)
    delivered(h, "b1", at(18, 35))
    came_back(h, "b2", at(18, 50))
    answer = runs(h)
    assert (answer["runs"], answer["delivered"], answer["back"], answer["out"]) == (2, 1, 1, 1)
    assert [(row["driver"], len(row["list"][0]["bags"])) for row in answer["drivers"]] == [("Tom", 2), ("Wei", 1)]


def the_guest_list() -> None:
    """The year's guests with their points (`tests/orders/test_spend_points.py`), Linda's reservation and
    the Novaks off the waitlist on one check: who sits there, who pays it, said at the table and from the
    list afterwards; a note, a tag and a name typed about Linda, points given her by hand, and what a
    check with her number on it can spend."""
    h = spending()
    _, linda, novak = two_at(h)
    sat = who_sits(h, "t-1")
    assert [(party["from"], party["name"], party["listed"]) for party in sat["parties"]] == [
        ("reservation", "Linda P.", True),
        ("waitlist", "Novak", True),
    ]
    assert [check["order_id"] for check in waiting(h)] == ["t-1"]
    assert [party["pays"] for party in says_who_pays(h, "t-1", novak)["parties"]] == [False, True]
    assert the_check(h, "t-1")["waits"] is False
    after = said_after(h, "t-1", linda)
    assert [(guest["name"], guest["pays"]) for guest in after["guests"]] == [("Linda P.", True), ("Novak", False)]
    written = kept(h, LINDA, note="Likes the window", tags=["VIP"], details={"name": "Linda Park"})
    assert written["tags"] == ["VIP"] and written["typed"]["name"]["said"] == "Linda Park"
    assert written["guest"]["typed"] is True
    assert at_table(h, "t-1") == {"order_id": "t-1", "tags": ["VIP"]}
    box = tag_box(h, LINDA).json()
    assert box["carried"] == ["VIP"] and {"tag": "VIP", "guests": 1} in box["tags"]
    closely = change_points(h, LINDA, 50)
    assert closely["points_changes"][0]["points"] == 50 and closely["latest"]
    assert every_change(h)["given"] == 50
    assert one_guest(h, LINDA)["guest"]["name"] == "Linda Park"
    report = guests(h)
    assert report["totals"]["guests"] == len(report["guests"]) >= 5 and report["points"]["spend"]["on"] is True
    lindas(h)
    spend(h, "w-1", 100)
    spendable = can_spend(h, "w-1")
    assert spendable["spent"]["points"] == 100 and spendable["guest"] is True


def a_customers_card() -> None:
    """Linda's card as whoever takes her call reads it, with the line kept about her and her last order; her
    tags as a ringing phone shows them; and the numbers a few typed digits could become."""
    c = taking_calls()
    phoned_in(c, "o1", 0, GTC_QUART, A_ROLL)
    line = c.put(f"/customers/{LINDA}", json={"note": "side door", "by": "Amy"})
    assert line.status_code == 200 and line.json()["note"] == "side door"
    card = customers_card(c, LINDA)
    assert (card["known"], card["name"], card["note"], card["orders"]) == (True, "Linda", "side door", 1)
    assert len(card["recent"][0]["items"]) == 2
    assert c.get("/customers/tags", params={"phone": LINDA}).json() == {"phone": LINDA, "tags": []}
    listed = numbers_like(an_evening_of_calls(), "781555")
    assert listed["typed"] == "781555" and len(listed["matches"]) >= 2


def the_same_again() -> None:
    """A past order of two dishes, and one from an older log that never came from the menu."""
    c = taking_calls()
    phoned_in(c, "o1", 0, GTC_QUART, A_ROLL)
    typed = payload(op_id="o1-typed", op_kind="add_line", at=11, order_id="o1", line_id="T1", item="Candle", qty=1)
    assert own_dishes(c, [typed]) == []  # written into the log as the hub's own
    again = c.get("/orders/o1/again").json()
    assert [line["request"] for line in again["lines"]] == [GTC_QUART, A_ROLL]
    assert [(gone["item"], gone["qty"]) for gone in again["missing"]] == [("Candle", 1)]


def an_orders_calls() -> None:
    """A phone order on a hub that is linked to no phone server: the order's number, and no call."""
    c = taking_calls()
    phoned_in(c, "o1", 0, GTC_QUART)
    answer = c.get("/orders/o1/calls").json()
    assert answer == {"order_id": "o1", "phone": LINDA, "linked": False, "problem": None, "calls": []}


def the_contests() -> None:
    """A contest on Monday's sales that everybody sees the whole board of, on the evening of
    `tests/orders/test_day.py`."""
    h = evening()
    (kept_contest,) = contests_saved(h, contest(board="all", note="Winner picks the staff meal"))
    whole = a_contests_board(h, kept_contest["id"])
    assert whole["of"] == len(whole["standings"]) >= 2 and whole["front"] == [whole["standings"][0]["name"]]
    (shown_to_amy,) = my_contests(h, "s1")
    assert shown_to_amy["takes_part"] is True and shown_to_amy["me"]["staff_id"] == "s1"
    assert shown_to_amy["standings"] == whole["standings"]


def a_guest_display() -> None:
    """A to-go order on a screen's guest display that suggests tips: the guest taps one, and the manager's
    page lists the display."""
    c, _ = showing_guests(a_to_go_order(), settings=tapping())
    assert screen_says(c, "mac1", "o1").json() == {"device": "mac1", "order_id": "o1"}
    before = display_shows(c, by="ipad1")
    assert before["showing"] == "o1" and len(before["order"]["lines"]) == 2
    assert before["order"]["tips"]["rows"] and before["guest"]["name"] == "Linda"
    tapped = tap(c, percent=before["order"]["tips"]["rows"][0]["percent"])
    assert tapped.status_code == 200 and tapped.json()["order"]["tip"]["amount"] is not None
    assert [row["device"] for row in c.get("/guest-display/displays").json()["displays"]] == ["ipad1"]


def the_deliveries_at_shipday() -> None:
    """Raj's delivery, taken at the POS: sent to Shipday, given to Tom and taken back, said ready, marked
    as picked up; and Shipday asked again by hand."""
    h = shipday.Hub(key=True)
    shipday.named(h)
    shipday.cooking(h)
    shipday.heard(h)
    assert [row["order_id"] for row in h.shown()["unsent"]] == ["o-7"]
    sent = shipday.send(h)
    assert sent["done"] is True and sent["number"]
    board = h.shown()
    (delivery,) = board["orders"]
    assert delivery["pos"]["order_id"] == "o-7" and board["drivers"] and board["pickup"]["name"] == "China Sky"
    ident = delivery["id"]
    assert shipday.give(h, order_id=ident)["done"] is True
    assert shipday.take_back(h, order_id=ident)["done"] is True
    assert set(shipday.ready(h, order_id=ident)) >= {"done", "check", "shipday"}
    assert shipday.give(h, order_id=ident)["done"] is True
    marked = shipday.mark(h, "PICKED_UP", h.shown()["orders"][0]["state"], order_id=ident)
    assert set(marked) >= {"done", "sent", "shown", "reason", "shipday"}
    h.now += 60_000
    asked = h.c.post("/shipday/ask").json()
    assert asked["asked"] is True and asked["shipday"]["on"] is True


def the_turn() -> None:
    """The host puts two servers on tonight's turn."""
    c, _ = host_stand_at_five()
    hosts_word(c, "s1")
    assert hosts_word(c, "s2") == ["s1", "s2"]


def saved_by_a_manager(c: TestClient, setting: str, /, **change: Any) -> dict[str, Any]:
    """A manager saves `setting` as it stands with `change` over it, and everybody reads it back as it was
    saved: the two calls of a setting answer alike."""
    path = f"/settings/{setting}"
    saved = c.put(path, json={**c.get(path).json(), **change}, headers=office(c))
    assert saved.status_code == 200, saved.text
    assert c.get(path).json() == saved.json()
    return saved.json()


def the_settings_of_no_one_part() -> None:
    """Location's own page: each setting saved by a manager with something in it, and read back."""
    c = client()
    quotes = saved_by_a_manager(c, "quotes", pay_at_pickup=["phone", "online"], presets=[10, 20, 40])
    assert quotes["minutes"]["delivery"] == 45 and quotes["big_orders"] == {"dishes": 0, "minutes": 0}
    assert (quotes["rush"], quotes["delivers"], quotes["emails"]) == (None, True, True)
    rush = c.put("/settings/rush", json={"minutes": 15}, headers=office(c)).json()
    assert (rush["rush"]["minutes"], rush["rush"]["by"]) == (15, "Mike") and rush["presets"] == [10, 20, 40]
    assert c.get("/settings/quotes").json() == rush  # the rush is said with the quotes while it is on
    soup = {"name": "Soup"}  # new on the screen: the hub names it
    coursing = saved_by_a_manager(c, "coursing", courses=[soup, {"id": "2", "name": "Mains"}], default="2")
    assert coursing == {
        "enabled": True,
        "default": "2",
        "courses": [{"id": "soup", "name": "Soup"}, coursing["courses"][1]],
        "by_dish": False,  # no category and no dish of this menu names a course (docs/own-course.md)
    }
    assert saved_by_a_manager(c, "seats", enabled=False) == {"enabled": False}
    assert saved_by_a_manager(c, "pin_entry", auto_confirm=False) == {"auto_confirm": False}
    assert saved_by_a_manager(c, "text_previews", maps=False) == {"links": True, "maps": False}
    timers = saved_by_a_manager(c, "table_timers", stages={"sat": {"warn": 3, "late": 8}})
    assert timers["enabled"] and timers["stages"]["sat"] == {"warn": 3, "late": 8}
    assert timers["stages"]["fired"] == {"warn": 25, "late": 0}  # a stage left out keeps its minutes
    voids = saved_by_a_manager(c, "voids", approval="none", reasons=[{"name": "Spilled"}])
    unpaid = [{"id": "left", "name": "Left without paying"}]
    assert voids["unpaid_reasons"][0] == unpaid[0] and voids["reasons"] == [{"id": "spilled", "name": "Spilled"}]
    voids = saved_by_a_manager(c, "voids", approval="none", reasons=[{"name": "Spilled"}], unpaid_reasons=unpaid)
    assert voids == {"approval": "none", "reasons": [{"id": "spilled", "name": "Spilled"}], "unpaid_reasons": unpaid}
    clock = saved_by_a_manager(c, "time_clock", enabled=True, week_starts="sun")
    assert clock == {"enabled": True, "breaks_paid": False, "week_starts": "sun"}
    bag = saved_by_a_manager(c, "bag", question="Chopsticks, forks or sauce?", choices=[{"name": "Duck sauce"}])
    assert bag["choices"] == [{"id": "duck-sauce", "name": "Duck sauce"}] and bag["enabled"]
    assert saved_by_a_manager(c, "kitchen_notes", notes=["Rush", "Cut in half"]) == {"notes": ["Rush", "Cut in half"]}
    cent = saved_by_a_manager(c, "cent_rounding", rule="half_even")
    assert (cent["rule"], cent["standard"], len(cent["rules"])) == ("half_even", "half_away_from_zero", 7)
    powers = saved_by_a_manager(c, "powers", roles={"void": ["server"], "rush": ["host", "server"]})
    assert powers["roles"]["void"] == ["server"] and set(powers["roles"]["rush"]) == {"host", "server"}
    assert powers["roles"]["adjust"] == [] and powers["always"] == ["manager", "owner"]
    assert {"id": "void", "about": powers["powers"][0]["about"], "session": False} in powers["powers"]
    assert "driver" in powers["handed"]


def the_restaurant_and_who_signs_in() -> None:
    """The restaurant's own details, and the switches of signing in and of the desk phones."""
    c = client()
    assert c.get("/settings/restaurant").json()["saved"] is False
    details = saved_by_a_manager(
        c,
        "restaurant",
        name="China Sky",
        address=["1 Main Street", "Winchester, MA 01890"],
        phone="(781) 555-0100",
        hours=["Mon-Sat 11:30 AM - 9:30 PM"],
    )
    assert (details["name"], details["address"][1], details["saved"]) == ("China Sky", "Winchester, MA 01890", True)
    assert (details["fax"], details["email"], details["website"]) == ("", "", "")
    assert saved_by_a_manager(c, "faces", enabled=True) == {"enabled": True}
    assert saved_by_a_manager(c, "presence", away_seconds=90) == {"switch": True, "away_seconds": 90}
    phones = saved_by_a_manager(c, "desk_phones", links=[{"extension": "200", "device": "tab1"}])
    assert phones == {"links": [{"extension": "200", "device": "tab1"}]}
    minutes = saved_by_a_manager(c, "kitchen_screens", warn=8, late=15, marks_ready=True)
    assert minutes == {"warn": 8, "late": 15, "marks_ready": True}
    waste = saved_by_a_manager(c, "waste", reasons=["Dropped", "Fell off the pass"])
    assert waste["reasons"] == ["Dropped", "Fell off the pass"] and waste["limits"] == {"reasons": 12, "reason": 24}


def the_printing_settings() -> None:
    """A printer for three stations, saved to print two of them on one ticket; what a ticket says; a bar
    screen whose drinks print nothing at the bar; and the bill's own printer and foot."""
    kept = SettingStore()
    one = {"id": "p1", "station": "wok", "stations": ["wok", "sushi", "bar"], "address": "10.0.0.1"}
    kept.put("printers", {"printers": [one], "takeout_station": "takeout"})
    c = cooking("wok", settings=kept)
    c.app.state.printing.printers = lambda: printers_from_setting(kept.get("printers"))
    read = c.get("/settings/printers").json()
    assert (read["source"], read["takeout_station"], read["bag_stations"]) == ("settings", "takeout", [])
    (printer,) = read["printers"]
    assert (printer["tickets"], printer["groups"], printer["detected"]) == ("one", [], None)
    asked = {"printers": [{**printer, "tickets": "each", "groups": [["wok", "sushi"]]}], "bag_stations": ["sushi"]}
    saved = c.put("/settings/printers", json={**read, **asked}, headers=office(c)).json()
    assert saved["printers"][0]["groups"] == [["wok", "sushi"]] and saved["bag_stations"] == ["sushi"]
    assert c.get("/settings/printers").json() == saved
    assert saved_by_a_manager(c, "tickets", also_at=False)["also_at"] is False
    skips = saved_by_a_manager(c, "ticket_skips", screens=[{"device": "bar1", "stations": ["bar"]}])
    assert skips == {"screens": [{"device": "bar1", "stations": ["bar"]}]}
    bill = saved_by_a_manager(c, "bill", printer="p1", footer=["Thank you!", "See you soon"])
    assert (bill["printer"], bill["prints_at"], bill["usual"]) == ("p1", "p1", "p1")
    assert bill["printers"] == [{"id": "p1", "name": bill["printers"][0]["name"]}] and len(bill["footer"]) == 2


def the_layouts_of_the_papers() -> None:
    """The layouts with a bill that carries one of every kind of element: a box around a row of two columns
    with typed words and a QR code, a logo, a tip guide, a rule and a gap; and a table's ticket of today to
    try a layout on."""
    c = cooking("wok1", "bar", "takeout")
    send_to_kitchen(c, "o1", CHICKEN, BEER, table="15", server="Noah", guests=3, order_type="dine_in")
    start = c.get("/settings/print_layouts").json()
    assert start["profiles"] == start["defaults"] and start["logos"] == []
    assert {"field", "grid_row"} == {
        element["kind"] for profile in start["profiles"] for element in profile["elements"]
    }
    (ticket,) = start["existing_tickets"]
    assert (ticket["order_id"], ticket["title"], ticket["stations"]) == ("o1", "Table 15 (3 guests)", ["wok", "bar"])
    assert start["restaurant"]["made_up"] is True and [p["id"] for p in start["printers"]] == ["wok1", "bar", "takeout"]
    assert set(start["catalog"]["fields"]) == {"ticket", "bill", "pack", "labels"}
    words = {"id": "pay", "kind": "custom_text", "text": "PLEASE PAY AT REGISTER", "size": "large", "bold": True}
    code = {"id": "review", "kind": "barcode_2d", "symbology": "qr", "data": "https://review.example/{short_id}"}
    row = {
        "id": "row",
        "kind": "grid_row",
        "cells": [{"flex": 8, "elements": [words]}, {"flex": 4, "elements": [code]}],
    }
    more = [
        {"id": "frame", "kind": "box", "style": "double", "elements": [row]},
        {"id": "emblem", "kind": "logo", "logo_id": "dragon", "size": "small"},
        {"id": "tips", "kind": "tip_guide", "percents": [18, 20], "tip_base": "after_tax"},
        {"id": "rule", "kind": "divider", "style": "stars"},
        {"id": "gap", "kind": "spacer", "lines": 2},
    ]
    profiles = [
        {**profile, "elements": [*profile["elements"], *more]} if profile["id"] == "bill-default" else profile
        for profile in start["profiles"]
    ]
    logo = {"id": "dragon", "name": "Dragon", "width": 8, "height": 2, "bits_b64": "/wA="}
    saved = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": [logo]}, headers=office(c))
    assert saved.status_code == 200, saved.text
    saved = saved.json()
    assert saved["logos"] == [logo] and c.get("/settings/print_layouts").json() == saved
    bill = next(profile for profile in saved["profiles"] if profile["id"] == "bill-default")
    frame, emblem, tips, rule, gap = bill["elements"][-5:]
    assert (frame["kind"], frame["margin"], frame["elements"][0]["cells"][0]["elements"][0]["text"]) == (
        "box",
        12,
        "PLEASE PAY AT REGISTER",
    )
    assert frame["elements"][0]["cells"][1]["elements"][0]["caption"] == ""
    assert (emblem["logo_id"], tips["percents"], tips["tip_line"]) == ("dragon", [18, 20], True)
    assert (rule["style"], gap["lines"]) == ("stars", 2)
    # a picture made into a logo, the table's bill drawn under the layout with it, and the same on paper
    picture = {"name": " Dragon  Emblem ", "image_b64": a_picture(100, 50), "dither": False}
    drawn = c.post("/print/layouts/logo", json=picture, headers=office(c)).json()
    assert (drawn["name"], drawn["width"], drawn["height"]) == ("Dragon Emblem", 100, 50)
    mark = {"id": "mark", "kind": "logo", "logo_id": drawn["id"], "size": "small"}
    tried = {"profile": {**bill, "elements": [*bill["elements"], mark]}, "logos": [logo, drawn], "order_id": "o1"}
    preview = c.post("/print/layouts/preview", json=tried, headers=office(c)).json()
    (sheet,) = preview["pages"]
    assert preview["columns"] == 48 and {"grid", "box", "bitmap", "rule", "feed", "cut"} <= {
        step["k"] for step in sheet
    }
    (box,) = [step for step in sheet if step["k"] == "box"]
    (row_in_box,) = box["steps"]
    assert (box["style"], row_in_box["k"], row_in_box["cells"][1]["steps"][0]["sym"]) == ("double", "grid", "qr")
    assert [step["w"] for step in sheet if step["k"] == "bitmap"] == [8, 100]
    sample = c.post("/print/layouts/sample", json={**tried, "printer": "takeout"}, headers=office(c)).json()
    assert (sample["status"], sample["printed_at"]) == ("queued", {"id": "takeout", "name": "Takeout"})


def a_picture(width: int, height: int) -> str:
    """A PNG of a black box on white, in base64."""
    drawn = io.BytesIO()
    picture = Image.new("L", (width, height), 255)
    picture.paste(0, (8, 8, width - 8, height - 8))
    picture.save(drawn, format="PNG")
    return base64.b64encode(drawn.getvalue()).decode("ascii")


def the_delivery_settings() -> None:
    """A hub with four map services: the fee by the mile, who is asked how far and who the drive right now,
    and live traffic turned on."""
    c, *_ = drive_lookups.four()
    fee = c.get("/settings/delivery_fee").json()
    assert (
        fee["bands"][0] == {"up_to": fee["bands"][0]["up_to"], "fee": fee["bands"][0]["fee"]} and fee["by"] == "miles"
    )
    assert (fee["maps"], fee["lookup"], fee["services"]) == (True, True, ["geocodio", "google"])
    saved = saved_by_a_manager(c, "delivery_fee", taxed=True, custom=False)
    assert (saved["taxed"], saved["custom"], saved["origin"]) == (True, False, fee["origin"])
    told = c.get("/settings/drive_lookups").json()
    assert told["distance"]["order"] == ["geocodio", "google", "mapbox", "azure"]
    assert told["distance"]["services"][0]["credit"] is None and told["traffic"]["services"][0]["left"] == 150
    turned = drive_lookups.put(c, traffic={"mapbox": True, "order": ["mapbox", "google", "azure"]})
    assert turned["traffic"]["order"] == ["mapbox", "google", "azure"] and turned["traffic"]["services"][0]["asks"]
    live = saved_by_a_manager(c, "live_drive", enabled=True, before=30)
    assert live == {"enabled": True, "before": 30, "traffic": True, "origin": True, "live": True}


def the_list_of_addresses() -> None:
    """Google turned on for the list of addresses and tried once by a manager."""
    h = address_list.delivered()
    world = address_list.World(address_list.prediction("1 Restaurant Row, Winchester, MA, USA"))
    address_list.asking(h, world, on=False)
    before = h.c.get("/settings/address_list").json()
    assert (before["google"], before["service"], before["asks"], before["origin_set"]) == (False, True, False, True)
    assert [one["name"] for one in before["services"]] == before["order"] == ["google", "mapbox", "azure"]
    on = h.c.put("/settings/address_list", json={"google": True, "near_miles": 2.5}, headers=h.manager()).json()
    assert (on["google"], on["asks"], on["near_miles"]) == (True, True, 2.5)
    google = on["services"][0]
    assert (google["on"], google["key"], google["asks"], google["used_up"]) == (True, True, True, False)
    assert on["services"][1]["left"] is None  # no key for Mapbox on this hub
    tried = h.c.post("/settings/address_list/try", headers=h.manager()).json()
    assert (tried["ok"], tried["found"], tried["reason"], tried["service"]) == (True, 1, None, "google")
    assert tried["left"] == google["left"] - 1


def the_floor_plan() -> None:
    """A manager redraws the floor with a table open on it, and puts back the plan the hub came with."""
    c = client()
    assert c.post("/orders/o1/ops", json=[payload("a", "create", 0, table="A7", guests=2)]).status_code == 202
    start = c.get("/settings/floor_plan").json()
    assert (start["edited"], start["by"], start["saved_ms"], start["busy"]) == (False, "", 0, ["A7"])
    drawn = floor_plan.as_drawn()
    drawn["tables"].append(floor_plan.table("P1", "#3", x=1500, y=300, shape="round", seats=5))
    drawn["rooms"].append({"name": "Patio"})
    saved = c.put("/settings/floor_plan", json=drawn, headers=office(c))
    assert saved.status_code == 200, saved.text
    saved = saved.json()
    assert (saved["edited"], saved["by"]) == (True, "Mike") and saved["rooms"][-1]["name"] == "Patio"
    assert saved["tables"][-1]["kind"] == "table" and c.get("/settings/floor_plan").json() == saved
    back = c.delete("/settings/floor_plan", headers=office(c)).json()
    assert (back["edited"], len(back["tables"])) == (False, len(start["tables"]))


def the_guest_displays_rules() -> None:
    """Tips suggested on every display, and the bar's display with rules of its own."""
    c = client()
    bar = {"tips": True, "tip_percents": [20, 25], "small_under": "15.00", "small_amounts": ["2.00", "3.00"]}
    saved = saved_by_a_manager(c, "guest_display", tips=True, tip_tap=True, devices={"Bar": bar})
    assert (saved["tips"], saved["tip_percents"], saved["small_under"]) == (True, [18, 20, 25], "10.00")
    assert saved["devices"]["bar"]["tip_percents"] == [20, 25] and saved["devices"]["bar"]["tip_base"] == "before_tax"


def the_word_to_shipday() -> None:
    """Whether Shipday moves the check, and what it is told of the restaurant."""
    h = shipday.Hub(key=True)
    start = h.c.get("/settings/shipday").json()
    assert (start["moves_checks"], start["tells_ready"], start["pickup_name"]) == (True, True, "")
    asked = {"moves_checks": False, "pickup_name": "China Sky", "pickup_address": "1 Main St, Winchester, MA 01890"}
    saved = h.c.put("/settings/shipday", json=asked, headers=h.manager()).json()
    assert saved["pickup"] == {"name": "China Sky", "address": "1 Main St, Winchester, MA 01890"}
    assert saved["moves_checks"] is False and set(saved["pickup_default"]) == {"name", "address"}
    assert h.c.get("/settings/shipday").json() == saved


def the_rules_of_the_points() -> None:
    """A year of points at one a dollar, and today a manager sets everything there is to set: a version
    before stays in the list, and two dishes can be had for points."""
    h = a_year_of_points("1")
    today = TODAY.isoformat()
    before = points_rules(h)
    assert (before["on"], before["per_dollar"], before["earlier"], before["rewards"]) == (True, "1", [], [])
    saved = save_points(
        h,
        per_dollar="2",
        first_visit=50,
        back=25,
        back_days=45,
        slow=[{"days": [0, 1], "times": "2", "from": "14:00", "until": "17:00", "name": "Slow afternoons"}],
        slow_names=True,
        dates=[{"date": "2026-11-26", "times": "3", "name": "Thanksgiving"}],
        yearly=[{"month": 12, "day": 24, "times": "2"}],
        names=True,
        worth="5",
        rewards=[ROLLS, A_QUART],
    )
    assert (saved["from"], saved["by"], saved["per_dollar"]) == (today, "Mike", "2") and saved["since"] < today
    (earlier,) = saved["earlier"]
    assert (earlier["per_dollar"], earlier["until"] < today, "first_visit" in earlier) == ("1", True, False)
    assert saved["slow"][0]["name"] == "Slow afternoons" and saved["dates"][0]["name"] == "Thanksgiving"
    assert saved["yearly"] == [{"month": 12, "day": 24, "times": "2"}]
    assert (saved["spend"]["on"], saved["spend"]["worth"], saved["spend_by"]) == (True, "5", "Mike")
    assert [(reward["item"], reward["points"], reward["gone"]) for reward in saved["rewards"]] == [
        ("SPRINGROLL", 60, False),
        ("GTC", 90, False),
    ]
    assert saved["rewards"][1]["size"] and points_rules(h) == saved


def the_contests_kept() -> None:
    """The manager's page of contests: one on sales and one on a dish, with what the page offers."""
    h = evening()
    start = h.c.get("/settings/contests", headers=h.manager()).json()
    assert start["contests"] == [] and start["limits"]["contests"] > 0 and "server" in start["roles"]
    assert {"code", "name", "menu"} == set(start["categories"][0])
    answer = h.c.put(
        "/settings/contests",
        json={"contests": [contest(), contest(name="Wings week", counts="dish", item="WINGS")]},
        headers=h.manager(),
    )
    assert answer.status_code == 200, answer.text
    sales_one, dish_one = answer.json()["contests"]
    assert (sales_one["what"], sales_one["item"], sales_one["set_by"]) == ("", None, "Mike")
    assert (dish_one["counts"], dish_one["item"], bool(dish_one["what"])) == ("dish", "WINGS", True)
    assert h.c.get("/settings/contests", headers=h.manager()).json() == answer.json()


def the_machine_under_the_hub() -> None:
    """A hub whose disk fills up, whose last backup is old and could not be read back, and which was started
    again three times since Monday. Then one that nobody watches."""
    now = int(time.time())
    note = {
        "v": 1,
        "at": now,
        "disk": {"used": 91, "full": True},
        "backup": {"nightly": True, "at": now - 50 * 3600, "old": True, "read_back": False},
        "again": [
            {"at": now - n * 86400, "away": 4 + n, "why": why} for n, why in enumerate(("mute", "machine", "stopped"))
        ],
    }
    with tempfile.TemporaryDirectory() as folder, pytest.MonkeyPatch.context() as env:
        env.setenv("POS_MACHINE_DIR", folder)
        api = TestClient(create_app(OpStore()))
        assert api.get("/hub/machine", headers=office(api)).json()["watched"] is False
        (Path(folder) / "state.json").write_text(json.dumps(note))
        said = api.get("/hub/machine", headers=office(api)).json()
    assert said["trouble"] == ["backup_old", "backup_unreadable", "disk_full", "often"]
    assert [once["why"] for once in said["again"]] == ["mute", "machine", "stopped"]


def the_keys_and_connections() -> None:
    """Keys and connections: a key typed and taken away again, and a second account of GloriaFood's added,
    named and removed. Every call of the page answers the whole page."""
    api, _ = hub_keys.wired(hub_keys.hub({"POS_GLORIAFOOD_KEY": hub_keys.FOOD_KEY}))
    auth = hub_keys.token(api)
    page = api.get("/hub/keys", headers=auth).json()
    assert page["kept"] is True and [account["id"] for account in page["online_accounts"]] == ["main"]
    typed = api.put("/hub/keys/maps", json={"key": hub_keys.GEOCODIO_KEY}, headers=auth).json()
    assert (typed["keys"][0]["source"], typed["keys"][0]["by"]) == ("app", "Mike")
    removed = api.delete("/hub/keys/maps", headers=auth).json()
    assert (removed["keys"][0]["set"], removed["keys"][0]["removed"]) == (False, True)
    sushi = {"name": "Sushi site", "key": hub_keys.SUSHI_KEY}
    added = api.post("/hub/online/accounts", json=sushi, headers=auth).json()
    assert hub_keys.account(added, "Sushi site")["key"]["ending"] == "5555"
    named = {"name": "Sushi bar", "test": True}
    changed = api.put(f"/hub/online/accounts/{added['added']}", json=named, headers=auth).json()
    assert hub_keys.account(changed, "Sushi bar")["test"] is True
    left = api.delete(f"/hub/online/accounts/{added['added']}", headers=auth).json()
    assert [account["id"] for account in left["online_accounts"]] == ["main"]


def the_way_in_tried() -> None:
    """The address GloriaFood sends its pushes to is typed, and the hub knocks at its own door and from
    outside."""
    with tempfile.TemporaryDirectory() as folder:
        wired = way_in.Wired(Path(folder))
        wired.put("/hub/keys/online_push", {"key": way_in.TYPED_KEY})
        named = wired.put("/hub/online/push/address", {"address": way_in.ADDRESS}).json()
        assert named["way_in"]["address"] == way_in.ADDRESS
        tried = wired.tried()
        assert tried["door"] == {"ok": True, "reason": None, "code": 401}
        assert tried["outside"]["url"] == f"https://{way_in.ADDRESS}/online/push"


def twilios_way_in() -> None:
    """Twilio's way in is turned on, tried at the door and from outside, and turned off again."""
    with tempfile.TemporaryDirectory() as folder:
        rig = texts_way.Rig(Path(folder))
        rig.address()
        on = rig.on()["texts_way"]
        assert on["on"] is True and on["url"].startswith(f"https://{texts_way.ADDRESS}/twilio/")
        tried = rig.api.post("/hub/texts/way/try", headers=rig.auth).json()["way_tried"]
        assert tried["door"] == {"ok": True, "reason": None, "code": 200}
        assert tried["outside"] == {"address": texts_way.ADDRESS, "ok": True, "reason": None, "code": 200}
        off = rig.api.delete("/hub/texts/way", headers=rig.auth).json()["texts_way"]
        assert (off["on"], off["url"]) == (False, None)


def a_text_tried() -> None:
    """A manager tries the Twilio account with one text to a number of their own. Then a text to a customer
    fails, and the page names it by its order's number."""
    api, _ = texts.wired(texts.FakeTwilio("ok", (400, 21610)))
    auth = texts.token(api)
    api.put("/hub/keys/texts", json=texts.TYPED, headers=auth)
    tried = api.post("/hub/texts/try", json={"to": "781 555 0142"}, headers=auth).json()
    assert tried["tried"] == {"ok": True, "state": "delivered", "code": None, "said": ""}
    texts.pickup_made_ready(api, "o7")
    api.app.state.messenger.run_due()
    now = api.get("/hub/keys", headers=auth).json()["texts"]
    assert (now["provider"], now["day"]["failed"]) == ("twilio", 1)
    failed = now["last_failed"]
    assert (failed["order_id"], failed["order_no"], failed["kind"], failed["code"]) == ("o7", 1, "ready", 21610)


def shipday_tried() -> None:
    """Shipday is asked now with the key a manager typed, and says how many deliveries and drivers it has."""
    h = shipday.Hub()
    h.shipday.orders = [shipday.order(1, "A-1")]
    h.shipday.carriers = [shipday.carrier(shipday.TOM), shipday.carrier(shipday.WEI, on_shift=False)]
    assert h.c.put("/hub/keys/shipday", json={"key": shipday.KEY}, headers=h.manager()).status_code == 200
    tried = h.c.post("/hub/shipday/try", headers=h.manager()).json()
    assert tried["shipday_tried"] == {"ok": True, "reason": None, "said": "", "orders": 1, "drivers": 2, "on_shift": 1}
    assert (tried["shipday"]["on"], tried["shipday"]["trouble"]) == (True, None)
    h.shipday.fail = 401
    refused = h.c.post("/hub/shipday/try", headers=h.manager()).json()
    assert refused["shipday_tried"]["reason"] == "refused" and refused["shipday"]["trouble"]["reason"] == "refused"


def the_staff_list() -> None:
    """A manager reads the staff, takes somebody on, gives them another role and takes them off again."""
    api, _ = staff_list.wired()
    mike = staff_list.session(api)
    said = api.get("/hub/staff", headers=mike).json()
    people = staff_list.by_id(said)
    assert people["s1"]["pin"] == {"from": "hub", "by": "", "at_ms": None}
    assert people["s3"]["you"] is True and people["s3"]["can"]["why"] == "yourself"
    added = api.post("/hub/staff", json={"name": "Kim", "role": "server", "pin": "4827"}, headers=mike).json()
    kim = added["added"]
    assert staff_list.by_id(added)[kim]["pin"] == {"from": "app", "by": "Mike", "at_ms": staff_list.NOW}
    changed = api.put(f"/hub/staff/{kim}", json={"role": "host"}, headers=mike).json()
    assert staff_list.by_id(changed)[kim]["role"] == "host" and changed["source"] == "app"
    left = api.delete(f"/hub/staff/{kim}", headers=mike).json()
    assert kim not in staff_list.by_id(left) and "owner" in left["roles"]


def who_signs_in() -> None:
    """A server sets her text size and signs in with her PIN; a manager's PIN approves a discount on one
    check and opens the back office; and the screens name the staff."""
    c = client()
    larger = {"text_scale": 1.3, "my_tables": True}
    kept = c.put("/staff/s1/preferences", json=larger, headers=server(c)).json()
    assert kept["preferences"] == {"text_scale": 1.3, "high_contrast": False, "locale": "en", "my_tables": True}
    assert c.get("/staff/s1/preferences").json() == kept
    signed = c.post("/signin", json={"device": "t1", "pin": "1111"}).json()
    assert (signed["name"], signed["role"], signed["method"]) == ("Amy", "server", "pin")
    assert signed["preferences"] == kept["preferences"] and signed["token"]
    asked = {"device": "t1", "pin": "9999", "order_id": "o1", "purpose": "adjust"}
    approved = c.post("/approvals", json=asked).json()
    assert (approved["name"], approved["role"]) == ("Mike", "manager") and approved["approval"]
    session = c.post("/admin/session", json={"device": "office", "pin": "9999"}).json()
    assert session["role"] == "manager" and "menu" in session["powers"] and session["token"]
    roster = {person["name"]: person for person in c.get("/staff").json()["staff"]}
    assert roster["Amy"]["takes_tables"] is True and roster["Amy"]["assigns_tables"] is False


def faces_and_tags() -> None:
    """A manager enrolls Amy's face and gives her a tag, her face signs her in, and both are forgotten."""
    api, _, _ = faces.client()
    auth = faces.token(api)
    frame = {"device": "mac1", "jpeg_b64": faces.b64(faces.jpeg_of(faces.RED))}
    view = api.post("/admin/staff/s1/face/samples", json=frame, headers=auth).json()
    assert (view["accepted"], view["samples"], view["done"], view["looks_like"]) == (True, 1, False, None)
    tag = api.put("/admin/staff/s1/tag", json={"tag_uid": "04:a2:b3:c4:d5:e6:f7"}, headers=auth).json()
    assert (tag["staff_id"], tag["tag"]["enrolled"], tag["tag"]["ends"]) == ("s1", True, "E6F7")
    amy, ben, _ = api.get("/admin/staff", headers=auth).json()["staff"]
    assert (amy["face"]["samples"], amy["tag"]["ends"], ben["tag"]["ends"]) == (1, "E6F7", None)
    looking = api.get("/faces/status").json()
    assert (looking["active"], looking["enrolled"], looking["model"]) == (True, 1, "fake")
    seen = api.post("/signin/face", json=frame).json()
    assert seen["face"] is True and seen["signed_in"]["name"] == "Amy" and seen["signed_in"]["method"] == "face"
    assert seen["signed_in"]["token"] and seen["signed_in"]["preferences"]["locale"] == "en"
    assert api.delete("/admin/staff/s1/face", headers=auth).json() == {"staff_id": "s1", "removed": 1}
    assert api.delete("/admin/staff/s1/tag", headers=auth).json() == {"staff_id": "s1", "removed": 1}


def the_screens() -> None:
    """Two screens are enrolled at a hub that serves https, the rule is turned on from one of them, and the
    other's key is taken back."""
    with tempfile.TemporaryDirectory() as folder:
        hub = TlsHub(Path(folder))
        hub.c.post("/signin", json={"device": "laptop", "pin": "1111"})
        assert [seen["device"] for seen in hub.c.get("/devices").json()["devices"]] == ["laptop"]
        made = hub.enroll("ipad1")
        assert made["name"] == "ipad1" and made["token"] and made["tls"]["port"] == 8443
        mine = screens.key(made)
        me = hub.c.get("/screens/me", headers=mine).json()
        assert (me["enrolled"], me["key"], me["screen_id"], me["listed"]) == (True, "ok", made["screen_id"], True)
        assert hub.c.get("/screens/tls").json() == me["tls"]
        hub.rule(True, headers=mine)
        both_rules = hub.c.get("/screens/rule", headers={**hub.manager, **mine}).json()
        assert both_rules == {"enrolled_only": True, "encrypted_only": False}
        other = hub.enroll("ipad2", headers=mine)
        listed = hub.c.get("/screens", headers={**hub.manager, **mine}).json()
        assert {(row["name"], row["this"]) for row in listed["screens"]} == {("ipad1", True), ("ipad2", False)}
        assert listed["enrolled_only"] is True and [seen["device"] for seen in listed["unenrolled"]] == ["laptop"]
        gone = hub.c.post(f"/screens/{other['screen_id']}/revoke", headers={**hub.manager, **mine}).json()
        assert (gone["name"], gone["revoked_by"]) == ("ipad2", "Mike") and gone["revoked_ms"]


def the_hub_itself() -> None:
    """The hub says it is up, and a manager reads the texts it sent and the log as it was written."""
    c = counter()
    takeout(c, "o1", 0, channel="phone", phone="+16175551234")
    ready = [payload("o1-c", "set_field", 5, "o1", stage="ready")]
    assert c.post("/orders/o1/ops", json=ready).json()["texts"][0]["kind"] == "ready"
    up = c.get("/health").json()
    assert (up["status"], up["cursor"], up["role"]) == ("ok", 3, "memory")
    sent = c.get("/messages", headers=office(c)).json()
    assert sent["provider"] == "LogMessenger" and [text["order_id"] for text in sent["messages"]] == ["o1"]
    log = c.get("/ops", headers=office(c)).json()
    assert sorted(op["kind"] for op in log["ops"]) == ["add_line", "create", "set_field"] and log["cursor"] == 3
    assert next(op for op in log["ops"] if op["kind"] == "create")["data"]["customer_name"] == "Linda"


def the_push_relay() -> None:
    """A phone registers its two tokens, the hub says how the relay stands and pushes to it by hand, and one
    token is taken off again."""
    devices = PushDevices(clock=lambda: push.NOW)
    relay = PushRelay(devices, push.FakeSender(), clock=lambda: push.NOW)  # type: ignore[arg-type]
    with TestClient(create_app(OpStore(), push_devices=devices, relay=relay)) as c:
        phone = {"device": "iphone1", "platform": "ios", "kind": "voip", "token": push.IPHONE_VOIP, "extension": "302"}
        kept = c.put("/push/devices", json=phone).json()
        assert kept == {"ok": True, "configured": True, "kind": "voip", "extension": "302", "env": None}
        c.put("/push/devices", json={**phone, "kind": "alert", "token": push.IPHONE_ALERT})
        tried = c.post("/push/test", json={"device": "iphone1"}).json()
        assert (tried["tokens"], tried["sent"], tried["results"][0]["env"]) == (1, 1, "production")
        status = c.get("/push/status").json()
        assert status["devices"] == {"voip": 1, "alert": 1} and status["pushes"]["test"] == 1
        assert [token["token"] for token in status["list"]] == ["bbbbbbbb…", "aaaaaaaa…"]
        assert c.delete(f"/push/devices/{push.IPHONE_VOIP}").json() == {"ok": True, "removed": True}


def the_menu_editor() -> None:
    """A manager reads the whole menu, checks a dearer quart and saves it, and sends back the spreadsheet
    with one price changed. This hub keeps its menu in no database, so its audit log is empty; with a
    database each row is read in tests/menu/test_admin.py."""
    c = client()
    auth = office(c)
    read = c.get("/admin/menu", headers=auth).json()
    assert len(read["catalog"]) == 16 and read["errors"] == []
    quart = next(size for size in read["catalog"]["variant"] if size["key"] == GTC_QUART["variant_id"])
    dearer = {name: value for name, value in quart.items() if name != "key"} | {"base_price": "25.95"}
    change = {"changes": [{"kind": "variant", "op": "put", "data": dearer}], "revision": read["revision"]}
    checked = c.post("/admin/menu/changes", json={**change, "dry_run": True}, headers=auth).json()
    assert checked["dry_run"] is True and checked["revision"] == read["revision"]
    saved = c.post("/admin/menu/changes", json=change, headers=auth).json()
    assert saved["revision"] == read["revision"] + 1 and saved["errors"] == []
    book = load_workbook(io.BytesIO(c.get("/admin/menu/workbook", headers=auth).content))
    for row in book["Variants"].iter_rows(min_row=2):
        if row[0].value == GTC_QUART["variant_id"]:
            row[5].value = "26.50"
    edited = io.BytesIO()
    book.save(edited)
    would = c.post("/admin/menu/workbook", content=edited.getvalue(), headers=auth).json()
    assert would["dry_run"] is True and would["changes"] == ["price GTC:quart: 25.95 -> 26.50"]
    assert c.get("/admin/menu/audit", headers=auth).json() == {"changes": []}


def the_menus_history() -> None:
    """The three saves of a menu in words, the last two first and then the one before them. (This hub keeps its
    menu in no database, so its log is made up, as tests/menu/test_history.py makes it; a real one is read there
    too.)"""
    c, auth, kept = history.a_hub(history.three_saves())
    page = c.get("/admin/menu/history", params={"saves": 2}, headers=auth).json()
    assert [line["did"] for line in page["saves"][0]["lines"]] == ["removed", "changed"] and page["older"]
    older = c.get("/admin/menu/history", params={"before": page["saves"][-1]["save"]}, headers=auth).json()
    assert [save["lines"][0]["did"] for save in older["saves"]] == ["added"] and not older["older"]
    kept.starts = {page["saves"][0]["save"]: history.NOON}
    assert c.get("/admin/menu/history", headers=auth).json()["saves"][0]["ahead"] is not None


def the_prices_that_changed() -> None:
    """A morning's save took six prices up and one down, a later one raised one more, and one at noon
    touched a dish and an option that are gone from the menu since. The manager reads the three and prints
    the morning's. (This hub keeps its menu in no database, so its log of saves is made up, as
    tests/menu/test_price_changes_api.py makes it; real saves are read there too, on a database.)"""
    gone = [
        size(31, NOON, None, "half", "Half", "21.95", "23.95"),
        option(32, NOON, None, "tofu", "Add tofu", "2", "3"),
    ]
    h = PricesHub([*A_RAISE, *A_LATER_RAISE, *gone])
    later, noon, morning = h.saves()
    assert (morning["up"], morning["down"], len(morning["sizes"]), len(morning["options"])) == (6, 1, 5, 2)
    assert (later["by"], later["sizes"][0]["size"]) == ("Holly", None)  # a dish with one size names none
    assert (noon["sizes"][0]["dish"], noon["sizes"][0]["size"], noon["options"][0]["group"]) == (None, "Half", None)
    printed = h.print(morning["save"]).json()
    assert (printed["save"], printed["printed_at"]) == (morning["save"], {"id": "front", "name": "takeout"})
    # then the morning's raise is regretted: its seven prices go back to what they were, as one save of the
    # manager's, after the page showed each (tests/menu/test_put_back.py holds the rules)
    read = h.c.get("/admin/menu/price-changes", headers=h.manager).json()
    shown = [
        {"kind": kind, "id": line["id"], "price": line["back"]}
        for kind in ("size", "option")
        for line in morning[kind + "s"]
        if line["back"] is not None
    ]
    back = h.c.post(
        f"/admin/menu/price-changes/{morning['save']}/back",
        json={"revision": read["revision"], "prices": shown},
        headers=h.manager,
    )
    assert back.status_code == 200, back.text
    assert (back.json()["put_back"], back.json()["prices"]) == (morning["save"], 7)


def the_prices_kept_for_a_day() -> None:
    """Three weeks before the new year the manager saves a quart's new price and brown rice's for January 1,
    reads what waits, prints it for the staff, adds the egg roll that was forgotten to them, takes all of it
    back and keeps the first two again; then changes the quart's price where it waits and takes brown rice's
    out, and calls what is left "New Year's Day". Until the day everything rings as it did; on it the price
    is on the menu by itself, and "Prices that changed" says that save was kept ahead.
    (tests/menu/test_prices_ahead_api.py holds the rules, tests/menu/test_prices_ahead_name.py those of a
    name, and tests/menu/test_prices_ahead_add.py those of adding to what waits.)"""
    h = prices_ahead.Hub()
    kept = h.kept(prices_ahead.NEW_YEAR, prices_ahead.QUART, prices_ahead.BROWN)
    assert (kept["day"], kept["up"], kept["down"]) == ("2027-01-01", 2, 0)
    assert (len(kept["sizes"]), len(kept["options"])) == (1, 1)
    assert h.waiting() == [kept] and h.rings() == "25.95"
    printed = h.print(kept["id"]).json()
    assert (printed["id"], printed["printed_at"]) == (kept["id"], {"id": "front", "name": "takeout"})
    # the egg roll was forgotten: it joins the prices that wait, in place of a second set for the same day
    body = {"revision": h.menu.revision, "day": kept["day"], "last": kept["last"], "prices": [prices_ahead.ROLL]}
    joined = h.c.post(f"/admin/menu/prices-ahead/{kept['id']}/prices", json=body, headers=h.manager)
    assert joined.status_code == 200, joined.text
    assert joined.json()["waiting"] == [joined.json()["added"]] and len(joined.json()["added"]["sizes"]) == 2
    assert h.back(kept["id"]).json() == {"taken_back": kept["id"], "waiting": []}
    again = h.kept(prices_ahead.NEW_YEAR, prices_ahead.QUART, prices_ahead.BROWN)
    # looked over a week later: the quart is to be 27.95, and brown rice stays as it is
    moved = h.change(again["id"], {**prices_ahead.QUART, "price": "27.95"}, {**prices_ahead.BROWN, "price": None})
    changed = moved.json()["changed"]
    assert [(line["id"], line["now"]) for line in changed["sizes"]] == [("GTC:quart", "27.95")]
    assert (changed["options"], changed["changed_by"], moved.json()["waiting"]) == ([], "Mike", [changed])
    called = h.c.put(f"/admin/menu/prices-ahead/{again['id']}/name", json={"name": "New Year's Day"}, headers=h.manager)
    assert called.status_code == 200, called.text
    assert (called.json()["named"], called.json()["name"]) == (again["id"], "New Year's Day")
    assert called.json()["waiting"] == [{**changed, "name": "New Year's Day"}] and called.json()["ran"] == []
    h.at = prices_ahead.DAWN
    assert h.rings() == "28.95" and h.waiting() == []  # 27.95, and brown rice still at 1.00


def the_holiday_prices_ended_early() -> None:
    """New Year's Eve has its own prices, kept for two days. That evening the manager ends them early: the
    screen shows every price that comes back, and at the press the hub puts exactly those on the menu and
    lists the stretch among what ran. (tests/menu/test_prices_ahead_now.py holds the rules.)"""
    h = prices_ahead.Hub()
    kept = h.kept("2026-12-31", prices_ahead.QUART, prices_ahead.BROWN, last="2027-01-01")
    h.at = prices_ahead.EVENING.replace(month=12, day=31, hour=21)
    seen = h.c.get("/admin/menu/prices-ahead", headers=h.manager).json()
    (back,) = seen["waiting"]
    assert back["back_from"] == "2026-12-31" and h.rings() == "28.95"
    shown = [
        *({"kind": "size", "id": line["id"], "price": line["now"]} for line in back["sizes"]),
        *({"kind": "option", "id": line["id"], "price": line["now"]} for line in back["options"]),
    ]
    body = {"revision": seen["revision"], "prices": shown}
    ended = h.c.post(f"/admin/menu/prices-ahead/{back['id']}/now", json=body, headers=h.manager)
    assert ended.status_code == 200, ended.text
    assert (ended.json()["ended"], ended.json()["waiting"]) == (back["id"], [])
    assert [(one["id"], one["last"]) for one in ended.json()["ran"]] == [(kept["id"], "2026-12-31")]
    assert h.rings() == "25.95"


def the_holiday_prices_started_early() -> None:
    """New Year's Eve has its own prices, kept for two days. Three weeks before, the manager starts them
    that evening: the screen shows every price, and at the press the hub puts exactly those on the menu
    and keeps the prices from before for the day after the last. (tests/menu/test_prices_ahead_start.py
    holds the rules.)"""
    h = prices_ahead.Hub()
    kept = h.kept("2026-12-31", prices_ahead.QUART, prices_ahead.BROWN, last="2027-01-01")
    seen = h.c.get("/admin/menu/prices-ahead", headers=h.manager).json()
    (waits,) = seen["waiting"]
    assert waits["id"] == kept["id"] and h.rings() == "25.95"
    shown = [
        *({"kind": "size", "id": line["id"], "price": line["now"]} for line in waits["sizes"]),
        *({"kind": "option", "id": line["id"], "price": line["now"]} for line in waits["options"]),
    ]
    body = {"revision": seen["revision"], "prices": shown}
    started = h.c.post(f"/admin/menu/prices-ahead/{kept['id']}/start", json=body, headers=h.manager)
    assert started.status_code == 200, started.text
    assert started.json()["started"] == kept["id"] and h.rings() == "28.95"
    (back,) = started.json()["waiting"]
    assert (back["day"], back["back_from"]) == ("2027-01-02", "2026-12-11") and started.json()["ran"] == []


def the_hosts_book() -> None:
    """The host books two tables close together, puts one right, marks its party here and sits it down,
    writes the other off as a no-show and puts it back; and whoever picks up Linda's call is told the table
    her number booked."""
    h = host_stand()
    chen = book_table(h, "Chen", LINDA, table="A7")["booking"]
    assert (chen["status"], chen["table_label"], chen["by"], chen["time"]) == ("booked", "A7", "Holly", "21:30")
    garcia = book_table(h, "Garcia", time="21:45", table="A7")["booking"]
    book = h.c.get("/reservations", params={"bonus": "true"}).json()
    assert [(row["name"], row["clash"] and row["clash"]["name"]) for row in book["booked"]] == [
        ("Chen", "Garcia"),
        ("Garcia", "Chen"),
    ]
    assert book["counts"]["guests"] == 4 and book["ahead"] == [{"day": MONDAY, "parties": 2, "guests": 4}]
    assert all((row["back_due"], row["first_due"]) == (0, 0) for row in book["booked"])
    calling = h.c.get("/reservations/caller", params={"phone": "(781) 555-0101"}).json()
    assert calling["phone"] == LINDA and [row["name"] for row in calling["booked"]] == ["Chen"]
    five = {**HOLLY, "name": "Chen", "size": 5, "day": MONDAY, "time": "21:30", "phone": LINDA, "table": "A7"}
    assert h.c.put(f"/reservations/{chen['id']}", json=five).json()["booking"]["size"] == 5
    here = h.c.post(f"/reservations/{chen['id']}/arrived", json=HOLLY).json()
    assert here["booking"]["arrived_ms"] == h.now
    sat = seat(h, chen, "t1")
    assert (sat["booking"]["status"], sat["booking"]["order_id"], sat["counts"]["seated"]) == ("seated", "t1", 1)
    gone = h.c.post(f"/reservations/{garcia['id']}/cancel", json={**HOLLY, "why": "no_show"}).json()
    assert (gone["booking"]["status"], gone["booking"]["ended_by"], gone["counts"]["no_show"]) == (
        "no_show",
        "Holly",
        1,
    )
    back = h.c.post(f"/reservations/{garcia['id']}/back", json=HOLLY).json()
    assert back["booking"]["status"] == "booked" and [row["name"] for row in back["earlier"]] == ["Chen"]


def the_waitlist() -> None:
    """The host puts three parties on the list, puts one right, calls and seats two of them, and the hub
    suggests the wait for the next; the third leaves and is put back."""
    c, wall = wait_list.hub()
    chen = wait_list.add(c, "Chen", 4, phone="781 555 0101", quoted_minutes=15, note="booth")
    wall.now = wait_list.at(18, 2)
    okafor = wait_list.add(c, "Okafor", 4)
    told = c.put(f"/waitlist/{okafor}", json={**HOLLY, "name": "Okafor", "size": 3, "quoted_minutes": 20}).json()
    assert (told["party"]["size"], told["party"]["due_ms"]) == (3, wait_list.at(18, 22))
    wall.now = wait_list.at(18, 8)
    assert c.post(f"/waitlist/{chen}/called", json=HOLLY).json()["party"]["called_ms"] == wall.now
    sat = c.post(f"/waitlist/{chen}/seat", json={**HOLLY, "table": "A1", "order_id": "t1"}).json()
    assert (sat["party"]["status"], sat["party"]["table_label"], sat["party"]["waited_minutes"]) == ("seated", "A1", 8)
    wall.now = wait_list.at(18, 14)
    wait_list.seat(c, okafor, "A2")
    wall.now = wait_list.at(18, 20)
    silva = wait_list.add(c, "Silva", 2)
    suggested = c.get("/waitlist/suggest").json()
    assert [(row["from"], row["to"]) for row in suggested["suggest"]] == [(1, 2), (3, 4), (5, 6), (7, 60)]
    assert {(row["minutes"], row["by"], row["ahead"], row["seated"]) for row in suggested["suggest"]} == {
        (15, "pace", 1, 2)
    }
    left = c.post(f"/waitlist/{silva}/left", json={**HOLLY, "why": "no_show"}).json()
    assert (left["party"]["status"], left["party"]["left_why"], left["counts"]["left"]) == ("left", "no_show", 1)
    assert c.post(f"/waitlist/{silva}/back", json=HOLLY).json()["party"]["status"] == "waiting"
    tonight = c.get("/waitlist", params={"bonus": "true"}).json()
    assert [row["name"] for row in tonight["waiting"]] == ["Silva"] and tonight["waiting"][0]["back_due"] == 0
    assert tonight["counts"] == {"waiting": 1, "guests": 2, "seated": 2, "left": 0, "average_wait_minutes": 10}


def a_party_that_is_texted() -> None:
    """The host taps that a waiting party's table is ready: the party is texted, answers, and is texted once
    more, by mistake, which is taken back."""
    door = table_text.Door()
    chen = door.add(quoted_minutes=15)
    told = door.tap(chen, table_text.A)
    assert told["held"]["words"].startswith("Hi Chen, your table at China Sky is ready.")
    door.arrives()
    door.writes("Parking now")
    text = door.c.get("/waitlist", params=HOLLY).json()["waiting"][0]["text"]
    assert (text["state"], text["wrote"]["body"], text["unread"]) == ("delivered", "Parking now", 1)
    door.tap(chen, table_text.B, again=True)
    back = door.undo(chen, table_text.B).json()
    assert back["held"] is None and back["party"]["text"]["state"] == "delivered"


def the_shift_notes() -> None:
    """A manager puts up two notes, changes one and takes the other down; a server reads hers and says she
    saw it; and the manager writes two entries in the log and strikes one out."""
    c, _ = shift_notes.hub()
    boss = shift_notes.manager(c)
    lobster = shift_notes.put_up(c)
    squid = shift_notes.put_up(c, "Specials: salt and pepper squid", lasts="stays")
    assert (lobster["lasts"], squid["lasts"], squid["until_ms"]) == ("tonight", "stays", None)
    changed = c.put(f"/notes/{lobster['id']}", json={"text": "Out tonight: lobster, crab"}, headers=boss).json()
    assert changed["edited_ms"] == shift_notes.at(16)
    assert sorted(shift_notes.unseen(c)) == ["Out tonight: lobster, crab", "Specials: salt and pepper squid"]
    assert shift_notes.saw(c, "s1", lobster["id"])["unseen"] == 1
    listed = shift_notes.board(c)
    by_text = {note["text"]: note for note in listed["notes"]}
    assert [who["name"] for who in by_text["Out tonight: lobster, crab"]["seen"]] == ["Mike", "Amy"]
    down = c.delete(f"/notes/{squid['id']}", headers=boss).json()
    assert (down["removed_ms"], down["removed_by"]) == (shift_notes.at(16), "Mike")
    assert [note["removed_by"] for note in shift_notes.board(c)["earlier"]] == ["Mike"]
    freezer = shift_notes.write(c, "repairs", "Walk-in freezer door does not seal")
    shift_notes.write(c, "guests", "Table of twelve on Friday wants the back room")
    struck = c.post(f"/logbook/{freezer['id']}/strike", headers=boss).json()
    assert (struck["struck_by"], struck["subject_name"]) == ("Mike", "Repairs")
    log = shift_notes.log(c)
    assert log["count"] == 1 and sorted(entry["subject"] for entry in log["entries"]) == ["guests", "repairs"]


def a_conversation_by_text() -> None:
    """A customer texts a contact, an invitation and a link; a server reads the conversation and what each
    of them is, answers, and marks it read."""
    api, twilio, text = text_files.hub(
        ("text/x-vcard", text_files.CONTACT),
        ("text/calendar", text_files.INVITE),
        body="See https://youtu.be/dQw4w9WgXcQ",
    )
    net = text_files.Net()
    api.app.state.text_previews = net.previews()
    text_files.youtube(net)
    amy = inbox.AMY
    assert api.get("/texts/unread", params=amy).json() == {"on": True, "unread": 1}
    listed = api.get("/texts", params=amy).json()
    assert (listed["number"], listed["threads"][0]["last"]["kinds"]) == (inbox.FROM, ["card", "invite"])
    contact = api.get(f"/texts/card/{text['id']}/0", params=amy).json()
    assert (contact["is"], contact["name"], contact["phones"][0]["label"]) == ("contact", "Dana Lee", "mobile")
    invite = api.get(f"/texts/card/{text['id']}/1", params=amy).json()
    assert (invite["is"], invite["title"], invite["all_day"]) == ("invite", "Rehearsal dinner, 40 guests", False)
    video = api.get(f"/texts/link/{text['id']}/0", params=amy).json()
    assert (video["is"], video["site"], video["image"]) == ("video", "YouTube", True)
    sent = api.post(f"/texts/with/{inbox.PAT}", json={**amy, "body": "We can do that.", "id": "ipad1-0000-0001"}).json()
    assert (sent["state"], sent["by"], sent["inbound"]) == ("waiting", "Amy", False)
    assert api.post(f"/texts/with/{inbox.PAT}/read", json=amy).json()["read_by"] == "Amy"
    opened = api.get(f"/texts/with/{inbox.PAT}", params=amy).json()
    assert [one["inbound"] for one in opened["texts"]] == [True, False] and opened["thread"]["unread"] == 0
    assert opened["previews"] == {"links": True, "maps": True} and opened["wrap"] == {"before": "", "after": ""}


def the_desk_phones() -> None:
    """A manager links a desk phone to a tablet, somebody picks an outside call up on it, and a phone that
    was woken for the call asks where it stands; then how the hub stands with the PBX and its recordings."""

    class Idle(desk_phones.AmiWatcher):
        def start(self) -> None:
            pass

        async def stop(self) -> None:
            pass

        async def extensions(self) -> list[dict[str, Any]]:
            return [{"extension": "200", "online": True}, {"extension": "201", "online": False}]

    tracker = desk_phones.CallTracker(clock=lambda: 1_730_000_000.0)
    answered = desk_phones.AnsweredCalls(lambda: {"200": "tab1"})
    watcher = Idle("pbx", 5038, "pos", "x", answered, tracker=tracker)
    with TestClient(create_app(OpStore(), watcher=watcher, answered=answered)) as c:
        for event in desk_phones.ring_group_answer():
            tracker.feed(event)
        stands = c.get(f"/phones/calls/{desk_phones.LINKED}").json()
        assert (stands["state"], stands["answered"], stands["name"]) == ("answered", ["200"], "LINDA CHEN")
        answered.record(desk_phones.answered("200", at_ms=int(time.time() * 1000)))
        seen = c.get("/phones/answered", params={"device": "tab1"}).json()
        assert seen["linked"] is True and [call["id"] for call in seen["calls"]] == [f"{desk_phones.LINKED}:200"]
        link = c.get("/phones/status").json()
        assert (link["configured"], link["host"], link["port"], link["connected"], link["pops"]) == (
            True,
            "pbx",
            5038,
            False,
            1,
        )
        assert [row["extension"] for row in c.get("/phones/extensions").json()["extensions"]] == ["200", "201"]
    with tempfile.TemporaryDirectory() as folder:
        h = recordings.Hub(Path(folder))
        began = recordings.at(18, 30)
        h.pbx.put(recordings.own_name(began), 9000, mtime=began / 1000 + 20)
        h.recordings.sweep()
        told = h.c.get("/phones/recordings").json()
        assert (told["calls"], told["program"], told["tools"]["sox"], told["stereo"]) == (1, "1", True, False)


def the_menu_beside_its_tiles() -> None:
    """A terminal reads every dish and the allergens to keep, finds a dish by its number and prices it; a
    server 86s the roll and counts the quarts down to three."""
    c = client()
    revision = c.get("/menu/revision").json()["revision"]
    dishes = c.get("/menu/items").json()
    assert dishes["revision"] == revision and all(dish["entry_id"] and dish["variants"] for dish in dishes["items"])
    assert {"code": "soy", "name": "Soybeans"} in c.get("/menu/allergens").json()["allergens"]
    (hit,) = c.get("/menu/search", params={"q": "87"}).json()["hits"]
    assert (hit["item"], hit["matched_on"], hit["number"]) == ("GTC", "number", "87")
    priced = c.post("/menu/price", json=GTC_QUART).json()
    assert (priced["name"], priced["unit_price"], priced["problems"]) == ("General Tso's Chicken (Quart)", "25.95", [])
    amy = server(c)
    out = c.post("/menu/86", json={"target_id": "CALROLL:roll", "status": "sold_out", "by": "s1"}, headers=amy)
    assert out.json()["items"] == [
        {"target_id": "CALROLL:roll", "name": "California roll", "status": "sold_out", "by": "Amy"}
    ]
    three = {"target_id": "GTC:quart", "status": "available", "remaining": 3, "by": "s1"}
    assert c.post("/menu/86", json=three, headers=amy).status_code == 200
    board = c.get("/menu/86").json()["items"]
    assert [(row["target_id"], row["status"], row.get("left")) for row in board] == [
        ("CALROLL:roll", "sold_out", None),
        ("GTC:quart", "available", 3),
    ]
    assert board[1]["total"] == 3 and board[1]["until"]


def the_time_clock() -> None:
    """Amy works four to ten with half an hour off, a manager corrects when she came in, writes a shift in
    for Ben and takes it off again, and reads the hours of the day."""
    c, wall = time_clock.hub()
    shift_id = time_clock.worked_shift(c, wall)
    stands = time_clock.punch(c)
    assert (stands["staff"]["name"], stands["state"], stands["punched"], stands["shift"]) == ("Amy", "out", None, None)
    wall.now = time_clock.at(23)
    boss = time_clock.manager(c)
    half_past_three = time_clock.at(15, 30)
    times = {"in_ms": half_past_three, "out_ms": time_clock.at(22), "breaks": [], "reason": "Came in to set up"}
    fixed = c.put(f"/timeclock/shifts/{shift_id}", json=times, headers=boss).json()
    assert (fixed["in_ms"], fixed["edited"], fixed["break_ms"]) == (half_past_three, True, 0)
    bens = {"staff_id": "s2", "in_ms": time_clock.at(17), "out_ms": time_clock.at(21), "reason": "Forgot to clock in"}
    written = c.post("/timeclock/shifts", json=bens, headers=boss).json()
    assert (written["name"], written["closed_by"], written["worked_ms"]) == ("Ben", "manager", 4 * time_clock.HOUR)
    off = c.delete(f"/timeclock/shifts/{written['shift_id']}", params={"reason": "Wrong day"}, headers=boss).json()
    assert (off["state"], off["removed"]) == ("removed", True)
    hours = time_clock.report(c)
    assert [(person["name"], person["shifts"]) for person in hours["people"]] == [("Amy", 1)]
    amys = next(shift for shift in hours["shifts"] if shift["shift_id"] == shift_id)
    assert [entry["action"] for entry in amys["log"]] == ["in", "break_start", "break_end", "out", "edit"]
    assert amys["log"][-1]["before"]["breaks"] == [{"start_ms": time_clock.at(19), "end_ms": time_clock.at(19, 30)}]
    assert (hours["enabled"], hours["week_starts"], hours["on_now"]) == (True, "mon", [])


def a_day_of_the_waste_log() -> None:
    """A cook writes down wings that fell and a tray of rice he typed, and strikes the wings out again."""
    h = WasteHub(store=WasteStore())
    wings = h.log(variant_id="WINGS:6pc", qty=2, reason="Dropped", note="off the pass")
    assert (wings["name"], wings["item"], wings["each"], wings["value"]) == ("Chicken wings", "WINGS", "8.95", "17.90")
    rice = h.log(h.now + 60_000, name="Tray of rice", qty=1, reason="Expired")
    assert (rice["item"], rice["each"], rice["value"]) == (None, None, None)
    struck = h.strike(wings["id"]).json()
    assert (struck["struck_by"], struck["struck_ms"]) == ("Amy", h.now)
    day = h.day()
    assert (day["day"], day["today"]) == ("2026-11-16", True)
    assert [entry["name"] for entry in day["entries"]] == ["Tray of rice", "Chicken wings"]
    assert day["total"] == {"entries": 1, "count": 1, "value": "0.00", "unpriced": 1}
    assert "Dropped" in day["reasons"] and day["limits"]["qty"] > 1


def the_printers_and_their_jobs() -> None:
    """A wok printer whose tickets go to the bar's when it does not answer: the printers and the stations as
    they stand, the two jobs of a send, one of them carried by a relay that fails once and then prints, the
    demo ticket, and a search of the restaurant's network that finds one printer."""
    c = cooking(Printer("wok", "10.0.0.1", id="wok", fallbacks=("bar",)), "bar", "takeout")
    wok, bar, _ = c.get("/print/printers").json()["printers"]
    assert (wok["station"], wok["address"], wok["fallbacks"], bar["fallbacks"]) == ("wok", "10.0.0.1", ["bar"], [])
    stations = c.get("/print/stations").json()
    assert (stations["takeout_station"], stations["missing"]) == ("takeout", ["fryer", "sushi"])
    assert [(s["code"], s["printer"]) for s in stations["stations"]][:2] == [("wok", "wok"), ("fryer", None)]
    send_to_kitchen(c, "o1", CHICKEN, BEER)
    waiting = c.get("/print/jobs").json()
    assert waiting["held"] == [] and [(job["job_id"], job["status"], job["fallbacks"]) for job in waiting["jobs"]] == [
        ("o1-0-fire:bar", "queued", []),
        ("o1-0-fire:wok", "queued", ["10.0.0.2"]),
    ]
    relay = {"relay": "ipad1", "printers": ["10.0.0.1"]}
    carried = c.post("/print/jobs/claim", json=relay).json()["job"]
    assert (carried["job_id"], carried["status"], carried["leased_to"]) == ("o1-0-fire:wok", "leased", "ipad1")
    assert len(base64.b64decode(carried["data_b64"])) == carried["bytes"]
    failed = c.post("/print/jobs/o1-0-fire:wok/failed", json={"by": "ipad1", "error": "no route"}).json()
    assert (failed["status"], failed["last_error"], failed["leased_to"]) == ("queued", "no route", None)
    assert c.post("/print/jobs/claim", json=relay).json()["job"]["attempts"] == 2
    done = c.post("/print/jobs/o1-0-fire:wok/done", json={"by": "ipad1"}).json()
    assert (done["status"], done["done_by"], done["last_error"]) == ("done", "ipad1", "no route")
    assert c.post("/print/jobs/claim", json={"relay": "ipad1", "printers": ["10.9.9.9"]}).json() == {"job": None}
    demo = c.post("/print/test", json={"printer": "wok"}).json()
    assert (demo["status"], demo["tickets"], demo["fallbacks"]) == ("queued", 1, ["10.0.0.2"])
    epson = Identity("10.27.1.50", reachable=True, dialect="escpos", model="TM-T88VI", maker="EPSON", kind="receipt")

    async def one_printer(subnets: list[str], **_: Any) -> list[Identity]:
        return [epson]

    with pytest.MonkeyPatch.context() as patch:
        search.Asked(patch, own=search.DOCKER)  # nothing is connected to
        patch.setattr(search.lan, "discover", one_printer)
        answers = c.post("/print/identify", json={"address": "10.27.1.50"}, headers=office(c)).json()
        assert (answers["reachable"], answers["dialect"], answers["kind"], answers["model"]) == (
            True,
            "escpos",
            "receipt",
            None,
        )
        looked = c.post("/print/discover", json={"addresses": ["10.27.1.33"]}, headers=office(c)).json()
        assert looked["subnets"] == ["10.27.1.0/24", "10.0.0.0/24"]
        assert [(found["address"], found["maker"], found["model"]) for found in looked["found"]] == [
            ("10.27.1.50", "EPSON", "TM-T88VI")
        ]


def the_papers_of_an_order() -> None:
    """A table's bill, a pickup's pack sheet and the labels of its two bags, and a bill made up to read the
    foot on before it is saved: each says the printer that took it."""
    c = cooking("wok", "bar", "takeout")
    send_to_kitchen(c, "o1", CHICKEN, BEER)
    send_to_kitchen(c, "o2", CHICKEN, ROLL, order_type="takeout", customer_name="Wu", phone="781 555 0142")
    bill = c.post("/orders/o1/bill", json={}).json()
    assert (bill["bills"], bill["status"], bill["printed_at"]) == (1, "queued", {"id": "takeout", "name": "Takeout"})
    assert [job["job_id"] for job in bill["jobs"]] == [bill["job_id"]]
    pack = c.post("/orders/o2/pack-sheet", json={}).json()
    labels = c.post("/orders/o2/bag-labels", json={"bags": 2}).json()
    assert pack["printed_at"] == labels["printed_at"] == bill["printed_at"] and labels["bags"] == 2
    tried = {"printer": "bar", "footer": ["Thank you!"]}
    sample = c.post("/print/bill-sample", json=tried, headers=office(c)).json()
    assert (sample["printer"], sample["printed_at"]) == ("10.0.0.2", {"id": "bar", "name": "Bar"})


def the_print_log() -> None:
    """A send's two tickets and the table's bill in the log. A relay fails the bar's ticket once and then
    prints it: a page of the log and the one after, the prints a word is on, the bar's ticket as it came
    out, and that ticket printed again at the wok's printer."""
    c = cooking("wok", "bar", "takeout")
    head = office(c)
    send_to_kitchen(c, "o1", CHICKEN, BEER)
    c.post("/orders/o1/bill", json={})
    relay = {"relay": "ipad1", "printers": ["10.0.0.2"]}
    assert c.post("/print/jobs/claim", json=relay).json()["job"]["job_id"] == "o1-0-fire:bar"
    c.post("/print/jobs/o1-0-fire:bar/failed", json={"by": "ipad1", "error": "no route"})
    c.post("/print/jobs/claim", json=relay)
    c.post("/print/jobs/o1-0-fire:bar/done", json={"by": "ipad1"})
    page = c.get("/print/log", params={"limit": 2}, headers=head).json()
    assert [(row["sort"], row["title"], row["status"]) for row in page["prints"]] == [
        ("bill", "Table 12", "waiting"),
        ("ticket", "Table 12", "printed"),
    ]
    assert (page["keeps_days"], page["types"]) == (14, ["kitchen", "bar", "bill", "reprint", "other"])
    assert page["printers"][0] == {"id": "wok", "name": "Wok", "address": "10.0.0.1"}
    rest = c.get("/print/log", params={"before": page["next"]}, headers=head).json()
    assert [row["job_id"] for row in rest["prints"]] == ["o1-0-fire:wok"] and rest["next"] is None
    beer = c.get("/print/log", params={"q": "tsingtao", "type": "bar"}, headers=head).json()["prints"]
    assert [(row["job_id"], row["places"], row["found"]) for row in beer] == [
        ("o1-0-fire:bar", ["bar"], "1 x Tsingtao")
    ]
    paper = c.get("/print/log/paper", params={"job": "o1-0-fire:bar"}, headers=head).json()
    assert (paper["printed_by"], paper["tries"], paper["error"]) == ("ipad1", 1, "no route")
    assert [(event["what"], event["text"]) for event in paper["events"]] == [("failed", "no route"), ("printed", "")]
    (ticket,) = paper["pages"]
    assert ticket[0]["k"] == "beep" and ticket[-1] == {"k": "cut"} and {"k": "rule"} in ticket
    again = c.post("/print/log/reprint", json={"job": "o1-0-fire:bar", "printer": "wok"}, headers=head).json()
    assert (again["print"]["reprint_of"], again["print"]["by"]) == ("o1-0-fire:bar", "Mike")
    assert (again["print"]["first_ms"], again["printed_at"]) == (paper["printed_ms"], {"id": "wok", "name": "Wok"})
    copy = c.get("/print/log/paper", params={"job": again["print"]["job_id"]}, headers=head).json()
    assert [step["text"] for step in copy["pages"][0] if step.get("re")][0] == "*** REPRINT ***"
    assert c.get("/print/log/paper", params={"job": "o1-0-fire:bar"}, headers=head).json()["reprints"] == 1


UNREAD = "GloriaFood's answer could not be read"


def the_orders_from_the_website() -> None:
    """A delivery that reached the hub after its time and a pickup that came by a push; a push with the
    wrong key; somebody looks; a round is asked for out of turn; and the delivery as the website sent it.
    Then a restaurant with two accounts, one of which answers what nobody can read for half an hour."""
    chicken = website_orders.row(*online_service.CHICKEN)
    hub = website.Hub(push=True)
    hub.clock = website.NOW + 45 * website.MINUTE
    hub.accept(website_orders.order(301, [chicken], kind="delivery"))
    assert hub.push(website_orders.order(302, [chicken])).json() == {"received": 1}
    assert hub.push(website_orders.order(303, [chicken]), key="wrong").status_code == 401
    status = hub.status()
    assert [(look["id"], look["via"], look["new"]) for look in status["look"]] == [
        ("301", "poll", True),
        ("302", "push", True),
    ]
    assert (status["today"]["came"], status["news"], status["seen_ms"]) == (2, 2, 0)
    assert status["push"]["refused"] == {"at_ms": hub.clock, "reason": "it carried the wrong key", "count": 1}
    hub.clock += website.MINUTE
    seen = hub.client.post("/online/seen", json={"by": "Mike"}).json()
    assert (seen["seen_ms"], seen["news"]) == (hub.clock, 0) and seen == hub.status()
    hub.clock += 10 * website.MINUTE
    hub.food.queue.append(website_orders.order(304, [chicken]))
    asked = hub.client.post("/online/fetch").json()
    assert (asked["asked"], asked["answered"], asked["came"], asked["placed"], asked["soon"]) == (
        True,
        True,
        1,
        1,
        False,
    )
    assert asked["status"]["today"]["by_poll"] == 2 and "accounts" not in asked
    kept = hub.client.get("/online/orders/301").json()
    assert (kept["id"], kept["kind"], kept["order_id"], kept["order"]["type"]) == (
        "301",
        "delivery",
        "gf-301",
        "delivery",
    )
    sushi = website.FakeFood("s1", key="another-made-up-key")
    sushi.fail = FetchFailed(UNREAD, "<html>Bad gateway</html>")
    two = website.Hub(more=(sushi,), accounts=(Account("main", "Chinese site"), Account("s1", "Sushi site")))
    told = two.client.post("/online/fetch").json()
    assert (told["answered"], told["reason"]) == (False, f"Sushi site: {UNREAD}")
    assert told["accounts"] == [
        {"id": "main", "name": "Chinese site", "answered": True, "reason": None, "came": 0},
        {"id": "s1", "name": "Sushi site", "answered": False, "reason": UNREAD},
    ]
    two.clock += 30 * website.MINUTE
    two.online.round()
    (trouble,) = two.status()["trouble"]
    assert (trouble["code"], trouble["account"], trouble["store"], trouble["urgent"]) == (
        "not_answering",
        "s1",
        "Sushi site",
        True,
    )
    assert two.status()["look"][0]["store"] == "Sushi site"


def an_address_being_typed() -> None:
    """The customer on the phone had a delivery to Elm Street before, and Google lists another Elm Street:
    the list for the letters typed, the parts of Google's line once it is tapped, and how often the list
    asked."""
    h = address_list.delivered()
    elm = ("12 Elm Street, Winchester, MA, USA", "12 Elm Street", "Winchester, MA, USA")
    world = address_list.World(address_list.prediction(*elm, place="ChIJ-elm_12"), components=address_list.ELM_PARTS)
    address_list.asking(h, world, origin="")
    told = h.c.post("/addresses/suggest", json={"typed": "12 Elm S", "phone": address_list.LINDA}).json()
    own, googles = told["suggestions"]
    assert (own["address"], own["from"], "ref" in own) == ("12 Elm St, Winchester", "customer", False)
    assert (googles["main"], googles["rest"], googles["from"]) == ("12 Elm Street", "Winchester, MA", "google")
    assert (told["credit"], told["service"], told["left"], told["monthly_most"]) == (
        "Google Maps",
        "google",
        9499,
        9500,
    )
    whole = h.c.post("/addresses/whole", json={"service": "google", "ref": googles["ref"]}).json()
    assert whole == {"parts": {"street": "12 Elm St", "unit": "", "city": "Winchester", "state": "MA", "zip": "01890"}}
    status = h.c.get("/maps/status").json()
    assert (status["suggest"]["service"], status["suggest"]["asked_month"], status["suggest"]["enabled"]) == (
        "google",
        2,
        True,
    )
    assert status["suggests"] == [status["suggest"]] and status["configured"] is False


def how_far_a_delivery_goes() -> None:
    """A hub with four map services and live traffic turned on: how far an address is, the band of the fee
    it falls in and the drive as the roads are now; and how often each service was asked today."""
    c, *_ = drive_lookups.four()
    saved_by_a_manager(c, "live_drive", enabled=True, before=30)
    far = c.post("/delivery/distance", json={"address": "12 Elm St, Winchester", "now": True}).json()
    assert (far["miles"], far["minutes"], far["by"], far["band"]) == (
        "3.2",
        9,
        "miles",
        {"up_to": "4.5", "fee": "5.00"},
    )
    assert (far["service"], far["credit"], far["keep"], far["saved"], far["left"]) == (
        "geocodio",
        None,
        True,
        False,
        499,
    )
    assert far["drive_now"] == {
        "minutes": 14,
        "before": 30,
        "credit": "Google Maps",
        "service": "google",
        "title": "Google Maps",
        "left": 149,
        "daily_most": 150,
    }
    status = c.get("/maps/status").json()
    assert (status["service"], status["asked_today"], status["fallback"]["service"]) == ("geocodio", 1, "google")
    assert [other["service"] for other in status["others"]] == ["mapbox", "azure"]
    assert status["traffic"] == status["traffics"][0] and status["traffic"]["asked_today"] == 1
    assert [one["name"] for one in status["distance"]] == ["geocodio", "google", "mapbox", "azure"]
    assert (status["live"], status["origin_set"], status["suggest"], status["suggests"]) == (True, True, None, [])


def what_may_come_off_a_check() -> None:
    """The reasons a discount is given for here and the charges that go on a check, as the app reads them
    before it offers one."""
    rules = client().get("/pricing/rules").json()
    assert [rule["code"] for rule in rules["discounts"]][:3] == ["comp", "staff_meal", "loyalty"]
    loyalty = rules["discounts"][2]
    assert (loyalty["max_percent"], loyalty["max_amount"], loyalty["approval"]) == ("20", "20", "none")
    assert rules["discounts"][1]["fixed_percent"] == "50"
    gratuity, fee = rules["charges"]
    assert (gratuity["value"], gratuity["min_party"], gratuity["removal"]) == ("18", 6, "manager")
    assert (fee["code"], fee["value"], fee["min_party"], fee["order_types"]) == (
        "delivery_fee",
        "4.00",
        None,
        ["delivery"],
    )


def the_pictures_the_screens_take() -> None:
    """A screen sends the picture it took at a send, and a camera one of a sign-in with nobody named; a
    manager lists them, the newest first."""
    c = client()
    jpeg = base64.b64encode(b"\xff\xd8\xff\xe0" + bytes(40) + b"\xff\xd9").decode("ascii")
    sent = {"photo_id": "ph1", "device": "ipad1", "event": "fire", "op_id": "op9", "staff_id": "s1"}
    taken = c.post("/events/photos", json={**sent, "jpeg_b64": jpeg, "taken_at": T0 // 1000}).json()
    assert taken == {"photo_id": "ph1", "bytes": 46}
    c.post("/events/photos", json={"photo_id": "ph2", "device": "door", "event": "sign_in", "jpeg_b64": jpeg})
    camera, screen = c.get("/events/photos", headers=office(c)).json()["photos"]
    assert (camera["photo_id"], camera["op_id"], camera["staff_id"]) == ("ph2", None, None)
    assert screen == {**sent, "taken_at": float(T0 // 1000), "bytes": 46}


EXAMPLES: dict[str, Callable[[], None]] = {
    "POST /addresses/suggest": an_address_being_typed,
    "POST /addresses/whole": an_address_being_typed,
    "GET /admin/menu": the_menu_editor,
    "GET /admin/menu/audit": the_menu_editor,
    "GET /admin/menu/history": the_menus_history,
    "POST /admin/menu/changes": the_menu_editor,
    "GET /admin/menu/price-changes": the_prices_that_changed,
    "POST /admin/menu/price-changes/print": the_prices_that_changed,
    "POST /admin/menu/price-changes/{save}/back": the_prices_that_changed,
    "GET /admin/menu/prices-ahead": the_prices_kept_for_a_day,
    "POST /admin/menu/prices-ahead": the_prices_kept_for_a_day,
    "POST /admin/menu/prices-ahead/print": the_prices_kept_for_a_day,
    "DELETE /admin/menu/prices-ahead/{set_id}": the_prices_kept_for_a_day,
    "PUT /admin/menu/prices-ahead/{set_id}": the_prices_kept_for_a_day,
    "PUT /admin/menu/prices-ahead/{set_id}/name": the_prices_kept_for_a_day,
    "POST /admin/menu/prices-ahead/{set_id}/prices": the_prices_kept_for_a_day,
    "POST /admin/menu/prices-ahead/{set_id}/now": the_holiday_prices_ended_early,
    "POST /admin/menu/prices-ahead/{set_id}/start": the_holiday_prices_started_early,
    "POST /admin/menu/workbook": the_menu_editor,
    "POST /admin/session": who_signs_in,
    "GET /admin/staff": faces_and_tags,
    "DELETE /admin/staff/{staff_id}/face": faces_and_tags,
    "POST /admin/staff/{staff_id}/face/samples": faces_and_tags,
    "DELETE /admin/staff/{staff_id}/tag": faces_and_tags,
    "PUT /admin/staff/{staff_id}/tag": faces_and_tags,
    "POST /approvals": who_signs_in,
    "GET /contests": the_contests,
    "GET /customers/lookup": a_customers_card,
    "POST /customers/match": a_customers_card,
    "GET /customers/tags": a_customers_card,
    "PUT /customers/{phone}": a_customers_card,
    "GET /deliveries/runs": the_drivers_runs,
    "POST /delivery/distance": how_far_a_delivery_goes,
    "GET /devices": the_screens,
    "GET /events/photos": the_pictures_the_screens_take,
    "POST /events/photos": the_pictures_the_screens_take,
    "GET /faces/status": faces_and_tags,
    "GET /floor": the_floor,
    "POST /floor/turn": the_turn,
    "GET /guest-display": a_guest_display,
    "GET /guest-display/displays": a_guest_display,
    "POST /guest-display/showing": a_guest_display,
    "POST /guest-display/tip": a_guest_display,
    "GET /health": the_hub_itself,
    "GET /hub/machine": the_machine_under_the_hub,
    "GET /hub/keys": the_keys_and_connections,
    "DELETE /hub/keys/{name}": the_keys_and_connections,
    "PUT /hub/keys/{name}": the_keys_and_connections,
    "POST /hub/online/accounts": the_keys_and_connections,
    "DELETE /hub/online/accounts/{account}": the_keys_and_connections,
    "PUT /hub/online/accounts/{account}": the_keys_and_connections,
    "PUT /hub/online/push/address": the_way_in_tried,
    "POST /hub/online/push/try": the_way_in_tried,
    "POST /hub/shipday/try": shipday_tried,
    "GET /hub/staff": the_staff_list,
    "POST /hub/staff": the_staff_list,
    "DELETE /hub/staff/{staff_id}": the_staff_list,
    "PUT /hub/staff/{staff_id}": the_staff_list,
    "POST /hub/texts/try": a_text_tried,
    "DELETE /hub/texts/way": twilios_way_in,
    "POST /hub/texts/way": twilios_way_in,
    "POST /hub/texts/way/try": twilios_way_in,
    "GET /kitchen/pass": the_pass,
    "GET /kitchen/screen": a_stations_screen,
    "GET /logbook": the_shift_notes,
    "POST /logbook": the_shift_notes,
    "POST /logbook/{entry_id}/strike": the_shift_notes,
    "GET /maps/status": how_far_a_delivery_goes,
    "GET /menu": the_menu,
    "GET /menu/86": the_menu_beside_its_tiles,
    "POST /menu/86": the_menu_beside_its_tiles,
    "GET /menu/allergens": the_menu_beside_its_tiles,
    "GET /menu/items": the_menu_beside_its_tiles,
    "GET /menu/items/{item_id}": a_dish,
    "POST /menu/price": the_menu_beside_its_tiles,
    "GET /menu/revision": the_menu_beside_its_tiles,
    "GET /menu/search": the_menu_beside_its_tiles,
    "GET /messages": the_hub_itself,
    "GET /notes": the_shift_notes,
    "POST /notes": the_shift_notes,
    "GET /notes/board": the_shift_notes,
    "POST /notes/seen": the_shift_notes,
    "DELETE /notes/{note_id}": the_shift_notes,
    "PUT /notes/{note_id}": the_shift_notes,
    "POST /online/fetch": the_orders_from_the_website,
    "GET /online/orders/{ext_id}": the_orders_from_the_website,
    "POST /online/push": the_orders_from_the_website,
    "POST /online/seen": the_orders_from_the_website,
    "GET /online/status": the_orders_from_the_website,
    "GET /ops": the_hub_itself,
    "GET /orders": the_orders,
    "GET /orders/ahead": the_orders_ahead,
    "GET /orders/ahead/prep": the_prep_list,
    "POST /orders/ahead/prep/print": the_prep_list,
    "GET /orders/last": the_last_order,
    "GET /orders/left-open": what_was_left_open,
    "POST /orders/left-open/close": what_was_left_open,
    "GET /orders/{order_id}": an_order,
    "GET /orders/{order_id}/again": the_same_again,
    "POST /orders/{order_id}/bag-labels": the_papers_of_an_order,
    "POST /orders/{order_id}/bill": the_papers_of_an_order,
    "GET /orders/{order_id}/calls": an_orders_calls,
    "GET /orders/{order_id}/check": a_check,
    "GET /orders/{order_id}/history": a_checks_history,
    "POST /orders/{order_id}/ops": a_batch,
    "POST /orders/{order_id}/pack-sheet": the_papers_of_an_order,
    "POST /orders/{order_id}/payer": the_guest_list,
    "GET /orders/{order_id}/points": the_guest_list,
    "GET /orders/{order_id}/seated": the_guest_list,
    "GET /orders/{order_id}/tags": the_guest_list,
    "GET /phones/answered": the_desk_phones,
    "GET /phones/calls/{call_id}": the_desk_phones,
    "GET /phones/extensions": the_desk_phones,
    "GET /phones/recordings": the_desk_phones,
    "GET /phones/status": the_desk_phones,
    "GET /pricing/rules": what_may_come_off_a_check,
    "POST /print/bill-sample": the_papers_of_an_order,
    "POST /print/discover": the_printers_and_their_jobs,
    "POST /print/identify": the_printers_and_their_jobs,
    "GET /print/jobs": the_printers_and_their_jobs,
    "POST /print/jobs/claim": the_printers_and_their_jobs,
    "POST /print/jobs/{job_id}/done": the_printers_and_their_jobs,
    "POST /print/jobs/{job_id}/failed": the_printers_and_their_jobs,
    "POST /print/layouts/logo": the_layouts_of_the_papers,
    "POST /print/layouts/preview": the_layouts_of_the_papers,
    "POST /print/layouts/sample": the_layouts_of_the_papers,
    "GET /print/log": the_print_log,
    "GET /print/log/paper": the_print_log,
    "POST /print/log/reprint": the_print_log,
    "GET /print/printers": the_printers_and_their_jobs,
    "GET /print/stations": the_printers_and_their_jobs,
    "POST /print/test": the_printers_and_their_jobs,
    "PUT /push/devices": the_push_relay,
    "DELETE /push/devices/{token}": the_push_relay,
    "GET /push/status": the_push_relay,
    "POST /push/test": the_push_relay,
    "GET /reports/adjustments": the_adjustments,
    "GET /reports/contests/{contest_id}": the_contests,
    "GET /reports/day": the_days_report,
    "POST /reports/day/print": the_days_report,
    "GET /reports/dishes": the_dishes_sold,
    "GET /reports/dishes/weeks": the_food_cost_by_week,
    "GET /reports/guests": the_guest_list,
    "GET /reports/guests/payers": the_guest_list,
    "GET /reports/guests/payers/{order_id}": the_guest_list,
    "POST /reports/guests/payers/{order_id}": the_guest_list,
    "GET /reports/guests/points": the_guest_list,
    "GET /reports/guests/tags": the_guest_list,
    "GET /reports/guests/{phone}": the_guest_list,
    "PUT /reports/guests/{phone}": the_guest_list,
    "POST /reports/guests/{phone}/points": the_guest_list,
    "GET /reports/kitchen": the_kitchens_times,
    "GET /reports/sales": the_sales,
    "GET /reports/sales/sheet": the_sales_sheet,
    "GET /reports/suggestions": the_suggestions_taken,
    "GET /reports/today": the_day_so_far,
    "GET /reports/waste": the_waste_of_a_week,
    "GET /reservations": the_hosts_book,
    "POST /reservations": the_hosts_book,
    "GET /reservations/caller": the_hosts_book,
    "PUT /reservations/{booking_id}": the_hosts_book,
    "POST /reservations/{booking_id}/arrived": the_hosts_book,
    "POST /reservations/{booking_id}/back": the_hosts_book,
    "POST /reservations/{booking_id}/cancel": the_hosts_book,
    "POST /reservations/{booking_id}/seat": the_hosts_book,
    "GET /screens": the_screens,
    "POST /screens/enroll": the_screens,
    "GET /screens/me": the_screens,
    "GET /screens/rule": the_screens,
    "PUT /screens/rule": the_screens,
    "GET /screens/tls": the_screens,
    "POST /screens/{screen_id}/revoke": the_screens,
    "GET /settings/address_list": the_list_of_addresses,
    "PUT /settings/address_list": the_list_of_addresses,
    "POST /settings/address_list/try": the_list_of_addresses,
    "GET /settings/bag": the_settings_of_no_one_part,
    "PUT /settings/bag": the_settings_of_no_one_part,
    "GET /settings/bill": the_printing_settings,
    "PUT /settings/bill": the_printing_settings,
    "GET /settings/contests": the_contests_kept,
    "PUT /settings/contests": the_contests_kept,
    "GET /settings/coursing": the_settings_of_no_one_part,
    "PUT /settings/coursing": the_settings_of_no_one_part,
    "GET /settings/delivery_fee": the_delivery_settings,
    "PUT /settings/delivery_fee": the_delivery_settings,
    "GET /settings/desk_phones": the_restaurant_and_who_signs_in,
    "PUT /settings/desk_phones": the_restaurant_and_who_signs_in,
    "GET /settings/drive_lookups": the_delivery_settings,
    "PUT /settings/drive_lookups": the_delivery_settings,
    "GET /settings/faces": the_restaurant_and_who_signs_in,
    "PUT /settings/faces": the_restaurant_and_who_signs_in,
    "DELETE /settings/floor_plan": the_floor_plan,
    "GET /settings/floor_plan": the_floor_plan,
    "PUT /settings/floor_plan": the_floor_plan,
    "GET /settings/food_cost": the_food_cost,
    "PUT /settings/food_cost": the_food_cost,
    "PUT /settings/food_cost/category": the_food_cost,
    "PUT /settings/food_cost/dish": the_food_cost,
    "GET /settings/guest_display": the_guest_displays_rules,
    "PUT /settings/guest_display": the_guest_displays_rules,
    "GET /settings/cent_rounding": the_settings_of_no_one_part,
    "PUT /settings/cent_rounding": the_settings_of_no_one_part,
    "GET /settings/kitchen_notes": the_settings_of_no_one_part,
    "PUT /settings/kitchen_notes": the_settings_of_no_one_part,
    "GET /settings/kitchen_screens": the_restaurant_and_who_signs_in,
    "PUT /settings/kitchen_screens": the_restaurant_and_who_signs_in,
    "GET /settings/live_drive": the_delivery_settings,
    "PUT /settings/live_drive": the_delivery_settings,
    "GET /settings/pin_entry": the_settings_of_no_one_part,
    "PUT /settings/pin_entry": the_settings_of_no_one_part,
    "GET /settings/points": the_rules_of_the_points,
    "PUT /settings/points": the_rules_of_the_points,
    "GET /settings/powers": the_settings_of_no_one_part,
    "PUT /settings/powers": the_settings_of_no_one_part,
    "GET /settings/presence": the_restaurant_and_who_signs_in,
    "PUT /settings/presence": the_restaurant_and_who_signs_in,
    "GET /settings/print_layouts": the_layouts_of_the_papers,
    "PUT /settings/print_layouts": the_layouts_of_the_papers,
    "GET /settings/printers": the_printing_settings,
    "PUT /settings/printers": the_printing_settings,
    "GET /settings/quotes": the_settings_of_no_one_part,
    "PUT /settings/quotes": the_settings_of_no_one_part,
    "GET /settings/restaurant": the_restaurant_and_who_signs_in,
    "PUT /settings/restaurant": the_restaurant_and_who_signs_in,
    "PUT /settings/rush": the_settings_of_no_one_part,
    "GET /settings/seats": the_settings_of_no_one_part,
    "PUT /settings/seats": the_settings_of_no_one_part,
    "GET /settings/shipday": the_word_to_shipday,
    "PUT /settings/shipday": the_word_to_shipday,
    "GET /settings/table_timers": the_settings_of_no_one_part,
    "PUT /settings/table_timers": the_settings_of_no_one_part,
    "GET /settings/text_previews": the_settings_of_no_one_part,
    "PUT /settings/text_previews": the_settings_of_no_one_part,
    "GET /settings/ticket_skips": the_printing_settings,
    "PUT /settings/ticket_skips": the_printing_settings,
    "GET /settings/tickets": the_printing_settings,
    "PUT /settings/tickets": the_printing_settings,
    "GET /settings/time_clock": the_settings_of_no_one_part,
    "PUT /settings/time_clock": the_settings_of_no_one_part,
    "GET /settings/voids": the_settings_of_no_one_part,
    "PUT /settings/voids": the_settings_of_no_one_part,
    "GET /settings/waste": the_restaurant_and_who_signs_in,
    "PUT /settings/waste": the_restaurant_and_who_signs_in,
    "GET /shipday": the_deliveries_at_shipday,
    "POST /shipday/ask": the_deliveries_at_shipday,
    "POST /shipday/orders/{order_id}/driver": the_deliveries_at_shipday,
    "POST /shipday/orders/{order_id}/driver/back": the_deliveries_at_shipday,
    "POST /shipday/orders/{order_id}/ready": the_deliveries_at_shipday,
    "POST /shipday/orders/{order_id}/status": the_deliveries_at_shipday,
    "POST /shipday/send": the_deliveries_at_shipday,
    "POST /signin": who_signs_in,
    "POST /signin/face": faces_and_tags,
    "GET /staff": who_signs_in,
    "GET /staff/{staff_id}/preferences": who_signs_in,
    "PUT /staff/{staff_id}/preferences": who_signs_in,
    "GET /texts": a_conversation_by_text,
    "GET /texts/card/{text_id}/{n}": a_conversation_by_text,
    "GET /texts/link/{text_id}/{n}": a_conversation_by_text,
    "GET /texts/unread": a_conversation_by_text,
    "GET /texts/with/{number}": a_conversation_by_text,
    "POST /texts/with/{number}": a_conversation_by_text,
    "POST /texts/with/{number}/read": a_conversation_by_text,
    "POST /timeclock/punch": the_time_clock,
    "GET /timeclock/report": the_time_clock,
    "POST /timeclock/shifts": the_time_clock,
    "DELETE /timeclock/shifts/{shift_id}": the_time_clock,
    "PUT /timeclock/shifts/{shift_id}": the_time_clock,
    "GET /waitlist": the_waitlist,
    "POST /waitlist": the_waitlist,
    "GET /waitlist/suggest": the_waitlist,
    "PUT /waitlist/{party_id}": the_waitlist,
    "POST /waitlist/{party_id}/back": the_waitlist,
    "POST /waitlist/{party_id}/called": the_waitlist,
    "POST /waitlist/{party_id}/left": the_waitlist,
    "POST /waitlist/{party_id}/seat": the_waitlist,
    "POST /waitlist/{party_id}/text": a_party_that_is_texted,
    "GET /waste": a_day_of_the_waste_log,
    "POST /waste": a_day_of_the_waste_log,
    "POST /waste/{entry_id}/strike": a_day_of_the_waste_log,
}
"""For each call that declares its answer, a function that asks for it with a good deal in it."""


def test_every_declared_answer_is_asked_for_here():
    declaring = {name for name, route in calls(hub()).items() if declared(route)}
    assert set(EXAMPLES) == declaring, (
        "a call that declares its answer gets an example in tests/contract/test_answers.py (EXAMPLES), and "
        f"only such a call has one: {sorted(set(EXAMPLES) ^ declaring)}"
    )
    for name, example in EXAMPLES.items():
        before = READ.get(name, 0)
        example()
        assert READ.get(name, 0) > before, f"{name}: its example got no answer that was read against it"


def test_an_order_declares_every_field_the_log_keeps():
    """`fields` is whatever an order's operations set of the names in `ORDER_FIELDS`: a new one is declared
    with it, or the first test that reads an order with it fails far from here."""
    assert set(OrderFields.__annotations__) == ORDER_FIELDS


# --- no call says nothing --------------------------------------------------------------------------------


def test_every_call_says_what_it_answers():
    silent = [name for name, route in calls(hub()).items() if not declared(route) and name not in NO_JSON]
    assert not silent, (
        f"{silent} do not say what they answer. A call declares it: a TypedDict in pos/api/answers/ and "
        "responses=gives(...) on the route (docs/answers.md). A call that answers no JSON goes into NO_JSON "
        "here, with what it answers."
    )


def test_what_answers_no_json_declares_nothing():
    described = calls(hub())
    for name, what in NO_JSON.items():
        assert name in described, f"{name} ({what}) is in NO_JSON and is no call of the hub"
        assert not declared(described[name]), f"{name} answers {what}, NO_JSON says, and declares an answer"


# --- the hub's description of itself ---------------------------------------------------------------------


def always(answer: Any) -> set[str]:
    """The keys of `answer` that are always there. (`__required_keys__` would say, but takes every key for
    one in a module whose annotations are strings, as `from __future__ import annotations` makes them.)"""
    hints = get_type_hints(answer, include_extras=True)
    return {key for key, hint in hints.items() if get_origin(hint) is not NotRequired}


def test_a_declared_answer_stands_in_the_description_under_its_own_name():
    app = hub()
    document = app.openapi()
    schemas = document["components"]["schemas"]
    for name, route in calls(app).items():
        method, path = name.split(" ", 1)
        said = document["paths"][path][method.lower()]["responses"]
        for status, answer in declared(route).items():
            schema = said[str(status)]["content"]["application/json"]["schema"]
            # the name and nothing beside it: FastAPI's "any object" for a handler that gives a dict is gone
            assert schema == {"$ref": f"#/components/schemas/{answer.__name__}"}, f"{name} {status}: {schema}"
            model = schemas[answer.__name__]
            assert set(model["properties"]) == set(answer.__annotations__), name
            assert set(model.get("required", ())) == always(answer), name
    assert always(Dish) == {"name", "price", "sides"}
    assert document is app.openapi()  # written once, as FastAPI does


def test_no_two_declared_types_go_by_one_name():
    """The description keeps every type in one list, by name. Two of one name are told apart there by where
    each is written (`pos__api__answers__check__FeeBand`), which renames the first in every call that says
    it: the app's file and `routes.txt` change for calls nobody touched."""
    schemas = hub().openapi()["components"]["schemas"]
    twice = sorted(name for name in schemas if "__" in name)
    assert not twice, f"give one of each pair a name of its own: {twice}"


# --- the declared answers, for the app -------------------------------------------------------------------

FOR_THE_APP = REPO / "apps" / "pos_app" / "test" / "answers.json"

WORDS = frozenset({"title", "description"})
"""What a schema says for a person: left out of the app's file, so a reworded docstring changes nothing there."""


def without_words(node: Any) -> Any:
    if isinstance(node, dict):
        return {
            # the fields of a model by name are kept whatever they are called: a field may be called "title"
            key: {name: without_words(field) for name, field in value.items()}
            if key == "properties"
            else without_words(value)
            for key, value in node.items()
            if key not in WORDS
        }
    if isinstance(node, list):
        return [without_words(value) for value in node]
    return node


def named_in(node: Any) -> set[str]:
    """The models a schema names (`$ref`), at any depth."""
    if isinstance(node, dict):
        ref = node.get("$ref")
        here = {ref.rsplit("/", 1)[1]} if isinstance(ref, str) else set()
        return here.union(*(named_in(value) for value in node.values()))
    if isinstance(node, list):
        return set().union(*(named_in(value) for value in node))
    return set()


def for_the_app(app: FastAPI) -> dict[str, Any]:
    """What the app's tests are given: for each call that declares its answer, the name of that answer, and
    every model such an answer is made of, as `/openapi.json` writes them out."""
    schemas = app.openapi()["components"]["schemas"]
    answers = {
        name: answer.__name__ for name, route in calls(app).items() for _status, answer in declared(route).items()
    }
    wanted, found = set(answers.values()), set[str]()
    while wanted:
        name = wanted.pop()
        found.add(name)
        wanted |= named_in(schemas[name]) - found
    return {"calls": answers, "schemas": {name: without_words(schemas[name]) for name in sorted(found)}}


def test_the_app_has_the_answers_as_they_are_declared():
    now = json.dumps(for_the_app(hub()), indent=1, sort_keys=True, ensure_ascii=True) + "\n"
    if os.environ.get("POS_ROUTES_WRITE"):
        FOR_THE_APP.write_text(now, encoding="utf-8")
    assert FOR_THE_APP.exists() and FOR_THE_APP.read_text(encoding="utf-8") == now, (
        "apps/pos_app/test/answers.json is not what the hub declares it answers. "
        "POS_ROUTES_WRITE=1 pytest tests/contract/test_answers.py writes it; then run the app's "
        "test/answers_test.dart, which says whether the app can still read every answer."
    )


def test_the_apps_file_leaves_out_the_words_and_keeps_the_fields():
    schema = {
        "title": "Dish",
        "description": "words",
        "properties": {"title": {"type": "string", "title": "Title"}, "side": {"$ref": "#/components/schemas/Side"}},
        "items": [{"$ref": "#/components/schemas/Other", "description": "more words"}],
    }
    assert without_words(schema) == {
        "properties": {"title": {"type": "string"}, "side": {"$ref": "#/components/schemas/Side"}},
        "items": [{"$ref": "#/components/schemas/Other"}],
    }
    assert named_in(schema) == {"Side", "Other"}
