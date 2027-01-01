"""Ending a stretch of days before its last day (docs/prices-ahead.md, "End holiday prices early"): the
prices that come back after it wait as a set, and whoever may change the menu can have that set start now,
at a press, in place of on its day. It is the one start that is somebody's doing and not the day's, so
nothing is put on the menu that the one who pressed did not see: the call carries what the screen showed, and
the hub puts exactly that on the menu, or nothing.

The rules first (`pos.menu.ahead`: `moves`, `shown_of`, `ended`), then what is kept in memory, then a hub that
keeps its menu in memory (`POST /admin/menu/prices-ahead/{id}/now`), "the prices that changed", and the same
on PostgreSQL, where the end is a save in the menu's own log in the name of whoever pressed.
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
from .test_prices_ahead import SAVED, kept, option, refused, size
from .test_prices_ahead_api import (
    BROWN,
    DSN,
    EASTERN,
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
from .test_prices_ran import as_listed, by_hand, ran, read, with_psycopg

EVE_NIGHT = datetime(2026, 12, 31, 21, 0, tzinfo=EASTERN)
"""Nine in the evening of New Year's Eve: the holiday prices ring, and their last day is tomorrow."""

NOT_STARTED = "Those prices have not started, so there is nothing to end. To drop them, take them back."
NOTHING = "Ending these prices now would change nothing: the menu has the prices from before already."

# --- the rules: what a set would put on the menu, and what a screen showed ---------------------------------------


def test_what_a_set_would_change_is_each_price_the_menu_has_another_for():
    one = coming_back(2, size("GTC:quart", "20.00"), option("addons:shrimp", "3.00"), size("WINGS:6pc", "9.5"))
    assert ahead.moves(menu(), one.prices) == {
        ("size", "GTC:quart"): D("20.00"),
        ("option", "addons:shrimp"): D("3.00"),
        ("size", "WINGS:6pc"): D("9.50"),
    }


def test_what_is_gone_from_the_menu_or_at_that_price_already_is_nothing_it_would_change():
    one = coming_back(2, size("GTC:quart", "20.00"), size("WINGS:6pc", "9.00"), option("addons:shrimp", "3.00"))
    defs = menu()
    del defs.variants["WINGS:6pc"]  # gone since
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], base_price=D("20"))  # typed by hand since
    defs.options["addons:shrimp"] = replace(defs.options["addons:shrimp"], price_mode="free")  # nobody is charged
    assert ahead.moves(defs, one.prices) == {}
    # what it is, is what a list shows of the set: the same lines, at the same prices
    shown = ahead.listed([one], menu())[0]
    assert ahead.moves(menu(), one.prices) == {
        **{("size", line["id"]): D(line["now"]) for line in shown["sizes"]},
        **{("option", line["id"]): D(line["now"]) for line in shown["options"]},
    }


def test_a_row_that_does_not_read_as_a_price_is_nothing_it_would_change():
    rows_ = [{"kind": "size", "id": "GTC:quart", "price": "a lot"}, {"kind": "dish", "id": "GTC", "price": "1.00"}]
    assert ahead.moves(menu(), [*rows_, {"kind": "size", "id": 7, "price": "1.00"}]) == {}


def test_what_a_screen_showed_is_read_by_what_each_price_is_of():
    assert ahead.shown_of([size("GTC:quart", "20.00"), option("addons:shrimp", "3"), size("WINGS:6pc", 9.5)]) == {
        ("size", "GTC:quart"): D("20.00"),
        ("option", "addons:shrimp"): D("3.00"),
        ("size", "WINGS:6pc"): D("9.50"),
    }
    assert ahead.shown_of([]) == {}  # a screen that showed no line says so


@pytest.mark.parametrize("sent", [None, "GTC:quart", b"20.00", 20, {"kind": "size"}])
def test_what_is_no_list_was_not_shown(sent: object):
    with refused("bad_price") as said:
        ahead.shown_of(sent)
    assert said.value.message == "No prices were sent."


@pytest.mark.parametrize(
    ("row", "words"),
    [
        ("GTC:quart", "A price was sent for neither a size nor an option."),
        ({"kind": "dish", "id": "GTC", "price": "20.00"}, "A price was sent for neither a size nor an option."),
        ({"kind": "size", "id": 7, "price": "20.00"}, "A price was sent for neither a size nor an option."),
        ({"kind": "size", "id": "GTC:quart"}, "size 'GTC:quart': None is not a price."),
        ({"kind": "size", "id": "GTC:quart", "price": "1e3"}, "size 'GTC:quart': '1e3' is not a price."),
        ({"kind": "option", "id": "rice:fried", "price": "-1"}, "option 'rice:fried': '-1' is not a price."),
        ({"kind": "size", "id": "GTC:quart", "price": "20.005"}, "size 'GTC:quart': '20.005' is not a price."),
    ],
)
def test_a_line_that_does_not_read_was_not_shown(row: object, words: str):
    with refused("bad_price") as said:
        ahead.shown_of([size("WINGS:6pc", "9.00"), row])
    assert said.value.message == words


def test_a_line_shown_twice_was_not_shown():
    with refused("bad_price") as said:
        ahead.shown_of([size("GTC:quart", "20.00"), size("GTC:quart", "21.00")])
    assert said.value.message == "size 'GTC:quart' was sent twice."
    # a size and an option are two things, whatever they are called
    assert len(ahead.shown_of([size("x", "1.00"), option("x", "1.00")])) == 2


# --- the rules: what may be ended now ----------------------------------------------------------------------------


def test_prices_that_come_back_may_start_now_where_they_are_what_was_shown():
    one = coming_back(2, size("GTC:quart", "20.00"), option("addons:shrimp", "3.00"))
    ahead.ended(one, menu(), [size("GTC:quart", "20.00"), option("addons:shrimp", "3.00")])
    # the order of the lines and how an amount is written are no difference
    ahead.ended(one, menu(), [option("addons:shrimp", "3"), size("GTC:quart", 20)])


@pytest.mark.parametrize(
    "shown",
    [
        [size("GTC:quart", "20.00")],  # a line is missing: it would come back unseen
        [size("GTC:quart", "20.00"), option("addons:shrimp", "3.00"), size("WINGS:6pc", "9.00")],  # one too many
        [size("GTC:quart", "20.01"), option("addons:shrimp", "3.00")],  # another amount, by a cent
        [size("GTC:quart", "20.00"), size("addons:shrimp", "3.00")],  # an option shown as a size
        [size("GTC:pint", "20.00"), option("addons:shrimp", "3.00")],  # another size
        [],  # nothing was shown
    ],
)
def test_prices_that_are_not_the_ones_shown_do_not_start(shown: list[dict[str, object]]):
    one = coming_back(2, size("GTC:quart", "20.00"), option("addons:shrimp", "3.00"))
    with pytest.raises(ahead.NotAsShown):
        ahead.ended(one, menu(), shown)


def test_what_was_shown_is_held_against_the_menu_as_it_stands_now():
    """A dish of the set is gone from the menu since the screen read it: it would not come back, and the
    screen showed that it would."""
    one = coming_back(2, size("GTC:quart", "20.00"), size("WINGS:6pc", "9.00"))
    shown = [size("GTC:quart", "20.00"), size("WINGS:6pc", "9.00")]
    ahead.ended(one, menu(), shown)
    defs = menu()
    del defs.variants["WINGS:6pc"]
    with pytest.raises(ahead.NotAsShown):
        ahead.ended(one, defs, shown)
    ahead.ended(one, defs, shown[:1])


def test_prices_that_have_not_started_end_nothing_and_are_not_started_now():
    for waits in (kept(1, EVE, size("GTC:quart", "32.00")), stretch(1)):
        with refused("not_running") as said:
            ahead.ended(waits, menu(), [size("GTC:quart", "32.00")])
        assert said.value.message == NOT_STARTED


def test_prices_that_would_change_nothing_are_not_started_now():
    one = coming_back(2, size("GTC:quart", "20.00"))
    defs = menu()
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], base_price=D("20.00"))
    for shown in ([], [size("GTC:quart", "20.00")]):
        with refused("nothing_new") as said:
            ahead.ended(one, defs, shown)
        assert said.value.message == NOTHING


def test_what_was_shown_is_read_before_anything_is_held_against_it():
    with refused("bad_price"):
        ahead.ended(stretch(1), menu(), "everything")
    with refused("bad_price"):
        ahead.ended(coming_back(2), menu(), [{"kind": "size", "id": "GTC:quart", "price": "free"}])


# --- in memory ---------------------------------------------------------------------------------------------------

STARTED_AT = datetime(2026, 12, 31, 4, 0, tzinfo=EASTERN)
PRESSED = datetime(2026, 12, 31, 21, 0, tzinfo=EASTERN)


def nothing(waiting: Any) -> None:
    """Nothing is held against the sets that wait."""


def running(first: date = EVE, last: date = LAST) -> tuple[InMemory, Kept, Kept]:
    """In memory: a stretch that started, and the prices that come back after it, which wait."""
    sets = InMemory()
    one = sets.ahead_keep(
        first, "Mike (s3)", ahead.asked(menu(), [size("GTC:quart", "32.00")]), SAVED, nothing, last=last
    )
    sets.ahead_started(one.id, STARTED_AT, 7, ahead.before(menu(), one.prices))
    (back,) = sets.ahead_waiting()
    return sets, one, back


def test_in_memory_prices_that_come_back_are_started_at_a_press_and_say_whose():
    sets, one, back = running()
    seen: list[Kept] = []
    after = sets.ahead_now(back.id, "Holly (s4)", PRESSED, EVE, lambda kept_: (seen.append(kept_), 12)[1])
    assert seen == [back]  # what was put on the menu is the set as it stood
    assert isinstance(after, Kept) and (after.id, after.day, after.prices) == (back.id, EVE, back.prices)
    assert after.changes == (
        {
            "at": PRESSED.isoformat(),
            "by": "Holly (s4)",
            "day": {"was": "2027-01-02", "now": "2026-12-31"},
            "early": True,
        },
    )
    assert sets.ahead_waiting() == []  # it waits no longer
    (row,) = [row for row in sets._rows if row.kept.id == back.id]
    assert (row.started_at, row.started_save, row.back_at) == (PRESSED, 12, None)
    # the stretch ended that day: its last day is the day of the press
    assert [row.kept.last for row in sets._rows if row.kept.id == one.id] == [EVE]


def test_in_memory_a_stretch_ended_at_a_press_ran_from_that_moment_on():
    sets, one, back = running()
    assert sets.ahead_ran(EVE, 12) == [] and sets.ahead_ran(LAST, 12) == []  # it runs
    sets.ahead_now(back.id, "Mike (s3)", PRESSED, EVE, lambda kept_: 12)
    (over,) = sets.ahead_ran(EVE, 12)  # the same day: its prices are off the menu
    assert (over.id, over.day, over.last) == (one.id, EVE, EVE)
    assert [again.id for again in sets.ahead_ran(LAST, 12)] == [one.id]


def test_in_memory_a_stretch_of_one_day_that_runs_today_did_not_run_yet():
    """Its last day is today, as that of a stretch ended at a press is: but its prices are on the menu, and
    what comes back after it waits."""
    sets, one, back = running(last=EVE)
    assert (one.last, back.day) == (EVE, LAST)
    assert sets.ahead_ran(EVE, 12) == []
    assert [over.id for over in sets.ahead_ran(LAST, 12)] == [one.id]


def test_in_memory_a_stretch_ended_on_a_later_day_has_that_day_as_its_last():
    sets, one, back = running(last=date(2027, 1, 5))
    sets.ahead_now(back.id, "Mike (s3)", PRESSED + timedelta(days=2), AFTER, lambda kept_: 12)
    (over,) = sets.ahead_ran(AFTER, 12)
    assert (over.id, over.day, over.last) == (one.id, EVE, AFTER)


def test_in_memory_a_stretch_whose_end_was_moved_past_its_last_day_keeps_that_day():
    """The day the prices come back was moved on, to January 5: the stretch still says the last day it was
    kept with, as it does when its end comes by itself. Ended on the 4th, it says no later day."""
    sets, one, back = running()
    sets.ahead_change(back.id, "Mike (s3)", PRESSED, lambda kept_: (date(2027, 1, 5), list(kept_.prices), {"day": {}}))
    sets.ahead_now(back.id, "Mike (s3)", PRESSED + timedelta(days=4), date(2027, 1, 4), lambda kept_: 12)
    assert [(over.id, over.last) for over in sets.ahead_ran(date(2027, 1, 4), 12)] == [(one.id, LAST)]


def test_in_memory_only_the_stretch_it_ends_has_another_last_day():
    sets, one, back = running()
    other = sets.ahead_keep(date(2027, 2, 13), "Mike (s3)", ahead.asked(menu(), [size("WINGS:6pc", "12.00")]), SAVED,
                            nothing, last=date(2027, 2, 14))  # fmt: skip
    sets.ahead_now(back.id, "Mike (s3)", PRESSED, EVE, lambda kept_: 12)
    assert {row.kept.id: row.kept.last for row in sets._rows} == {
        one.id: EVE,
        back.id: None,
        other.id: date(2027, 2, 14),
    }
    assert [waits.id for waits in sets.ahead_waiting()] == [other.id]


def test_in_memory_what_is_refused_while_it_is_put_on_the_menu_leaves_everything_as_it_was():
    sets, one, back = running()

    def refuses(kept_: Kept) -> int:
        raise ahead.NotAsShown("not what was shown")

    with pytest.raises(ahead.NotAsShown):
        sets.ahead_now(back.id, "Mike (s3)", PRESSED, EVE, refuses)
    assert sets.ahead_waiting() == [back] and sets.ahead_ran(EVE, 12) == []
    assert [row.kept.last for row in sets._rows if row.kept.id == one.id] == [LAST]


def test_in_memory_a_set_that_started_was_taken_back_or_never_was_is_not_started_now():
    sets, one, back = running()
    put: list[Kept] = []

    def never(kept_: Kept) -> int:
        put.append(kept_)
        return 12

    assert sets.ahead_now(one.id, "Mike (s3)", PRESSED, EVE, never) == ahead.STARTED  # the stretch itself: it runs
    assert sets.ahead_now(99, "Mike (s3)", PRESSED, EVE, never) == ahead.UNKNOWN
    sets.ahead_back(back.id, "Mike (s3)", PRESSED)
    assert sets.ahead_now(back.id, "Mike (s3)", PRESSED, EVE, never) == ahead.UNKNOWN
    assert put == []
    # and one that was started at a press is not started a second time
    sets, one, back = running()
    sets.ahead_now(back.id, "Mike (s3)", PRESSED, EVE, never)
    assert sets.ahead_now(back.id, "Mike (s3)", PRESSED, EVE, never) == ahead.STARTED and put == [back]


# --- a hub that keeps its menu in memory -------------------------------------------------------------------------


def running_hub(h: Hub, *prices: dict[str, Any], **more: Any) -> tuple[dict[str, Any], dict[str, Any]]:
    """The evening of New Year's Eve at a hub: the prices kept for it and for New Year's Day ring, and the
    prices from before wait for January 2. The stretch as it was kept, and the set that comes back."""
    kept_ = held_for_the_holiday(h, *prices, **more)
    h.at = EVE_DAWN
    h.waiting()
    h.at = EVE_NIGHT
    (back,) = [one for one in h.waiting() if one["back_from"] == NEW_YEARS_EVE]
    del h.heard[:]
    return kept_, back


def end(h: Hub, set_id: int, shown: list[dict[str, Any]] | None = None, revision: int | None = None) -> Any:
    """Asks for a stretch to be ended now as a screen does: with what it shows of the set, which is the list
    as it reads just then where nothing else is given."""
    seen = read(h)
    one = next((waits for waits in seen["waiting"] if waits["id"] == set_id), None)
    body = {
        "revision": seen["revision"] if revision is None else revision,
        "prices": shown if shown is not None else as_listed(one) if one is not None else [],
    }
    return h.c.post(f"/admin/menu/prices-ahead/{set_id}/now", json=body, headers=h.manager)


def ended(h: Hub, set_id: int) -> dict[str, Any]:
    answer = end(h, set_id)
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_a_stretch_is_ended_at_a_press_and_the_prices_from_before_ring_at_once():
    h = Hub()
    kept_, back = running_hub(h)
    assert h.rings() == "28.95" and (back["day"], [line["now"] for line in back["sizes"]]) == (THE_SECOND, ["24.95"])
    revision, told = h.menu.revision, h.told
    answer = ended(h, back["id"])
    assert h.rings() == "25.95" and h.prices() == (D("24.95"), D("1.00"))
    assert (h.menu.revision, h.told) == (revision + 1, told + 1)  # one save, told to the screens as a save is
    assert h.heard == ["menu", "prices_ahead"]  # the menu changed, and so did the list of what waits
    # the answer is what the screen reads from now on: nothing waits, and the stretch is among what ran
    assert set(answer) == {"ended", "waiting", "ran", "revision", "kinds"} and answer == {
        "ended": back["id"],
        **read(h),
    }
    assert answer["waiting"] == [] and answer["revision"] == h.menu.revision
    (over,) = answer["ran"]
    assert (over["id"], over["day"], over["last"]) == (kept_["id"], NEW_YEARS_EVE, NEW_YEARS_EVE)
    # said against the menu as it stands now: keeping it again would put the holiday prices on
    assert [(line["was"], line["now"]) for line in over["sizes"]] == [("24.95", "27.45")] and over["of"] == 2
    # and what the hub keeps of the set says whose press it was
    (row,) = [row for row in h.menu._ahead._rows if row.kept.id == back["id"]]
    assert [(change["by"], change.get("early")) for change in row.kept.changes] == [("Mike (s3)", True)]


def test_nothing_more_happens_on_the_day_the_prices_were_to_come_back():
    h = Hub()
    _, back = running_hub(h)
    ended(h, back["id"])
    revision, told = h.menu.revision, h.told
    h.at = SECOND_DAWN
    assert h.waiting() == [] and h.rings() == "25.95"
    h.at = SECOND_DAWN + timedelta(days=30)
    assert h.rings() == "25.95" and (h.menu.revision, h.told) == (revision, told)


def test_ended_in_the_small_hours_the_last_day_is_the_day_whose_service_it_was():
    """Half past one at night after New Year's Eve is still that day's service, as a start counts a day."""
    h = Hub()
    kept_, back = running_hub(h)
    h.at = datetime(2027, 1, 1, 1, 30, tzinfo=EASTERN)
    (over,) = ended(h, back["id"])["ran"]
    assert (over["id"], over["last"]) == (kept_["id"], NEW_YEARS_EVE)


def test_ended_on_its_last_day_a_stretch_keeps_that_day_and_is_listed_at_once():
    h = Hub()
    kept_, back = running_hub(h)
    h.at = datetime(2027, 1, 1, 15, 0, tzinfo=EASTERN)
    assert ran(h) == []  # the afternoon of its last day: it runs
    (over,) = ended(h, back["id"])["ran"]
    assert (over["id"], over["day"], over["last"]) == (kept_["id"], NEW_YEARS_EVE, THE_FIRST)


def test_a_stretch_whose_end_was_moved_on_keeps_the_last_day_it_was_kept_with():
    h = Hub()
    kept_, back = running_hub(h)
    h.changed(back["id"], day="2027-01-05")
    h.at = datetime(2027, 1, 3, 12, 0, tzinfo=EASTERN)
    assert [(one["id"], one["last"]) for one in ran(h)] == [(kept_["id"], THE_FIRST)] and h.rings() == "28.95"
    (over,) = ended(h, back["id"])["ran"]
    assert (over["id"], over["last"]) == (kept_["id"], THE_FIRST) and h.rings() == "25.95"


def test_only_the_prices_the_list_shows_come_back_and_a_price_typed_since_is_replaced():
    h = Hub()
    _, back = running_hub(h, QUART, BROWN, ROLL)
    by_hand(h, "GTC:quart", "30.00")  # typed during the stretch: the list says the menu has it
    gone = ahead.copy_of(h.menu.defs)
    del gone.variants["EGGROLL:regular"]
    h.menu.save(gone, actor="Holly (s4)")
    (shown,) = [one for one in h.waiting() if one["id"] == back["id"]]
    assert [(line["id"], line["was"], line["now"]) for line in shown["sizes"]] == [("GTC:quart", "30.00", "24.95")]
    ended(h, back["id"])
    assert h.prices() == (D("24.95"), D("1.00")) and "EGGROLL:regular" not in h.menu.defs.variants


def test_a_named_stretch_is_listed_under_its_name_once_it_is_ended():
    h = Hub()
    _, back = running_hub(h, name="New Year's Eve")
    assert back["name"] == "New Year's Eve"
    (over,) = ended(h, back["id"])["ran"]
    assert over["name"] == "New Year's Eve"


def test_once_ended_its_dishes_wait_for_nothing_and_it_can_be_kept_again():
    h = Hub()
    kept_, back = running_hub(h)
    assert refusal(h.keep("2027-02-01", {**QUART, "price": "26.00"}))[:2] == (409, "already_waits")
    (over,) = ended(h, back["id"])["ran"]
    again = h.kept("2027-02-13", *as_listed(over), last="2027-02-14", revision=read(h)["revision"])
    assert (again["day"], again["last"], [line["now"] for line in again["sizes"]]) == (
        "2027-02-13",
        "2027-02-14",
        ["27.45"],
    )


def test_a_menu_saved_since_the_list_was_read_ends_nothing():
    h = Hub()
    _, back = running_hub(h)
    seen = read(h)
    by_hand(h, "TEA:pot", "2.25")  # another dish altogether: the list was read against another menu
    del h.heard[:]
    revision, told = h.menu.revision, h.told
    answer = end(h, back["id"], as_listed(back), seen["revision"])
    assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": revision}})
    assert h.rings() == "28.95" and (h.menu.revision, h.told, h.heard) == (revision, told, [])
    assert [one["id"] for one in h.waiting()] == [back["id"]] and ran(h) == []
    # read again, the same press ends it
    assert ended(h, back["id"])["waiting"] == []


def test_a_set_changed_since_the_list_was_read_ends_nothing():
    """At another terminal somebody typed another price into the set, or took one out: what this screen
    showed is not what would come back."""
    h = Hub()
    _, back = running_hub(h)
    shown, revision = as_listed(back), read(h)["revision"]
    h.changed(back["id"], {"kind": "size", "id": "GTC:quart", "price": "26.00"})
    del h.heard[:]
    answer = end(h, back["id"], shown, revision)
    assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": revision}})
    h.changed(back["id"], {"kind": "option", "id": "rice:brown", "price": None})
    del h.heard[:]
    assert end(h, back["id"], shown, revision).status_code == 409
    assert h.rings() == "28.95" and h.menu.revision == revision and h.heard == []
    # what the list says now is what comes back: the quart at 26.00, and brown rice keeps its holiday price
    ended(h, back["id"])
    assert h.prices() == (D("26.00"), D("1.50"))


@pytest.mark.parametrize("less", ["revision", "prices"])
def test_a_press_that_does_not_say_what_was_shown_ends_nothing(less: str):
    h = Hub()
    _, back = running_hub(h)
    body = {"revision": read(h)["revision"], "prices": as_listed(back)}
    del body[less]
    answer = h.c.post(f"/admin/menu/prices-ahead/{back['id']}/now", json=body, headers=h.manager)
    assert answer.status_code == 422 and h.rings() == "28.95" and h.heard == []
    assert [one["id"] for one in h.waiting()] == [back["id"]]


def test_a_list_that_does_not_read_ends_nothing():
    h = Hub()
    _, back = running_hub(h)
    answer = end(h, back["id"], [{"kind": "size", "id": "GTC:quart", "price": "cheap"}])
    assert refusal(answer) == (422, "bad_price", "size 'GTC:quart': 'cheap' is not a price.")
    assert h.rings() == "28.95" and h.heard == []


def test_prices_that_have_not_started_are_not_ended():
    h = Hub()
    waits = h.kept("2027-02-01", ROLL)
    holiday = held_for_the_holiday(h)
    for one in (waits, holiday):
        assert refusal(end(h, one["id"])) == (409, "not_running", NOT_STARTED)
    assert [one["id"] for one in h.waiting()] == [holiday["id"], waits["id"]] and h.heard == ["prices_ahead"] * 2
    assert h.rings() == "25.95"


def test_where_the_menu_has_the_prices_from_before_already_there_is_nothing_to_end():
    h = Hub()
    _, back = running_hub(h, QUART)
    by_hand(h, "GTC:quart", "24.95")
    del h.heard[:]
    revision = h.menu.revision
    assert refusal(end(h, back["id"])) == (422, "nothing_new", NOTHING)
    assert h.menu.revision == revision and [one["id"] for one in h.waiting()] == [back["id"]] and h.heard == []


def test_a_set_that_was_taken_back_or_never_was_is_not_ended():
    h = Hub()
    _, back = running_hub(h)
    shown, revision = as_listed(back), read(h)["revision"]
    assert h.back(back["id"]).status_code == 200
    del h.heard[:]
    assert refusal(end(h, back["id"], shown, revision)) == (404, "no_such_set", "Those prices do not wait any more.")
    assert refusal(end(h, 99, shown, revision))[:2] == (404, "no_such_set")
    assert h.rings() == "28.95" and h.heard == []  # taken back, the holiday prices stay


def test_prices_that_are_back_already_are_not_ended_a_second_time():
    h = Hub()
    _, back = running_hub(h)
    shown, revision = as_listed(back), read(h)["revision"]
    ended(h, back["id"])
    after, told = h.menu.revision, h.told
    del h.heard[:]
    for again in (end(h, back["id"], shown, revision), end(h, back["id"], shown, after)):
        assert refusal(again)[:2] == (409, "started")
    assert (h.menu.revision, h.told, h.heard) == (after, told, [])


def test_prices_that_came_back_by_themselves_meanwhile_are_not_ended():
    """The screen stood open across the morning the prices came back: the hub starts what is due before it
    looks at what is asked, as before the list is read."""
    h = Hub()
    _, back = running_hub(h)
    shown, revision = as_listed(back), read(h)["revision"]
    h.at = SECOND_DAWN
    answer = h.c.post(
        f"/admin/menu/prices-ahead/{back['id']}/now", json={"revision": revision, "prices": shown}, headers=h.manager
    )
    assert refusal(answer)[:2] == (409, "started") and h.rings() == "25.95"


def test_only_whoever_may_change_the_menu_ends_prices():
    h = Hub()
    _, back = running_hub(h)
    body = {"revision": read(h)["revision"], "prices": as_listed(back)}
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    for headers in ({}, amy):
        answer = h.c.post(f"/admin/menu/prices-ahead/{back['id']}/now", json=body, headers=headers)
        assert answer.status_code == 401
    assert h.rings() == "28.95" and h.heard == []
    # a host who was handed the reports has a back-office session, and it ends no price: that is the menu's
    assert h.c.put("/settings/powers", json={"roles": {"reports": ["host"]}}, headers=h.manager).status_code == 200
    holly = office(h.c, pin="3333")
    del h.heard[:]
    answer = h.c.post(f"/admin/menu/prices-ahead/{back['id']}/now", json=body, headers=holly)
    assert (answer.status_code, answer.json()["detail"]) == (
        403,
        {"error": "not_allowed", "role": "host", "power": "menu"},
    )
    assert h.rings() == "28.95" and h.heard == []
    # handed the menu, the same session ends them: who may is weighed at each call
    assert h.c.put("/settings/powers", json={"roles": {"menu": ["host"]}}, headers=h.manager).status_code == 200
    answer = h.c.post(f"/admin/menu/prices-ahead/{back['id']}/now", json=body, headers=holly)
    assert answer.status_code == 200 and h.rings() == "25.95"


def test_a_standby_hub_ends_nothing_and_says_so(monkeypatch):
    h = Hub()
    _, back = running_hub(h)

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("the menu's database is a standby")

    monkeypatch.setattr(h.menu._ahead, "ahead_now", standby)
    answer = end(h, back["id"])
    assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}})
    assert h.rings() == "28.95" and h.heard == []


def test_prices_the_menu_would_not_take_end_nothing_and_the_hub_says_so_in_words(monkeypatch):
    h = Hub()
    _, back = running_hub(h)

    def will_not(*args: Any, **more: Any) -> Any:
        raise ahead.CannotStart("the prices that come back could not be written")

    monkeypatch.setattr(h.menu._ahead, "ahead_now", will_not)
    status, word, words = refusal(end(h, back["id"]))
    assert (status, word) == (409, "cannot_start")
    assert words == (
        "The hub could not put those prices on the menu, so nothing was changed. "
        "Type the prices you want in their boxes and press Save."
    )
    assert h.heard == []


def test_the_stretch_of_another_holiday_is_left_as_it_is():
    h = Hub()
    _, back = running_hub(h)
    valentines = h.kept("2027-02-13", ROLL, last="2027-02-14")
    answer = ended(h, back["id"])
    assert answer["waiting"] == [valentines] and [one["last"] for one in answer["ran"]] == [NEW_YEARS_EVE]


# --- the prices that changed ---------------------------------------------------------------------------------------


def test_a_save_that_ended_a_stretch_at_a_press_says_so_and_no_other_does():
    later = MORNING + timedelta(days=2)
    pressed = {"at": "2026-12-31T21:00:00-05:00", "by": "Holly (s4)", "day": {}, "early": True}
    moved = {"at": "2026-12-20T10:00:00-05:00", "by": "Holly (s4)", "day": {}}
    made = saves(
        [
            logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
            logged(21, later, "WINGS", "6pc", "6 pieces", "10.95", "9.95", actor="Holly (s4)"),
            logged(30, later + timedelta(days=1), "EGGROLL", "regular", "Regular", "5.45", "5.5"),
        ],
        menu(),
        ahead={12: SAVED, 21: SAVED},
        changed={12: moved, 21: pressed, 30: pressed},
        back={21: EVE},
    )
    assert [(save["save"], save["ahead_early"], save["ahead_back_from"], save["by"]) for save in made] == [
        (30, False, None, "Mike"),  # no start at all: a change of it means nothing
        (21, True, "2026-12-31", "Holly"),  # the save of the press, by whoever pressed
        (12, False, None, "Mike"),  # changed while it waited, and started by itself on its day
    ]
    assert (made[1]["ahead_changed"], made[1]["ahead_changed_by"]) == (pressed["at"], "Holly")
    # where nobody says what was changed, nothing was early
    (plain,) = saves([logged(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95")], menu(), ahead={12: SAVED})
    assert plain["ahead_early"] is False


# --- on a database -----------------------------------------------------------------------------------------------


def sets() -> list[dict[str, Any]]:
    """Every set of the table, in the order they were kept."""
    return rows("SELECT * FROM prices_ahead ORDER BY id")


@needs_database
def test_on_a_database_the_end_is_a_save_by_whoever_pressed_and_the_rows_say_what_was_done(stored: Hub):  # noqa: F811
    h = stored
    kept_, back = running_hub(h)
    before = h.menu.revision
    revision = read(h)["revision"]
    answer = h.menu.end_ahead(back["id"], shown=as_listed(back), expect=revision, actor="Holly (s4)")
    assert isinstance(answer, dict) and (answer["ended"], answer["waiting"]) == (back["id"], [])
    assert h.rings() == "25.95" and h.menu.revision > before
    # the save is in the menu's log in the name of whoever pressed, not of whoever kept the prices
    logged_ = rows("SELECT DISTINCT actor, table_name FROM audit_log WHERE id > %s ORDER BY table_name", before)
    assert logged_ == [
        {"actor": "Holly (s4)", "table_name": "item_variant"},
        {"actor": "Holly (s4)", "table_name": "modifier_option"},
    ]
    stretch_, came_back = sets()
    assert (stretch_["id"], stretch_["starts_on"], stretch_["ends_on"]) == (kept_["id"], EVE, EVE)
    assert (came_back["id"], came_back["starts_on"], came_back["back_of"]) == (back["id"], EVE, kept_["id"])
    assert came_back["started_at"] is not None and came_back["started_save"] == h.menu.revision
    assert (came_back["back_at"], came_back["saved_by"]) == (None, "Mike (s3)")
    (change,) = came_back["changes"]
    assert {**change, "at": None} == {
        "at": None,
        "by": "Holly (s4)",
        "day": {"was": THE_SECOND, "now": NEW_YEARS_EVE},
        "early": True,
    }
    assert datetime.fromisoformat(change["at"]) == came_back["started_at"]  # one moment: one transaction
    # and the list of what ran has the stretch at once, with the day of the press as its last
    assert [(one["id"], one["last"]) for one in answer["ran"]] == [(kept_["id"], NEW_YEARS_EVE)]


@needs_database
def test_on_a_database_the_call_ends_a_stretch_and_nothing_more_happens_on_its_day(stored: Hub):  # noqa: F811
    h = stored
    kept_, back = running_hub(h)
    answer = ended(h, back["id"])
    assert answer == {"ended": back["id"], **read(h)} and h.heard == ["menu", "prices_ahead"]
    assert h.rings() == "25.95" and [one["id"] for one in answer["ran"]] == [kept_["id"]]
    revision = h.menu.revision
    h.at = SECOND_DAWN
    assert h.waiting() == [] and h.rings() == "25.95" and h.menu.revision == revision
    assert [(row["id"], row["ends_on"]) for row in sets() if row["ends_on"]] == [(kept_["id"], EVE)]
    # a second press finds them on the menu
    again = h.c.post(
        f"/admin/menu/prices-ahead/{back['id']}/now",
        json={"revision": revision, "prices": as_listed(back)},
        headers=h.manager,
    )
    assert refusal(again)[:2] == (409, "started") and h.menu.revision == revision


@needs_database
def test_on_a_database_the_prices_that_changed_say_the_save_was_an_early_end_and_whose(stored: Hub):  # noqa: F811
    h = stored
    _, back = running_hub(h)
    h.menu.end_ahead(back["id"], shown=as_listed(back), expect=read(h)["revision"], actor="Holly (s4)")
    newest, start = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert (newest["by"], newest["ahead_early"], newest["ahead_back_from"]) == ("Holly", True, NEW_YEARS_EVE)
    assert (newest["ahead_changed_by"], newest["down"], newest["up"]) == ("Holly", 2, 0)
    assert (start["by"], start["ahead_early"], start["ahead_back_from"]) == ("Mike", False, None)


@needs_database
def test_on_a_database_an_end_that_came_by_itself_is_not_said_to_be_early(stored: Hub):  # noqa: F811
    h = stored
    _, back = running_hub(h)
    h.changed(back["id"], {"kind": "size", "id": "GTC:quart", "price": "26.00"})  # changed while it waited
    h.at = SECOND_DAWN
    h.waiting()
    newest, _ = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert (newest["ahead_early"], newest["ahead_back_from"], newest["ahead_changed_by"]) == (
        False,
        NEW_YEARS_EVE,
        "Mike",
    )
    assert [(row["ends_on"], row["starts_on"]) for row in sets()] == [(LAST, EVE), (None, AFTER)]


@needs_database
def test_on_a_database_what_is_not_as_shown_or_against_another_menu_writes_nothing(stored: Hub):  # noqa: F811
    h = stored
    _, back = running_hub(h)
    shown, revision = as_listed(back), read(h)["revision"]
    was = sets()
    log = rows("SELECT count(*) AS n FROM audit_log")
    with pytest.raises(ahead.NotAsShown):
        h.menu.end_ahead(back["id"], shown=shown[:1], expect=revision, actor="Holly (s4)")
    with pytest.raises(StaleMenu):
        h.menu.end_ahead(back["id"], shown=shown, expect=revision - 1, actor="Holly (s4)")
    assert sets() == was and rows("SELECT count(*) AS n FROM audit_log") == log and h.rings() == "28.95"
    # through the call, both are the one refusal a screen reads its list again for
    for body in ({"revision": revision, "prices": shown[:1]}, {"revision": revision - 1, "prices": shown}):
        answer = h.c.post(f"/admin/menu/prices-ahead/{back['id']}/now", json=body, headers=h.manager)
        assert (answer.status_code, answer.json()) == (409, {"detail": {"error": "stale", "revision": revision}})
    assert sets() == was and h.heard == []


@needs_database
def test_on_a_database_a_set_that_is_none_to_end_is_told_apart(stored: Hub):  # noqa: F811
    h = stored
    waits = h.kept("2027-02-01", ROLL)
    kept_, back = running_hub(h)
    assert refusal(end(h, waits["id"])) == (409, "not_running", NOT_STARTED)
    assert refusal(end(h, kept_["id"]))[:2] == (409, "started")  # the stretch itself: it is on the menu
    assert refusal(end(h, back["id"] + 1000))[:2] == (404, "no_such_set")
    assert h.back(back["id"]).status_code == 200
    assert refusal(end(h, back["id"], as_listed(back)))[:2] == (404, "no_such_set")
    assert h.rings() == "28.95" and [row["started_at"] is None for row in sets()] == [True, False, True]
    assert [row["ends_on"] for row in sets()] == [None, LAST, None]


@needs_database
def test_on_a_database_a_stretch_whose_end_was_moved_on_keeps_its_last_day(stored: Hub):  # noqa: F811
    h = stored
    kept_, back = running_hub(h)
    h.changed(back["id"], day="2027-01-05")
    h.at = datetime(2027, 1, 3, 12, 0, tzinfo=EASTERN)
    ended(h, back["id"])
    stretch_, came_back = sets()
    assert (stretch_["ends_on"], came_back["starts_on"]) == (LAST, date(2027, 1, 3))
    assert [change.get("early") for change in came_back["changes"]] == [None, True]
    assert came_back["changes"][1]["day"] == {"was": "2027-01-05", "now": "2027-01-03"}


@needs_database
def test_on_a_database_only_the_stretch_that_is_ended_has_another_last_day(stored: Hub):  # noqa: F811
    h = stored
    kept_, back = running_hub(h)
    valentines = h.kept("2027-02-13", ROLL, last="2027-02-14")
    ended(h, back["id"])
    assert {one["id"]: one["ends_on"] for one in sets()} == {
        kept_["id"]: EVE,
        back["id"]: None,
        valentines["id"]: date(2027, 2, 14),
    }
    assert [one["id"] for one in h.waiting()] == [valentines["id"]]


@needs_database
def test_on_a_database_a_stretch_ended_today_ran_and_one_of_one_day_that_runs_did_not(stored: Hub):  # noqa: F811
    h = stored
    store = h.menu.store
    eve = h.kept(NEW_YEARS_EVE, QUART, last=NEW_YEARS_EVE)  # one night
    other = h.kept(NEW_YEARS_EVE, ROLL, last=THE_FIRST)
    h.at = EVE_DAWN
    h.waiting()
    h.at = EVE_NIGHT
    assert store.ahead_ran(EVE, 12) == []  # both run; the last day of the first is today
    (back,) = [one for one in h.waiting() if [line["id"] for line in one["sizes"]] == ["EGGROLL:regular"]]
    ended(h, back["id"])
    assert [(one.id, one.last) for one in store.ahead_ran(EVE, 12)] == [(other["id"], EVE)]
    assert [one.id for one in store.ahead_ran(LAST, 12)] == [other["id"], eve["id"]]
    assert [one.id for one in store.ahead_ran(LAST, 1)] == [other["id"]]


@needs_database
def test_on_a_database_prices_the_menu_cannot_take_end_nothing(stored: Hub):  # noqa: F811
    """The menu's tables refuse a price of the set: a rule put on the table for this test stands for
    whatever a database may come to hold against a row. The whole end is undone, and the call says so."""
    import psycopg

    h = stored
    kept_, back = running_hub(h)
    was, before = sets(), h.menu.revision
    with psycopg.connect(DSN) as conn:
        conn.execute("ALTER TABLE item_variant ADD CONSTRAINT over_27 CHECK (base_price > 27 OR code <> 'quart')")
    try:
        assert refusal(end(h, back["id"]))[:2] == (409, "cannot_start")
    finally:
        with psycopg.connect(DSN) as conn:
            conn.execute("ALTER TABLE item_variant DROP CONSTRAINT over_27")
    assert sets() == was and h.menu.revision == before and h.rings() == "28.95" and h.heard == []
    assert rows("SELECT count(*) AS n FROM audit_log WHERE id > %s", before) == [{"n": 0}]
    assert ended(h, back["id"])["waiting"] == [] and h.rings() == "25.95"


@needs_database
def test_a_database_that_takes_no_writes_ends_nothing(stored: Hub):  # noqa: F811
    """A standby answers a write with PostgreSQL's own error: the store says it as the menu's
    (`ReadOnlyError`), the call answers 503 `read_only`, and the screen goes to the hub in charge."""
    from psycopg.rows import dict_row

    from pos import db
    from pos.menu.store import MenuStore

    h = stored
    _, back = running_hub(h)
    was = sets()
    standby = MenuStore.__new__(MenuStore)  # reads, and is refused every write, as a standby is
    standby._pool = db.pool(f"{DSN}?options=-c%20default_transaction_read_only%3Don", row_factory=dict_row)
    writer = h.menu.store
    try:
        with pytest.raises(ReadOnlyError):
            standby.ahead_now(
                back["id"], "Mike (s3)", EVE, None, ahead.applied, lambda one, defs: None, h.menu.revision
            )
        h.menu.store = standby
        answer = end(h, back["id"])
        assert (answer.status_code, answer.json()) == (503, {"detail": {"error": "read_only"}}) and h.heard == []
    finally:
        h.menu.store = writer
        standby.close()
    assert sets() == was and h.rings() == "28.95"


@needs_database
def test_on_a_database_the_table_has_not_reached_nothing_is_ended_and_nothing_fails(stored: Hub):  # noqa: F811
    """A hub whose database is from before prices were kept for a day has no such table: there is no set to
    end, and the call says so as of any set it does not know."""
    from pos.migrations import (
        m009_prices_ahead,
        m010_prices_ahead_changes,
        m011_prices_ahead_last_day,
        m012_prices_ahead_name,
    )

    h = stored
    try:
        with_psycopg("DROP TABLE prices_ahead, schema_migrations")
        store = h.menu.store
        gone = store.ahead_now(1, "Mike (s3)", EVE, None, ahead.applied, lambda one, defs: None, h.menu.revision)
        assert gone == ahead.UNKNOWN
        assert refusal(end(h, 1, [dict(QUART)]))[:2] == (404, "no_such_set")
    finally:
        with_psycopg("DROP TABLE IF EXISTS prices_ahead, schema_migrations")
        for step in (m009_prices_ahead, m010_prices_ahead_changes, m011_prices_ahead_last_day, m012_prices_ahead_name):
            with_psycopg(step.SQL)
    assert (read(h)["waiting"], read(h)["ran"], read(h)["revision"]) == ([], [], h.menu.revision)  # the steps arrive
