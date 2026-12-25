"""New prices that start on a day (docs/prices-ahead.md), on a hub: the five calls, the day itself, and the
paper of a set. The rules alone are in `tests/menu/test_prices_ahead.py`.

The hub here keeps its menu in memory, with a clock the test moves; the same is tried on PostgreSQL at the
foot of the file, where the start of a set is a save in the menu's own log.
"""

from __future__ import annotations

import os
from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal as D
from typing import Any
from zoneinfo import ZoneInfo

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.staff import Directory, Staff
from pos.identity.tokens import Tokens
from pos.menu import ahead
from pos.menu.defs import ReadOnlyError
from pos.menu.service import MenuService, load_definitions
from pos.printing.prices import ahead_paper, will
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from ..conftest import T0, office, server
from ..printing.fake_printer import decode

DSN = os.environ.get("POS_TEST_DATABASE_URL")
EASTERN = ZoneInfo("America/New_York")

EVENING = datetime(2026, 12, 11, 19, 0, tzinfo=EASTERN)
"""A Friday evening three weeks before the new year: when the prices are kept."""

NEW_YEAR = "2027-01-01"
DAWN = datetime(2027, 1, 1, 4, 0, tzinfo=EASTERN)
"""When the service of January 1 begins, and with it the prices kept for that day."""

GTC_QUART = {
    "variant_id": "GTC:quart",
    "entry_id": "dinner:87",
    "selections": [{"group_id": "spice", "option_id": "spice:extra"}, {"group_id": "rice", "option_id": "rice:brown"}],
}
"""A quart of General Tso's with brown rice: 24.95 and 1.00 as the menu stands."""

QUART = {"kind": "size", "id": "GTC:quart", "price": "27.45"}
BROWN = {"kind": "option", "id": "rice:brown", "price": "1.50"}
ROLL = {"kind": "size", "id": "EGGROLL:regular", "price": "3.95"}
TEA = {"kind": "size", "id": "TEA:pot", "price": "2.00"}


class Hub:
    """A hub with the restaurant's example menu in memory, a printer for its bills, and a clock that stands
    at `at` until a test moves it."""

    def __init__(self, *, printers: bool = True, menu: MenuService | None = None, **more: Any) -> None:
        self.at = EVENING
        self.menu = menu or MenuService(load_definitions("restaurant"), now=lambda: self.at)
        self.menu._now = lambda: self.at
        self.told = 0  # how often the screens were told that the menu changed
        self.printing = PrintService([Printer("takeout", "10.0.0.9", id="front")] if printers else [], direct=False)
        app = create_app(
            OpStore(physical=lambda: T0 + 100),
            menu=self.menu,
            taxes=massachusetts(),
            printing=self.printing,
            settings=SettingStore(),
            **more,
        )
        feed = self.menu.on_change

        def counted() -> None:
            self.told += 1
            if feed is not None:
                feed()

        self.menu.on_change = counted
        self.heard: list[str] = []  # what the screens were told changed, by the feed's name for each
        say = app.state.feed.changed
        app.state.feed.changed = lambda topic: (self.heard.append(topic), say(topic))[1]
        self.c = TestClient(app)
        self.manager = office(self.c)

    def keep(self, day: object, *prices: dict[str, Any], **more: Any) -> Any:
        body = {"day": day, "prices": list(prices), **more}
        return self.c.post("/admin/menu/prices-ahead", json=body, headers=self.manager)

    def kept(self, day: object, *prices: dict[str, Any], **more: Any) -> dict[str, Any]:
        answer = self.keep(day, *prices, **more)
        assert answer.status_code == 201, answer.text
        return answer.json()["kept"]

    def waiting(self) -> list[dict[str, Any]]:
        answer = self.c.get("/admin/menu/prices-ahead", headers=self.manager)
        assert answer.status_code == 200, answer.text
        return answer.json()["waiting"]

    def change(self, set_id: int, *prices: dict[str, Any], **more: Any) -> Any:
        """Asks for a set that waits to be changed: these prices of it, and with `day=` its day."""
        body = {"prices": list(prices), **more}
        return self.c.put(f"/admin/menu/prices-ahead/{set_id}", json=body, headers=self.manager)

    def changed(self, set_id: int, *prices: dict[str, Any], **more: Any) -> dict[str, Any]:
        answer = self.change(set_id, *prices, **more)
        assert answer.status_code == 200, answer.text
        return answer.json()["changed"]

    def back(self, set_id: int) -> Any:
        return self.c.delete(f"/admin/menu/prices-ahead/{set_id}", headers=self.manager)

    def print(self, set_id: int, **more: Any) -> Any:
        return self.c.post("/admin/menu/prices-ahead/print", json={"id": set_id, **more}, headers=self.manager)

    def paper(self, job_id: str) -> list[str]:
        """What came out, line by line, without the empty ones."""
        return [line.strip() for line in decode(self.printing.store.get(job_id).data).text if line.strip()]

    def rings(self) -> str:
        """What a quart of General Tso's with brown rice rings at now."""
        return self.c.post("/menu/price", json=GTC_QUART).json()["unit_price"]

    def prices(self) -> tuple[D, D]:
        self.menu.refresh(force=True)
        return self.menu.defs.variants["GTC:quart"].base_price, self.menu.defs.options["rice:brown"].price


def refusal(answer: Any) -> tuple[int, str, str]:
    detail = answer.json()["detail"]
    return answer.status_code, detail["error"], detail.get("message", "")


# --- what the screens are told -----------------------------------------------------------------------------------


def test_what_waits_kept_changed_or_taken_back_is_told_to_the_screens_and_the_menu_is_not():
    """The list of what waits may be up at another terminal: it is told at once that the list is another
    (`prices_ahead`), and marks its "Read again". The menu did not change, and no screen is told it did."""
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    assert h.heard == ["prices_ahead"]
    h.changed(kept["id"], {**QUART, "price": "27.95"})
    assert h.heard == ["prices_ahead"] * 2
    h.changed(kept["id"], day="2027-01-04")
    assert h.heard == ["prices_ahead"] * 3
    assert h.back(kept["id"]).status_code == 200
    assert h.heard == ["prices_ahead"] * 4 and h.told == 0


def test_what_was_refused_is_told_to_no_screen():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    started = h.kept("2026-12-12", ROLL)
    del h.heard[:]
    assert h.keep("2026-12-11", TEA).status_code == 422  # today
    assert h.keep("2027-02-01", QUART).status_code == 409  # the quart waits already
    assert h.change(kept["id"], {**TEA, "price": "2.50"}).status_code == 422  # the set has no price for the tea
    assert h.change(kept["id"], {**QUART, "price": None}, {**BROWN, "price": None}).status_code == 422  # none left
    assert h.change(99, {**QUART, "price": "27.95"}).status_code == 404
    assert h.back(99).status_code == 404
    assert h.heard == [] and h.waiting() == [started, kept]  # (reading the list tells nobody either)
    h.at = datetime(2026, 12, 12, 4, 0, tzinfo=EASTERN)  # the day of the egg roll's set: it starts, as a save
    assert h.change(started["id"], {**ROLL, "price": "4.25"}).status_code == 409
    assert h.back(started["id"]).status_code == 409
    assert h.heard == ["menu"] and h.told == 1


# --- keeping -------------------------------------------------------------------------------------------------


def test_new_prices_are_kept_for_a_day_and_the_menu_rings_as_it_did():
    h = Hub()
    revision, told = h.menu.revision, h.told
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    assert (kept["day"], kept["by"], kept["up"], kept["down"]) == (NEW_YEAR, "Mike", 2, 0)
    assert kept["saved_at"] == EVENING.isoformat()
    (quart,) = kept["sizes"]
    assert (quart["category"], quart["dish"], quart["size"]) == ("Chef's Specials", "General Tso's Chicken", "Quart")
    assert (quart["was"], quart["now"]) == ("24.95", "27.45")
    assert kept["options"] == [
        {"id": "rice:brown", "group": "Choice of rice", "option": "Brown rice", "was": "1.00", "now": "1.50"}
    ]
    assert (quart["id"], kept["changed_at"], kept["changed_by"]) == ("GTC:quart", None, None)
    # nothing of the menu moved, and no screen was told to read it again
    assert (h.menu.revision, h.told) == (revision, told)
    assert h.prices() == (D("24.95"), D("1.00")) and h.rings() == "25.95"


def test_the_answer_to_keeping_has_the_whole_list_with_the_new_set_in_it():
    h = Hub()
    first = h.kept("2027-02-01", ROLL)
    answer = h.keep(NEW_YEAR, QUART).json()
    assert [one["id"] for one in answer["waiting"]] == [answer["kept"]["id"], first["id"]]  # the soonest day first
    assert answer["waiting"] == h.waiting()


def test_what_waits_is_listed_until_its_day():
    h = Hub()
    assert h.waiting() == []
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    assert h.waiting() == [kept]
    h.at = DAWN - timedelta(seconds=1)
    assert h.waiting() == [kept]


def test_until_the_day_everything_rings_at_the_old_price_and_on_it_the_new_ones_come_on_by_themselves():
    h = Hub()
    h.kept(NEW_YEAR, QUART, BROWN)
    for moment in (
        EVENING + timedelta(days=1),
        datetime(2026, 12, 31, 23, 59, tzinfo=EASTERN),
        DAWN - timedelta(seconds=1),  # one in the morning of January 1 is still the night of December 31
    ):
        h.at = moment
        assert h.rings() == "25.95", moment
    told = h.told
    h.at = DAWN
    assert h.rings() == "28.95"  # 27.45 and 1.50: nobody touched the POS
    assert h.prices() == (D("27.45"), D("1.50"))
    assert h.told == told + 1  # the screens were told once, as after a save
    assert h.waiting() == []  # and nothing waits any more


def test_what_is_rung_already_keeps_its_price():
    h = Hub()
    h.kept(NEW_YEAR, QUART, BROWN)

    def ring(op_id: str, line: str, at: int) -> dict[str, Any]:
        return {
            "op_id": op_id,
            "order_id": "o1",
            "hlc": str(HLC(T0 + at, 0, "t1")),
            "device": "t1",
            "kind": "add_line",
            "data": {"line_id": line, "item": "?", "qty": 1, "seat": 1, "request": GTC_QUART},
        }

    create = {**ring("a", "", 0), "kind": "create", "data": {"table": "12", "guests": 2, "order_type": "dine_in"}}
    h.at = datetime(2026, 12, 31, 23, 30, tzinfo=EASTERN)
    assert h.c.post("/orders/o1/ops", json=[create, ring("b", "L1", 1)]).status_code == 202
    h.at = datetime(2027, 1, 1, 19, 0, tzinfo=EASTERN)  # the same check, still open the next evening
    assert h.c.post("/orders/o1/ops", json=[ring("c", "L2", 2)]).status_code == 202
    check = h.c.get("/orders/o1/check").json()
    assert [(line["line_id"], line["total"]) for line in check["lines"]] == [("L1", "25.95"), ("L2", "28.95")]


def test_a_hub_that_was_off_that_morning_starts_them_when_it_is_back():
    h = Hub()
    h.kept(NEW_YEAR, QUART)
    h.at = datetime(2027, 1, 5, 11, 0, tzinfo=EASTERN)
    assert h.prices()[0] == D("27.45") and h.waiting() == []


def test_each_set_starts_on_its_own_day():
    h = Hub()
    january = h.kept(NEW_YEAR, QUART)
    february = h.kept("2027-02-01", BROWN, ROLL)
    h.at = DAWN
    assert h.prices() == (D("27.45"), D("1.00"))
    assert [one["id"] for one in h.waiting()] == [february["id"]] and january["id"] != february["id"]
    h.at = datetime(2027, 2, 1, 4, 0, tzinfo=EASTERN)
    assert h.prices() == (D("27.45"), D("1.50")) and h.waiting() == []
    assert h.menu.defs.variants["EGGROLL:regular"].base_price == D("3.95")


def test_two_sets_of_one_day_both_start_and_two_whose_days_are_both_over_start_the_earlier_first():
    h = Hub()
    h.kept(NEW_YEAR, QUART)
    h.kept(NEW_YEAR, BROWN)
    h.kept("2027-01-02", ROLL)
    revision = h.menu.revision
    h.at = datetime(2027, 1, 3, 12, 0, tzinfo=EASTERN)
    assert h.prices() == (D("27.45"), D("1.50")) and h.waiting() == []
    assert h.menu.defs.variants["EGGROLL:regular"].base_price == D("3.95")
    assert h.menu.revision == revision + 3  # a save a set


def test_a_size_that_is_gone_by_the_day_is_passed_over_and_the_rest_start():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, TEA)
    gone = ahead.copy_of(h.menu.defs)
    del gone.variants["TEA:pot"]
    h.menu.save(gone, actor="Mike (s3)")
    (waits,) = h.waiting()
    assert waits["id"] == kept["id"] and [line["dish"] for line in waits["sizes"]] == ["General Tso's Chicken"]
    h.at = DAWN
    assert h.prices()[0] == D("27.45") and "TEA:pot" not in h.menu.defs.variants


def test_a_price_typed_by_hand_before_the_day_gives_way_to_the_one_kept_for_it():
    """What was kept for the day is what the size sells for from that day. The list says so beforehand: its
    "now" is the menu's of the moment."""
    h = Hub()
    h.kept(NEW_YEAR, QUART)
    by_hand = ahead.copy_of(h.menu.defs)
    by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D("29.00"))
    h.menu.save(by_hand, actor="Mike (s3)")
    (waits,) = h.waiting()
    assert [(line["was"], line["now"]) for line in waits["sizes"]] == [("29.00", "27.45")]
    assert (waits["up"], waits["down"]) == (0, 1)
    h.at = DAWN
    assert h.prices()[0] == D("27.45")


def test_nothing_starts_twice():
    h = Hub()
    h.kept(NEW_YEAR, QUART)
    h.at = DAWN
    assert h.prices()[0] == D("27.45")
    revision, told = h.menu.revision, h.told
    by_hand = ahead.copy_of(h.menu.defs)
    by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D("26.00"))
    h.menu.save(by_hand, actor="Mike (s3)")
    h.at = DAWN + timedelta(days=2)
    assert h.prices()[0] == D("26.00")  # the price typed since stands
    assert (h.menu.revision, h.told) == (revision + 1, told + 1)


def test_a_start_that_fails_leaves_the_menu_as_it_is_and_is_tried_again_later(caplog, monkeypatch):
    h = Hub()
    h.kept(NEW_YEAR, QUART)
    h.at = DAWN

    def broken(defs: Any, prices: Any) -> Any:
        raise ValueError("a set that cannot be read")

    monkeypatch.setattr(ahead, "applied", broken)
    with caplog.at_level("ERROR", logger="pos.menu.service"):
        assert h.rings() == "25.95"  # the menu is sold from as it stands
    assert "the prices kept for a day could not be started" in caplog.text
    caplog.clear()
    monkeypatch.undo()
    assert h.rings() == "25.95" and not caplog.text  # not tried again at once, look after look
    h.menu._ahead_after = 0.0  # a minute on
    assert h.rings() == "28.45" and h.waiting() == []


# --- taking back ---------------------------------------------------------------------------------------------


def test_a_set_taken_back_never_starts():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    other = h.kept("2027-02-01", ROLL)
    revision, told = h.menu.revision, h.told
    answer = h.back(kept["id"])
    assert answer.status_code == 200, answer.text
    assert answer.json() == {"taken_back": kept["id"], "waiting": [other]}
    assert (h.menu.revision, h.told) == (revision, told)  # the menu was not touched
    h.at = DAWN
    assert h.prices() == (D("24.95"), D("1.00")) and h.rings() == "25.95"
    assert h.waiting() == [other]


def test_taking_back_what_somebody_took_back_already_is_no_trouble():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    assert h.back(kept["id"]).status_code == 200
    again = h.back(kept["id"])
    assert again.status_code == 200 and again.json() == {"taken_back": kept["id"], "waiting": []}


def test_what_was_taken_back_frees_its_sizes_for_another_day():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    assert h.keep("2027-02-01", QUART).status_code == 409
    h.back(kept["id"])
    assert h.kept("2027-02-01", QUART)["day"] == "2027-02-01"


def test_a_set_that_started_cannot_be_taken_back_and_the_words_say_what_to_do():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    h.at = DAWN
    assert refusal(h.back(kept["id"])) == (
        409,
        "started",
        "Those prices started already: they are on the menu now. To change one, type it in its box and press Save.",
    )
    assert h.prices()[0] == D("27.45")


def test_a_set_there_never_was_cannot_be_taken_back():
    h = Hub()
    assert refusal(h.back(7)) == (404, "no_such_set", "Those prices are not kept here.")


# --- changing what waits ---------------------------------------------------------------------------------------

LATER = datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN)
"""A Sunday afternoon nine days on: when the prices that wait are looked over."""


def test_one_price_of_a_set_is_changed_where_it_waits_and_the_menu_rings_as_it_did():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    other = h.kept("2027-02-01", ROLL)
    revision, told = h.menu.revision, h.told
    h.at = LATER
    answer = h.change(kept["id"], {**QUART, "price": "27.95"})
    assert answer.status_code == 200, answer.text
    changed = answer.json()["changed"]
    assert [(line["id"], line["was"], line["now"]) for line in changed["sizes"]] == [("GTC:quart", "24.95", "27.95")]
    assert changed["options"] == kept["options"]  # brown rice waits as it did
    # who kept it and when stays; who changed it and when is said beside it
    assert (changed["id"], changed["day"], changed["saved_at"], changed["by"]) == (
        kept["id"],
        NEW_YEAR,
        EVENING.isoformat(),
        "Mike",
    )
    assert (changed["changed_at"], changed["changed_by"]) == (LATER.isoformat(), "Mike")
    assert answer.json()["waiting"] == [changed, other] == h.waiting()
    # nothing of the menu moved, and no screen was told to read it again
    assert (h.menu.revision, h.told) == (revision, told) and h.rings() == "25.95"
    h.at = DAWN
    assert h.prices() == (D("27.95"), D("1.50")) and h.rings() == "29.45"


def test_a_price_is_taken_out_of_a_set_and_stays_as_the_menu_has_it():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    changed = h.changed(kept["id"], {**BROWN, "price": None})
    assert changed["sizes"] == kept["sizes"] and changed["options"] == [] and (changed["up"], changed["down"]) == (1, 0)
    h.at = DAWN
    assert h.prices() == (D("27.45"), D("1.00"))
    # and brown rice is free for a set of another day, as after a take back
    h2 = Hub()
    first = h2.kept(NEW_YEAR, QUART, BROWN)
    assert h2.keep("2027-02-01", BROWN).status_code == 409
    h2.changed(first["id"], {**BROWN, "price": None})
    assert h2.kept("2027-02-01", BROWN)["day"] == "2027-02-01"


def test_the_price_the_menu_has_takes_it_out_of_the_set_too():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    changed = h.changed(kept["id"], {**QUART, "price": "24.95"})
    assert changed["sizes"] == [] and changed["options"] == kept["options"]
    h.at = DAWN
    assert h.prices() == (D("24.95"), D("1.50"))


def test_the_day_of_a_set_is_moved_and_it_starts_on_the_new_day():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    other = h.kept("2027-01-02", ROLL)
    h.at = LATER
    changed = h.changed(kept["id"], day="2027-01-04")
    assert (changed["day"], changed["sizes"]) == ("2027-01-04", kept["sizes"])
    assert (changed["changed_at"], changed["changed_by"]) == (LATER.isoformat(), "Mike")
    assert h.waiting() == [other, changed]  # the soonest day first: it stands behind the other now
    h.at = DAWN + timedelta(days=2)  # January 3: its old day is over and it has not started
    assert h.prices()[0] == D("24.95") and [one["id"] for one in h.waiting()] == [kept["id"]]
    h.at = datetime(2027, 1, 4, 4, 0, tzinfo=EASTERN)
    assert h.prices()[0] == D("27.45") and h.waiting() == []


def test_a_set_can_be_moved_to_an_earlier_day_down_to_tomorrow():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    assert h.changed(kept["id"], day="2026-12-12")["day"] == "2026-12-12"
    h.at = datetime(2026, 12, 12, 4, 0, tzinfo=EASTERN)
    assert h.prices()[0] == D("27.45")


def test_the_day_and_prices_are_changed_in_one_call():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN, ROLL)
    changed = h.changed(kept["id"], {**QUART, "price": "28"}, {**ROLL, "price": None}, day="2027-01-15")
    assert changed["day"] == "2027-01-15"
    assert [(line["id"], line["now"]) for line in changed["sizes"]] == [("GTC:quart", "28.00")]
    assert [(line["id"], line["now"]) for line in changed["options"]] == [("rice:brown", "1.50")]


def test_a_change_that_changes_nothing_is_answered_as_done_and_nothing_says_it_was_changed():
    """What a screen sent twice (the answer to the first was lost) is no trouble the second time."""
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    h.at = LATER
    for body in ({}, {"day": NEW_YEAR}, {"prices": [QUART]}, {"day": NEW_YEAR, "prices": [QUART, BROWN]}):
        answer = h.c.put(f"/admin/menu/prices-ahead/{kept['id']}", json=body, headers=h.manager)
        assert answer.status_code == 200 and answer.json() == {"changed": kept, "waiting": [kept]}
    first = h.changed(kept["id"], {**QUART, "price": "27.95"})
    h.at = LATER + timedelta(hours=1)
    again = h.changed(kept["id"], {**QUART, "price": "27.95"})
    assert again == first and again["changed_at"] == LATER.isoformat()  # the first time is when it was changed


def test_the_last_change_is_the_one_a_set_says():
    h = Hub(
        staff=Directory(
            [Staff.with_pin("s3", "Mike", "manager", "9999"), Staff.with_pin("s5", "Holly", "manager", "3333")]
        ),
        tokens=Tokens("test"),
    )
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    h.at = LATER
    h.changed(kept["id"], {**QUART, "price": "27.95"})
    holly = office(h.c, pin="3333")
    h.at = LATER + timedelta(days=1)
    answer = h.c.put(f"/admin/menu/prices-ahead/{kept['id']}", json={"day": "2027-01-02"}, headers=holly)
    changed = answer.json()["changed"]
    assert (changed["by"], changed["changed_by"]) == ("Mike", "Holly")
    assert changed["changed_at"] == (LATER + timedelta(days=1)).isoformat()


@pytest.mark.parametrize(
    ("day", "message"),
    [
        ("2026-12-20", "Pick a day after today. Prices that start today are saved with Save."),
        ("2026-12-11", "Pick a day after today. Prices that start today are saved with Save."),
        ("2027-12-22", "Pick a day within a year from now."),
        ("someday", "Pick the day the new prices start."),
    ],
)
def test_a_set_is_not_moved_to_a_day_that_will_not_do(day: str, message: str):
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    h.at = LATER  # today is December 20 by now: the day is weighed against the day of the change
    assert refusal(h.change(kept["id"], {**QUART, "price": "28.00"}, day=day)) == (422, "bad_day", message)
    assert h.waiting() == [kept]  # and the price that came with it was not changed either


def test_a_price_that_will_not_do_is_refused_and_the_set_waits_as_it_did():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    assert refusal(h.change(kept["id"], {**QUART, "price": "lots"})) == (
        422,
        "bad_price",
        "General Tso's Chicken, Quart: 'lots' is not a price.",
    )
    assert refusal(h.change(kept["id"], {**BROWN, "price": "1.75"}, {**ROLL, "price": "4.25"})) == (
        422,
        "bad_price",
        "These prices have none for size 'EGGROLL:regular'. Read the list again.",
    )
    assert refusal(h.change(kept["id"], QUART, QUART))[:2] == (422, "bad_price")
    assert h.waiting() == [kept]


def test_the_last_price_is_not_taken_out_and_the_words_say_what_to_do():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    for price in (None, "24.95"):
        assert refusal(h.change(kept["id"], {**QUART, "price": price})) == (
            422,
            "nothing_new",
            "That would leave no new price in this set. Take the set back instead.",
        )
    assert h.waiting() == [kept]


def test_a_set_that_started_is_not_changed_and_the_words_say_what_to_do():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    h.at = DAWN  # the change comes as the day does: the set starts first, as before the list is read
    assert refusal(h.change(kept["id"], {**QUART, "price": "27.95"})) == (
        409,
        "started",
        "Those prices started already: they are on the menu now. To change one, type it in its box and press Save.",
    )
    assert refusal(h.change(kept["id"], day="2027-01-04"))[:2] == (409, "started")
    assert h.prices()[0] == D("27.45")


def test_a_set_that_was_taken_back_or_never_was_is_not_changed():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    h.back(kept["id"])
    gone = (404, "no_such_set", "Those prices do not wait any more.")
    assert refusal(h.change(kept["id"], {**QUART, "price": "27.95"})) == gone
    assert refusal(h.change(kept["id"] + 7, day="2027-01-04")) == gone
    h.at = DAWN
    assert h.prices()[0] == D("24.95")


def test_a_body_that_is_no_change_is_not_read():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    path = f"/admin/menu/prices-ahead/{kept['id']}"
    for body in (
        {"day": 20270104},
        {"prices": "all"},
        {"prices": [["size", "GTC:quart"]]},
        {"day": "2027-01-04 at dawn"},
    ):
        assert h.c.put(path, json=body, headers=h.manager).status_code == 422, body
    assert h.c.put("/admin/menu/prices-ahead/first", json={}, headers=h.manager).status_code == 422
    assert h.waiting() == [kept]


# --- what is refused -------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("day", "message"),
    [
        ("2026-12-11", "Pick a day after today. Prices that start today are saved with Save."),
        ("2026-12-01", "Pick a day after today. Prices that start today are saved with Save."),
        ("2027-12-13", "Pick a day within a year from now."),
        ("someday", "Pick the day the new prices start."),
    ],
)
def test_a_day_that_will_not_do_is_refused_and_nothing_is_kept(day: str, message: str):
    h = Hub()
    assert refusal(h.keep(day, QUART)) == (422, "bad_day", message)
    assert h.waiting() == []


def test_today_is_the_day_whose_service_is_running():
    """At one in the morning of December 12 the night of December 11 is still running, and the prices for
    December 12 start three hours later."""
    h = Hub()
    h.at = datetime(2026, 12, 12, 1, 0, tzinfo=EASTERN)
    assert h.kept("2026-12-12", QUART)["day"] == "2026-12-12"
    assert h.rings() == "25.95"
    h.at = datetime(2026, 12, 12, 4, 0, tzinfo=EASTERN)
    assert h.prices()[0] == D("27.45")


def test_a_price_that_is_none_is_refused_and_nothing_is_kept():
    h = Hub()
    bad = h.keep(NEW_YEAR, ROLL, {**QUART, "price": "27.456"})
    assert refusal(bad) == (422, "bad_price", "General Tso's Chicken, Quart: '27.456' is not a price.")
    assert refusal(h.keep(NEW_YEAR, {**QUART, "id": "GTC:gallon"}))[:2] == (422, "bad_price")
    assert h.waiting() == []


def test_prices_the_menu_has_already_are_no_new_prices():
    h = Hub()
    same = h.keep(NEW_YEAR, {**QUART, "price": "24.95"}, {**BROWN, "price": "1"})
    assert refusal(same) == (422, "nothing_new", "None of these is another price than the menu has now.")
    assert refusal(h.keep(NEW_YEAR))[:2] == (422, "nothing_new")
    # and with a new one among them, the new one alone is kept
    kept = h.kept(NEW_YEAR, {**QUART, "price": "24.95"}, BROWN)
    assert (kept["sizes"], [line["option"] for line in kept["options"]]) == ([], ["Brown rice"])


def test_a_size_waits_for_one_new_price_at_a_time():
    h = Hub()
    first = h.kept(NEW_YEAR, QUART, BROWN)
    again = h.keep("2027-02-01", ROLL, {**QUART, "price": "28.00"}, {**BROWN, "price": "2.00"})
    assert refusal(again) == (
        409,
        "already_waits",
        "General Tso's Chicken, Quart and 1 more already have a new price that waits for January 1, 2027. "
        "Take those prices back first, then keep these.",
    )
    assert h.waiting() == [first]
    assert h.kept("2027-02-01", ROLL)["day"] == "2027-02-01"  # what waits for nothing is kept


def test_prices_typed_against_a_menu_that_moved_since_are_refused_as_a_save_is():
    h = Hub()
    read = h.c.get("/admin/menu", headers=h.manager).json()["revision"]
    moved = ahead.copy_of(h.menu.defs)
    moved.variants["GTC:quart"] = replace(moved.variants["GTC:quart"], base_price=D("25.50"))
    h.menu.save(moved, actor="Holly (s4)")
    stale = h.keep(NEW_YEAR, QUART, revision=read)
    assert stale.status_code == 409 and stale.json()["detail"] == {"error": "stale", "revision": h.menu.revision}
    assert h.waiting() == []
    assert h.keep(NEW_YEAR, QUART, revision=h.menu.revision).status_code == 201


def test_more_prices_than_a_menu_has_are_not_read():
    h = Hub()
    many = [{"kind": "size", "id": f"X:{n}", "price": "1"} for n in range(5001)]
    assert h.keep(NEW_YEAR, *many).status_code == 422
    assert h.c.post("/admin/menu/prices-ahead", json={"prices": [QUART]}, headers=h.manager).status_code == 422


def test_only_whoever_may_change_the_menu_keeps_reads_changes_takes_back_or_prints():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    amy = server(h.c)  # a server's sign-in at a screen is no back-office session
    for headers in ({}, amy):
        assert h.c.get("/admin/menu/prices-ahead", headers=headers).status_code == 401
        body = {"day": "2027-02-01", "prices": [ROLL]}
        assert h.c.post("/admin/menu/prices-ahead", json=body, headers=headers).status_code == 401
        assert h.c.delete(f"/admin/menu/prices-ahead/{kept['id']}", headers=headers).status_code == 401
        moved = h.c.put(f"/admin/menu/prices-ahead/{kept['id']}", json={"day": "2027-02-01"}, headers=headers)
        assert moved.status_code == 401
        printed = h.c.post("/admin/menu/prices-ahead/print", json={"id": kept["id"]}, headers=headers)
        assert printed.status_code == 401
    assert h.waiting() == [kept] and h.printing.store.all() == []


def test_a_standby_hub_keeps_changes_and_takes_back_nothing_and_says_so(monkeypatch):
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("the menu's database is a standby")

    monkeypatch.setattr(h.menu._ahead, "ahead_keep", standby)
    monkeypatch.setattr(h.menu._ahead, "ahead_back", standby)
    monkeypatch.setattr(h.menu._ahead, "ahead_change", standby)
    assert h.keep("2027-02-01", ROLL).json() == {"detail": {"error": "read_only"}}
    assert h.keep("2027-02-01", ROLL).status_code == 503
    assert h.back(kept["id"]).status_code == 503 and h.back(kept["id"]).json() == {"detail": {"error": "read_only"}}
    moved = h.change(kept["id"], day="2027-02-01")
    assert moved.status_code == 503 and moved.json() == {"detail": {"error": "read_only"}}


# --- a set on paper ----------------------------------------------------------------------------------------------


def test_a_set_prints_where_the_bills_print_with_each_price_now_and_from_the_day():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN, ROLL, {"kind": "size", "id": "TSINGTAO:bottle", "price": "6.00"})
    answer = h.print(kept["id"])
    assert answer.status_code == 202, answer.text
    assert answer.json()["id"] == kept["id"]
    assert answer.json()["printed_at"] == {"id": "front", "name": "takeout"}
    text = h.paper(answer.json()["job_id"])
    assert text[:2] == ["PRICES TO START", "Friday, January 1, 2027"]
    assert text[2:5] == [
        "The prices start that day by themselves",
        "Kept December 11 at 7:00 PM by Mike",
        "3 prices go up, 1 goes down",
    ]
    assert text[5].startswith("Printed ") and text[5].endswith(" by Mike")

    def row(words: str) -> str:
        (found,) = [line for line in text if line.startswith(words + "  ")]
        return found.removeprefix(words).strip()

    assert row("General Tso's Chicken, Quart") == "24.95 to 27.45"
    assert row("Egg roll") == "3.50 to 3.95"
    assert row("Tsingtao") == "6.50 to 6.00"
    assert row("Brown rice") == "1.00 to 1.50"
    assert "OPTIONS: CHOICE OF RICE" in text and "CHEF'S SPECIALS" in text


def test_the_print_log_files_the_paper_as_a_price_list():
    h = Hub()
    job_id = h.print(h.kept(NEW_YEAR, QUART)["id"]).json()["job_id"]
    entry, _ = h.printing.log.get(job_id)
    assert (entry.sort, entry.title) == ("prices", "Friday, January 1, 2027")


def test_a_set_prints_at_the_printer_asked_for():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART)
    h.printing.printers = [*h.printing.printers, Printer("bar", "10.0.0.8", id="bar")]
    assert h.print(kept["id"], printer="bar").json()["printed_at"] == {"id": "bar", "name": "Bar"}
    assert h.print(kept["id"], printer="gone").json()["printed_at"]["id"] == "front"  # a stale choice refuses nothing


def test_no_printer_no_paper():
    h = Hub(printers=False)
    kept = h.kept(NEW_YEAR, QUART)
    assert refusal(h.print(kept["id"]))[:2] == (409, "no_printer")


def test_a_set_that_waits_no_longer_is_not_printed():
    h = Hub()
    back, started = h.kept(NEW_YEAR, QUART), h.kept(NEW_YEAR, BROWN)
    h.back(back["id"])
    assert refusal(h.print(back["id"])) == (404, "no_such_set", "Those prices do not wait any more.")
    assert refusal(h.print(99))[:2] == (404, "no_such_set")
    h.at = DAWN
    assert refusal(h.print(started["id"]))[:2] == (404, "no_such_set")
    assert h.printing.store.all() == []


def a_set(**more: Any) -> dict[str, Any]:
    return {
        "id": 3,
        "day": "2027-01-01",
        "saved_at": "2026-12-12T03:30:00+00:00",
        "by": "Mike",
        "up": 1,
        "down": 0,
        "sizes": [{"category": "Appetizers", "dish": "Egg Roll (2)", "size": None, "was": "4.95", "now": "5.45"}],
        "options": [],
        **more,
    }


def test_the_paper_says_the_day_they_start_when_they_were_kept_and_when_it_was_printed():
    paper = ahead_paper(a_set(), at=datetime(2026, 12, 20, 16, 30, tzinfo=EASTERN), by="Holly")
    assert (paper.title, paper.sort, paper.day) == ("PRICES TO START", "prices", "Friday, January 1, 2027")
    # kept late in the evening of the 11th by the restaurant's clock, wherever the hub's own stands
    assert paper.notes == (
        "The prices start that day by themselves",
        "Kept December 11 at 10:30 PM by Mike",
        "1 price goes up",
        "Printed December 20 at 4:30 PM by Holly",
    )
    assert ahead_paper(a_set(), at=datetime(2026, 12, 20, 8, 0, tzinfo=EASTERN)).notes[3] == (
        "Printed December 20 at 8:00 AM"
    )
    assert [(block.title, block.rows) for block in paper.blocks] == [
        ("APPETIZERS", (("Egg Roll (2)", "4.95 to 5.45"),))
    ]


def test_the_paper_of_a_set_that_was_changed_says_when_it_last_was_and_by_whom():
    changed = a_set(changed_at="2026-12-20T21:30:00+00:00", changed_by="Holly")
    paper = ahead_paper(changed, at=datetime(2026, 12, 21, 9, 0, tzinfo=EASTERN))
    assert paper.notes == (
        "The prices start that day by themselves",
        "Kept December 11 at 10:30 PM by Mike",
        "Changed December 20 at 4:30 PM by Holly",
        "1 price goes up",
        "Printed December 21 at 9:00 AM",
    )
    # nobody changed it: the paper is as it was
    assert len(ahead_paper(a_set(changed_at=None, changed_by=None)).notes) == 4
    nobody = ahead_paper(a_set(changed_at="2026-12-20T21:30:00+00:00", changed_by=None))
    assert nobody.notes[2] == "Changed December 20 at 4:30 PM"


def test_a_changed_set_prints_as_it_stands_now():
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    h.at = LATER
    h.changed(kept["id"], {**QUART, "price": "27.95"}, {**BROWN, "price": None}, day="2027-01-04")
    text = h.paper(h.print(kept["id"]).json()["job_id"])
    assert text[:2] == ["PRICES TO START", "Monday, January 4, 2027"]
    assert text[2:6] == [
        "The prices start that day by themselves",
        "Kept December 11 at 7:00 PM by Mike",
        "Changed December 20 at 4:30 PM by Mike",
        "1 price goes up",
    ]
    assert any("27.95" in line for line in text) and not any("Brown rice" in line for line in text)


@pytest.mark.parametrize(
    ("up", "down", "words"),
    [
        (12, 1, "12 prices go up, 1 goes down"),
        (1, 0, "1 price goes up"),
        (2, 0, "2 prices go up"),
        (0, 1, "1 price goes down"),
        (0, 3, "3 prices go down"),
        (1, 1, "1 price goes up, 1 goes down"),
        (1, 2, "1 price goes up, 2 go down"),
        (0, 0, "No price changes: the menu has these prices already"),
    ],
)
def test_how_many_go_up_and_down_in_words(up: int, down: int, words: str):
    assert will(up, down) == words


# --- on a database -----------------------------------------------------------------------------------------------

needs_database = pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")


@pytest.fixture
def stored():
    """A hub whose menu is kept in PostgreSQL, the restaurant's example menu just read in, and no prices
    waiting; what a test left waiting is taken away after it, so no other test's menu meets its day."""
    import psycopg

    from pos.menu.store import MenuStore

    from .test_store import TABLES

    with psycopg.connect(DSN) as conn:
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations CASCADE")
    store = MenuStore(DSN)
    menu = MenuService(load_definitions("restaurant"), store=store)
    menu.REFRESH_SECONDS = 0.0  # every look reads the store, so a test need not wait two seconds for the next
    try:
        yield Hub(
            menu=menu,
            staff=Directory([Staff.with_pin("s3", "Mike", "manager", "9999")]),
            tokens=Tokens("test"),
        )
    finally:
        with psycopg.connect(DSN) as conn:
            conn.execute("DELETE FROM prices_ahead")
        store.close()


def rows(sql: str, *args: Any) -> list[dict[str, Any]]:
    import psycopg
    from psycopg.rows import dict_row

    with psycopg.connect(DSN, row_factory=dict_row) as conn:
        return conn.execute(sql, args).fetchall()


@needs_database
def test_on_a_database_prices_are_kept_listed_and_started_as_a_save_of_the_menu(stored: Hub):
    h = stored
    before = h.menu.revision
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    assert (kept["by"], kept["up"], [line["now"] for line in kept["sizes"]]) == ("Mike", 2, ["27.45"])
    assert h.waiting() == [kept] and h.menu.revision == before and h.rings() == "25.95"
    (row,) = rows("SELECT * FROM prices_ahead")
    assert (row["starts_on"], row["saved_by"], row["started_at"], row["back_at"]) == (
        date(2027, 1, 1),
        "Mike (s3)",
        None,
        None,
    )
    assert row["prices"] == [
        {"kind": "size", "id": "GTC:quart", "price": "27.45", "names": row["prices"][0]["names"]},
        {"kind": "option", "id": "rice:brown", "price": "1.50", "names": row["prices"][1]["names"]},
    ]
    assert [one["names"]["en"] for one in row["prices"]] == ["Quart", "Brown rice"]
    h.at = DAWN - timedelta(seconds=1)
    assert h.rings() == "25.95" and h.menu.revision == before
    told = h.told
    h.at = DAWN
    assert h.rings() == "28.95" and h.prices() == (D("27.45"), D("1.50"))
    assert h.told == told + 1 and h.waiting() == []
    # the start is a save in the menu's log, in the name of whoever kept the prices: two rows, one moment
    log = rows("SELECT * FROM audit_log WHERE id > %s ORDER BY id", before)
    assert [(entry["actor"], entry["table_name"], entry["action"]) for entry in log] == [
        ("Mike (s3)", "item_variant", "update"),
        ("Mike (s3)", "modifier_option", "update"),
    ]
    assert len({entry["at"] for entry in log}) == 1 and h.menu.revision == log[-1]["id"]
    (row,) = rows("SELECT * FROM prices_ahead")
    assert (row["started_at"], row["started_save"], row["back_at"]) == (log[0]["at"], log[-1]["id"], None)
    # and "the prices that changed" lists it as one, and says when its prices were kept
    (save,) = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert (save["save"], save["by"], save["up"], save["down"]) == (log[-1]["id"], "Mike", 2, 0)
    assert save["ahead"] == row["saved_at"].isoformat() and save["at"] == log[0]["at"].isoformat()
    # a start is not started again
    h.at = DAWN + timedelta(days=3)
    assert h.prices() == (D("27.45"), D("1.50")) and h.menu.revision == log[-1]["id"]


@needs_database
def test_on_a_database_each_set_is_a_save_of_its_own_the_earlier_day_first(stored: Hub):
    h = stored
    h.kept("2027-01-02", ROLL)
    h.kept(NEW_YEAR, QUART)
    h.kept(NEW_YEAR, BROWN)
    # they wait by their day, and of one day in the order they were kept: not in the order kept alone
    assert [(one["day"], len(one["options"])) for one in h.waiting()] == [
        (NEW_YEAR, 0),
        (NEW_YEAR, 1),
        ("2027-01-02", 0),
    ]
    before = h.menu.revision
    h.at = datetime(2027, 1, 4, 12, 0, tzinfo=EASTERN)  # the hub was off for three days
    assert h.prices() == (D("27.45"), D("1.50")) and h.waiting() == []
    log = rows("SELECT * FROM audit_log WHERE id > %s ORDER BY id", before)
    assert [entry["table_name"] for entry in log] == ["item_variant", "modifier_option", "item_variant"]
    assert [entry["after"]["code"] for entry in log] == ["quart", "brown", "regular"]
    assert len({entry["at"] for entry in log}) == 3
    saves = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert [save["save"] for save in saves] == [entry["id"] for entry in reversed(log)]
    assert all(save["ahead"] is not None for save in saves)


@needs_database
def test_on_a_database_a_set_taken_back_never_starts_and_stays_written_down(stored: Hub):
    h = stored
    kept = h.kept(NEW_YEAR, QUART)
    before = h.menu.revision
    assert h.back(kept["id"]).json() == {"taken_back": kept["id"], "waiting": []}
    assert h.back(kept["id"]).status_code == 200  # again is no trouble, and whoever was first stays written
    h.at = DAWN
    assert h.prices()[0] == D("24.95") and h.menu.revision == before
    (row,) = rows("SELECT * FROM prices_ahead")
    assert (row["back_by"], row["started_at"]) == ("Mike (s3)", None) and row["back_at"] is not None
    assert refusal(h.back(kept["id"] + 50))[:2] == (404, "no_such_set")
    # its size is free for another day, and that one cannot be taken back once it has started
    again = h.kept("2027-02-01", QUART)
    h.at = datetime(2027, 2, 1, 4, 0, tzinfo=EASTERN)
    assert h.prices()[0] == D("27.45")
    assert refusal(h.back(again["id"]))[:2] == (409, "started")


@needs_database
def test_on_a_database_a_set_is_changed_in_its_row_and_what_it_was_stays_written_down(stored: Hub):
    h = stored
    kept = h.kept(NEW_YEAR, QUART, BROWN, ROLL)
    before = h.menu.revision
    (was,) = rows("SELECT * FROM prices_ahead")
    first = h.changed(kept["id"], {**QUART, "price": "27.95"}, {**BROWN, "price": None})
    second = h.changed(kept["id"], day="2027-01-04")
    (row,) = rows("SELECT * FROM prices_ahead")
    # the row is the set as it stands; who kept it and when is as it was, and it still waits
    assert (row["id"], row["starts_on"], row["saved_at"], row["saved_by"]) == (
        kept["id"],
        date(2027, 1, 4),
        was["saved_at"],
        "Mike (s3)",
    )
    assert (row["started_at"], row["back_at"]) == (None, None)
    assert [(one["id"], one["price"]) for one in row["prices"]] == [("GTC:quart", "27.95"), ("EGGROLL:regular", "3.95")]
    assert row["prices"][0]["names"] == was["prices"][0]["names"] and row["prices"][1] == was["prices"][2]
    # and each change is written after the one before it, with who and when, and what was another
    one, two = row["changes"]
    assert {key: value for key, value in one.items() if key != "at"} == {
        "by": "Mike (s3)",
        "prices": [
            {"kind": "size", "id": "GTC:quart", "was": "27.45", "now": "27.95"},
            {"kind": "option", "id": "rice:brown", "was": "1.50", "now": None},
        ],
    }
    assert {key: value for key, value in two.items() if key != "at"} == {
        "by": "Mike (s3)",
        "day": {"was": "2027-01-01", "now": "2027-01-04"},
    }
    assert was["saved_at"] <= datetime.fromisoformat(one["at"]) <= datetime.fromisoformat(two["at"])
    assert (first["changed_at"], second["changed_at"]) == (one["at"], two["at"])
    assert (second["changed_by"], second["by"], second["day"]) == ("Mike", "Mike", "2027-01-04")
    assert h.waiting() == [second]
    # the menu was not touched: nothing in its log, and the quart rings as it did
    assert h.menu.revision == before and rows("SELECT * FROM audit_log WHERE id > %s", before) == []
    assert h.rings() == "25.95"
    # the old day passes and nothing starts; on the new one the prices as they were left are a save
    h.at = DAWN + timedelta(days=2)
    assert h.prices() == (D("24.95"), D("1.00")) and h.menu.revision == before
    h.at = datetime(2027, 1, 4, 4, 0, tzinfo=EASTERN)
    assert h.prices() == (D("27.95"), D("1.00")) and h.waiting() == []
    # "the prices that changed" says who kept them, and who changed them last while they waited
    (save,) = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert (save["by"], save["ahead"], save["up"]) == ("Mike", was["saved_at"].isoformat(), 2)
    assert (save["ahead_changed"], save["ahead_changed_by"]) == (two["at"], "Mike")


@needs_database
def test_on_a_database_a_change_that_changes_nothing_or_is_refused_writes_nothing(stored: Hub):
    h = stored
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    (was,) = rows("SELECT * FROM prices_ahead")
    assert h.changed(kept["id"], QUART, day=NEW_YEAR) == kept
    assert refusal(h.change(kept["id"], {**QUART, "price": "27.95"}, {**ROLL, "price": "4.25"}))[:2] == (
        422,
        "bad_price",
    )
    assert refusal(h.change(kept["id"], {**QUART, "price": "27.95"}, day="2026-12-11"))[:2] == (422, "bad_day")
    assert refusal(h.change(kept["id"], {**QUART, "price": None}, {**BROWN, "price": "1.00"}))[:2] == (
        422,
        "nothing_new",
    )
    assert rows("SELECT * FROM prices_ahead") == [was] and was["changes"] == []
    # one that started says nobody changed it where "the prices that changed" lists its save
    h.at = DAWN
    (save,) = h.c.get("/admin/menu/price-changes", headers=h.manager).json()["saves"]
    assert save["ahead"] is not None and (save["ahead_changed"], save["ahead_changed_by"]) == (None, None)


@needs_database
def test_on_a_database_a_set_that_started_or_was_taken_back_is_not_changed(stored: Hub):
    h = stored
    back = h.kept("2027-02-01", ROLL)
    kept = h.kept(NEW_YEAR, QUART)
    assert h.back(back["id"]).status_code == 200
    assert refusal(h.change(back["id"], {**ROLL, "price": "4.25"})) == (
        404,
        "no_such_set",
        "Those prices do not wait any more.",
    )
    assert refusal(h.change(kept["id"] + 50, day="2027-01-04"))[:2] == (404, "no_such_set")
    h.at = DAWN
    assert refusal(h.change(kept["id"], {**QUART, "price": "27.95"}))[:2] == (409, "started")
    assert [row["changes"] for row in rows("SELECT * FROM prices_ahead ORDER BY id")] == [[], []]
    assert h.prices()[0] == D("27.45")


@needs_database
def test_on_a_database_a_second_change_is_made_to_what_the_first_left(stored: Hub):
    """Two terminals change one set: each change is weighed against the set as it is read with its row
    held, so the second sees what the first did, and the last one stands."""
    from pos.menu.store import MenuStore

    h = stored
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    seen: list[list[str]] = []

    def to(price: str):
        def change(one: ahead.Kept):
            seen.append([row["price"] for row in one.prices])
            return ahead.changed(one, h.menu.defs, date(2026, 12, 11), prices=[{**QUART, "price": price}])

        return change

    second = MenuStore(DSN)
    try:
        first = h.menu.store.ahead_change(kept["id"], "Mike (s3)", to("27.95"))
        last = second.ahead_change(kept["id"], "Holly (s5)", to("28.45"))
        same = second.ahead_change(kept["id"], "Holly (s5)", to("28.45"))
    finally:
        second.close()
    assert seen == [["27.45", "1.50"], ["27.95", "1.50"], ["28.45", "1.50"]]
    assert isinstance(first, ahead.Kept) and isinstance(last, ahead.Kept) and same == last
    assert [(entry["by"], entry["prices"][0]["was"], entry["prices"][0]["now"]) for entry in last.changes] == [
        ("Mike (s3)", "27.45", "27.95"),
        ("Holly (s5)", "27.95", "28.45"),
    ]
    (listed,) = h.waiting()
    assert (listed["sizes"][0]["now"], listed["changed_by"]) == ("28.45", "Holly")


@needs_database
def test_on_a_database_a_change_waits_for_a_start_under_way_and_is_then_refused(stored: Hub):
    """The day's start holds the set's row while it puts the prices on the menu. A change that comes in that
    moment waits for it, and is then told the set has started: it is not written onto a set whose prices
    are on the menu already (the answer would say a price waits that never will be the menu's)."""
    import threading

    import psycopg

    h = stored
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    answers: list[Any] = []

    def to_2795(one: ahead.Kept):
        return ahead.changed(one, h.menu.defs, date(2026, 12, 11), prices=[{**QUART, "price": "27.95"}])

    asked = threading.Thread(target=lambda: answers.append(h.menu.store.ahead_change(kept["id"], "Mike (s3)", to_2795)))
    with psycopg.connect(DSN) as start:
        start.execute("SELECT * FROM prices_ahead WHERE id = %s FOR UPDATE", (kept["id"],))  # as `ahead_start` holds it
        asked.start()
        asked.join(0.5)
        assert asked.is_alive() and answers == []  # it waits
        start.execute("UPDATE prices_ahead SET started_at = now() WHERE id = %s", (kept["id"],))
    asked.join(10)
    assert not asked.is_alive() and answers == ["started"]
    (row,) = rows("SELECT * FROM prices_ahead")
    assert [one["price"] for one in row["prices"]] == ["27.45", "1.50"] and row["changes"] == []


@needs_database
def test_a_database_that_takes_no_writes_says_so_of_prices_that_wait_in_the_menu_s_own_words(stored: Hub):
    """A standby answers a write with PostgreSQL's own error. The store says it as the menu's (`ReadOnlyError`),
    which a call answers as 503 `read_only`, and the screen goes to the hub in charge: of a keep, of a change
    (also one that would change nothing: the row cannot be held there), of a take-back and of the start."""
    from psycopg.rows import dict_row

    from pos import db
    from pos.menu.store import MenuStore

    h = stored
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    standby = MenuStore.__new__(MenuStore)  # reads, and is refused every write, as a standby is
    standby._pool = db.pool(f"{DSN}?options=-c%20default_transaction_read_only%3Don", row_factory=dict_row)

    def change(price: str):
        return lambda one: ahead.changed(one, h.menu.defs, date(2026, 12, 11), prices=[{**QUART, "price": price}])

    try:
        assert [one.id for one in standby.ahead_waiting()] == [kept["id"]]
        with pytest.raises(ReadOnlyError):
            standby.ahead_keep(date(2027, 2, 1), "Mike (s3)", [dict(ROLL)], check=lambda waiting: None)
        with pytest.raises(ReadOnlyError):
            standby.ahead_change(kept["id"], "Mike (s3)", change("27.95"))
        with pytest.raises(ReadOnlyError):
            standby.ahead_change(kept["id"], "Mike (s3)", change("27.45"))
        with pytest.raises(ReadOnlyError):
            standby.ahead_back(kept["id"], "Mike (s3)")
        with pytest.raises(ReadOnlyError):
            standby.ahead_start(date(2027, 1, 1), None, ahead.applied)
    finally:
        standby.close()
    (row,) = rows("SELECT * FROM prices_ahead")
    assert [one["price"] for one in row["prices"]] == ["27.45", "1.50"] and row["changes"] == []
    assert (row["started_at"], row["back_at"]) == (None, None)


@needs_database
def test_on_a_database_a_set_that_changes_nothing_starts_as_no_save(stored: Hub):
    h = stored
    h.kept(NEW_YEAR, QUART, TEA)
    by_hand = ahead.copy_of(h.menu.defs)
    by_hand.variants["GTC:quart"] = replace(by_hand.variants["GTC:quart"], base_price=D("27.45"))
    del by_hand.variants["TEA:pot"]
    by_hand.entries = [entry for entry in by_hand.entries if entry.item != "TEA"]
    h.menu.save(by_hand, actor="Mike (s3)")
    before = h.menu.revision
    h.at = DAWN
    assert h.prices()[0] == D("27.45") and h.waiting() == [] and h.menu.revision == before
    (row,) = rows("SELECT * FROM prices_ahead")
    assert row["started_at"] is not None and row["started_save"] is None
    assert rows("SELECT * FROM audit_log WHERE id > %s", before) == []


@needs_database
def test_on_a_database_the_rules_hold_as_in_memory(stored: Hub):
    h = stored
    first = h.kept(NEW_YEAR, QUART)
    assert refusal(h.keep("2027-02-01", QUART))[:2] == (409, "already_waits")
    assert refusal(h.keep("2026-12-11", ROLL))[:2] == (422, "bad_day")
    stale = h.keep(NEW_YEAR, ROLL, revision=h.menu.revision - 1)
    assert stale.status_code == 409 and stale.json()["detail"] == {"error": "stale", "revision": h.menu.revision}
    assert h.waiting() == [first] and len(rows("SELECT * FROM prices_ahead")) == 1
    assert h.keep("2027-02-01", ROLL, revision=h.menu.revision).status_code == 201
    printed = h.print(first["id"])
    assert printed.status_code == 202 and h.paper(printed.json()["job_id"])[0] == "PRICES TO START"


@needs_database
def test_on_a_database_two_hubs_that_look_at_once_start_a_set_once(stored: Hub):
    from pos.menu.store import MenuStore

    h = stored
    h.kept(NEW_YEAR, QUART)
    before = h.menu.revision
    second = MenuStore(DSN)
    try:
        day = date(2027, 1, 1)
        assert h.menu.store.ahead_due(day) and second.ahead_due(day)
        started = [store.ahead_start(day, None, ahead.applied) for store in (second, h.menu.store, second)]
        assert [one is not None for one in started] == [True, False, False]
        assert not second.ahead_due(day)
    finally:
        second.close()
    assert len(rows("SELECT * FROM audit_log WHERE id > %s", before)) == 1


@needs_database
def test_on_a_database_a_standby_starts_nothing_and_leaves_it_to_the_hub_in_charge(stored: Hub, monkeypatch):
    h = stored
    h.kept(NEW_YEAR, QUART)

    def standby(*args: Any, **more: Any) -> Any:
        raise ReadOnlyError("the menu's database is a standby")

    writes = h.menu.store.ahead_start
    monkeypatch.setattr(h.menu.store, "ahead_start", standby)
    h.at = DAWN
    assert h.rings() == "25.95" and len(h.waiting()) == 1  # it reads what waits, and sells as the menu stands
    monkeypatch.setattr(h.menu.store, "ahead_start", writes)
    assert h.rings() == "25.95"  # and does not try again look after look
    h.menu._ahead_after = 0.0  # a minute on (or the hub in charge did it meanwhile: the menu's revision moved)
    assert h.prices()[0] == D("27.45")


@needs_database
def test_on_a_database_a_set_the_menu_cannot_take_is_left_waiting_and_the_menu_is_sold_from(stored: Hub, caplog):
    """The menu's tables refuse a price of the set: a rule put on the table for this test stands for
    whatever a database may come to hold against a row. On the day the save is undone as a whole, the hub
    says so in its log and goes on selling; the set still waits, and starts once the tables take it."""
    import psycopg

    h = stored
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    before = h.menu.revision
    with psycopg.connect(DSN) as conn:
        conn.execute("ALTER TABLE item_variant ADD CONSTRAINT under_27 CHECK (base_price < 27)")
    h.at = DAWN
    with caplog.at_level("ERROR", logger="pos.menu.service"):
        assert h.rings() == "25.95"  # the quart's was refused, so brown rice's is not on the menu either
    assert "the prices kept for a day could not be started" in caplog.text and "CannotStart" in caplog.text
    assert h.menu.revision == before and [one["id"] for one in h.waiting()] == [kept["id"]]
    assert rows("SELECT started_at, started_save FROM prices_ahead") == [{"started_at": None, "started_save": None}]
    assert rows("SELECT count(*) AS n FROM audit_log WHERE id > %s", before) == [{"n": 0}]
    with psycopg.connect(DSN) as conn:
        conn.execute("ALTER TABLE item_variant DROP CONSTRAINT under_27")
    h.menu._ahead_after = 0.0  # a minute on
    assert h.rings() == "28.95" and h.waiting() == []


def test_a_price_of_a_set_that_reads_as_none_is_passed_over_and_the_others_start():
    """A row somebody wrote by hand: the calls keep no such price (`bad_price`). The day does not stop for
    it, and the price it would have changed stays."""
    h = Hub()
    kept = h.kept(NEW_YEAR, QUART, BROWN)
    (row,) = h.menu._ahead._rows
    assert row.kept.id == kept["id"]
    wrong = ({**row.kept.prices[0], "price": "123456789012.00"}, *row.kept.prices[1:])
    row.kept = replace(row.kept, prices=wrong)
    assert [line["now"] for line in h.waiting()[0]["options"]] == ["1.50"] and h.waiting()[0]["sizes"] == []
    h.at = DAWN
    assert h.rings() == "26.45" and h.prices() == (D("24.95"), D("1.50")) and h.waiting() == []


@needs_database
def test_on_a_database_the_table_has_not_reached_nothing_waits_and_nothing_fails(stored: Hub):
    """A standby whose primary has not been updated yet reads its primary's tables: no `prices_ahead`."""
    import psycopg

    h = stored
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE prices_ahead, schema_migrations")
    try:
        h.at = DAWN
        assert h.waiting() == [] and h.rings() == "25.95"
        assert h.menu.store.ahead_starts() == {} and not h.menu.store.ahead_due(date(2027, 1, 1))
        assert refusal(h.back(1))[:2] == (404, "no_such_set")
        listed = h.c.get("/admin/menu/price-changes", headers=h.manager).json()
        assert listed == {"saves": [], "revision": h.menu.revision}
    finally:
        from pos.migrations import m009_prices_ahead

        with psycopg.connect(DSN) as conn:
            conn.execute(m009_prices_ahead.SQL)


def test_a_save_that_was_a_start_says_when_its_prices_were_kept():
    from pos.menu.price_changes import saves

    from .test_price_changes import EVENING as LATER
    from .test_price_changes import MORNING, menu, size

    made = saves(
        [
            size(11, MORNING, "EGGROLL", "regular", "Regular", "4.95", "5.45"),
            size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
            size(21, LATER, "EGGROLL", "regular", "Regular", "5.45", "5.5"),
        ],
        menu(),
        ahead={12: datetime(2026, 11, 20, 15, 0, tzinfo=UTC), 11: datetime(2020, 1, 1, tzinfo=UTC)},
    )
    # by the number that names the save (its last row's), and of no other save
    assert [(save["save"], save["ahead"]) for save in made] == [(21, None), (12, "2026-11-20T15:00:00+00:00")]
    assert [
        save["ahead"] for save in saves([size(11, MORNING, "EGGROLL", "regular", "Regular", "1", "2")], menu())
    ] == [None]


def test_a_save_that_was_the_start_of_changed_prices_says_who_changed_them_last():
    from pos.menu.price_changes import saves

    from .test_price_changes import EVENING as LATER_SAVE
    from .test_price_changes import MORNING, menu, size

    rows = [
        size(12, MORNING, "WINGS", "6pc", "6 pieces", "9.95", "10.95"),
        size(21, LATER_SAVE, "EGGROLL", "regular", "Regular", "5.45", "5.5"),
        size(30, LATER_SAVE + timedelta(days=1), "EGGROLL", "regular", "Regular", "5.5", "5.75"),
    ]
    kept = datetime(2026, 11, 20, 15, 0, tzinfo=UTC)
    last = {"at": "2026-11-25T17:00:00+00:00", "by": "Holly (s4)", "day": {"was": "2026-12-01", "now": "2026-12-08"}}
    made = saves(rows, menu(), ahead={12: kept, 30: kept}, changed={12: last, 21: last})
    assert [(save["save"], save["ahead_changed"], save["ahead_changed_by"]) for save in made] == [
        (30, None, None),  # a start nobody changed
        (21, None, None),  # no start at all: a change of it means nothing
        (12, "2026-11-25T17:00:00+00:00", "Holly"),
    ]
    # and a change nobody is named for says so
    (nobody,) = saves(rows[:1], menu(), ahead={12: kept}, changed={12: {"at": "2026-11-25T17:00:00+00:00"}})
    assert (nobody["ahead_changed"], nobody["ahead_changed_by"]) == ("2026-11-25T17:00:00+00:00", "nobody named")
