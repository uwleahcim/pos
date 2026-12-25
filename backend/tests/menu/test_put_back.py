"""Putting the old prices of a save back (docs/price-changes.md, "Put the old prices back"): the rules
(`pos.menu.put_back`), what the list says of each line, and the call.

The list is made from the log a hub's database keeps of every save. The rules are tried on made-up rows; the
call on a hub whose log is made up (`tests/menu/test_price_changes_api.py`), and at the foot of the file on
a database, after real saves.
"""

from __future__ import annotations

import threading
from datetime import date, timedelta
from decimal import Decimal as D
from typing import Any

import pytest

from pos.menu import ahead, price_changes, put_back
from pos.menu.defs import Option, ReadOnlyError, StaleMenu
from pos.menu.service import MenuService

from ..conftest import office, server
from .test_price_changes import EVENING, MORNING, NOON, menu, option, reprice, size
from .test_price_changes_api import LATER, RAISE
from .test_price_changes_api import Hub as LogHub
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    QUART,
    ROLL,
    TEA,
    Hub,
    needs_database,
    refusal,
    rows,
    stored,  # noqa: F401  (a fixture)
)
from .test_prices_ahead_last_day import (
    EVE_DAWN,
    NEW_YEARS_EVE,
    SECOND_DAWN,
    held_for_the_holiday,
)

WINGS = size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95")
"""A row of the log whose price the menu of these tests still has: the wings went from 9.95 to 10.95."""

NOTHING = "There is nothing to put back: the menu has none of these prices as that change left them."

# --- the rule: which rows are a save's ------------------------------------------------------------------------------


def test_a_save_is_the_rows_of_one_moment_named_by_the_largest_number_among_them():
    log = [*RAISE, *LATER]
    assert put_back.of_save(log, 17) == RAISE
    assert put_back.of_save(list(reversed(log)), 17) == list(reversed(RAISE))
    assert put_back.of_save(log, 21) == LATER


@pytest.mark.parametrize("number", [16, 18, 0, 999])
def test_a_number_that_names_no_save_has_no_rows(number: int):
    # (16 is a row of the morning's save, and not what the list calls it)
    assert put_back.of_save([*RAISE, *LATER], number) == []


# --- the rule: how the menu stands to one price --------------------------------------------------------------------


def test_a_price_the_menu_still_has_goes_back_to_what_it_was():
    assert put_back.stands(WINGS, menu()) == ("WINGS:6pc", D("10.95"), D("9.95"))
    assert put_back.line(WINGS, menu()) == {"id": "WINGS:6pc", "has": "10.95", "back": "9.95"}


def test_a_price_that_was_changed_again_since_stays_and_says_what_the_menu_has():
    again = size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.45")  # the menu has 10.95, not 10.45
    assert put_back.stands(again, menu()) == ("WINGS:6pc", D("10.95"), None)
    assert put_back.line(again, menu()) == {"id": "WINGS:6pc", "has": "10.95", "back": None}


def test_a_price_that_is_back_already_stays():
    back = size(12, MORNING, "WINGS", "6pc", "6 pieces", "10.95", "12.95")  # the menu has what it was
    assert put_back.stands(back, menu()) == ("WINGS:6pc", D("10.95"), None)


@pytest.mark.parametrize(
    "row",
    [
        size(31, NOON, None, "half", "Half", "21.95", "23.95"),  # its dish is gone
        size(31, NOON, "WINGS", "24pc", "24 pieces", "30", "33"),  # its size is gone
        size(31, NOON, "DUCK", "half", "Half", "21.95", "23.95"),  # the log names a dish the menu has not
        option(32, NOON, None, "tofu", "Add tofu", "2", "3"),  # its group is gone
        option(32, NOON, "addons", "tofu", "Add tofu", "2", "3"),  # the option is gone
    ],
)
def test_what_is_gone_from_the_menu_has_no_price_to_go_back(row: dict[str, Any]):
    assert put_back.stands(row, menu()) == (None, None, None)
    assert put_back.line(row, menu()) == {"id": None, "has": None, "back": None}


def test_what_an_option_adds_goes_back_like_the_price_of_a_size():
    shrimp = option(16, MORNING, "addons", "shrimp", "Extra shrimp", "3", "3.5")
    assert put_back.line(shrimp, menu()) == {"id": "addons:shrimp", "has": "3.50", "back": "3.00"}
    # (the way it was priced in that save is the way it is priced now)
    assert put_back.line({**shrimp, "mode": "delta"}, menu()) == {"id": "addons:shrimp", "has": "3.50", "back": "3.00"}


def test_an_option_that_is_free_now_or_priced_another_way_has_no_price_to_go_back():
    shrimp = option(16, MORNING, "addons", "shrimp", "Extra shrimp", "3", "3.5")
    free = menu().add(Option("addons:shrimp", "addons", "shrimp", {"en": "Extra shrimp"}, price=D("3.50")))
    free.options["addons:shrimp"] = Option(
        "addons:shrimp", "addons", "shrimp", {"en": "Extra shrimp"}, price=D("3.50"), price_mode="free"
    )
    assert put_back.stands(shrimp, free) == (None, None, None)
    # it added 3.50 to the price in that save, and sets the price to 3.50 now: not one price before and after
    assert put_back.stands({**shrimp, "mode": "absolute"}, menu()) == (None, None, None)


@pytest.mark.parametrize("was", ["-1", "9.955", "100000"])
def test_what_it_was_goes_back_only_where_it_is_a_price_a_box_takes(was: str):
    odd = size(12, MORNING, "WINGS", "6pc", "6 pieces", was, "10.95")
    assert put_back.stands(odd, menu()) == ("WINGS:6pc", D("10.95"), None)


def test_a_price_the_log_wrote_without_cents_goes_back_to_the_cent():
    whole = size(12, MORNING, "WINGS", "6pc", "6 pieces", "9", "10.95")
    assert put_back.line(whole, menu())["back"] == "9.00"
    assert put_back.would([whole], menu()) == {("size", "WINGS:6pc"): D("9.00")}


def test_only_the_lines_that_go_back_are_what_a_put_back_would_do():
    again = size(13, MORNING, "WINGS", "12pc", "12 pieces", "17.95", "18.95")  # the menu has 19.75
    gone = size(14, MORNING, None, "half", "Half", "21.95", "23.95")
    shrimp = option(16, MORNING, "addons", "shrimp", "Extra shrimp", "3", "3.5")
    assert put_back.would([WINGS, again, gone, shrimp], menu()) == {
        ("size", "WINGS:6pc"): D("9.95"),
        ("option", "addons:shrimp"): D("3.00"),
    }
    assert put_back.would([again, gone], menu()) == {}


# --- the rule: what a press is held to ------------------------------------------------------------------------------


def shown(*prices: tuple[str, str, str]) -> list[dict[str, str]]:
    return [{"kind": kind, "id": key, "price": price} for kind, key, price in prices]


THE_MORNING = shown(
    ("size", "EGGROLL:regular", "4.95"),
    ("size", "WINGS:6pc", "9.95"),
    ("size", "WINGS:12pc", "17.95"),
    ("size", "GTC:quart", "24.95"),
    ("size", "TSINGTAO:bottle", "7.50"),
    ("option", "addons:shrimp", "3.00"),
    ("option", "rice:fried", "2.00"),
)
"""What a page shows would go back of the morning's save: its seven prices, each as it was before."""


def test_what_was_shown_is_what_goes_on_the_menu():
    went = put_back.held(RAISE, menu(), THE_MORNING, None)
    assert sorted(went, key=str) == sorted(THE_MORNING, key=str)
    after = ahead.applied(menu(), went)
    assert after.variants["WINGS:6pc"].base_price == D("9.95") and after.options["rice:fried"].price == D("2.00")
    assert after.variants["CRAB:regular"] == menu().variants["CRAB:regular"]  # and nothing else is another


def test_the_order_of_what_was_shown_does_not_matter():
    assert len(put_back.held(RAISE, menu(), list(reversed(THE_MORNING)), None)) == 7


@pytest.mark.parametrize(
    "saw",
    [
        THE_MORNING[:-1],  # a line less than would go back
        [*THE_MORNING, {"kind": "size", "id": "CRAB:regular", "price": "8.25"}],  # a line more
        [{**THE_MORNING[0], "price": "4.94"}, *THE_MORNING[1:]],  # a cent off
        [{**THE_MORNING[0], "kind": "option"}, *THE_MORNING[1:]],  # a size said as an option
        [],
    ],
)
def test_nothing_goes_back_that_was_not_shown_to_the_cent_and_to_the_last_line(saw: list[dict[str, str]]):
    with pytest.raises(ahead.NotAsShown):
        put_back.held(RAISE, menu(), saw, None)


def test_with_no_price_to_go_back_nothing_is_put_back_and_the_words_say_so():
    again = size(13, MORNING, "WINGS", "12pc", "12 pieces", "17.95", "18.95")
    with pytest.raises(ahead.Refused) as said:
        put_back.held([again], menu(), [], None)
    assert (said.value.code, said.value.message) == ("nothing_new", NOTHING)
    # (and not where something was shown for it either: there is still nothing to put back)
    with pytest.raises(ahead.Refused) as said:
        put_back.held([again], menu(), shown(("size", "WINGS:12pc", "17.95")), None)
    assert said.value.code == "nothing_new"


def test_the_start_of_a_stretch_whose_end_waits_is_not_put_back_and_the_words_say_where_it_is_ended():
    with pytest.raises(ahead.Refused) as said:
        put_back.held(RAISE, menu(), THE_MORNING, date(2027, 1, 2), date(2026, 12, 31))
    assert said.value.code == "ends_by_itself"
    assert said.value.message == (
        "These prices end by themselves: the prices from before come back on January 2, 2027. "
        'To have them back now, press End now under "Prices come back" on "Start on a day".'
    )
    with pytest.raises(ahead.Refused) as said:
        put_back.held(RAISE, menu(), THE_MORNING, date(2027, 1, 2), date(2027, 1, 1))
    assert "come back on January 2. To" in said.value.message  # the year is said where it is another


@pytest.mark.parametrize("saw", [None, "all", [{"kind": "dish", "id": "WINGS", "price": "1"}], [{"kind": "size"}]])
def test_what_cannot_be_read_was_not_shown(saw: object):
    with pytest.raises(ahead.Refused) as said:
        put_back.held(RAISE, menu(), saw, None)
    assert said.value.code == "bad_price"
    with pytest.raises(ahead.Refused) as said:  # (said before anything else is)
        put_back.held(RAISE, menu(), saw, date(2027, 1, 2))
    assert said.value.code == "bad_price"


# --- the list: what each line says --------------------------------------------------------------------------------


def test_the_list_says_of_each_line_how_the_menu_stands_to_it_where_it_is_asked_to():
    defs = menu()
    (plain,) = price_changes.saves([WINGS], defs)
    assert plain["sizes"] == [
        {"category": "Appetizers", "dish": "Chicken Wings", "size": "6 pieces", "was": "9.95", "now": "10.95"}
    ]
    assert "ends" not in plain  # the lists of the prices that wait are made of these too, and say none of it
    (asked,) = price_changes.saves([WINGS], defs, ends={}, stands=lambda row: put_back.line(row, defs))
    assert asked["sizes"] == [{**plain["sizes"][0], "id": "WINGS:6pc", "has": "10.95", "back": "9.95"}]
    assert asked["ends"] is None
    (ending,) = price_changes.saves([WINGS], defs, ends={12: date(2027, 1, 2)})
    assert ending["ends"] == "2027-01-02"


# --- the call, at a hub whose log is made up -----------------------------------------------------------------------


def read(h: Any) -> dict[str, Any]:
    answer = h.c.get("/admin/menu/price-changes", headers=h.manager)
    assert answer.status_code == 200, answer.text
    return answer.json()


def going_back(save: dict[str, Any]) -> list[dict[str, str]]:
    """What a page shows would go back of a save: its lines that say `back`, as the call takes them."""
    sizes = [("size", line) for line in save["sizes"]]
    options = [("option", line) for line in save["options"]]
    return [
        {"kind": kind, "id": line["id"], "price": line["back"]}
        for kind, line in [*sizes, *options]
        if line["back"] is not None
    ]


def put(h: Any, save: int, saw: object, revision: object, headers: Any = None) -> Any:
    body = {"revision": revision, "prices": saw}
    return h.c.post(f"/admin/menu/price-changes/{save}/back", json=body, headers=headers or h.manager)


def test_the_read_says_the_menus_revision_and_what_each_line_would_go_back_to():
    h = LogHub()
    answer = read(h)
    later, morning = answer["saves"]
    assert answer["revision"] == h.menu.revision == 0
    assert going_back(morning) == THE_MORNING
    assert morning["ends"] is None and later["ends"] is None
    # the later save says the roll went to 5.50, and the menu has 5.45: it stays
    assert going_back(later) == [] and later["sizes"][0]["has"] == "5.45"


def test_the_old_prices_of_a_save_go_back_as_one_save_by_whoever_pressed():
    h = LogHub()
    before = read(h)
    morning = before["saves"][1]
    answer = put(h, morning["save"], going_back(morning), before["revision"])
    assert answer.status_code == 200, answer.text
    done = answer.json()
    assert (done["put_back"], done["prices"], done["revision"]) == (17, 7, 1)
    assert h.menu.defs.variants["WINGS:6pc"].base_price == D("9.95")
    assert h.menu.defs.options["addons:shrimp"].price == D("3.00")
    newest = done["saves"][0]
    assert (newest["by"], newest["up"], newest["down"]) == ("Mike", 1, 6)  # the beer had gone down, and is up again
    assert [(line["dish"], line["was"], line["now"]) for line in newest["sizes"]][:2] == [
        ("Egg Roll (2)", "5.45", "4.95"),
        ("Chicken Wings", "10.95", "9.95"),
    ]
    assert done["saves"] == read(h)["saves"]
    # the morning's save is still listed, and none of its prices is as it left them any more
    again = next(save for save in done["saves"] if save["save"] == 17)
    assert going_back(again) == [] and again["sizes"][1]["has"] == "9.95"


def test_putting_back_twice_puts_back_once():
    h = LogHub()
    before = read(h)
    morning = before["saves"][1]
    assert put(h, 17, going_back(morning), 0).status_code == 200
    second = put(h, 17, going_back(morning), 0)  # the same press again, from a page that was not read again
    assert refusal(second)[:2] == (409, "stale") and second.json()["detail"]["revision"] == 1
    third = put(h, 17, [], 1)
    assert refusal(third) == (422, "nothing_new", NOTHING)
    assert h.menu.revision == 1 and len(read(h)["saves"]) == 3


def test_a_put_back_can_itself_be_put_back():
    h = LogHub()
    morning = read(h)["saves"][1]
    done = put(h, 17, going_back(morning), 0).json()
    undo = done["saves"][0]
    assert len(going_back(undo)) == 7
    assert put(h, undo["save"], going_back(undo), done["revision"]).status_code == 200
    assert h.menu.defs.variants["WINGS:6pc"].base_price == D("10.95")


def test_what_is_not_as_the_page_showed_changes_nothing():
    h = LogHub()
    morning = read(h)["saves"][1]
    for saw in (going_back(morning)[1:], [], [{**going_back(morning)[0], "price": "4.00"}, *going_back(morning)[1:]]):
        answer = put(h, 17, saw, 0)
        assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": 0}})
    stale = put(h, 17, going_back(morning), 5)  # a revision the menu is not at
    assert (stale.status_code, stale.json()) == (409, {"detail": {"error": "stale", "revision": 0}})
    assert h.menu.defs.variants["WINGS:6pc"].base_price == D("10.95") and len(read(h)["saves"]) == 2


def test_a_save_that_is_not_in_the_list_and_a_hub_with_no_log_put_nothing_back():
    h = LogHub()
    assert refusal(put(h, 16, THE_MORNING, 0)) == (404, "no_such_save", "That save is not in the list any more.")
    assert refusal(put(h, 404, [], 0))[:2] == (404, "no_such_save")
    h.menu.store = None  # a hub that keeps its menu in no database logs no save
    assert refusal(put(h, 17, THE_MORNING, h.menu.revision))[:2] == (404, "no_such_save")


def test_the_start_of_a_stretch_whose_end_waits_is_answered_as_one_that_ends_by_itself():
    h = LogHub()
    h.log.ends[17] = date(2027, 1, 2)
    assert [one["ends"] for one in read(h)["saves"]] == [None, "2027-01-02"]  # that save, and no other
    status, word, words = refusal(put(h, 17, THE_MORNING, 0))
    assert (status, word) == (409, "ends_by_itself") and words.startswith("These prices end by themselves")
    assert h.menu.defs.variants["WINGS:6pc"].base_price == D("10.95")


def test_a_body_without_the_revision_or_the_prices_is_refused_and_changes_nothing():
    h = LogHub()
    for body in ({}, {"revision": 0}, {"prices": THE_MORNING}, {"revision": "x", "prices": THE_MORNING}):
        answer = h.c.post("/admin/menu/price-changes/17/back", json=body, headers=h.manager)
        assert answer.status_code == 422, answer.text
    assert refusal(put(h, 17, [{"kind": "dish", "id": "WINGS", "price": "1"}], 0))[:2] == (422, "bad_price")
    assert h.menu.revision == 0


def test_only_whoever_may_change_the_menu_puts_prices_back():
    h = LogHub()
    body = {"revision": 0, "prices": THE_MORNING}
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    for headers in ({}, amy):
        assert h.c.post("/admin/menu/price-changes/17/back", json=body, headers=headers).status_code == 401
    # a host who was handed the reports has a back-office session, and it puts no price back: that is the menu's
    assert h.c.put("/settings/powers", json={"roles": {"reports": ["host"]}}, headers=h.manager).status_code == 200
    holly = office(h.c, pin="3333")
    answer = put(h, 17, THE_MORNING, 0, headers=holly)
    assert (answer.status_code, answer.json()["detail"]) == (
        403,
        {"error": "not_allowed", "role": "host", "power": "menu"},
    )
    assert h.menu.defs.variants["WINGS:6pc"].base_price == D("10.95")
    # handed the menu, the same session puts them back, and the save is hers
    assert h.c.put("/settings/powers", json={"roles": {"menu": ["host"]}}, headers=h.manager).status_code == 200
    done = put(h, 17, THE_MORNING, 0, headers=holly)
    assert done.status_code == 200 and done.json()["saves"][0]["by"] == "Holly"


def test_a_standby_hub_puts_nothing_back_and_says_so(monkeypatch: pytest.MonkeyPatch):
    h = LogHub()

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("the menu's database is a standby")

    monkeypatch.setattr(h.log, "reprice", standby)
    answer = put(h, 17, THE_MORNING, 0)
    assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}})


def test_the_save_is_looked_for_among_as_many_as_can_be_printed():
    h = LogHub()
    put(h, 17, THE_MORNING, 0)
    assert h.log.asked[-2:] == [100, 20]  # the press looks among the last hundred, and the read after it lists twenty


# --- on a database, after real saves ------------------------------------------------------------------------------


def raised(h: Hub, *prices: dict[str, Any], by: str = "Holly (s4)") -> None:
    """One save by `by` that sets these prices (`{kind, id, price}`, as a set of prices keeps them)."""
    reprice(
        h.menu,
        by,
        *(
            ("variant", one["id"], {"base_price": one["price"]})
            if one["kind"] == "size"
            else ("option", one["id"], {"price": one["price"]})
            for one in prices
        ),
    )


def has(h: Hub, *keys: str) -> list[D]:
    """What the hub sells these sizes and options at, as its database has them."""
    h.menu.refresh(force=True)
    defs = h.menu.defs
    return [defs.variants[key].base_price if key in defs.variants else defs.options[key].price for key in keys]


THREE = ("GTC:quart", "rice:brown", "EGGROLL:regular")


@needs_database
def test_on_a_database_a_raise_is_put_back_as_one_save_and_every_screen_is_told(stored: Hub):  # noqa: F811
    h = stored
    before = has(h, *THREE)
    raised(h, QUART, BROWN, ROLL)
    assert has(h, *THREE) == [D("27.45"), D("1.50"), D("3.95")]
    listed = read(h)
    (the_raise,) = listed["saves"]
    assert listed["revision"] == h.menu.revision and (the_raise["by"], the_raise["ends"]) == ("Holly", None)
    assert {line["id"]: line["back"] for line in [*the_raise["sizes"], *the_raise["options"]]} == {
        key: format(was, "f") for key, was in zip(THREE, before, strict=True)
    }
    told = h.told
    answer = put(h, the_raise["save"], going_back(the_raise), listed["revision"])
    assert answer.status_code == 200, answer.text
    done = answer.json()
    assert has(h, *THREE) == before
    assert (done["put_back"], done["prices"]) == (the_raise["save"], 3) and done["revision"] == h.menu.revision
    assert done["revision"] > listed["revision"] and h.told == told + 1
    undo, first = done["saves"]
    assert first["save"] == the_raise["save"] and going_back(first) == []
    assert (undo["by"], undo["up"] + undo["down"], undo["ahead"]) == ("Mike", 3, None)
    assert {(line["was"], line["now"]) for line in undo["sizes"]} == {
        ("27.45", format(before[0], "f")),
        ("3.95", format(before[2], "f")),
    }
    # one save: every row of it was written at one moment, by whoever pressed
    written = rows("SELECT DISTINCT at, actor FROM audit_log WHERE id > %s", listed["revision"])
    assert [row["actor"] for row in written] == ["Mike (s3)"]


@needs_database
def test_on_a_database_a_price_changed_again_since_stays_and_the_rest_goes_back(stored: Hub):  # noqa: F811
    h = stored
    before = has(h, *THREE)
    raised(h, QUART, BROWN, ROLL)
    raised(h, {**QUART, "price": "29.95"}, by="Mike (s3)")  # a later save prices the quart again
    listed = read(h)
    later, the_raise = listed["saves"]
    quart = next(line for line in the_raise["sizes"] if line["id"] == "GTC:quart")
    assert (quart["has"], quart["back"]) == ("29.95", None)
    assert sorted(one["id"] for one in going_back(the_raise)) == ["EGGROLL:regular", "rice:brown"]
    # with the quart among what is shown it is not what would go back: nothing does
    stale = put(
        h, the_raise["save"], [*going_back(the_raise), {**QUART, "price": format(before[0], "f")}], listed["revision"]
    )
    assert refusal(stale)[:2] == (409, "stale") and has(h, *THREE) == [D("29.95"), D("1.50"), D("3.95")]
    done = put(h, the_raise["save"], going_back(the_raise), listed["revision"])
    assert done.status_code == 200 and done.json()["prices"] == 2
    assert has(h, *THREE) == [D("29.95"), before[1], before[2]]  # the quart is as the later save left it


@needs_database
def test_on_a_database_a_menu_saved_since_the_page_was_read_gets_nothing_back(stored: Hub):  # noqa: F811
    h = stored
    before = has(h, *THREE)
    raised(h, QUART, BROWN, ROLL)
    listed = read(h)
    (the_raise,) = listed["saves"]
    raised(h, {"kind": "size", "id": "TEA:pot", "price": "2.25"}, by="Mike (s3)")  # another terminal saves
    stale = put(h, the_raise["save"], going_back(the_raise), listed["revision"])
    assert (stale.status_code, stale.json()) == (409, {"detail": {"error": "stale", "revision": h.menu.revision}})
    assert has(h, *THREE) == [D("27.45"), D("1.50"), D("3.95")]
    # read again, the same press puts the three back: the other save touched none of them
    again = read(h)
    the_raise = again["saves"][1]
    assert put(h, the_raise["save"], going_back(the_raise), again["revision"]).status_code == 200
    assert has(h, *THREE) == before and has(h, "TEA:pot") == [D("2.25")]


@needs_database
def test_on_a_database_a_dish_deleted_since_stays_out_and_the_rest_goes_back(stored: Hub):  # noqa: F811
    from pos.menu import admin

    h = stored
    before = has(h, "GTC:quart", "rice:brown")
    raised(h, QUART, BROWN, TEA)
    h.menu.save(
        admin.apply(h.menu.defs, [{"kind": "item", "op": "delete", "key": "TEA", "cascade": True}]), actor="Mike (s3)"
    )
    listed = read(h)
    (the_raise,) = listed["saves"]
    tea = next(line for line in the_raise["sizes"] if line["dish"] is None)
    assert (tea["id"], tea["has"], tea["back"], tea["now"]) == (None, None, None, "2.00")
    done = put(h, the_raise["save"], going_back(the_raise), listed["revision"])
    assert done.status_code == 200 and done.json()["prices"] == 2
    assert has(h, "GTC:quart", "rice:brown") == before


@needs_database
def test_on_a_database_an_early_start_of_prices_that_stay_is_put_back(stored: Hub):  # noqa: F811
    """What this is for: a raise kept for a day and started early by mistake. Its start is a save like any,
    and is put back like any."""
    h = stored
    before = has(h, "GTC:quart", "rice:brown")
    kept = h.kept(NEW_YEARS_EVE, QUART, BROWN)  # no last day: they stay
    waiting = h.c.get("/admin/menu/prices-ahead", headers=h.manager).json()
    one = waiting["waiting"][0]
    lines = [{"kind": "size", "id": line["id"], "price": line["now"]} for line in one["sizes"]]
    lines += [{"kind": "option", "id": line["id"], "price": line["now"]} for line in one["options"]]
    started = h.c.post(
        f"/admin/menu/prices-ahead/{kept['id']}/start",
        json={"revision": waiting["revision"], "prices": lines},
        headers=h.manager,
    )
    assert started.status_code == 200, started.text
    assert has(h, "GTC:quart", "rice:brown") == [D("27.45"), D("1.50")]
    listed = read(h)
    (start,) = listed["saves"]
    assert start["ahead"] is not None and start["ends"] is None
    assert put(h, start["save"], going_back(start), listed["revision"]).status_code == 200
    assert has(h, "GTC:quart", "rice:brown") == before


@needs_database
def test_on_a_database_the_start_of_a_stretch_is_put_back_only_once_its_end_no_longer_waits(stored: Hub):  # noqa: F811
    h = stored
    before = has(h, "GTC:quart", "rice:brown")
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    listed = read(h)  # (the look starts what is due)
    (start,) = listed["saves"]
    assert has(h, "GTC:quart", "rice:brown") == [D("27.45"), D("1.50")]
    assert start["ends"] == "2027-01-02" and len(going_back(start)) == 2
    status, word, words = refusal(put(h, start["save"], going_back(start), listed["revision"]))
    assert (status, word) == (409, "ends_by_itself")
    assert "come back on January 2, 2027." in words  # the day is in 2026, and said with the other year
    h.at = EVE_DAWN + timedelta(days=1, hours=8)  # noon of January 1: the year is this one now
    listed = read(h)
    (start,) = listed["saves"]
    _, word, words = refusal(put(h, start["save"], going_back(start), listed["revision"]))
    assert word == "ends_by_itself" and "come back on January 2. " in words
    assert has(h, "GTC:quart", "rice:brown") == [D("27.45"), D("1.50")]
    # the prices that come back are taken back: nothing ends the holiday's prices by itself any more
    (end,) = h.waiting()
    assert h.back(end["id"]).status_code == 200
    listed = read(h)
    (start,) = listed["saves"]
    assert start["ends"] is None
    assert put(h, start["save"], going_back(start), listed["revision"]).status_code == 200
    assert has(h, "GTC:quart", "rice:brown") == before


@needs_database
def test_on_a_database_a_stretch_that_ended_by_itself_says_no_day_any_more(stored: Hub):  # noqa: F811
    """Once the prices from before came back on their day, nothing waits: the save that began the stretch
    says no day and is held like any save (its prices are back already, so nothing of it goes back), and
    the save that ended it is one like any too."""
    h = stored
    before = has(h, "GTC:quart", "rice:brown")
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    read(h)  # (the look starts what is due)
    h.at = SECOND_DAWN
    listed = read(h)  # (and this one ends it: the prices from before come back)
    end, start = listed["saves"]
    assert has(h, "GTC:quart", "rice:brown") == before
    store = h.menu.store
    assert store is not None and store.ahead_ends() == {}
    assert (start["ends"], end["ends"]) == (None, None) and going_back(start) == []
    status, word, _ = refusal(put(h, start["save"], [], listed["revision"]))
    assert (status, word) == (422, "nothing_new")
    # the end is a save like any: put back, the holiday's prices are on the menu again, and stay
    assert len(going_back(end)) == 2
    assert put(h, end["save"], going_back(end), listed["revision"]).status_code == 200
    assert has(h, "GTC:quart", "rice:brown") == [D("27.45"), D("1.50")]
    assert h.waiting() == []


@needs_database
def test_on_a_database_the_store_names_the_starts_whose_end_waits_and_no_other(stored: Hub):  # noqa: F811
    h = stored
    store = h.menu.store
    assert store is not None and store.ahead_ends() == {}
    held_for_the_holiday(h)
    h.kept("2027-02-01", ROLL)  # prices that stay, for another day
    assert store.ahead_ends() == {}  # nothing has started
    h.at = EVE_DAWN
    (start,) = read(h)["saves"]
    assert store.ahead_ends() == {start["save"]: date(2027, 1, 2)}
    (end,) = [one for one in h.waiting() if one["day"] == "2027-01-02"]
    assert h.back(end["id"]).status_code == 200
    assert store.ahead_ends() == {}


@needs_database
def test_on_a_database_the_rows_say_how_an_option_was_priced(stored: Hub):  # noqa: F811
    h = stored
    raised(h, QUART, BROWN)
    store = h.menu.store
    assert store is not None
    assert {(row["kind"], row["mode"]) for row in store.price_rows(1)} == {("size", None), ("option", "delta")}


@needs_database
def test_on_a_database_the_revision_is_held_under_the_menus_lock(stored: Hub):  # noqa: F811
    """A save that is being written holds the menu's lock; the press waits for it, and then finds the menu
    moved. Held to the revision before it had the lock, it would put prices on a menu nobody was shown."""
    import psycopg

    h = stored
    raised(h, QUART, BROWN, ROLL)
    listed = read(h)
    (the_raise,) = listed["saves"]
    done = threading.Event()
    out: list[Any] = []
    service: MenuService = h.menu

    def asks() -> None:
        try:
            out.append(
                service.put_back(
                    the_raise["save"], shown=going_back(the_raise), expect=listed["revision"], actor="Mike (s3)"
                )
            )
        except StaleMenu as err:
            out.append(err)
        done.set()

    asking = threading.Thread(target=asks)
    try:
        with psycopg.connect(DSN, autocommit=True) as holder:
            holder.execute("SELECT pg_advisory_lock(7032)")
            asking.start()
            assert not done.wait(0.6)  # it waits for whoever writes the menu
            holder.execute(
                "INSERT INTO audit_log (actor, table_name, row_id, action, before, after)"
                " VALUES ('Holly (s4)', 'item', 'x', 'update', '{}', '{}')"
            )
            holder.execute("SELECT pg_advisory_unlock(7032)")
    finally:
        asking.join(10)
    assert done.is_set() and isinstance(out[0], StaleMenu)
    assert has(h, *THREE) == [D("27.45"), D("1.50"), D("3.95")]


@needs_database
def test_a_database_that_takes_no_writes_puts_nothing_back(stored: Hub):  # noqa: F811
    """A standby answers a write with PostgreSQL's own error: the store says it as the menu's
    (`ReadOnlyError`), the call answers 503 `read_only`, and the screen goes to the hub in charge."""
    from psycopg.rows import dict_row

    from pos import db
    from pos.menu.store import MenuStore

    h = stored
    raised(h, QUART, BROWN, ROLL)
    listed = read(h)
    (the_raise,) = listed["saves"]
    logged = rows("SELECT max(id) AS n FROM audit_log")[0]["n"]
    standby = MenuStore.__new__(MenuStore)  # reads, and is refused every write, as a standby is
    standby._pool = db.pool(f"{DSN}?options=-c%20default_transaction_read_only%3Don", row_factory=dict_row)
    writer = h.menu.store
    try:
        h.menu.store = standby
        answer = put(h, the_raise["save"], going_back(the_raise), listed["revision"])
        assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}})
    finally:
        h.menu.store = writer
        standby.close()
    assert rows("SELECT max(id) AS n FROM audit_log")[0]["n"] == logged
    assert has(h, *THREE) == [D("27.45"), D("1.50"), D("3.95")]


@needs_database
def test_on_a_database_what_the_rules_refuse_is_not_written(stored: Hub):  # noqa: F811
    h = stored
    raised(h, QUART, BROWN, ROLL)
    listed = read(h)
    (the_raise,) = listed["saves"]
    revision = h.menu.revision
    for saw in ([], going_back(the_raise)[:1]):
        assert refusal(put(h, the_raise["save"], saw, listed["revision"]))[:2] == (409, "stale")
    unknown = put(h, the_raise["save"] + 1000, going_back(the_raise), listed["revision"])
    assert refusal(unknown)[:2] == (404, "no_such_save")
    assert h.menu.revision == revision == rows("SELECT max(id) AS n FROM audit_log")[0]["n"]
    assert has(h, *THREE) == [D("27.45"), D("1.50"), D("3.95")]


def test_the_evening_of_these_tests_is_after_their_morning():
    assert EVENING > MORNING  # the later save of the made-up log is the newer of the two
