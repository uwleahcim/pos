"""Starting prices before their day (docs/prices-ahead.md, "Start prices early"): new prices kept for a day
wait as a set, and whoever may change the menu can have that set start now, at a press, in place of on its
day. Like the end of a stretch at a press (tests/menu/test_prices_ahead_now.py) it is somebody's doing and not
the day's, so nothing is put on the menu that the one who pressed did not see: the call carries what the
screen showed, and the hub puts exactly that on the menu, or nothing.

The rule first (`pos.menu.ahead.started_early`), then what is kept in memory, then a hub that keeps its menu
in memory (`POST /admin/menu/prices-ahead/{id}/start`), "the prices that changed", and the same on PostgreSQL,
where the start is a save in the menu's own log in the name of whoever pressed and a stretch leaves its end
behind in the same transaction.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import date, datetime, timedelta
from decimal import Decimal as D
from typing import Any

import pytest

from pos.menu import ahead
from pos.menu.ahead import InMemory, Kept
from pos.menu.defs import ReadOnlyError, StaleMenu
from pos.menu.price_changes import saves

from ..conftest import office, server
from .test_price_changes import MORNING, menu
from .test_price_changes import size as logged
from .test_prices_ahead import SAVED, TODAY, kept, option, refused, size
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    EASTERN,
    EVENING,
    QUART,
    ROLL,
    Hub,
    needs_database,
    refusal,
    rows,
    stored,  # noqa: F401  (a fixture)
)
from .test_prices_ahead_last_day import (
    AFTER,
    EVE,
    EVE_DAWN,
    LAST,
    NEW_YEARS_EVE,
    SECOND_DAWN,
    THE_FIRST,
    THE_SECOND,
    coming_back,
    held_for_the_holiday,
    stretch,
)
from .test_prices_ahead_now import end, ended
from .test_prices_ran import as_listed, by_hand, ran, read

PRESSED = datetime(2026, 12, 11, 19, 30, tzinfo=EASTERN)
"""Half past seven on the evening the prices were kept: three weeks before their day."""

THE_ELEVENTH = "2026-12-11"

COMES_BACK = "Those prices come back after a stretch of days. To have them back now, end that stretch."
NOTHING = "Starting these prices now would change nothing: the menu has them already."

# --- the rule: what may be started now ---------------------------------------------------------------------------


def test_prices_that_wait_for_their_first_day_may_start_now_where_they_are_what_was_shown():
    one = kept(1, EVE, size("GTC:quart", "32.00"), option("addons:shrimp", "3.00"))
    ahead.started_early(one, menu(), [size("GTC:quart", "32.00"), option("addons:shrimp", "3.00")])
    # the order of the lines and how an amount is written are no difference
    ahead.started_early(one, menu(), [option("addons:shrimp", "3"), size("GTC:quart", 32)])
    # and prices kept for a stretch of days start as prices kept for good do
    ahead.started_early(stretch(1), menu(), [size("GTC:quart", "32.00")])


@pytest.mark.parametrize(
    "shown",
    [
        [size("GTC:quart", "32.00")],  # a line is missing: it would start unseen
        [size("GTC:quart", "32.00"), option("addons:shrimp", "3.00"), size("WINGS:6pc", "9.00")],  # one too many
        [size("GTC:quart", "32.01"), option("addons:shrimp", "3.00")],  # another amount, by a cent
        [size("GTC:quart", "32.00"), size("addons:shrimp", "3.00")],  # an option shown as a size
        [size("GTC:pint", "32.00"), option("addons:shrimp", "3.00")],  # another size
        [],  # nothing was shown
    ],
)
def test_prices_that_are_not_the_ones_shown_are_not_started(shown: list[dict[str, object]]):
    one = kept(1, EVE, size("GTC:quart", "32.00"), option("addons:shrimp", "3.00"))
    with pytest.raises(ahead.NotAsShown):
        ahead.started_early(one, menu(), shown)


def test_what_was_shown_is_held_against_the_menu_as_it_stands_now():
    """A dish of the set is gone from the menu since the screen read it: it would not start, and the screen
    showed that it would."""
    one = kept(1, EVE, size("GTC:quart", "32.00"), size("WINGS:6pc", "12.00"))
    shown = [size("GTC:quart", "32.00"), size("WINGS:6pc", "12.00")]
    ahead.started_early(one, menu(), shown)
    defs = menu()
    del defs.variants["WINGS:6pc"]
    with pytest.raises(ahead.NotAsShown):
        ahead.started_early(one, defs, shown)
    ahead.started_early(one, defs, shown[:1])


def test_prices_that_come_back_are_not_started_this_way():
    """They end a stretch: that is asked for as an end, which holds them to what an end is held to."""
    one = coming_back(2, size("GTC:quart", "20.00"))
    with refused("comes_back") as said:
        ahead.started_early(one, menu(), [size("GTC:quart", "20.00")])
    assert said.value.message == COMES_BACK


def test_prices_that_would_change_nothing_are_not_started_now():
    one = kept(1, EVE, size("GTC:quart", "32.00"))
    defs = menu()
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], base_price=D("32.00"))
    for shown in ([], [size("GTC:quart", "32.00")]):
        with refused("nothing_new") as said:
            ahead.started_early(one, defs, shown)
        assert said.value.message == NOTHING


def test_what_was_shown_is_read_before_anything_is_held_against_it():
    with refused("bad_price"):
        ahead.started_early(coming_back(2), menu(), "everything")
    with refused("bad_price"):
        ahead.started_early(stretch(1), menu(), [{"kind": "size", "id": "GTC:quart", "price": "free"}])


# --- in memory ---------------------------------------------------------------------------------------------------


def nothing(waiting: Any) -> None:
    """Nothing is held against the sets that wait."""


def waits(last: date | None = None, name: str | None = None) -> tuple[InMemory, Kept]:
    """In memory: the quart at 32.00, kept for New Year's Eve (and with `last`, for the days up to it)."""
    sets = InMemory()
    asked = ahead.asked(menu(), [size("GTC:quart", "32.00")])
    return sets, sets.ahead_keep(EVE, "Mike (s3)", asked, SAVED, nothing, last=last, name=name)


def had(one: Kept) -> list[dict[str, Any]]:
    """What the menu has for the prices of a set: what comes back after it."""
    return ahead.before(menu(), one.prices)


def test_in_memory_prices_that_wait_are_started_at_a_press_and_say_whose():
    sets, one = waits()
    seen: list[Kept] = []
    after = sets.ahead_now(one.id, "Holly (s4)", PRESSED, TODAY, lambda kept_: (seen.append(kept_), 12)[1], had)
    assert seen == [one]  # what was put on the menu is the set as it stood
    assert isinstance(after, Kept) and (after.id, after.day, after.last, after.prices) == (
        one.id,
        TODAY,
        None,
        one.prices,
    )
    assert after.changes == (
        {
            "at": PRESSED.isoformat(),
            "by": "Holly (s4)",
            "day": {"was": "2026-12-31", "now": "2026-12-11"},
            "early": True,
        },
    )
    assert sets.ahead_waiting() == []  # it waits no longer, and with no last day nothing comes back
    (row,) = sets._rows
    assert (row.started_at, row.started_save, row.back_at) == (PRESSED, 12, None)


def test_in_memory_a_stretch_started_at_a_press_leaves_the_prices_that_come_back():
    sets, one = waits(last=LAST, name="New Year's Eve")
    asked: list[str] = []

    def before(kept_: Kept) -> list[dict[str, Any]]:
        asked.append("before")
        return had(kept_)

    def put(kept_: Kept) -> int:
        asked.append("put")
        return 12

    after = sets.ahead_now(one.id, "Holly (s4)", PRESSED, TODAY, put, before)
    assert asked == ["before", "put"]  # what the menu had is read ahead of the save that changes it
    assert isinstance(after, Kept) and (after.day, after.last) == (TODAY, LAST)  # its last day stays
    (back,) = sets.ahead_waiting()
    assert (back.day, back.back_from, back.last, back.name) == (AFTER, TODAY, None, "New Year's Eve")
    assert (back.saved_at, back.saved_by, back.changes) == (one.saved_at, one.saved_by, ())
    assert [(price["id"], price["price"]) for price in back.prices] == [
        (price["id"], price["price"]) for price in had(one)
    ]
    assert [row.back_of for row in sets._rows] == [None, one.id]
    # it runs: not among what ran until its last day is over, or its prices are ended at a press
    assert sets.ahead_ran(TODAY, 12) == [] and [over.id for over in sets.ahead_ran(AFTER, 12)] == [one.id]


def test_in_memory_where_the_menu_had_nothing_else_for_a_stretch_nothing_comes_back():
    sets, one = waits(last=LAST)
    sets.ahead_now(one.id, "Mike (s3)", PRESSED, TODAY, lambda kept_: 12, lambda kept_: [])
    assert sets.ahead_waiting() == [] and len(sets._rows) == 1


def test_in_memory_what_comes_back_is_asked_only_of_a_stretch_that_starts():
    """Not of prices kept for good, and not of prices that come back themselves: they end a stretch."""
    never: list[Kept] = []

    def before(kept_: Kept) -> list[dict[str, Any]]:
        never.append(kept_)
        return had(kept_)

    sets, one = waits()
    sets.ahead_now(one.id, "Mike (s3)", PRESSED, TODAY, lambda kept_: 12, before)
    sets, one = waits(last=LAST)
    sets.ahead_started(one.id, PRESSED, 7, had(one))
    (back,) = sets.ahead_waiting()
    sets.ahead_now(back.id, "Mike (s3)", PRESSED, TODAY, lambda kept_: 13, before)
    assert never == [] and len(sets._rows) == 2 and sets.ahead_waiting() == []
    # and with nobody to ask, a stretch starts with nothing kept to come back
    sets, one = waits(last=LAST)
    sets.ahead_now(one.id, "Mike (s3)", PRESSED, TODAY, lambda kept_: 12)
    assert sets.ahead_waiting() == []


def test_in_memory_what_is_refused_while_it_is_put_on_the_menu_leaves_everything_as_it_was():
    sets, one = waits(last=LAST)

    def will_not(kept_: Kept) -> int:
        raise ahead.NotAsShown("these prices are not the ones that were shown")

    with pytest.raises(ahead.NotAsShown):
        sets.ahead_now(one.id, "Mike (s3)", PRESSED, TODAY, will_not, had)
    assert sets.ahead_waiting() == [one] and len(sets._rows) == 1
    assert (sets._rows[0].started_at, sets._rows[0].kept.changes) == (None, ())


def test_in_memory_a_set_that_started_was_taken_back_or_never_was_is_not_started_now():
    put: list[Kept] = []

    def never(kept_: Kept) -> int:
        put.append(kept_)
        return 12

    sets, one = waits()
    assert sets.ahead_now(one.id + 5, "Mike (s3)", PRESSED, TODAY, never, had) == ahead.UNKNOWN
    sets.ahead_back(one.id, "Mike (s3)", PRESSED)
    assert sets.ahead_now(one.id, "Mike (s3)", PRESSED, TODAY, never, had) == ahead.UNKNOWN
    sets, one = waits()
    sets.ahead_started(one.id, PRESSED, 7)
    assert sets.ahead_now(one.id, "Mike (s3)", PRESSED, TODAY, never, had) == ahead.STARTED and put == []


# --- a hub that keeps its menu in memory -------------------------------------------------------------------------


def start(h: Hub, set_id: int, shown: list[dict[str, Any]] | None = None, revision: int | None = None) -> Any:
    """Asks for a set to start now as a screen does: with what it shows of the set, which is the list as it
    reads just then where nothing else is given."""
    seen = read(h)
    one = next((waits_ for waits_ in seen["waiting"] if waits_["id"] == set_id), None)
    body = {
        "revision": seen["revision"] if revision is None else revision,
        "prices": shown if shown is not None else as_listed(one) if one is not None else [],
    }
    return h.c.post(f"/admin/menu/prices-ahead/{set_id}/start", json=body, headers=h.manager)


def started(h: Hub, set_id: int) -> dict[str, Any]:
    answer = start(h, set_id)
    assert answer.status_code == 200, answer.text
    return answer.json()


def waiting_hub(h: Hub, *prices: dict[str, Any], **more: Any) -> dict[str, Any]:
    """Three weeks before New Year's Eve at a hub: new prices kept for good from that day on (the quart and
    the brown rice where none are named). The set as it was kept."""
    kept_ = h.kept(NEW_YEARS_EVE, *(prices or (QUART, BROWN)), **more)
    del h.heard[:]
    return kept_


def test_prices_that_wait_are_started_at_a_press_and_ring_at_once():
    h = Hub()
    kept_ = waiting_hub(h)
    assert h.rings() == "25.95" and (kept_["day"], [line["now"] for line in kept_["sizes"]]) == (
        NEW_YEARS_EVE,
        ["27.45"],
    )
    revision, told = h.menu.revision, h.told
    answer = started(h, kept_["id"])
    assert h.rings() == "28.95" and h.prices() == (D("27.45"), D("1.50"))
    assert (h.menu.revision, h.told) == (revision + 1, told + 1)  # one save, told to the screens as a save is
    assert h.heard == ["menu", "prices_ahead"]  # the menu changed, and so did the list of what waits
    # the answer is what the screen reads from now on: nothing waits, and nothing ran
    assert set(answer) == {"started", "waiting", "ran", "revision", "kinds"} and answer == {
        "started": kept_["id"],
        **read(h),
    }
    assert (answer["waiting"], answer["ran"], answer["revision"]) == ([], [], h.menu.revision)
    # and what the hub keeps of the set says whose press it was, and the day it is on the menu from
    (row,) = h.menu._ahead._rows
    assert [(change["by"], change["day"], change.get("early")) for change in row.kept.changes] == [
        ("Mike (s3)", {"was": NEW_YEARS_EVE, "now": THE_ELEVENTH}, True)
    ]
    assert (row.kept.day, row.started_save) == (date(2026, 12, 11), h.menu.revision)


def test_nothing_more_happens_on_the_day_the_prices_were_kept_for():
    h = Hub()
    kept_ = waiting_hub(h)
    started(h, kept_["id"])
    revision, told = h.menu.revision, h.told
    h.at = EVE_DAWN
    assert h.waiting() == [] and h.rings() == "28.95" and (h.menu.revision, h.told) == (revision, told)


def test_a_stretch_started_at_a_press_keeps_its_last_day_and_its_end_waits():
    h = Hub()
    kept_ = held_for_the_holiday(h, name="New Year's Eve")
    del h.heard[:]
    answer = started(h, kept_["id"])
    assert h.rings() == "28.95" and h.heard == ["menu", "prices_ahead"]
    (back,) = answer["waiting"]
    # the prices the menu had come back the day after the last day it was kept with, under its name
    assert (back["day"], back["back_from"], back["last"], back["name"]) == (
        THE_SECOND,
        THE_ELEVENTH,
        None,
        "New Year's Eve",
    )
    assert [(line["id"], line["was"], line["now"]) for line in back["sizes"]] == [("GTC:quart", "27.45", "24.95")]
    assert [(line["id"], line["was"], line["now"]) for line in back["options"]] == [("rice:brown", "1.50", "1.00")]
    assert (back["by"], back["id"]) == ("Mike", kept_["id"] + 1) and answer["ran"] == []
    # nothing more on the day they were kept for; on the day after the last, the prices come back by themselves
    revision = h.menu.revision
    h.at = EVE_DAWN
    assert [one["id"] for one in h.waiting()] == [back["id"]] and h.menu.revision == revision
    h.at = SECOND_DAWN
    assert h.waiting() == [] and h.rings() == "25.95"
    (over,) = ran(h)
    assert (over["id"], over["day"], over["last"], over["name"]) == (
        kept_["id"],
        THE_ELEVENTH,
        THE_FIRST,
        "New Year's Eve",
    )


def test_a_stretch_started_at_a_press_is_ended_at_a_press_like_any_that_runs():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    (back,) = started(h, kept_["id"])["waiting"]
    h.at = EVENING + timedelta(days=2)
    answer = ended(h, back["id"])
    assert h.rings() == "25.95" and answer["waiting"] == []
    assert [(one["id"], one["day"], one["last"]) for one in answer["ran"]] == [
        (kept_["id"], THE_ELEVENTH, "2026-12-13")
    ]


def test_started_in_the_small_hours_the_day_is_the_day_whose_service_it_was():
    """Half past one at night is still the evening's service, as the day's own start counts a day."""
    h = Hub()
    kept_ = held_for_the_holiday(h)
    h.at = datetime(2026, 12, 12, 1, 30, tzinfo=EASTERN)
    (back,) = started(h, kept_["id"])["waiting"]
    assert back["back_from"] == THE_ELEVENTH


def test_only_the_prices_the_list_shows_start_and_a_price_typed_since_is_replaced():
    h = Hub()
    kept_ = waiting_hub(h, QUART, BROWN, ROLL)
    by_hand(h, "GTC:quart", "26.00")  # typed since they were kept: the list says the menu has it
    gone = ahead.copy_of(h.menu.defs)
    del gone.variants["EGGROLL:regular"]
    h.menu.save(gone, actor="Holly (s4)")
    (shown,) = h.waiting()
    assert [(line["id"], line["was"], line["now"]) for line in shown["sizes"]] == [("GTC:quart", "26.00", "27.45")]
    started(h, kept_["id"])
    assert h.prices() == (D("27.45"), D("1.50")) and "EGGROLL:regular" not in h.menu.defs.variants


def test_what_comes_back_after_a_stretch_started_early_is_what_the_menu_had_at_the_press():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    by_hand(h, "GTC:quart", "26.00")  # typed after the stretch was kept: that is the price from before now
    (back,) = started(h, kept_["id"])["waiting"]
    assert [(line["was"], line["now"]) for line in back["sizes"]] == [("27.45", "26.00")]


def test_once_started_its_dishes_wait_for_nothing_and_new_prices_can_be_kept_for_them():
    h = Hub()
    kept_ = waiting_hub(h)
    assert refusal(h.keep("2027-02-01", {**QUART, "price": "29.00"}))[:2] == (409, "already_waits")
    started(h, kept_["id"])
    again = h.kept("2027-02-01", {**QUART, "price": "29.00"})
    assert [(line["was"], line["now"]) for line in again["sizes"]] == [("27.45", "29.00")]


def test_a_menu_saved_since_the_list_was_read_starts_nothing():
    h = Hub()
    kept_ = waiting_hub(h)
    seen = read(h)
    by_hand(h, "TEA:pot", "2.25")  # another dish altogether: the list was read against another menu
    del h.heard[:]
    revision, told = h.menu.revision, h.told
    answer = start(h, kept_["id"], as_listed(kept_), seen["revision"])
    assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": revision}})
    assert h.rings() == "25.95" and (h.menu.revision, h.told, h.heard) == (revision, told, [])
    assert [one["id"] for one in h.waiting()] == [kept_["id"]]
    # read again, the same press starts it
    assert started(h, kept_["id"])["waiting"] == []


def test_a_set_changed_since_the_list_was_read_starts_nothing():
    """At another terminal somebody typed another price into the set, or took one out: what this screen
    showed is not what would start."""
    h = Hub()
    kept_ = waiting_hub(h)
    shown, revision = as_listed(kept_), read(h)["revision"]
    h.changed(kept_["id"], {"kind": "size", "id": "GTC:quart", "price": "28.00"})
    del h.heard[:]
    answer = start(h, kept_["id"], shown, revision)
    assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": revision}})
    assert h.rings() == "25.95" and h.heard == []
    h.changed(kept_["id"], {"kind": "option", "id": "rice:brown", "price": None})  # taken out
    assert start(h, kept_["id"], shown, revision).status_code == 409
    # with what the list says now, they start: the quart as it was changed, and the rice as it was
    assert started(h, kept_["id"])["waiting"] == [] and h.prices() == (D("28.00"), D("1.00"))


@pytest.mark.parametrize("less", ["revision", "prices"])
def test_a_press_that_does_not_say_what_was_shown_starts_nothing(less: str):
    h = Hub()
    kept_ = waiting_hub(h)
    body = {"revision": read(h)["revision"], "prices": as_listed(kept_)}
    del body[less]
    answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/start", json=body, headers=h.manager)
    assert answer.status_code == 422 and h.rings() == "25.95" and h.heard == []


def test_a_list_that_does_not_read_starts_nothing():
    h = Hub()
    kept_ = waiting_hub(h)
    status, word, words = refusal(start(h, kept_["id"], [{"kind": "size", "id": "GTC:quart", "price": "free"}]))
    assert (status, word, words) == (422, "bad_price", "size 'GTC:quart': 'free' is not a price.")
    assert h.rings() == "25.95" and h.heard == []


def test_prices_that_come_back_are_not_started_this_way_and_the_hub_says_how():
    h = Hub()
    kept_ = held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = h.waiting()
    del h.heard[:]
    assert refusal(start(h, back["id"])) == (409, "comes_back", COMES_BACK)
    assert h.rings() == "28.95" and h.heard == [] and [one["id"] for one in h.waiting()] == [back["id"]]
    # the stretch itself is on the menu
    assert refusal(start(h, kept_["id"], as_listed(kept_)))[:2] == (409, "started")


def test_where_the_menu_has_those_prices_already_there_is_nothing_to_start():
    h = Hub()
    kept_ = waiting_hub(h, QUART)
    by_hand(h, "GTC:quart", "27.45")
    del h.heard[:]
    for shown in ([], as_listed(kept_)):
        assert refusal(start(h, kept_["id"], shown)) == (422, "nothing_new", NOTHING)
    assert h.heard == [] and [one["id"] for one in h.waiting()] == [kept_["id"]]


def test_a_set_that_was_taken_back_or_never_was_is_not_started():
    h = Hub()
    kept_ = waiting_hub(h)
    assert refusal(start(h, kept_["id"] + 7))[:2] == (404, "no_such_set")
    assert h.back(kept_["id"]).status_code == 200
    del h.heard[:]
    status, word, words = refusal(start(h, kept_["id"], as_listed(kept_)))
    assert (status, word, words) == (404, "no_such_set", "Those prices do not wait any more.")
    assert h.rings() == "25.95" and h.heard == []


def test_prices_that_started_already_are_not_started_a_second_time():
    h = Hub()
    kept_ = waiting_hub(h)
    seen = read(h)
    started(h, kept_["id"])
    del h.heard[:]
    revision = h.menu.revision
    for expect in (seen["revision"], revision):
        again = start(h, kept_["id"], as_listed(kept_), expect)
        assert refusal(again)[:2] == (409, "started")
    assert (h.menu.revision, h.heard) == (revision, []) and h.rings() == "28.95"


def test_prices_that_started_by_themselves_meanwhile_are_not_started():
    """The list was read the night before their day, and the press comes after four in the morning: the day
    has started them, as it starts every set, before the press is looked at."""
    h = Hub()
    kept_ = waiting_hub(h)
    h.at = datetime(2026, 12, 30, 23, 0, tzinfo=EASTERN)
    seen = read(h)
    h.at = EVE_DAWN
    answer = h.c.post(
        f"/admin/menu/prices-ahead/{kept_['id']}/start",
        json={"revision": seen["revision"], "prices": as_listed(kept_)},
        headers=h.manager,
    )
    assert refusal(answer)[:2] == (409, "started") and h.rings() == "28.95"
    (row,) = h.menu._ahead._rows
    assert row.kept.changes == () and row.kept.day == EVE  # started by its day, in nobody's name but the keeper's


def test_only_whoever_may_change_the_menu_starts_prices():
    h = Hub()
    kept_ = waiting_hub(h)
    body = {"revision": read(h)["revision"], "prices": as_listed(kept_)}
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    for headers in ({}, amy):
        answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/start", json=body, headers=headers)
        assert answer.status_code == 401
    assert h.rings() == "25.95" and h.heard == []
    # a host who was handed the reports has a back-office session, and it starts no price: that is the menu's
    assert h.c.put("/settings/powers", json={"roles": {"reports": ["host"]}}, headers=h.manager).status_code == 200
    holly = office(h.c, pin="3333")
    del h.heard[:]
    answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/start", json=body, headers=holly)
    assert (answer.status_code, answer.json()["detail"]) == (
        403,
        {"error": "not_allowed", "role": "host", "power": "menu"},
    )
    assert h.rings() == "25.95" and h.heard == []
    # handed the menu, the same session starts them, and the set says it was her press
    assert h.c.put("/settings/powers", json={"roles": {"menu": ["host"]}}, headers=h.manager).status_code == 200
    answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/start", json=body, headers=holly)
    assert answer.status_code == 200 and h.rings() == "28.95"
    (row,) = h.menu._ahead._rows
    assert [change["by"] for change in row.kept.changes] == ["Holly (s4)"]


def test_a_standby_hub_starts_nothing_and_says_so(monkeypatch):
    h = Hub()
    kept_ = waiting_hub(h)

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("the menu's database is a standby")

    monkeypatch.setattr(h.menu._ahead, "ahead_now", standby)
    answer = start(h, kept_["id"])
    assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}})
    assert h.rings() == "25.95" and h.heard == []


def test_prices_the_menu_would_not_take_start_nothing_and_the_hub_says_so_in_words(monkeypatch):
    h = Hub()
    kept_ = waiting_hub(h)

    def will_not(*args: Any, **more: Any) -> Any:
        raise ahead.CannotStart("the prices started at a press could not be written")

    monkeypatch.setattr(h.menu._ahead, "ahead_now", will_not)
    status, word, words = refusal(start(h, kept_["id"]))
    assert (status, word) == (409, "cannot_start")
    assert words == (
        "The hub could not put those prices on the menu, so nothing was changed. "
        "Type the prices you want in their boxes and press Save."
    )
    assert h.heard == []


def test_the_other_sets_that_wait_are_left_as_they_are():
    h = Hub()
    valentines = h.kept("2027-02-13", ROLL, last="2027-02-14")
    kept_ = waiting_hub(h)
    answer = started(h, kept_["id"])
    assert answer["waiting"] == [valentines] and answer["ran"] == []


def test_an_end_asked_of_prices_that_wait_for_their_first_day_is_still_refused():
    """The two calls are two things: what waits for its first day is not ended, and is not started by the
    call that ends."""
    h = Hub()
    kept_ = waiting_hub(h)
    assert refusal(end(h, kept_["id"]))[:2] == (409, "not_running")
    assert h.rings() == "25.95" and [one["id"] for one in h.waiting()] == [kept_["id"]]


# --- the prices that changed ---------------------------------------------------------------------------------------


def test_a_save_that_started_prices_at_a_press_says_so_and_ends_nothing():
    later = MORNING + timedelta(days=2)
    pressed = {"at": "2026-12-11T19:30:00-05:00", "by": "Holly (s4)", "day": {}, "early": True}
    made = saves(
        [
            logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
            logged(21, later, "WINGS", "6pc", "6 pieces", "10.95", "11.95", actor="Holly (s4)"),
        ],
        menu(),
        ahead={12: SAVED, 21: SAVED},
        changed={21: pressed},
    )
    assert [(save["save"], save["ahead_early"], save["ahead_back_from"], save["by"]) for save in made] == [
        (21, True, None, "Holly"),  # the save of the press, by whoever pressed: it ends no stretch
        (12, False, None, "Mike"),  # started by itself on its day
    ]
    assert (made[0]["ahead_changed"], made[0]["ahead_changed_by"]) == (pressed["at"], "Holly")


# --- on a database -----------------------------------------------------------------------------------------------


def sets() -> list[dict[str, Any]]:
    """Every set of the table, in the order they were kept."""
    return rows("SELECT * FROM prices_ahead ORDER BY id")


@needs_database
def test_on_a_database_the_start_is_a_save_by_whoever_pressed_and_the_row_says_what_was_done(stored: Hub):  # noqa: F811
    h = stored
    kept_ = waiting_hub(h)
    before = h.menu.revision
    revision = read(h)["revision"]
    answer = h.menu.start_ahead(kept_["id"], shown=as_listed(kept_), expect=revision, actor="Holly (s4)")
    assert isinstance(answer, dict) and (answer["started"], answer["waiting"], answer["ran"]) == (kept_["id"], [], [])
    assert h.rings() == "28.95" and h.menu.revision > before
    # the save is in the menu's log in the name of whoever pressed, not of whoever kept the prices
    logged_ = rows("SELECT DISTINCT actor, table_name FROM audit_log WHERE id > %s ORDER BY table_name", before)
    assert logged_ == [
        {"actor": "Holly (s4)", "table_name": "item_variant"},
        {"actor": "Holly (s4)", "table_name": "modifier_option"},
    ]
    (row,) = sets()  # kept with no last day: nothing comes back, and no second set is written
    assert (row["id"], row["starts_on"], row["ends_on"], row["back_of"]) == (kept_["id"], TODAY, None, None)
    assert row["started_at"] is not None and row["started_save"] == h.menu.revision
    assert (row["back_at"], row["saved_by"]) == (None, "Mike (s3)")
    (change,) = row["changes"]
    assert {**change, "at": None} == {
        "at": None,
        "by": "Holly (s4)",
        "day": {"was": NEW_YEARS_EVE, "now": THE_ELEVENTH},
        "early": True,
    }
    assert datetime.fromisoformat(change["at"]) == row["started_at"]  # one moment: one transaction


@needs_database
def test_on_a_database_a_stretch_started_at_a_press_has_its_end_kept_with_it(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h, name="New Year's Eve")
    del h.heard[:]
    answer = started(h, kept_["id"])
    assert answer == {"started": kept_["id"], **read(h)} and h.heard == ["menu", "prices_ahead"]
    stretch_, back = sets()
    assert (stretch_["id"], stretch_["starts_on"], stretch_["ends_on"]) == (kept_["id"], TODAY, LAST)
    assert stretch_["started_at"] is not None and [change["early"] for change in stretch_["changes"]] == [True]
    # the prices the menu had, for the day after the last, in the name of whoever kept the stretch
    assert (back["starts_on"], back["back_of"], back["back_from"], back["ends_on"]) == (AFTER, kept_["id"], TODAY, None)
    assert (back["saved_by"], back["saved_at"], back["name"]) == ("Mike (s3)", stretch_["saved_at"], "New Year's Eve")
    assert (back["started_at"], back["back_at"], back["changes"]) == (None, None, [])
    assert sorted((price["id"], price["price"]) for price in back["prices"]) == [
        ("GTC:quart", "24.95"),
        ("rice:brown", "1.00"),
    ]
    (waits_,) = answer["waiting"]
    assert (waits_["id"], waits_["day"], waits_["back_from"], waits_["name"]) == (
        back["id"],
        THE_SECOND,
        THE_ELEVENTH,
        "New Year's Eve",
    )
    # nothing more on the day it was kept for, and on the day after the last the prices come back by themselves
    revision = h.menu.revision
    h.at = EVE_DAWN
    assert [one["id"] for one in h.waiting()] == [back["id"]] and h.menu.revision == revision
    h.at = SECOND_DAWN
    assert h.waiting() == [] and h.rings() == "25.95"
    assert [(one["id"], one["day"], one["last"]) for one in ran(h)] == [(kept_["id"], THE_ELEVENTH, THE_FIRST)]


@needs_database
def test_on_a_database_a_stretch_with_no_name_has_its_end_kept_with_none(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    started(h, kept_["id"])
    _, back = sets()
    assert (back["name"], back["back_of"], back["back_from"]) == (None, kept_["id"], TODAY)


@needs_database
def test_on_a_database_a_stretch_started_at_a_press_is_ended_at_a_press(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    (back,) = started(h, kept_["id"])["waiting"]
    h.at = EVENING + timedelta(days=2)
    answer = ended(h, back["id"])
    assert h.rings() == "25.95" and answer["waiting"] == []
    assert [(one["id"], one["last"]) for one in answer["ran"]] == [(kept_["id"], "2026-12-13")]
    assert [(row["starts_on"], row["ends_on"]) for row in sets()] == [
        (TODAY, date(2026, 12, 13)),
        (date(2026, 12, 13), None),
    ]


@needs_database
def test_on_a_database_a_second_press_finds_the_prices_on_the_menu(stored: Hub):  # noqa: F811
    h = stored
    kept_ = waiting_hub(h)
    started(h, kept_["id"])
    revision = h.menu.revision
    again = h.c.post(
        f"/admin/menu/prices-ahead/{kept_['id']}/start",
        json={"revision": revision, "prices": as_listed(kept_)},
        headers=h.manager,
    )
    assert refusal(again)[:2] == (409, "started") and h.menu.revision == revision and len(sets()) == 1


@needs_database
def test_on_a_database_the_prices_that_changed_say_the_save_was_an_early_start_and_whose(stored: Hub):  # noqa: F811
    h = stored
    kept_ = waiting_hub(h)
    h.menu.start_ahead(kept_["id"], shown=as_listed(kept_), expect=read(h)["revision"], actor="Holly (s4)")
    (newest,) = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert (newest["by"], newest["ahead_early"], newest["ahead_back_from"]) == ("Holly", True, None)
    assert (newest["ahead_changed_by"], newest["up"], newest["down"]) == ("Holly", 2, 0)
    assert newest["ahead"] is not None  # kept ahead: it says when


@needs_database
def test_on_a_database_what_is_not_as_shown_or_against_another_menu_writes_nothing(stored: Hub):  # noqa: F811
    h = stored
    kept_ = held_for_the_holiday(h)
    del h.heard[:]
    shown, revision = as_listed(kept_), read(h)["revision"]
    was = sets()
    log = rows("SELECT count(*) AS n FROM audit_log")
    with pytest.raises(ahead.NotAsShown):
        h.menu.start_ahead(kept_["id"], shown=shown[:1], expect=revision, actor="Holly (s4)")
    with pytest.raises(StaleMenu):
        h.menu.start_ahead(kept_["id"], shown=shown, expect=revision - 1, actor="Holly (s4)")
    assert sets() == was and rows("SELECT count(*) AS n FROM audit_log") == log and h.rings() == "25.95"
    # through the call, both are the one refusal a screen reads its list again for
    for body in ({"revision": revision, "prices": shown[:1]}, {"revision": revision - 1, "prices": shown}):
        answer = h.c.post(f"/admin/menu/prices-ahead/{kept_['id']}/start", json=body, headers=h.manager)
        assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": revision}})
    assert sets() == was and h.heard == []


@needs_database
def test_on_a_database_a_set_that_is_none_to_start_is_told_apart(stored: Hub):  # noqa: F811
    h = stored
    waits_ = h.kept("2027-02-01", ROLL)
    kept_ = held_for_the_holiday(h)
    h.at = EVE_DAWN
    (back,) = [one for one in h.waiting() if one["back_from"] == NEW_YEARS_EVE]
    assert refusal(start(h, back["id"])) == (409, "comes_back", COMES_BACK)
    assert refusal(start(h, kept_["id"], as_listed(kept_)))[:2] == (409, "started")  # it is on the menu
    assert refusal(start(h, back["id"] + 1000))[:2] == (404, "no_such_set")
    assert h.back(waits_["id"]).status_code == 200
    assert refusal(start(h, waits_["id"], as_listed(waits_)))[:2] == (404, "no_such_set")
    assert h.rings() == "28.95" and [row["started_at"] is None for row in sets()] == [True, False, True]
    assert len(sets()) == 3  # and nothing was kept to come back for any of them


@needs_database
def test_on_a_database_only_the_set_that_is_started_is_another(stored: Hub):  # noqa: F811
    h = stored
    valentines = h.kept("2027-02-13", ROLL, last="2027-02-14")
    kept_ = held_for_the_holiday(h)
    (was,) = [row for row in sets() if row["id"] == valentines["id"]]
    started(h, kept_["id"])
    (now,) = [row for row in sets() if row["id"] == valentines["id"]]
    assert now == was and len(sets()) == 3
    assert sorted(one["id"] for one in h.waiting()) == [valentines["id"], kept_["id"] + 1]


@needs_database
def test_on_a_database_prices_the_menu_cannot_take_start_nothing(stored: Hub):  # noqa: F811
    """The menu's tables refuse a price of the set: a rule put on the table for this test stands for
    whatever a database may come to hold against a row. The whole start is undone, the end of the stretch
    with it, and the call says so."""
    import psycopg

    h = stored
    kept_ = held_for_the_holiday(h)
    del h.heard[:]
    was, before = sets(), h.menu.revision
    with psycopg.connect(DSN) as conn:
        conn.execute("ALTER TABLE item_variant ADD CONSTRAINT under_27 CHECK (base_price < 27 OR code <> 'quart')")
    try:
        assert refusal(start(h, kept_["id"]))[:2] == (409, "cannot_start")
    finally:
        with psycopg.connect(DSN) as conn:
            conn.execute("ALTER TABLE item_variant DROP CONSTRAINT under_27")
    assert sets() == was and h.menu.revision == before and h.rings() == "25.95" and h.heard == []
    assert rows("SELECT count(*) AS n FROM audit_log WHERE id > %s", before) == [{"n": 0}]
    assert [one["back_from"] for one in started(h, kept_["id"])["waiting"]] == [THE_ELEVENTH] and h.rings() == "28.95"


@needs_database
def test_a_database_that_takes_no_writes_starts_nothing(stored: Hub):  # noqa: F811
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
        answer = start(h, kept_["id"])
        assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}}) and h.heard == []
    finally:
        h.menu.store = writer
        standby.close()
    assert sets() == was and h.rings() == "25.95"
