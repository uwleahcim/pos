"""Adding to prices that wait (docs/prices-ahead.md, "Add to prices that wait"): new prices kept for a day on
which a set already waits may join that set, in place of being kept as a second set for the same day. They
are held to what new prices are held to when they are kept, the set must still have the days the screen
that asks showed, and nothing of the menu changes: they wait, and start and end with the others.

The rule first (`pos.menu.ahead.added`), then what is kept in memory, then a hub that keeps its menu in
memory (`POST /admin/menu/prices-ahead/{id}/prices`), and the same on PostgreSQL, where the add is written
under the menu's lock with the set's row held.
"""

from __future__ import annotations

import threading
from datetime import date, datetime
from decimal import Decimal as D
from typing import Any

import pytest

from pos.menu import ahead
from pos.menu.ahead import InMemory, Kept
from pos.menu.defs import ReadOnlyError, StaleMenu

from ..conftest import office, server
from .test_price_changes import menu
from .test_prices_ahead import SAVED, TODAY, kept, option, refused, size
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    EASTERN,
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
    EVE,
    EVE_DAWN,
    LAST,
    NEW_YEARS_EVE,
    SECOND_DAWN,
    THE_FIRST,
    THE_SECOND,
    coming_back,
    held_for_the_holiday,
    nothing,
    stretch,
)
from .test_prices_ran import as_listed, by_hand, read

ADDED = datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN)
"""An afternoon nine days after the prices were kept: when the forgotten dish is added."""

COMES_BACK = (
    "Those prices come back after a stretch of days: no new price is added to them. "
    "Keep the new prices for a day of their own."
)
CHANGED = (
    "The days of those prices were changed since this list was read, here or at another terminal. "
    "Nothing was added: look at the list, then keep the new prices again."
)
GONE = "Those prices do not wait any more."

# --- the rule: what may be added to a set that waits -------------------------------------------------------------


def new(*prices: dict[str, object]) -> list[dict[str, Any]]:
    """New prices as they are asked to be kept, held against the menu."""
    return ahead.asked(menu(), list(prices))


def add(one: Kept, fresh: list[dict[str, Any]], *others: Kept, **shown: object) -> Any:
    """Adds to a set as the screen that showed it asks: with the days it has, where no others are given."""
    days = {"day": one.day.isoformat(), "last": one.last.isoformat() if one.last is not None else None}
    return ahead.added(one, fresh, [one, *others], menu(), TODAY, **{**days, **shown})


def test_new_prices_join_a_set_that_waits_after_the_prices_it_has():
    one = kept(1, EVE, size("GTC:quart", "32.00"), option("rice:fried", "3.00"))
    fresh = new(size("WINGS:6pc", "12.95"), option("addons:shrimp", "4.25"))
    prices, entry = add(one, fresh)
    assert prices == [*one.prices, *fresh]
    assert [(price["kind"], price["id"], price["price"]) for price in prices] == [
        ("size", "GTC:quart", "32.00"),
        ("option", "rice:fried", "3.00"),
        ("size", "WINGS:6pc", "12.95"),
        ("option", "addons:shrimp", "4.25"),
    ]
    # what the row keeps of it: each had no price in the set before
    assert entry == {
        "prices": [
            {"kind": "size", "id": "WINGS:6pc", "was": None, "now": "12.95"},
            {"kind": "option", "id": "addons:shrimp", "was": None, "now": "4.25"},
        ]
    }
    # and neither the set nor what was asked is written on
    prices[0]["price"], prices[2]["price"] = "1.00", "1.00"
    assert (one.prices[0]["price"], fresh[0]["price"]) == ("32.00", "12.95")


def test_a_set_kept_with_a_last_day_is_added_to_where_the_screen_showed_that_day():
    one = stretch()
    prices, _ = add(one, new(size("WINGS:6pc", "12.95")))
    assert [price["id"] for price in prices] == ["GTC:quart", "WINGS:6pc"]


def test_no_price_is_added_to_prices_that_come_back():
    back = coming_back()
    with refused("comes_back") as err:
        add(back, new(size("WINGS:6pc", "12.95")))
    assert err.value.message == COMES_BACK
    # and that is said before anything else is held against them: the days sent are not looked at
    with refused("comes_back"):
        add(back, new(size("WINGS:6pc", "12.95")), day="2027-02-01")


@pytest.mark.parametrize(
    ("one", "shown"),
    [
        (kept(1, EVE, size("GTC:quart", "32.00")), {"day": "2026-12-30"}),  # its day was moved
        (kept(1, EVE, size("GTC:quart", "32.00")), {"last": "2027-01-01"}),  # it had a last day, and has none
        (stretch(), {"last": None}),  # it has a last day now
        (stretch(), {"last": "2027-01-02"}),  # its last day is another
        (stretch(), {"day": "2026-12-30", "last": "2027-01-01"}),
        (kept(1, EVE, size("GTC:quart", "32.00")), {"day": None}),  # and what is no day is none of its days
        (kept(1, EVE, size("GTC:quart", "32.00")), {"day": date(2026, 12, 31)}),
        (kept(1, EVE, size("GTC:quart", "32.00")), {"day": "12/31/2026"}),
    ],
)
def test_a_set_whose_days_are_not_the_ones_shown_is_not_added_to(one: Kept, shown: dict[str, object]):
    with refused("changed") as err:
        add(one, new(size("WINGS:6pc", "12.95")), **shown)
    assert err.value.message == CHANGED


def test_a_price_the_set_has_already_is_not_added_a_second_time_and_the_words_say_where_it_is_changed():
    one = kept(1, EVE, size("GTC:quart", "32.00"), size("WINGS:6pc", "12.00"), option("rice:fried", "3.00"))
    with refused("already_waits") as err:
        add(one, new(size("CRAB:regular", "9.95"), size("WINGS:6pc", "12.95")))
    assert err.value.message == (
        "Chicken Wings, 6 pieces already has a new price among these prices. To change one, press it in the list."
    )
    with refused("already_waits") as err:
        add(one, new(option("rice:fried", "3.25"), size("WINGS:6pc", "12.95"), size("GTC:quart", "33.00")))
    assert err.value.message == (
        "Fried rice and 2 more already have a new price among these prices. To change one, press it in the list."
    )


def test_a_price_that_waits_in_another_set_is_not_added_and_the_words_say_for_what_day():
    one = kept(1, EVE, size("GTC:quart", "32.00"))
    other = kept(2, date(2027, 2, 1), size("WINGS:6pc", "12.00"))
    with refused("already_waits") as err:
        add(one, new(size("WINGS:6pc", "12.95")), other)
    assert err.value.message == (
        "Chicken Wings, 6 pieces already has a new price that waits for February 1, 2027. "
        "Take those prices back first, then keep these."
    )
    # one that waits in the set itself is said as the set's, whatever else waits elsewhere
    with refused("already_waits") as err:
        add(one, new(size("GTC:quart", "33.00"), size("WINGS:6pc", "12.95")), other)
    assert "among these prices" in err.value.message


def test_the_days_are_held_before_the_prices_are():
    """A set that was moved is said as moved, also where one of the new prices waits already: the list is
    read again first."""
    one = kept(1, EVE, size("GTC:quart", "32.00"))
    with refused("changed"):
        add(one, new(size("GTC:quart", "33.00")), day="2026-12-30")


def test_the_set_is_not_held_against_itself_and_other_sets_only_for_what_is_added():
    one = kept(1, EVE, size("GTC:quart", "32.00"))
    other = kept(2, date(2027, 2, 1), size("CRAB:regular", "9.95"))
    prices, _ = add(one, new(size("WINGS:6pc", "12.95")), other)
    assert [price["id"] for price in prices] == ["GTC:quart", "WINGS:6pc"]


# --- in memory ---------------------------------------------------------------------------------------------------


def waits(last: date | None = None, name: str | None = None) -> tuple[InMemory, Kept]:
    """In memory: the quart at 32.00, kept for New Year's Eve (and with `last`, for the days up to it)."""
    sets = InMemory()
    asked = ahead.asked(menu(), [size("GTC:quart", "32.00")])
    return sets, sets.ahead_keep(EVE, "Mike (s3)", asked, SAVED, nothing, last=last, name=name)


def the_wings(one: Kept, waiting: Any) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    return add(one, new(size("WINGS:6pc", "12.95")))


def test_in_memory_new_prices_are_added_to_a_set_and_it_says_who_added_them():
    sets, one = waits(last=LAST, name="New Year's Eve")
    after = sets.ahead_add(one.id, "Holly (s4)", ADDED, the_wings)
    assert isinstance(after, Kept)
    assert [(price["id"], price["price"]) for price in after.prices] == [("GTC:quart", "32.00"), ("WINGS:6pc", "12.95")]
    # everything else of the set is as it was kept: its days, its name, who kept it and when
    assert (after.id, after.day, after.last, after.name) == (one.id, EVE, LAST, "New Year's Eve")
    assert (after.saved_at, after.saved_by, after.back_from) == (one.saved_at, one.saved_by, None)
    assert after.changes == (
        {
            "at": ADDED.isoformat(),
            "by": "Holly (s4)",
            "prices": [{"kind": "size", "id": "WINGS:6pc", "was": None, "now": "12.95"}],
        },
    )
    assert sets.ahead_waiting() == [after] and len(sets._rows) == 1  # one set still, and it waits
    (row,) = sets._rows
    assert (row.started_at, row.started_save, row.back_at) == (None, None, None)


def test_in_memory_what_adds_is_handed_the_set_and_every_set_that_waits():
    sets, one = waits()
    crab = ahead.asked(menu(), [size("CRAB:regular", "9.95")])
    roll = ahead.asked(menu(), [size("EGGROLL:regular", "5.95")])
    pint = ahead.asked(menu(), [size("GTC:pint", "16.00")])
    other = sets.ahead_keep(date(2027, 2, 1), "Mike (s3)", crab, SAVED, nothing)
    began = sets.ahead_keep(EVE, "Mike (s3)", roll, SAVED, nothing)
    sets.ahead_started(began.id, ADDED, 7)
    taken = sets.ahead_keep(EVE, "Mike (s3)", pint, SAVED, nothing)
    sets.ahead_back(taken.id, "Mike (s3)", ADDED)
    seen: list[tuple[Kept, list[Kept]]] = []

    def looks(kept_: Kept, waiting: Any) -> tuple[list[dict[str, Any]], dict[str, Any]]:
        seen.append((kept_, list(waiting)))
        return add(kept_, new(size("WINGS:6pc", "12.95")))

    sets.ahead_add(one.id, "Mike (s3)", ADDED, looks)
    # (what started and what was taken back wait for nothing: they are in nobody's way)
    assert seen == [(one, [one, other])]


def test_in_memory_what_is_refused_leaves_the_set_as_it_was():
    sets, one = waits()

    def will_not(kept_: Kept, waiting: Any) -> Any:
        raise ahead.Refused("already_waits", "no")

    with refused("already_waits"):
        sets.ahead_add(one.id, "Mike (s3)", ADDED, will_not)
    assert sets.ahead_waiting() == [one] and sets._rows[0].kept.changes == ()


def test_in_memory_a_set_that_started_was_taken_back_or_never_was_is_not_added_to():
    asked: list[Kept] = []

    def never(kept_: Kept, waiting: Any) -> Any:
        asked.append(kept_)
        return the_wings(kept_, waiting)

    sets, one = waits()
    assert sets.ahead_add(one.id + 5, "Mike (s3)", ADDED, never) == ahead.UNKNOWN
    sets.ahead_back(one.id, "Mike (s3)", ADDED)
    assert sets.ahead_add(one.id, "Mike (s3)", ADDED, never) == ahead.UNKNOWN
    sets, one = waits()
    sets.ahead_started(one.id, ADDED, 7)
    assert sets.ahead_add(one.id, "Mike (s3)", ADDED, never) == ahead.STARTED and asked == []
    assert [len(row.kept.prices) for row in sets._rows] == [1]


# --- a hub that keeps its menu in memory -------------------------------------------------------------------------


def adding(h: Hub, one: dict[str, Any], *prices: dict[str, Any], headers: Any = None, **more: Any) -> Any:
    """Asks for new prices to be added to a set as a screen does: with the days it shows of the set and the
    revision of the menu the prices were typed against, where nothing else is given."""
    body = {"revision": h.menu.revision, "day": one["day"], "last": one["last"], "prices": list(prices), **more}
    return h.c.post(
        f"/admin/menu/prices-ahead/{one['id']}/prices", json=body, headers=h.manager if headers is None else headers
    )


def added(h: Hub, one: dict[str, Any], *prices: dict[str, Any], **more: Any) -> dict[str, Any]:
    answer = adding(h, one, *prices, **more)
    assert answer.status_code == 200, answer.text
    return answer.json()


def waiting_hub(h: Hub, *prices: dict[str, Any], **more: Any) -> dict[str, Any]:
    """Three weeks before New Year's Eve at a hub: new prices kept for good from that day on (the quart and
    the brown rice where none are named). The set as it was kept."""
    kept_ = h.kept(NEW_YEARS_EVE, *(prices or (QUART, BROWN)), **more)
    del h.heard[:]
    return kept_


def lines(one: dict[str, Any]) -> list[tuple[str, str]]:
    """What a listed set would put on the menu: each size and each option with its new price."""
    return [(line["id"], line["now"]) for line in (*one["sizes"], *one["options"])]


def roll_rings(h: Hub) -> D:
    h.menu.refresh(force=True)
    return h.menu.defs.variants["EGGROLL:regular"].base_price


def test_a_forgotten_dish_is_added_to_the_prices_that_wait_and_the_menu_rings_as_it_did():
    h = Hub()
    kept_ = waiting_hub(h, name="New Year's Eve")
    assert lines(kept_) == [("GTC:quart", "27.45"), ("rice:brown", "1.50")]
    revision, told, had = h.menu.revision, h.told, roll_rings(h)
    h.at = ADDED
    answer = added(h, kept_, ROLL)
    # the answer is the set as the list says it from now on, and the whole list: one set, not two
    assert set(answer) == {"added", "waiting"} and answer["waiting"] == [answer["added"]] == h.waiting()
    one = answer["added"]
    assert (one["id"], one["day"], one["last"], one["name"]) == (kept_["id"], NEW_YEARS_EVE, None, "New Year's Eve")
    assert sorted(lines(one)) == [("EGGROLL:regular", "3.95"), ("GTC:quart", "27.45"), ("rice:brown", "1.50")]
    # it says who kept it, as before, and who changed it last: whoever added
    assert (one["by"], one["saved_at"]) == (kept_["by"], kept_["saved_at"])
    assert (one["changed_by"], datetime.fromisoformat(one["changed_at"])) == ("Mike", ADDED)
    # nothing of the menu changed, and no screen is told it did: only that the list is another
    assert (h.menu.revision, h.told, h.rings(), roll_rings(h)) == (revision, told, "25.95", had)
    assert h.heard == ["prices_ahead"]


def test_what_was_added_starts_with_the_set_on_its_day():
    h = Hub()
    kept_ = waiting_hub(h)
    added(h, kept_, ROLL)
    h.at = EVE_DAWN
    assert h.waiting() == [] and h.rings() == "28.95" and roll_rings(h) == D("3.95")


def test_what_was_added_to_a_stretch_ends_with_it():
    h = Hub()
    kept_ = held_for_the_holiday(h, name="New Year's Eve")
    had = roll_rings(h)
    one = added(h, kept_, ROLL)["added"]
    assert (one["last"], one["name"]) == (THE_FIRST, "New Year's Eve")  # its last day and its name stay
    h.at = EVE_DAWN
    (back,) = h.waiting()
    # the prices from before wait to come back, the roll's among them
    assert (back["day"], back["back_from"]) == (THE_SECOND, NEW_YEARS_EVE)
    assert sorted(lines(back)) == [
        ("EGGROLL:regular", format(had, "f")),
        ("GTC:quart", "24.95"),
        ("rice:brown", "1.00"),
    ]
    assert roll_rings(h) == D("3.95")
    h.at = SECOND_DAWN
    assert h.waiting() == [] and h.rings() == "25.95" and roll_rings(h) == had


def test_a_price_that_was_added_is_changed_taken_out_and_started_like_any_other_of_the_set():
    h = Hub()
    kept_ = waiting_hub(h)
    one = added(h, kept_, ROLL, TEA)["added"]
    assert len(lines(one)) == 4
    one = h.changed(one["id"], {**ROLL, "price": "4.25"}, {**TEA, "price": None})
    assert sorted(lines(one)) == [("EGGROLL:regular", "4.25"), ("GTC:quart", "27.45"), ("rice:brown", "1.50")]
    body = {"revision": read(h)["revision"], "prices": as_listed(one)}
    answer = h.c.post(f"/admin/menu/prices-ahead/{one['id']}/start", json=body, headers=h.manager)
    assert answer.status_code == 200 and h.rings() == "28.95" and roll_rings(h) == D("4.25")


def test_more_can_be_added_a_second_time_and_the_set_keeps_every_addition():
    h = Hub()
    kept_ = waiting_hub(h)
    one = added(h, kept_, ROLL)["added"]
    one = added(h, one, TEA)["added"]
    assert len(lines(one)) == 4 and len(h.waiting()) == 1
    (row,) = h.menu._ahead._rows
    assert [[price["id"] for price in change["prices"]] for change in row.kept.changes] == [
        ["EGGROLL:regular"],
        ["TEA:pot"],
    ]
    assert all(price["was"] is None for change in row.kept.changes for price in change["prices"])


def test_a_price_the_menu_has_already_is_left_out_and_with_nothing_new_nothing_is_added():
    h = Hub()
    kept_ = waiting_hub(h)
    has = format(roll_rings(h), "f")
    one = added(h, kept_, {**ROLL, "price": has}, TEA)["added"]
    assert sorted(lines(one)) == [("GTC:quart", "27.45"), ("TEA:pot", "2.00"), ("rice:brown", "1.50")]
    del h.heard[:]
    assert refusal(adding(h, one, {**ROLL, "price": has})) == (
        422,
        "nothing_new",
        "None of these is another price than the menu has now.",
    )
    assert refusal(adding(h, one, {**ROLL, "price": "a lot"}))[:2] == (422, "bad_price")
    assert refusal(adding(h, one, {"kind": "size", "id": "NOPE:regular", "price": "1.00"}))[:2] == (422, "bad_price")
    assert h.waiting() == [one] and h.heard == []


def test_a_set_that_was_moved_since_the_list_was_read_is_not_added_to():
    h = Hub()
    kept_ = waiting_hub(h)
    h.changed(kept_["id"], day="2027-01-05")  # at another terminal, after this screen read its list
    del h.heard[:]
    assert refusal(adding(h, kept_, ROLL)) == (409, "changed", CHANGED)
    (one,) = h.waiting()
    assert (one["day"], lines(one)) == ("2027-01-05", lines(kept_)) and h.heard == []
    # and a set that was given a last day, or lost it, is none the screen showed either
    assert refusal(adding(h, one, ROLL, last=THE_FIRST)) == (409, "changed", CHANGED)
    stretch_ = h.changed(one["id"], last="2027-01-06")
    assert refusal(adding(h, one, ROLL)) == (409, "changed", CHANGED)
    assert lines(added(h, stretch_, ROLL)["added"]) != lines(kept_)  # read again, it is added to


def test_no_price_is_added_to_prices_that_come_back_at_a_hub():
    h = Hub()
    held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    del h.heard[:]
    assert refusal(adding(h, back, ROLL)) == (409, "comes_back", COMES_BACK)
    assert h.waiting() == [back] and h.heard == []


def test_a_price_that_waits_already_is_not_added_here_or_from_another_set():
    h = Hub()
    kept_ = waiting_hub(h)
    other = h.kept("2027-02-01", ROLL)
    del h.heard[:]
    status, word, words = refusal(adding(h, kept_, {**QUART, "price": "28.00"}, TEA))
    assert (status, word) == (409, "already_waits") and words.endswith(
        "already has a new price among these prices. To change one, press it in the list."
    )
    status, word, words = refusal(adding(h, kept_, ROLL))
    assert (status, word) == (409, "already_waits") and words.endswith(
        "already has a new price that waits for February 1, 2027. Take those prices back first, then keep these."
    )
    assert h.waiting() == [kept_, other] and h.heard == []
    # once the other set is taken back, its dish is free to join this one
    assert h.back(other["id"]).status_code == 200
    assert len(lines(added(h, kept_, ROLL)["added"])) == 3


def test_the_day_whose_service_is_running_says_what_year_it_is():
    """Until 4 in the morning of January 1 the service of New Year's Eve is running: a day of the year that
    begins then is said with its year, as it is everywhere a day is said to somebody at that hour."""
    h = Hub()
    kept_ = h.kept(THE_SECOND, QUART)
    h.kept("2027-02-01", ROLL)
    h.at = datetime(2027, 1, 1, 2, 0, tzinfo=EASTERN)
    status, word, words = refusal(adding(h, kept_, ROLL))
    assert (status, word) == (409, "already_waits") and words.endswith(
        "already has a new price that waits for February 1, 2027. Take those prices back first, then keep these."
    )
    h.at = datetime(2027, 1, 1, 4, 0, tzinfo=EASTERN)
    assert refusal(adding(h, kept_, ROLL))[2].endswith(
        "that waits for February 1. Take those prices back first, then keep these."
    )


def test_new_prices_typed_against_a_menu_that_was_saved_since_are_not_added():
    h = Hub()
    kept_ = waiting_hub(h)
    typed_against = h.menu.revision
    by_hand(h, "TEA:pot", "1.75")
    del h.heard[:]
    answer = adding(h, kept_, ROLL, revision=typed_against)
    assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": h.menu.revision}})
    assert h.waiting() == [kept_] and h.heard == []
    assert len(lines(added(h, kept_, ROLL)["added"])) == 3  # against the menu as it is, they are


def test_a_set_that_started_or_was_taken_back_is_not_added_to_and_is_said_before_a_menu_that_moved():
    h = Hub()
    kept_ = waiting_hub(h)
    gone = h.kept("2027-02-01", TEA)
    assert h.back(gone["id"]).status_code == 200
    typed_against = h.menu.revision
    h.at = EVE_DAWN  # its day came: the hub starts it, which is a save of the menu
    del h.heard[:]
    status, word, words = refusal(adding(h, kept_, ROLL, revision=typed_against))
    assert (status, word) == (409, "started") and words.startswith("Those prices started already")
    assert h.menu.revision > typed_against  # (a menu that moved, and still it is the start that is said)
    assert refusal(adding(h, gone, ROLL)) == (404, "no_such_set", GONE)
    assert refusal(adding(h, {**kept_, "id": 99}, ROLL)) == (404, "no_such_set", GONE)
    assert h.waiting() == [] and roll_rings(h) != D("3.95")
    assert "prices_ahead" not in h.heard


@pytest.mark.parametrize("less", ["revision", "day", "prices"])
def test_a_call_that_does_not_say_the_menu_the_day_or_the_prices_adds_nothing(less: str):
    h = Hub()
    kept_ = waiting_hub(h)
    body = {"revision": h.menu.revision, "day": kept_["day"], "last": None, "prices": [ROLL]}
    del body[less]
    answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/prices", json=body, headers=h.manager)
    assert answer.status_code == 422 and h.waiting() == [kept_] and h.heard == []


def test_a_last_day_left_out_says_the_set_has_none():
    h = Hub()
    kept_ = waiting_hub(h)
    body = {"revision": h.menu.revision, "day": kept_["day"], "prices": [ROLL]}
    answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/prices", json=body, headers=h.manager)
    assert answer.status_code == 200 and len(lines(answer.json()["added"])) == 3
    held = h.kept("2027-02-13", TEA, last="2027-02-14")
    body = {"revision": h.menu.revision, "day": held["day"], "prices": [{**ROLL, "id": "TEA:pot"}]}
    answer = h.c.post(f"/admin/menu/prices-ahead/{held['id']}/prices", json=body, headers=h.manager)
    assert refusal(answer)[:2] == (409, "changed")  # it has one, and the call says it was shown none


def test_only_whoever_may_change_the_menu_adds_prices():
    h = Hub()
    kept_ = waiting_hub(h)
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    for headers in ({}, amy):
        assert adding(h, kept_, ROLL, headers=headers).status_code == 401
    assert h.waiting() == [kept_] and h.heard == []
    # a host who was handed the reports has a back-office session, and it adds no price: that is the menu's
    assert h.c.put("/settings/powers", json={"roles": {"reports": ["host"]}}, headers=h.manager).status_code == 200
    holly = office(h.c, pin="3333")
    del h.heard[:]
    answer = adding(h, kept_, ROLL, headers=holly)
    assert (answer.status_code, answer.json()["detail"]) == (
        403,
        {"error": "not_allowed", "role": "host", "power": "menu"},
    )
    assert h.waiting() == [kept_] and h.heard == []
    # handed the menu, the same session adds them, and the set says it was her doing
    assert h.c.put("/settings/powers", json={"roles": {"menu": ["host"]}}, headers=h.manager).status_code == 200
    answer = adding(h, kept_, ROLL, headers=holly)
    assert answer.status_code == 200 and answer.json()["added"]["changed_by"] == "Holly"
    (row,) = h.menu._ahead._rows
    assert [change["by"] for change in row.kept.changes] == ["Holly (s4)"]


def test_a_standby_hub_adds_nothing_and_says_so(monkeypatch):
    h = Hub()
    kept_ = waiting_hub(h)

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("the menu's database is a standby")

    monkeypatch.setattr(h.menu._ahead, "ahead_add", standby)
    answer = adding(h, kept_, ROLL)
    assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}})
    assert h.waiting() == [kept_] and h.heard == []


def test_the_other_sets_that_wait_are_left_as_they_are():
    h = Hub()
    valentines = h.kept("2027-02-13", TEA, last="2027-02-14", name="Valentine's")
    kept_ = waiting_hub(h)
    answer = added(h, kept_, ROLL)
    assert answer["waiting"] == [answer["added"], valentines]


# --- on PostgreSQL -----------------------------------------------------------------------------------------------


def sets() -> list[dict[str, Any]]:
    return rows("SELECT * FROM prices_ahead ORDER BY id")


@needs_database
def test_on_a_database_the_add_is_written_to_the_set_and_nothing_to_the_menu(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h, name="New Year's Eve")
    del h.heard[:]
    (was,) = sets()
    before, log = h.menu.revision, rows("SELECT count(*) AS n FROM audit_log")
    one = added(h, kept_, ROLL, TEA)["added"]
    assert sorted(lines(one)) == [
        ("EGGROLL:regular", "3.95"),
        ("GTC:quart", "27.45"),
        ("TEA:pot", "2.00"),
        ("rice:brown", "1.50"),
    ]
    assert h.heard == ["prices_ahead"] and h.rings() == "25.95"
    # the menu's tables and its log are as they were: nothing was saved
    assert h.menu.revision == before and rows("SELECT count(*) AS n FROM audit_log") == log
    (row,) = sets()
    assert [(price["kind"], price["id"], price["price"]) for price in row["prices"]] == [
        *((price["kind"], price["id"], price["price"]) for price in was["prices"]),
        ("size", "EGGROLL:regular", "3.95"),
        ("size", "TEA:pot", "2.00"),
    ]
    (change,) = row["changes"]
    assert {**change, "at": None} == {
        "at": None,
        "by": "Mike (s3)",
        "prices": [
            {"kind": "size", "id": "EGGROLL:regular", "was": None, "now": "3.95"},
            {"kind": "size", "id": "TEA:pot", "was": None, "now": "2.00"},
        ],
    }
    assert datetime.fromisoformat(change["at"]) > was["saved_at"]
    # and everything else of the row is as it was kept
    same = ("id", "starts_on", "ends_on", "name", "saved_at", "saved_by", "started_at", "back_at", "back_of")
    assert {column: row[column] for column in same} == {column: was[column] for column in same}
    assert (one["changed_by"], one["last"], one["name"]) == ("Mike", THE_FIRST, "New Year's Eve")


@needs_database
def test_on_a_database_what_was_added_starts_and_ends_with_the_stretch(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    had = roll_rings(h)
    added(h, kept_, ROLL)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    assert roll_rings(h) == D("3.95") and h.rings() == "28.95"
    assert ("EGGROLL:regular", format(had, "f")) in lines(back)
    h.at = SECOND_DAWN
    assert h.waiting() == [] and roll_rings(h) == had and h.rings() == "25.95"


@needs_database
def test_on_a_database_what_is_refused_writes_nothing(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    other = h.kept("2027-02-01", ROLL)
    typed_against = h.menu.revision
    del h.heard[:]
    was = sets()
    assert refusal(adding(h, kept_, ROLL))[:2] == (409, "already_waits")  # it waits in the other set
    assert refusal(adding(h, kept_, {**QUART, "price": "28.00"}))[:2] == (409, "already_waits")  # and here
    assert refusal(adding(h, kept_, TEA, day="2026-12-30")) == (409, "changed", CHANGED)
    assert refusal(adding(h, kept_, TEA, last=None)) == (409, "changed", CHANGED)
    assert refusal(adding(h, kept_, {**TEA, "price": "free"}))[:2] == (422, "bad_price")
    assert sets() == was and h.heard == []
    by_hand(h, "TEA:pot", "1.75")
    del h.heard[:]  # (that save was heard, as every save is)
    answer = adding(h, kept_, TEA, revision=typed_against)
    assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": h.menu.revision}})
    with pytest.raises(StaleMenu):
        h.menu.add_ahead(kept_["id"], [TEA], day=NEW_YEARS_EVE, last=THE_FIRST, expect=typed_against, actor="Mike (s3)")
    assert sets() == was and h.heard == []
    assert [one["id"] for one in h.waiting()] == [kept_["id"], other["id"]]


@needs_database
def test_on_a_database_a_set_that_is_none_to_add_to_is_told_apart(stored: Hub):  # noqa: F811
    h = stored
    gone = h.kept("2027-02-01", TEA)
    kept_ = held_for_the_holiday(h)
    assert h.back(gone["id"]).status_code == 200
    typed_against = h.menu.revision
    h.at = EVE_DAWN
    (back,) = h.waiting()
    del h.heard[:]
    was = sets()
    assert refusal(adding(h, back, ROLL)) == (409, "comes_back", COMES_BACK)
    # (its day came and the menu moved with it: the start is what is said, not a menu saved since)
    assert refusal(adding(h, kept_, ROLL, revision=typed_against))[:2] == (409, "started")
    assert refusal(adding(h, gone, ROLL, revision=typed_against)) == (404, "no_such_set", GONE)
    assert refusal(adding(h, {**kept_, "id": back["id"] + 1000}, ROLL)) == (404, "no_such_set", GONE)
    assert sets() == was and h.heard == []


@needs_database
def test_on_a_database_only_the_set_that_is_added_to_is_another(stored: Hub):  # noqa: F811
    h = stored
    valentines = h.kept("2027-02-13", TEA, last="2027-02-14")
    kept_ = held_for_the_holiday(h)
    (was,) = [row for row in sets() if row["id"] == valentines["id"]]
    added(h, kept_, ROLL)
    (now,) = [row for row in sets() if row["id"] == valentines["id"]]
    assert now == was and len(sets()) == 2


@needs_database
def test_on_a_database_an_add_waits_for_the_menus_lock_as_keeping_does(stored: Hub):  # noqa: F811
    """What is held against the sets that wait (a size or an option waits for one new price at a time) must
    still hold when the add is written: so it is weighed under the menu's lock, one after another with
    every set that is kept and every save. Held by somebody else, the add waits; let go, it is made."""
    import psycopg

    h = stored
    kept_ = held_for_the_holiday(h)
    done = threading.Event()
    out: list[Any] = []

    def asks() -> None:
        out.append(
            h.menu.add_ahead(
                kept_["id"], [ROLL], day=NEW_YEARS_EVE, last=THE_FIRST, expect=h.menu.revision, actor="Mike (s3)"
            )
        )
        done.set()

    with psycopg.connect(DSN) as holder:
        holder.execute("SELECT pg_advisory_lock(7032)")
        try:
            asking = threading.Thread(target=asks)
            asking.start()
            assert not done.wait(0.6)  # it waits for whoever holds the menu
            assert [len(row["prices"]) for row in sets()] == [2]
        finally:
            holder.execute("SELECT pg_advisory_unlock(7032)")
    asking.join(10)
    assert done.is_set() and len(lines(out[0])) == 3 and [len(row["prices"]) for row in sets()] == [3]


@needs_database
def test_on_a_database_the_row_keeps_every_addition_after_what_it_kept_before(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    one = added(h, kept_, ROLL)["added"]
    added(h, one, TEA)
    (row,) = sets()
    assert [[price["id"] for price in change["prices"]] for change in row["changes"]] == [
        ["EGGROLL:regular"],
        ["TEA:pot"],
    ]
    assert [change["by"] for change in row["changes"]] == ["Mike (s3)", "Mike (s3)"]


@needs_database
def test_on_a_database_an_add_takes_the_menus_lock_before_the_sets_row(stored: Hub):  # noqa: F811
    """The day's own start takes the menu's lock first and a set's row second. An add that took them the
    other way round could wait for a start that waits for it: so while it waits for the row, it holds the
    menu's lock already, and nobody else gets it."""
    import psycopg

    h = stored
    kept_ = held_for_the_holiday(h)
    done = threading.Event()
    out: list[Any] = []

    def asks() -> None:
        out.append(
            h.menu.add_ahead(
                kept_["id"], [ROLL], day=NEW_YEARS_EVE, last=THE_FIRST, expect=h.menu.revision, actor="Mike (s3)"
            )
        )
        done.set()

    asking = threading.Thread(target=asks)
    try:
        with psycopg.connect(DSN) as holder, psycopg.connect(DSN, autocommit=True) as other:
            holder.execute("SELECT * FROM prices_ahead WHERE id = %s FOR UPDATE", (kept_["id"],))
            asking.start()
            assert not done.wait(0.6)  # it waits for whoever holds the set
            got = other.execute("SELECT pg_try_advisory_lock(7032)").fetchone()
            if got is not None and got[0]:
                other.execute("SELECT pg_advisory_unlock(7032)")
            assert got is not None and not got[0]
            holder.rollback()
    finally:
        asking.join(10)
    assert done.is_set() and len(lines(out[0])) == 3 and [len(row["prices"]) for row in sets()] == [3]


@needs_database
def test_on_a_database_an_add_holds_the_sets_row_as_a_change_of_it_does(stored: Hub):  # noqa: F811
    """A set is added to or started, never both: the add holds its row, as a change of it and its start do.
    With the row held by somebody else, the add waits; let go, it is made to the set as it then stands."""
    import psycopg

    h = stored
    kept_ = held_for_the_holiday(h)
    done = threading.Event()
    out: list[Any] = []

    def asks() -> None:
        out.append(
            h.menu.add_ahead(
                kept_["id"], [ROLL], day=NEW_YEARS_EVE, last=THE_FIRST, expect=h.menu.revision, actor="Mike (s3)"
            )
        )
        done.set()

    with psycopg.connect(DSN) as holder:
        holder.execute("SELECT * FROM prices_ahead WHERE id = %s FOR UPDATE", (kept_["id"],))
        asking = threading.Thread(target=asks)
        asking.start()
        assert not done.wait(0.6)  # it waits for whoever holds the set
        holder.execute("UPDATE prices_ahead SET back_at = now() WHERE id = %s", (kept_["id"],))
    asking.join(10)
    # (it was taken back in that moment: the add finds a set that waits no longer, and adds nothing)
    assert done.is_set() and out == [ahead.UNKNOWN] and [len(row["prices"]) for row in sets()] == [2]


@needs_database
def test_a_database_that_takes_no_writes_adds_nothing(stored: Hub):  # noqa: F811
    """A standby answers a write with PostgreSQL's own error: the store says it as the menu's
    (`ReadOnlyError`), the call answers 503 `read_only`, and the screen goes to the hub in charge."""
    from psycopg.rows import dict_row

    from pos import db
    from pos.menu.store import MenuStore

    h = stored
    kept_ = held_for_the_holiday(h)
    del h.heard[:]
    was = sets()
    standby = MenuStore.__new__(MenuStore)  # reads, and is refused every write, as a standby is
    standby._pool = db.pool(f"{DSN}?options=-c%20default_transaction_read_only%3Don", row_factory=dict_row)
    writer = h.menu.store
    try:
        h.menu.store = standby
        answer = adding(h, kept_, ROLL)
        assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}}) and h.heard == []
    finally:
        h.menu.store = writer
        standby.close()
    assert sets() == was
