"""Sold out until tomorrow (the Toast comparison, 2027-01-02; docs/eighty-six.md): a size or a choice is
marked for tonight and is back on sale by itself when the night is over; the same choice is marked wherever
it stands in one go; and a dish that comes with something the kitchen is out of says so where it is rung."""

from __future__ import annotations

import json
import os
from datetime import UTC, datetime, timedelta
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.defs import Availability
from pos.menu.gloriafood import load_restaurant_menu
from pos.menu.service import MenuService, load_definitions
from pos.printing.service import PrintService
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from ..conftest import T0
from ..orders.test_counts import Clock, add, offer, payload, said, send
from .test_menu_holds import Kept, hub

ROLL = "CALROLL:roll"
QUART = {"variant_id": "GTC:quart"}
EVENING = datetime(2026, 10, 28, 22, 30, tzinfo=UTC)  # a Wednesday, 6:30 PM in Winchester
NIGHT_OVER = datetime(2026, 10, 29, 8, 0, tzinfo=UTC)  # 4 AM the next morning

# The restaurant's own menu has brown rice in three places, and pineapple in two that are not the same thing.
BROWN, LUNCH_BROWN, SUSHI_BROWN = "rice_929524:4904279", "lunch_rice_929539:4904330", "sushi_options:brown_rice"
WHITE = "rice_929524:4904277"  # what a dish with rice comes with
JUICE, FRUIT = "juice_941130:17743392", "ingredients:pineapple"


def client(menu: str = "restaurant", at: datetime = EVENING) -> tuple[TestClient, MenuService, Clock]:
    clock = Clock(at)
    defs = load_restaurant_menu()[0] if menu == "gloriafood" else load_definitions(menu)
    service = MenuService(defs, now=clock)
    app = create_app(
        OpStore(physical=lambda: T0 + 100_000), menu=service, taxes=massachusetts(), printing=PrintService([])
    )
    return TestClient(app), service, clock


def mark(c: TestClient, target: str, status: str = "sold_out", code: int = 200, **more: Any) -> Any:
    answer = c.post("/menu/86", json={"target_id": target, "status": status, "by": "Amy", **more})
    assert answer.status_code == code, answer.text
    return answer.json()["items"] if code == 200 else answer.json()["detail"]


def choices(c: TestClient) -> dict[str, dict[str, Any]]:
    return {row["option_id"]: row for row in c.get("/menu").json()["choices"]}


def option(c: TestClient, item: str, target: str) -> dict[str, Any]:
    groups = c.get(f"/menu/items/{item}").json()["groups"]
    return next(o for g in groups for o in g["options"] if o["option_id"] == target)


def tile(c: TestClient, item: str) -> dict[str, Any]:
    def walk(sections: list[dict[str, Any]]) -> dict[str, Any] | None:
        for section in sections:
            found = next((e for e in section["entries"] if e["item"] == item), None) or walk(section["sections"])
            if found is not None:
                return found
        return None

    return next(found for menu in c.get("/menu").json()["menus"] if (found := walk(menu["sections"])) is not None)


# --- back by itself ------------------------------------------------------------------------------------------


def test_a_dish_marked_for_tonight_is_back_by_itself_when_the_night_is_over():
    c, _, clock = client()
    assert (offer(c, ROLL)["status"], offer(c, ROLL)["until"]) == ("available", None)
    (row,) = mark(c, ROLL, until="tonight")
    assert (row["target_id"], row["name"], row["status"], row["by"]) == (ROLL, "California roll", "sold_out", "Amy")
    assert datetime.fromisoformat(row["until"]) == NIGHT_OVER
    assert offer(c, ROLL)["status"] == "sold_out"
    assert datetime.fromisoformat(offer(c, ROLL)["until"]) == NIGHT_OVER
    assert said(add(c, "o1", "L1", 1)) == ["California roll is sold out"]

    clock.at = NIGHT_OVER - timedelta(minutes=1)
    assert offer(c, ROLL)["status"] == "sold_out"  # a bar still open at a quarter to four
    clock.at = NIGHT_OVER
    assert (offer(c, ROLL)["status"], offer(c, ROLL)["until"]) == ("available", None)
    assert c.get("/menu/86").json() == {"items": []}
    assert add(c, "o1", "L2", 2)["refused"] == []


def test_when_it_is_back_is_text_wherever_the_menu_says_it():
    _, service, _ = client()
    service.set_availability("GTC:quart", "sold_out", tonight=True, also=["rice:brown"])
    for answer in (service.menus(), service.item("GTC"), service.word_choices(), service.eighty_sixed()):
        assert '"until": "2026-10-29T04:00:00-04:00"' in json.dumps(answer)


def test_a_dish_marked_as_before_stays_off_until_somebody_brings_it_back():
    c, _, clock = client()
    (row,) = mark(c, ROLL)
    assert row["until"] is None and offer(c, ROLL)["until"] is None
    clock.at += timedelta(days=30)
    assert offer(c, ROLL)["status"] == "sold_out" and len(c.get("/menu/86").json()["items"]) == 1
    assert mark(c, ROLL, "available") == [] and offer(c, ROLL)["status"] == "available"


def test_marked_after_midnight_it_is_back_the_same_morning():
    c, _, _ = client(at=datetime(2026, 10, 29, 5, 0, tzinfo=UTC))  # 1 AM: still last night's service
    (row,) = mark(c, ROLL, until="tonight")
    assert datetime.fromisoformat(row["until"]) == NIGHT_OVER


def test_for_tonight_becomes_for_good_and_the_other_way_round():
    c, _, clock = client()
    mark(c, ROLL, until="tonight")
    assert mark(c, ROLL)[0]["until"] is None  # the delivery will not come tomorrow either
    assert mark(c, ROLL, until="tonight")[0]["until"] is not None
    clock.at = NIGHT_OVER
    assert c.get("/menu/86").json() == {"items": []}


def test_a_number_left_says_when_it_clears_and_a_dish_marked_out_has_no_number():
    c, service, _ = client()
    (row,) = mark(c, ROLL, "available", remaining=3)
    assert (row["status"], row["left"]) == ("available", 3) and datetime.fromisoformat(row["until"]) == NIGHT_OVER
    assert datetime.fromisoformat(offer(c, ROLL)["until"]) == NIGHT_OVER
    (row,) = mark(c, ROLL, until="tonight")  # the last three fell on the floor
    assert row["status"] == "sold_out" and "left" not in row and offer(c, ROLL)["left"] is None
    assert mark(c, ROLL, remaining=3, code=422) == {"error": "bad_count", "id": ROLL}  # one or the other
    out = service.engine.availability_for(ROLL, "sold_out", remaining=3)
    assert out is not None and out.remaining is None  # and nothing is left to count, whoever asks the engine


def test_the_screens_are_told_when_the_night_is_over():
    """A screen that is never switched off keeps what it read of a dish until it hears that the menu changed.
    Nobody writes anything at 4 AM, so it is the clock that says so: once for all that ended, a number left too."""
    c, service, clock = client()
    told: list[datetime] = []
    service.on_change = lambda: told.append(clock.at)
    mark(c, ROLL, until="tonight")
    mark(c, "rice:brown", until="tonight")
    mark(c, "GTC:quart", "available", remaining=3)
    mark(c, "TSINGTAO:bottle")  # until somebody brings it back: no night ends that
    assert told == [EVENING] * 4
    clock.at = NIGHT_OVER - timedelta(seconds=1)
    service.refresh()
    assert len(told) == 4
    clock.at = NIGHT_OVER + timedelta(seconds=1)  # (a look is once a second, and seldom on the stroke of four)
    service.refresh()
    service.refresh()
    assert told[4:] == [clock.at]
    clock.at += timedelta(days=1)
    service.refresh()
    assert len(told) == 5


def test_a_hub_with_a_database_tells_it_too_between_its_looks_at_the_database():
    clock = Clock(EVENING)
    _, kept, told = hub()
    service = MenuService(store=kept, now=clock)
    service.on_change = lambda: told.append(1)
    service.set_availability("GTC:quart", "sold_out", tonight=True)
    service.refresh(force=True)
    assert told == [1]
    clock.at = NIGHT_OVER
    service.refresh()  # (the database was looked at a moment ago, and is not asked again)
    assert told == [1, 1]
    clock.at += timedelta(seconds=1)
    service.refresh()  # told on the stroke of four, they are not told again a second later
    assert told == [1, 1]


@pytest.mark.parametrize("body", [{"until": "tomorrow"}, {"until": "2027-01-03"}, {"until": ""}, {"until": 4}])
def test_it_is_for_tonight_or_until_it_is_brought_back(body):
    c, _, _ = client()
    asked = {"target_id": ROLL, "status": "sold_out", "by": "Amy", **body}
    assert c.post("/menu/86", json=asked).status_code == 422
    assert c.get("/menu/86").json() == {"items": []}


def test_a_dish_on_sale_is_not_on_sale_for_tonight_only():
    """`until` goes with sold out. Said with `available` it says nothing: the dish is on sale."""
    c, _, clock = client()
    mark(c, ROLL)
    assert mark(c, ROLL, "available", until="tonight") == []
    clock.at = NIGHT_OVER
    assert offer(c, ROLL)["status"] == "available"


# --- a choice ------------------------------------------------------------------------------------------------


def test_the_menu_lists_every_choice_that_is_only_a_word_with_its_group():
    c, service, _ = client("gloriafood")
    listed = c.get("/menu").json()["choices"]
    assert choices(c)[BROWN] == {
        "option_id": BROWN,
        "name": "Brown Rice",
        "group": "Rice",
        "status": "available",
        "until": None,
    }
    rices = [(row["group"], row["name"]) for row in listed if row["name"].casefold() == "brown rice"]
    assert sorted(rices) == [("Lunch Rice", "Brown Rice"), ("Rice", "Brown Rice"), ("Sushi options", "Brown rice")]
    # a choice that is a dish is left to the dish's own tile
    dishes = {o.id for o in service.defs.options.values() if o.linked_variant}
    assert dishes and not dishes & {row["option_id"] for row in listed}
    # group after group, in the menu's order
    groups = [row["group"] for row in listed]
    assert [g for n, g in enumerate(groups) if n == 0 or groups[n - 1] != g] == list(dict.fromkeys(groups))
    assert groups.index("Rice") < groups.index("Sauces") < groups.index("Sushi options")


def test_the_choices_are_called_what_they_are_in_the_language_asked_for():
    c, _, _ = client("gloriafood")
    in_chinese = c.get("/menu", params={"locale": "zh"}).json()["choices"]
    hot = next(row for row in in_chinese if row["option_id"] == "temperature:hot")
    assert (hot["name"], hot["group"]) == ("热", "温度")
    assert (choices(c)["temperature:hot"]["name"], choices(c)["temperature:hot"]["group"]) == ("Hot", "Temperature")


def test_a_choice_nobody_can_pick_is_not_listed():
    from dataclasses import replace

    c, service, _ = client()
    assert {"rice:white", "rice:brown", "rice:none"} <= set(choices(c))
    defs = service.defs
    defs.options["rice:none"] = replace(defs.options["rice:none"], active=False)
    defs.attachments[:] = [a for a in defs.attachments if a.group != "addons"]
    service._changed()
    assert "rice:none" not in choices(c)  # taken off the menu
    assert not [o for o in choices(c) if o.startswith("addons:")]  # a group no dish asks
    defs.options["rice:brown"] = replace(defs.options["rice:brown"], child_groups=("addons",))
    service._changed()
    assert [o for o in choices(c) if o.startswith("addons:")]  # asked of whoever has the brown rice


def test_a_choice_marked_for_tonight_is_off_where_it_is_picked_and_back_by_itself():
    c, _, clock = client()
    brown = {**QUART, "selections": [{"group_id": "rice", "option_id": "rice:brown"}]}
    (row,) = mark(c, "rice:brown", until="tonight")
    assert (row["name"], row["groups"], row["also"]) == ("Brown rice", ["Choice of rice"], [])
    assert option(c, "GTC", "rice:brown")["status"] == "sold_out"
    assert choices(c)["rice:brown"]["status"] == "sold_out"
    assert datetime.fromisoformat(choices(c)["rice:brown"]["until"]) == NIGHT_OVER
    assert said(add(c, "o1", "L1", 1, brown)) == ["Brown rice is sold out"]
    assert add(c, "o1", "L2", 2, QUART)["refused"] == []  # with the white rice it comes with

    clock.at = NIGHT_OVER
    assert option(c, "GTC", "rice:brown")["status"] == "available"
    assert choices(c)["rice:brown"] == {**choices(c)["rice:brown"], "status": "available", "until": None}
    assert add(c, "o1", "L3", 3, brown)["refused"] == []


def test_a_choice_that_is_a_dish_is_out_when_the_dish_is_and_when_it_is_itself():
    """The egg roll beside a combination plate: out with the egg rolls themselves, and off the plate alone
    (by a program of ours or the web: a screen marks the dish) with the egg rolls still on sale."""
    c, _, _ = client()
    roll, beside = "EGGROLL:regular", "side_slot:eggroll"
    (row,) = mark(c, roll, until="tonight")
    assert "groups" not in row and option(c, "C5", beside)["status"] == "sold_out"
    mark(c, roll, "available")
    (row,) = mark(c, beside, until="tonight")
    assert row["groups"] and option(c, "C5", beside)["status"] == "sold_out"
    assert offer(c, roll)["status"] == "available"


def test_the_same_rice_is_marked_everywhere_in_one_go_and_is_one_row_of_the_board():
    c, service, _ = client("gloriafood")
    told: list[int] = []
    service.on_change = lambda: told.append(1)
    (row,) = mark(c, BROWN, until="tonight", also=[LUNCH_BROWN, SUSHI_BROWN])
    assert told == [1]  # the screens read the menu again once, not three times
    assert {row["target_id"], *row["also"]} == {BROWN, LUNCH_BROWN, SUSHI_BROWN}
    assert row["name"] == "Brown Rice" and sorted(row["groups"]) == ["Lunch Rice", "Rice", "Sushi options"]
    assert {i for i, r in choices(c).items() if r["status"] == "sold_out"} == {BROWN, LUNCH_BROWN, SUSHI_BROWN}
    assert mark(c, row["target_id"], "available", also=row["also"]) == [] and told == [1, 1]
    assert all(r["status"] == "available" for r in choices(c).values())


def test_what_was_not_marked_the_same_is_a_row_of_its_own():
    c, _, _ = client("gloriafood")
    mark(c, BROWN, until="tonight", also=[LUNCH_BROWN])
    rows = mark(c, SUSHI_BROWN)  # the sushi bar has none this week
    assert [(r["groups"], r["until"] is None) for r in rows] == [
        (["Lunch Rice", "Rice"], False),
        (["Sushi options"], True),
    ]
    # two things of one name are told apart by where they stand, whoever reads the list
    rows = mark(c, JUICE, until="tonight")
    assert [r["groups"] for r in rows if r["name"] == "Pineapple"] == [["Juice"]]
    assert choices(c)[FRUIT]["status"] == "available"


def test_what_two_people_marked_is_a_row_of_each():
    c, _, _ = client("gloriafood")
    mark(c, BROWN)
    rows = mark(c, LUNCH_BROWN, by="Ben")
    assert [(r["groups"], r["by"]) for r in rows] == [(["Lunch Rice"], "Ben"), (["Rice"], "Amy")]


def test_all_the_sizes_of_a_dish_are_marked_in_one_go():
    c, _, _ = client()
    rows = mark(c, "GTC:quart", until="tonight", also=["GTC:pint"])
    assert {r["target_id"] for r in rows} == {"GTC:quart", "GTC:pint"} and all(r["until"] for r in rows)
    assert all("also" not in r and "groups" not in r for r in rows)  # a dish stands on its tile


def test_one_that_is_not_on_the_menu_leaves_all_of_them_as_they_were():
    c, service, _ = client()
    told: list[int] = []
    service.on_change = lambda: told.append(1)
    gone = {"error": "unknown_id", "id": "GTC:bucket", "message": "That is not on the menu any more."}
    assert mark(c, "GTC:quart", also=["GTC:pint", "GTC:bucket"], code=404) == gone
    assert mark(c, "GTC:bucket", also=["GTC:pint"], code=404) == gone
    assert c.get("/menu/86").json() == {"items": []} and told == []


def test_a_number_is_for_one_size():
    c, _, _ = client()
    refused = mark(c, "GTC:quart", "available", remaining=5, also=["GTC:pint"], code=422)
    assert refused == {"error": "bad_count", "id": "GTC:quart"} and c.get("/menu/86").json() == {"items": []}


def test_one_the_database_would_not_take_leaves_this_hub_s_board_as_it_was():
    service, kept, told = hub()

    class Standby(Kept):
        def set_availabilities(self, states: dict[str, Availability | None]) -> None:
            raise OSError("the database went away")

    kept.__class__ = Standby
    with pytest.raises(OSError):
        service.set_availability("GTC:quart", "sold_out", tonight=True, also=["GTC:pint"])
    assert service.eighty_sixed() == [] and told == []


# --- a dish that comes with something the kitchen is out of -----------------------------------------------------


def test_a_dish_whose_rice_is_out_asks_for_another_instead_of_going_with_none():
    c, _, _ = client("gloriafood")
    defs = load_restaurant_menu()[0]
    dish = next(
        i.code for i in defs.items.values() if [g.code for g, _ in defs.attachments_for(i.code)][:1] == ["rice_929524"]
    )
    size = next(v.id for v in defs.variants_of(dish))
    asked = tile(c, dish)["needs_choice"]
    mark(c, WHITE, until="tonight")
    assert tile(c, dish)["needs_choice"] is True and not asked  # one tap rang it, with white rice
    assert said(add(c, "o1", "L1", 1, {"variant_id": size})) == ["White Rice is sold out"]
    brown = {"variant_id": size, "selections": [{"group_id": "rice_929524", "option_id": BROWN}]}
    assert add(c, "o1", "L2", 2, brown)["refused"] == []
    mark(c, WHITE, "available")
    assert tile(c, dish)["needs_choice"] is False


def test_a_dish_goes_without_what_it_only_comes_with():
    """The sample menu's rolls come inside out unless another style is asked for, and need not be: a roll is
    sold all the same when that is marked, and its check does not say it."""
    c, _, _ = client()
    add(c, "o1", "L1", 1)
    mark(c, "roll_style:inside_out", until="tonight")
    assert add(c, "o1", "L2", 2)["refused"] == []
    lines = c.get("/orders/o1").json()["lines"]
    assert [m["option_id"] for m in lines["L1"]["priced"]["modifiers"]] == ["roll_style:inside_out"]
    assert lines["L2"]["priced"]["modifiers"] == []
    # asked for by name it is refused, as any choice that is out
    asked = {"variant_id": ROLL, "selections": [{"group_id": "roll_style", "option_id": "roll_style:inside_out"}]}
    assert said(add(c, "o1", "L3", 3, asked)) == ["Inside out is sold out"]


def test_no_onions_is_said_also_when_there_are_none():
    c, _, _ = client("gloriafood")
    defs = load_restaurant_menu()[0]
    onion = next(
        o.id
        for o in defs.options.values()
        if o.group == "ingredients" and defs.localizer.text(o.names, "en") == "Onion"
    )
    dish = next(
        i.code for i in defs.items.values() if "ingredients" in [g.code for g, _ in defs.attachments_for(i.code)]
    )
    size = next(v.id for v in defs.variants_of(dish))
    mark(c, onion, until="tonight")

    def rung(line: str, at: int, **words: Any) -> dict[str, Any]:
        picked = [{"group_id": "ingredients", "option_id": onion, **words}]
        return add(c, "o1", line, at, {"variant_id": size, "selections": picked})

    assert rung("L1", 1, prefix="no")["refused"] == []
    assert said(rung("L2", 2)) == ["Onion is sold out"] == said(rung("L3", 3, prefix="extra"))


# --- what it is called --------------------------------------------------------------------------------------------


def test_a_refused_dish_is_called_by_its_name_and_its_size():
    c, service, _ = client()
    mark(c, "GTC:quart")
    assert said(add(c, "o1", "L1", 1, QUART)) == ["General Tso's Chicken (Quart) is sold out"]
    mark(c, "TSINGTAO:bottle")
    assert said(add(c, "o1", "L2", 2, {"variant_id": "TSINGTAO:bottle"})) == ["Tsingtao is sold out"]
    service.engine.set_availability("TSINGTAO:bottle", "hidden")
    assert said(add(c, "o1", "L3", 3, {"variant_id": "TSINGTAO:bottle"})) == ["Tsingtao is sold out"]
    shown = c.post("/menu/price", json=QUART).json()["problems"]
    assert [p["message"] for p in shown] == ["General Tso's Chicken (Quart) is sold out"]


# --- kept in the database -------------------------------------------------------------------------------------------


@pytest.mark.skipif(not os.environ.get("POS_TEST_DATABASE_URL"), reason="needs PostgreSQL")
def test_the_database_keeps_all_of_them_or_none_and_when_they_end():
    import psycopg

    from pos.menu.store import MenuStore

    from .test_store import DSN, TABLES

    with psycopg.connect(DSN) as conn:
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")
    store = MenuStore(DSN)
    try:
        clock = Clock(EVENING)
        one = MenuService(load_definitions("restaurant"), store=store, now=clock)
        one.set_availability("rice:brown", "sold_out", by="Amy", tonight=True, also=["GTC:quart"])
        other = MenuService(store=store, now=clock)  # the location's other hub, or this one started again
        assert {r["target_id"]: datetime.fromisoformat(r["until"]) for r in other.eighty_sixed()} == {
            "rice:brown": NIGHT_OVER,
            "GTC:quart": NIGHT_OVER,
        }
        out = Availability("GTC:pint", "sold_out", None, None, "Amy", EVENING)
        with pytest.raises(ValueError):
            store.set_availabilities({"GTC:pint": out, "GTC:quart": None, "NOPE:x": out})
        assert set(store.availability()) == {"rice:brown", "GTC:quart"}  # not the pint, and the quart is still out
        clock.at = NIGHT_OVER
        assert other.eighty_sixed() == []
        other.set_availability("rice:brown", "available", also=["GTC:quart"])
        assert store.availability() == {}
    finally:
        store.close()


def test_the_change_of_a_dish_on_a_check_says_what_is_out():
    """A dish changed on its check to one with a choice that is out stays as it was, and the screen is told
    which choice, by its name."""
    c, _, _ = client()
    brown = {**QUART, "selections": [{"group_id": "rice", "option_id": "rice:brown"}]}
    add(c, "o1", "L1", 1, QUART)
    mark(c, "rice:brown", until="tonight")
    answer = send(
        c,
        "o1",
        payload("o1", "V1", "void_line", 2, line_id="L1", reason="changed"),
        payload("o1", "A2", "add_line", 2, line_id="L2", item="?", qty=1, request=brown, replaces="L1"),
    )
    assert said(answer) == ["Brown rice is sold out", "That dish stays on the check as it was."]
    lines = c.get("/orders/o1").json()["lines"]
    assert list(lines) == ["L1"] and lines["L1"]["status"] != "voided"
