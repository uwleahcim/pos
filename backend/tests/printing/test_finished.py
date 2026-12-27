"""Ready by itself (docs/kitchen-screens.md): with the location's switch on, the kitchen's last mark on a to-go
order marks it Ready, as a tap on Ready at a POS screen does. Off until a manager turns it on. The order is
finished once nothing of it is left to mark where its bag is packed: at the takeout station's screen (the
packer's tap, or the pass sending the dish out), and for a dish that screen never lists, at the pass."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from pos.api.owed import TEXTS, TICKETS, Followed
from pos.printing.finished import BY, DEVICE, finished, op_ready, packed_at, readies
from pos.printing.printers import clean_printers
from pos.printing.reading import SOON_MS
from pos.printing.screen import PASS, clean_kitchen_screens
from pos.settings import DEFAULTS, SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore, replay
from pos.sync.pgstore import ReadOnlyError, StuckError

from ..conftest import T0, make_op, office
from .test_held import CATERING, START, hub, post, release
from .test_other_stations import BEER, CHICKEN, ROLL, kitchen
from .test_screen import PHONE, at_pass, mark, on, out, passed, screen, send
from .test_stations import manager
from .test_ticket_skips import op, skipping
from .test_ticket_skips import send as send_from

LINDA = {**PHONE, "phone": "781 555 0142"}
"""A phone order with a number to text."""
STATIONS = ("wok", "sushi", "bar", "takeout")


def marking(settings: SettingStore | None = None, *, on: bool = True) -> SettingStore:
    """The location's settings with the kitchen marking to-go orders Ready (or told not to)."""
    settings = settings or SettingStore()
    settings.put("kitchen_screens", clean_kitchen_screens({"marks_ready": on}))
    return settings


def shop(settings: SettingStore | None = None) -> TestClient:
    """A kitchen with a printer at every station, where the kitchen marks to-go orders Ready."""
    return kitchen(*STATIONS, settings=marking(settings))


def stage(c: TestClient, order_id: str = "o1") -> str:
    return c.get(f"/orders/{order_id}").json()["fields"].get("stage") or "new"


def texts(c: TestClient) -> list[tuple[str, str]]:
    """The texts that went out: what kind, and to which order."""
    listed = c.get("/messages", headers=office(c)).json()["messages"]
    return [(text["kind"], text["order_id"]) for text in listed]


def say(c: TestClient, order_id: str, name: str, kind: str, at: int, device: str = "t1", **data) -> dict:
    """One more operation on the order from a POS screen; what the hub answered."""
    sent = {**op(device, f"{order_id}-{name}", kind, at, **data), "order_id": order_id}
    answer = c.post(f"/orders/{order_id}/ops", json=[sent])
    assert answer.status_code == 202 and answer.json()["refused"] == [], answer.text
    return answer.json()


# --- the switch ---------------------------------------------------------------------------------------------


def test_the_kitchen_marks_nothing_ready_until_a_manager_turns_it_on():
    c = kitchen(*STATIONS)
    assert c.get("/settings/kitchen_screens").json() == {"warn": 10, "late": 20, "marks_ready": False}
    assert DEFAULTS["kitchen_screens"]["marks_ready"] is False
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    mark(c, "o1", "takeout", "L0-1", "L0-2", at=60)
    out(c, "o1", "L0-1", "L0-2", at=70)
    assert stage(c) == "new" and texts(c) == []
    # the packer's ticket is finished and can be brought back, as before
    assert on(c, "takeout") == [] and [order for order, _ in on(c, "takeout", recent=True)] == ["o1"]
    assert "readies" not in screen(c, "takeout")["recent"][0]


def test_a_manager_turns_it_on_and_the_minutes_stay_as_they_were():
    c = kitchen(*STATIONS)
    assert c.put("/settings/kitchen_screens", json={"marks_ready": True}).status_code == 401
    boss = manager(c)
    assert c.put("/settings/kitchen_screens", json={"warn": 5, "late": 12}, headers=boss).status_code == 200
    kept = c.put("/settings/kitchen_screens", json={"marks_ready": True}, headers=boss)
    assert kept.status_code == 200 and kept.json() == {"warn": 5, "late": 12, "marks_ready": True}
    # a screen from before the switch saves the minutes alone: the switch stays where the manager put it
    kept = c.put("/settings/kitchen_screens", json={"warn": 6, "late": 12}, headers=boss)
    assert kept.json() == {"warn": 6, "late": 12, "marks_ready": True}
    assert c.put("/settings/kitchen_screens", json={"marks_ready": False}, headers=boss).json()["marks_ready"] is False
    assert c.put("/settings/kitchen_screens", json={"marks_ready": "yes please"}, headers=boss).status_code == 422
    assert c.get("/settings/kitchen_screens").json() == {"warn": 6, "late": 12, "marks_ready": False}


def test_the_setting_is_yes_or_no():
    assert clean_kitchen_screens({}) == {"warn": 10, "late": 20, "marks_ready": False}
    assert clean_kitchen_screens({"marks_ready": True, "warn": 3}) == {"warn": 3, "late": 20, "marks_ready": True}
    assert clean_kitchen_screens({"marks_ready": None})["marks_ready"] is False  # left out: as it starts
    for wrong in (1, 0, "true", []):
        with pytest.raises(ValueError, match="yes or no"):
            clean_kitchen_screens({"marks_ready": wrong})


# --- the packer's tap ---------------------------------------------------------------------------------------


def test_the_packer_s_done_marks_the_order_ready_and_the_customer_is_told():
    c = shop()
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    mark(c, "o1", "wok", "L0-1", at=55)  # a cook's word is about the dish, not about the bag
    assert stage(c) == "new" and texts(c) == []
    said = op("k1", "o1-bagged", "done", 60, station="takeout", line_ids=["L0-1", "L0-2"])
    answer = c.post("/orders/o1/ops", json=[{**said, "order_id": "o1"}]).json()
    assert stage(c) == "ready"
    assert texts(c) == [("ready", "o1")]
    # the screen's answer is about what it sent, and carries the text that went out for it
    assert answer["accepted"] == ["o1-bagged"] and answer["refused"] == []
    assert [text["kind"] for text in answer["texts"]] == ["ready"]
    # the Ready is the hub's own operation, in the check's history like a person's
    ready = [o for o in c.app.state.store.for_order("o1") if o.kind == "set_field" and o.data.get("stage") == "ready"]
    assert [(o.op_id, o.device, o.hlc.node, o.data) for o in ready] == [
        ("o1-bagged:ready", "kitchen", "kitchen", {"stage": "ready", "by": "Kitchen screen"})
    ]
    assert (DEVICE, BY) == ("kitchen", "Kitchen screen")
    assert c.app.state.store.owed() == [], "what follows the Ready was done, and struck out"
    assert ready[0].hlc > HLC(T0 + 60, 0, "k1"), "after the mark it answers, whatever the screens' clocks say"
    steps = c.get("/orders/o1/history", headers=office(c)).json()["steps"]
    assert [(step["by"], step["device"]) for step in steps if step["what"] == "stage"] == [(BY, DEVICE)]
    # and it is off every screen of the kitchen, the last ones too: it is the counter's now
    assert on(c, "takeout") == on(c, "takeout", recent=True) == [] and on(c, "wok") == [] and at_pass(c) == []


def test_a_dish_at_a_time_marks_it_with_the_last_dish():
    c = shop()
    send(c, "o1", CHICKEN, ROLL, BEER, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)
    mark(c, "o1", "takeout", "L0-2", at=61)
    assert stage(c) == "new"
    mark(c, "o1", "takeout", "L0-2", at=62, done=False)  # not that one after all
    mark(c, "o1", "takeout", "L0-3", at=63)
    assert stage(c) == "new", "one dish is still to go in the bag"
    mark(c, "o1", "takeout", "L0-2", at=64)
    assert stage(c) == "ready" and texts(c) == [("ready", "o1")]


def test_an_order_sent_twice_is_ready_when_both_tickets_are_done():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    send(c, "o1", ROLL, at=60)  # the customer rang back for a roll: a ticket of its own
    mark(c, "o1", "takeout", "L0-1", at=120)
    assert stage(c) == "new" and [order for order, _ in on(c, "takeout")] == ["o1"]
    mark(c, "o1", "takeout", "L60-1", at=130)
    assert stage(c) == "ready"


def test_taking_a_mark_back_marks_nothing():
    c = shop()
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)
    mark(c, "o1", "takeout", "L0-1", at=61, done=False)
    assert stage(c) == "new"
    # nor does a word about a dish the order never had
    mark(c, "o1", "takeout", "L9", at=62)
    assert stage(c) == "new" and texts(c) == []


def test_a_mark_taken_back_never_marks_an_order_ready():
    """Also where everything else of it is packed: only a word that something is made can finish an order."""
    settings = marking(on=False)
    c = kitchen(*STATIONS, settings=settings)
    send(c, "o1", CHICKEN, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)  # bagged while the kitchen marked nothing Ready
    assert stage(c) == "new"
    marking(settings)  # a manager turns it on: nothing is marked for that
    assert stage(c) == "new" and texts(c) == []
    mark(c, "o1", "wok", "L0-1", at=70, done=False)  # the wok takes a word back
    assert stage(c) == "new" and texts(c) == []
    mark(c, "o1", "wok", "L0-1", at=80)  # the next word that something of it is made says it
    assert stage(c) == "ready" and texts(c) == [("ready", "o1")]


def test_what_follows_the_ready_is_owed_until_it_is_done(monkeypatch):
    """The Ready is stored first and followed after (docs/after-a-step.md): a hub that stops between the two
    has it written down that the customer is still to be told, and whoever finds that does it."""
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    store = c.app.state.store
    assert store.owed() == []
    monkeypatch.setattr("pos.api.kitchen.follow", lambda app, accepted, owes: Followed())  # it stops there
    mark(c, "o1", "takeout", "L0-1", at=60)
    assert stage(c) == "ready" and texts(c) == []
    (left,) = store.owed()
    assert (left.batch, tuple(left.parts), tuple(left.orders)) == ("o1-takeout-60:ready", (TICKETS, TEXTS), ("o1",))


def test_the_same_mark_heard_twice_marks_once():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)
    mark(c, "o1", "takeout", "L0-1", at=60)  # the screen's outbox sends it again
    log = c.app.state.store.for_order("o1")
    assert [o.op_id for o in log if o.device == DEVICE] == ["o1-takeout-60:ready"]
    assert texts(c) == [("ready", "o1")]


def test_an_order_put_back_with_the_kitchen_is_marked_again_by_the_next_mark_alone():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)
    say(c, "o1", "back", "set_field", 200, stage="new")
    assert stage(c) == "new", "nothing marks it again by the clock"
    assert on(c, "takeout") == [] and [order for order, _ in on(c, "takeout", recent=True)] == ["o1"]
    mark(c, "o1", "wok", "L0-1", at=210)  # a cook's word: the bag is still as the packer left it
    assert stage(c) == "ready", "the kitchen spoke again, and nothing of the order is left to pack"
    log = c.app.state.store.for_order("o1")
    assert [o.op_id for o in log if o.device == DEVICE] == ["o1-takeout-60:ready", "o1-wok-210:ready"]


# --- which order --------------------------------------------------------------------------------------------


def test_a_table_s_check_and_a_bar_tab_are_never_marked():
    c = shop()
    send(c, "o1", CHICKEN)  # table 12
    send(c, "o2", BEER, tab=True, customer_name="Priya", order_type="dine_in")
    mark(c, "o1", "wok", "L0-1", at=60)
    mark(c, "o1", "takeout", "L0-1", at=61)
    out(c, "o1", "L0-1", at=62)
    out(c, "o2", "L0-1", at=63)
    assert (stage(c, "o1"), stage(c, "o2")) == ("new", "new") and texts(c) == []
    assert not [o for order in ("o1", "o2") for o in c.app.state.store.for_order(order) if o.device == DEVICE]


def test_a_dish_still_to_send_holds_the_order_back():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    say(c, "o1", "more", "add_line", 55, line_id="L2", item="?", request=ROLL)  # rung in, not sent yet
    mark(c, "o1", "takeout", "L0-1", at=60)
    assert stage(c) == "new", "the roll has not gone to the kitchen"
    say(c, "o1", "fire2", "fire", 70, course="*")
    assert stage(c) == "new", "sending a dish is not the kitchen's word"
    mark(c, "o1", "takeout", "L2", at=80)
    assert stage(c) == "ready"


def test_a_dish_on_hold_holds_the_order_back():
    c = shop()
    say(c, "o1", "open", "create", 0, **LINDA)
    say(c, "o1", "a", "add_line", 1, line_id="L1", item="?", request=CHICKEN)
    say(c, "o1", "b", "add_line", 2, line_id="L2", item="?", request=ROLL)
    say(c, "o1", "hold", "set_line", 3, line_id="L2", on_hold=True)
    say(c, "o1", "fire", "fire", 50, course="*")
    assert on(c, "takeout") == [("o1", ["1 左宗鸡 (Qt)"])]
    mark(c, "o1", "takeout", "L1", at=60)
    assert stage(c) == "new", "the roll waits on hold: the order is not all made"


def test_a_voided_dish_does_not_hold_the_order_back():
    c = shop(skipping({}, voids=True))
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    say(c, "o1", "void", "void_line", 55, line_id="L0-2", reason="kitchen-error", by="Amy", by_id="s1")
    assert on(c, "takeout") == [("o1", ["1 左宗鸡 (Qt)", "~1 加州卷~"])]
    mark(c, "o1", "takeout", "L0-1", at=60)  # the struck dish was never tapped "seen"
    assert stage(c) == "ready"


def test_an_order_with_nothing_left_on_it_is_not_ready():
    c = shop(skipping({}, voids=True))
    send(c, "o1", CHICKEN, **LINDA)
    say(c, "o1", "void", "void_line", 55, line_id="L0-1", reason="kitchen-error", by="Amy", by_id="s1")
    mark(c, "o1", "takeout", "L0-1", at=60)  # seen
    assert stage(c) == "new" and texts(c) == []


def test_a_closed_order_and_one_that_is_ready_already_are_left_as_they_stand():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    say(c, "o1", "close", "close", 55)  # closed at the order's screen: no Ready is offered for it at the POS
    mark(c, "o1", "takeout", "L0-1", at=60)
    assert stage(c, "o1") == "new" and texts(c) == []
    send(c, "o2", CHICKEN, **LINDA)
    say(c, "o2", "ready", "set_field", 55, stage="ready")
    assert texts(c) == [("ready", "o2")]
    mark(c, "o2", "takeout", "L0-1", at=60)
    assert [o.op_id for o in c.app.state.store.for_order("o2") if o.device == DEVICE] == []
    assert texts(c) == [("ready", "o2")], "told once, by the person who tapped Ready"
    send(c, "o3", CHICKEN, **LINDA)
    say(c, "o3", "gone", "set_field", 55, stage="picked_up")
    mark(c, "o3", "takeout", "L0-1", at=60)
    assert stage(c, "o3") == "picked_up"


def test_an_order_sent_ahead_is_not_marked_before_its_ticket_prints():
    clock = [T0 + 100]
    c = hub(clock, log=OpStore(physical=lambda: clock[0]), settings=marking())
    post(
        c,
        op("t1", "o1-open", "create", 0, **{**CATERING, "phone": "781 555 0142"}),
        op("t1", "o1-1", "add_line", 1, line_id="L1", item="?", request=CHICKEN),
        op("t1", "o1-fire", "fire", 50, course="*"),
    )
    assert on(c, "takeout") == []  # sent on Tuesday for Saturday: no screen lists it
    mark(c, "o1", "takeout", "L1", at=60)  # a word no screen can give yet
    assert stage(c) == "new" and texts(c) == [], "a customer whose food nobody has started is told nothing"
    clock[0] = START - SOON_MS - 60_000
    mark(c, "o1", "wok", "L1", at=clock[0] - T0)
    assert stage(c) == "new", "a minute before its tickets print"
    clock[0] = START
    assert release(c)  # its time has come: the kitchen has it
    mark(c, "o1", "wok", "L1", at=START - T0 + 1)
    assert stage(c) == "ready" and texts(c) == [("ready", "o1")]


def test_a_delivery_is_marked_ready_and_nobody_is_told_to_come_for_it():
    c = shop()
    raj = {**LINDA, "customer_name": "Raj", "handover": "delivery", "address": "4 Oak Road"}
    send(c, "o1", CHICKEN, **raj)
    mark(c, "o1", "takeout", "L0-1", at=60)
    assert stage(c) == "ready" and texts(c) == [], "a delivery is brought: its text is the one when it leaves"


# --- the pass -----------------------------------------------------------------------------------------------


def test_the_pass_sending_every_dish_out_marks_the_order_ready():
    c = shop()
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    out(c, "o1", "L0-1", at=60)
    assert stage(c) == "new"
    out(c, "o1", "L0-2", at=70)
    assert stage(c) == "ready" and texts(c) == [("ready", "o1")]
    assert [o.op_id for o in c.app.state.store.for_order("o1") if o.device == DEVICE] == [f"o1-{PASS}-70:ready"]


def test_a_packer_who_took_the_word_back_after_the_pass_is_heard():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)
    assert stage(c) == "ready"
    say(c, "o1", "back", "set_field", 200, stage="new")
    mark(c, "o1", "takeout", "L0-1", at=210, done=False)  # brought back at the takeout station
    assert on(c, "takeout") == [("o1", ["1 左宗鸡 (Qt)"])] and stage(c) == "new"
    out(c, "o1", "L0-1", at=220)  # the pass's later word takes it off the packer's screen, as it always did
    assert on(c, "takeout") == [] and stage(c) == "ready"


def test_a_location_with_no_takeout_station_goes_by_the_pass_alone():
    settings = marking()
    settings.put("printers", clean_printers({"printers": [], "takeout_station": None, "bag_stations": []}))
    c = kitchen("wok", "sushi", settings=settings)
    send(c, "o1", CHICKEN, **LINDA)
    mark(c, "o1", "takeout", "L0-1", at=60)  # a station nobody packs at here
    mark(c, "o1", "wok", "L0-1", at=61)
    assert stage(c) == "new"
    out(c, "o1", "L0-1", at=70)
    assert stage(c) == "ready"


def test_a_dish_the_packer_s_screen_never_lists_counts_once_the_pass_sent_it_out():
    # the bar's own screen prints no ticket at the takeout station: a drink rung in there is handed over the bar
    skips = {"screens": [{"device": "bar1", "stations": ["takeout"]}]}
    c = shop(skipping(skips))
    send_from(c, "bar1", "o1", BEER, **LINDA)
    send_from(c, "t1", "o1", CHICKEN, at=60)
    assert on(c, "takeout") == [("o1", ["1 左宗鸡 (Qt)"])]
    mark(c, "o1", "takeout", "L0-1", at=119)  # a word the packer's screen cannot give: it does not list the beer
    assert says(c, "takeout") == [("o1", False)], "nor does the packer's button say it finishes the order"
    mark(c, "o1", "takeout", "L60-1", at=120)
    assert stage(c) == "new", "the beer is not the packer's to mark"
    out(c, "o1", "L0-1", at=130)
    assert stage(c) == "ready"


# --- what the screen is told ----------------------------------------------------------------------------------


def says(c: TestClient, *stations: str, at_the_pass: bool = False) -> list[tuple[str, bool]]:
    """Each ticket still to make on a screen, with whether it says its button marks the order Ready."""
    board = passed(c, *stations) if at_the_pass else screen(c, *stations)
    return [(ticket["id"].split(":")[0], ticket.get("readies") is True) for ticket in board["tickets"]]


def test_a_ticket_says_when_finishing_it_marks_the_order_ready():
    c = shop()
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    send(c, "o2", CHICKEN)  # a table's
    assert says(c, "takeout") == [("o1", True)]
    assert says(c, "wok") == [("o1", False), ("o2", False)], "a cook's Done is about the dishes"
    assert says(c, at_the_pass=True) == [("o1", True), ("o2", False)]
    assert screen(c, "takeout")["tickets"][0]["readies"] is True
    # one screen for the wok and the bags: its mark names the takeout station too
    assert says(c, "wok", "takeout") == [("o1", True), ("o2", False)]


def test_the_first_ticket_of_two_does_not_say_it_and_the_last_one_does():
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    send(c, "o1", ROLL, at=60)
    assert says(c, "takeout") == [("o1", False), ("o1", False)], "neither finishes the order by itself"
    mark(c, "o1", "takeout", "L0-1", at=120)
    assert says(c, "takeout") == [("o1", True)]
    assert says(c, at_the_pass=True) == [("o1", False), ("o1", True)]


def test_a_finished_ticket_never_says_it():
    """Its button brings it back. Also where one more word of that screen would finish the order: the pass sent
    the first ticket out, and the packer has taken the word on it back since."""
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    send(c, "o1", ROLL, at=60)
    out(c, "o1", "L0-1", at=120)
    mark(c, "o1", "takeout", "L0-1", at=130, done=False)
    mark(c, "o1", "takeout", "L60-1", at=140)
    (gone,) = passed(c)["recent"]
    assert [line["line_id"] for line in gone["lines"]] == ["L0-1"] and "readies" not in gone
    assert says(c, "takeout") == [("o1", True)] and stage(c) == "new"


def test_no_ticket_says_it_where_the_kitchen_marks_nothing_ready_or_the_order_is_not_one_for_ready():
    off = kitchen(*STATIONS, settings=marking(on=False))
    send(off, "o1", CHICKEN, **LINDA)
    assert says(off, "takeout") == [("o1", False)] and says(off, at_the_pass=True) == [("o1", False)]
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    say(c, "o1", "more", "add_line", 55, line_id="L2", item="?", request=ROLL)  # still to send
    assert says(c, "takeout") == [("o1", False)]
    send(c, "o2", CHICKEN, **LINDA)
    say(c, "o2", "close", "close", 55)
    assert says(c, "takeout") == [("o1", False), ("o2", False)]


def test_a_ticket_shown_ahead_of_its_time_does_not_say_it(monkeypatch):
    """A screen can list an order sent ahead a little early: the hub could not read what it holds (the paper
    is what the kitchen cooks from, so the screen shows rather than hides), and the screen that sent it has a
    fast clock. A tap on that ticket marks nothing Ready before its time, so its button does not say so."""
    clock = [T0 + 100]
    c = hub(clock, log=OpStore(physical=lambda: clock[0]), settings=marking())
    due = T0 + 5_000  # when its tickets print: five seconds from now
    soon = {**CATERING, "phone": "781 555 0142", "promised_at": due + SOON_MS + 60 * 60_000}
    post(
        c,
        op("t1", "o1-open", "create", 0, **soon),
        op("t1", "o1-1", "add_line", 1, line_id="L1", item="?", request=CHICKEN),
        op("t9", "o1-fire", "fire", 6_000, course="*"),  # sent by a screen whose clock is six seconds fast
    )
    assert says(c, "takeout") == []  # held, like every order sent ahead

    def unread():
        raise RuntimeError("what is held cannot be read")

    monkeypatch.setattr(c.app.state.printing.held, "all", unread)
    assert says(c, "takeout") == [("o1", False)]
    # nothing but the clock changes, and the hub keeps what it answered (`Looks`): the button says it in the
    # millisecond a tap would do it, and not before
    for when, there in ((due - 1, False), (due, True), (due - 1, False), (T0 + 100, False)):
        clock[0] = when
        assert says(c, "takeout") == [("o1", there)]
    mark(c, "o1", "takeout", "L1", at=60)
    assert stage(c) == "new" and texts(c) == []
    clock[0] = due  # its time has come: the next word of the kitchen finishes it
    mark(c, "o1", "wok", "L1", at=5_001)
    assert stage(c) == "ready"


def test_a_pass_that_leaves_a_station_out_says_it_only_where_its_tap_finishes_the_order():
    c = shop()
    send(c, "o1", CHICKEN, BEER, **LINDA)
    assert says(c, "wok", "sushi", at_the_pass=True) == [("o1", False)], "the beer is not on this pass"
    assert says(c, at_the_pass=True) == [("o1", True)]


# --- when the Ready cannot be written -------------------------------------------------------------------------


def test_a_ready_that_cannot_be_written_leaves_the_mark_standing(monkeypatch, caplog):
    c = shop()
    send(c, "o1", CHICKEN, **LINDA)
    store = c.app.state.store
    real = store.append

    def standing_by(ops, **how):
        if any(o.device == DEVICE for o in ops):
            raise ReadOnlyError("this database is a standby")
        return real(ops, **how)

    monkeypatch.setattr(store, "append", standing_by)
    mark(c, "o1", "takeout", "L0-1", at=60)  # answered 202 all the same: the screen's word is stored
    assert stage(c) == "new" and texts(c) == []
    assert on(c, "takeout") == [], "the packer's mark stands"
    assert "could not be marked Ready" in caplog.text and "Linda" not in caplog.text


def test_a_ready_the_database_did_not_take_is_written_when_the_screen_sends_its_mark_again(monkeypatch):
    """The Ready is a write after the mark's own. One the log does not take in time (docs/hub-reliability.md,
    "A write that is held up") fails the call with a 503, and the screen sends the mark again until the hub
    says it has it: by then the log has the mark, and the order is marked all the same."""
    c = shop()
    send(c, "o1", CHICKEN, ROLL, **LINDA)
    store = c.app.state.store
    real, held_up = store.append, [True]

    def stuck(ops, **how):
        if held_up[0] and any(o.device == DEVICE for o in ops):
            raise StuckError("the order log takes no write just now")
        return real(ops, **how)

    monkeypatch.setattr(store, "append", stuck)
    # (not listed as they were tapped: the last tap, in the middle here, is the one that finished the order)
    taps = [
        {**op("k1", "o1-chicken", "done", 60, station="takeout", line_ids=["L0-1"]), "order_id": "o1"},
        {**op("k1", "o1-roll", "done", 62, station="takeout", line_ids=["L0-2"]), "order_id": "o1"},
        {**op("k1", "o1-wok", "done", 61, station="wok", line_ids=["L0-1"]), "order_id": "o1"},
    ]
    for _ in range(2):
        answer = c.post("/orders/o1/ops", json=taps)
        assert (answer.status_code, answer.json()["detail"]["error"]) == (503, "not_written")
        assert stage(c) == "new" and texts(c) == []
        assert on(c, "takeout") == [], "the marks are in the log"
    held_up[0] = False
    answer = c.post("/orders/o1/ops", json=taps)
    assert answer.status_code == 202 and answer.json()["accepted"] == []  # the hub had them
    assert [text["kind"] for text in answer.json()["texts"]] == ["ready"]
    assert c.post("/orders/o1/ops", json=taps).status_code == 202  # and once more changes nothing
    assert stage(c) == "ready" and texts(c) == [("ready", "o1")]
    assert [o.op_id for o in store.for_order("o1") if o.device == DEVICE] == ["o1-roll:ready"]


# --- the rule by itself ---------------------------------------------------------------------------------------


def to_go(*more, stage: str | None = None, **fields):
    """A phone order with a chicken (L1) and a roll (L2) sent to the kitchen, and whatever happened after."""
    first = {"order_type": "takeout", "channel": "phone", **({"stage": stage} if stage else {}), **fields}
    return replay(
        [
            make_op("create", at=0, **first),
            make_op("add_line", at=1, line_id="L1", item="Chicken"),
            make_op("add_line", at=2, line_id="L2", item="Roll"),
            make_op("fire", at=3, course="*"),
            *more,
        ]
    )


def made(station: str, *lines: str, at: int = 10, done: bool = True):
    return make_op("done", at=at, station=station, line_ids=list(lines), done=done)


def test_where_a_dish_is_packed():
    assert packed_at("takeout", frozenset()) == "takeout"
    assert packed_at("takeout", {"wok"}) == "takeout"
    assert packed_at("takeout", {"takeout"}) == PASS  # the screen that sent it prints no ticket there
    assert packed_at(None, frozenset()) == PASS  # the location has no takeout station


def test_finished_is_every_dish_marked_where_the_bag_is_packed():
    assert not finished(to_go(), takeout="takeout")
    assert not finished(to_go(made("takeout", "L1")), takeout="takeout")
    assert finished(to_go(made("takeout", "L1", "L2")), takeout="takeout")
    assert not finished(to_go(made("wok", "L1", "L2")), takeout="takeout")
    assert finished(to_go(made(PASS, "L1", "L2")), takeout="takeout")
    assert finished(to_go(made(PASS, "L1"), made("takeout", "L2")), takeout="takeout")
    assert not finished(to_go(made("takeout", "L1", "L2")), takeout=None)
    assert finished(to_go(made(PASS, "L1", "L2")), takeout=None)
    assert not finished(to_go(made("takeout", "L1", "L2")), takeout="takeout", ticket_waits=True)
    # sent from a screen that prints no ticket at the takeout station (every dish here is sent by device "a")
    skipped = to_go(made("takeout", "L1", "L2"))
    assert skipped.lines["L1"].fired_at.node == "a"
    assert not finished(skipped, takeout="takeout", skips=lambda device: {"takeout"} if device == "a" else set())


def test_finished_is_only_an_order_the_ready_button_is_offered_for():
    done = made("takeout", "L1", "L2")
    assert finished(to_go(done, stage="new"), takeout="takeout")
    for stood in ("ready", "out", "picked_up"):
        assert not finished(to_go(done, stage=stood), takeout="takeout")
    assert not finished(to_go(done, make_op("close", at=20)), takeout="takeout")
    assert not finished(to_go(done, make_op("void_order", at=20, reason="test")), takeout="takeout")
    table = replay(
        [
            make_op("create", at=0, table="3"),
            make_op("add_line", at=1, line_id="L1", item="Chicken"),
            make_op("fire", at=2, course="*"),
            made("takeout", "L1"),
            made(PASS, "L1", at=11),
        ]
    )
    assert not finished(table, takeout="takeout")
    assert not finished(replay([]), takeout="takeout")
    # a dish rung in after the kitchen finished the rest
    assert not finished(to_go(done, make_op("add_line", at=20, line_id="L3", item="Tea")), takeout="takeout")


def test_readies_asks_it_ahead_for_a_ticket():
    both = {"L1": ["takeout"], "L2": ["takeout"]}
    assert readies(to_go(), both, takeout="takeout")
    assert not readies(to_go(), {"L1": ["takeout"]}, takeout="takeout"), "the roll is on another ticket, unmarked"
    assert readies(to_go(made("takeout", "L2")), {"L1": ["takeout"]}, takeout="takeout")
    assert not readies(to_go(), {"L1": ["wok"], "L2": ["sushi"]}, takeout="takeout")
    assert readies(to_go(), {"L1": [PASS], "L2": [PASS]}, takeout="takeout")
    assert readies(to_go(), {"L1": ["wok", "takeout"], "L2": ["takeout"]}, takeout="takeout")
    assert not readies(to_go(), both, takeout="takeout", ticket_waits=True)
    assert not readies(to_go(stage="ready"), both, takeout="takeout")
    # nothing is left for a tap to say on an order that is finished already
    assert not readies(to_go(made("takeout", "L1", "L2")), both, takeout="takeout")
    # a packer who took the word back after the pass: the pass tapping again is the later word
    back = to_go(made(PASS, "L1", "L2"), made("takeout", "L1", at=20, done=False))
    assert not finished(back, takeout="takeout")
    assert readies(back, {"L1": [PASS]}, takeout="takeout")


def test_the_ready_the_hub_writes():
    said = make_op("done", at=10, station="takeout", line_ids=["L1"])
    ready = op_ready(said, HLC(T0 + 500, 2, DEVICE))
    assert (ready.op_id, ready.order_id, ready.kind) == (f"{said.op_id}:ready", said.order_id, "set_field")
    assert (ready.device, str(ready.hlc)) == (DEVICE, f"{T0 + 500:013d}-0002-{DEVICE}")
    assert ready.data == {"stage": "ready", "by": BY}
    # and the order reads it as it reads a screen's own Ready
    opened = make_op("create", at=0, order_type="takeout", channel="phone", stage="new")
    assert replay([opened, said, ready]).fields["stage"] == "ready"
