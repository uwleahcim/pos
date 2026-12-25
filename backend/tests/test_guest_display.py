"""The guest display (docs/guest-display.md): a screen turned to the customer shows the order open on the
screen it is linked to, as the bill would say it. A screen says which order it has open; the hub turns that
order into what a guest may read; a screen that falls silent has nothing open."""

from __future__ import annotations

from datetime import datetime

from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.check_guests import guest_of
from pos.devices import DevicesSeen
from pos.guest_display import (
    QUIET_MS,
    Showing,
    clean_guest_display,
    greeting_name,
    guest_view,
    host_view,
    rules_for,
    tips_of,
)
from pos.orders.adjustments import default_rules
from pos.orders.check import check_for
from pos.printing.bill import bill_for
from pos.printing.service import PrintService
from pos.settings import DEFAULTS, SettingStore
from pos.sync.oplog import OpStore, replay
from pos.tax import massachusetts

from .conftest import T0, make_op
from .orders.test_adjustments import DUCK, TEA, adj, payload
from .printing.test_stations import manager

AT = datetime(2026, 11, 28, 18, 30)
SHRIMP = {
    "unit_price": "24.95",
    "tax_class": "prepared_food",
    "name": "General Gao's Chicken (Qt)",
    "modifiers": [
        {"label": "Brown rice", "price": "1.00"},
        {"label": "Spicy mayo", "price": "0", "depth": 1},
    ],
}


def to_go(*more, name: str = "Linda Chen"):
    return [
        make_op(
            "create",
            at=0,
            order_type="takeout",
            channel="counter",
            order_no=7,
            customer_name=name,
            phone="617-555-0142",
            server="Amy",
        ),
        make_op("add_line", at=1, line_id="L1", item="Tea", qty=2, priced=TEA),
        make_op("add_line", at=2, line_id="L2", item="Duck", qty=1, priced=DUCK),
        *more,
    ]


def view_of(ops):
    state = replay(list(ops), "o1")
    check = check_for(state, massachusetts(), default_rules())
    return guest_view(bill_for(check, state.fields, head=("China Sky",), at=AT), state.fields, state.status)


class Clock:
    def __init__(self) -> None:
        self.now = 1_800_000_000.0

    def __call__(self) -> float:
        return self.now

    def pass_ms(self, ms: int) -> None:
        self.now += ms / 1000


def hub(*orders, settings: SettingStore | None = None, location: str | None = None):
    """A hub with these orders in its log, and the clock its screens are heard on."""
    store = OpStore(physical=lambda: T0 + 100)
    for ops in orders:
        store.append(ops)
    clock = Clock()
    devices = DevicesSeen(clock=clock)
    app = create_app(
        store,
        taxes=massachusetts(),
        pricing=default_rules(),
        printing=PrintService([]),
        devices=devices,
        showing=Showing(devices.last_heard, clock=clock),
        settings=settings,
        location=location,
    )
    return TestClient(app), clock


def says(c: TestClient, device: str, order_id: str | None):
    return c.post("/guest-display/showing", json={"device": device, "order_id": order_id})


def shown(c: TestClient, of: str = "mac1", by: str | None = None) -> dict:
    answer = c.get("/guest-display", params={"of": of} if by is None else {"of": of, "by": by})
    assert answer.status_code == 200
    return answer.json()


# What a guest reads ------------------------------------------------------------------------------------------


def test_a_guest_reads_the_bill_and_no_more():
    view = view_of(to_go())
    assert view["where"] == "Order #7"
    assert view["detail"] == "Linda"  # the first name alone, as on the pickup board
    assert [(line["qty"], line["name"], line["amount"]) for line in view["lines"]] == [
        (2, "Tea", "20.00"),
        (1, "Duck", "20.00"),
    ]
    assert view["sums"] == [
        {"label": "Subtotal", "amount": "40.00"},
        {"label": "Sales tax 7%", "amount": "2.80"},  # one line, as on the bill: 6.25% and 0.75%
    ]
    assert view["total"] == "42.80"
    assert view["paid"] == [] and view["due"] is None and view["paid_in_full"] is False
    # nothing of who took the order, the customer's family name or their number
    said = repr(view)
    for hidden in ("Amy", "Chen", "617", "Server", "counter"):
        assert hidden not in said, hidden


def test_a_choice_stands_under_its_dish_and_a_comp_is_said_and_taken_off():
    view = view_of(
        [
            make_op("create", at=0, table="5", guests=2, server="Amy", order_type="dine_in"),
            make_op("add_line", at=1, line_id="L1", item="GTC", qty=2, priced=SHRIMP),
            make_op("add_line", at=2, line_id="L2", item="Duck", qty=1, priced=DUCK),
            adj("discount", 3, discount_id="D1", reason="comp", kind="comp", line_id="L2", applied_by="Amy"),
        ]
    )
    assert (view["where"], view["detail"]) == ("Table 5", "")
    gao, duck = view["lines"]
    assert gao["amount"] == "49.90"  # the dish with its choices, twice; the choices are said in words
    assert gao["notes"] == [{"text": "Brown rice +2.00", "depth": 0}, {"text": "Spicy mayo", "depth": 1}]
    assert duck["notes"] == [{"text": "Manager comp -20.00", "depth": 0}]
    assert {"label": "Manager comp, Duck", "amount": "-20.00"} in view["sums"]
    assert "Amy" not in repr(view)  # who approved it is the house's to know


def test_what_was_paid_and_the_change_are_on_it():
    part = adj("pay", 5, payment_id="P1", method="cash", amount="20.00", tendered="50.00")
    view = view_of(to_go(part))
    assert view["paid"] == [
        {"label": "Paid cash", "amount": "-20.00"},
        {"label": "50.00 handed over, 30.00 change", "amount": ""},
    ]
    assert (view["due"], view["paid_in_full"]) == ("22.80", False)
    rest = adj("pay", 6, payment_id="P2", method="card", amount="22.80")
    view = view_of(to_go(part, rest))
    assert (view["due"], view["paid_in_full"]) == ("0.00", True)


def test_a_tax_exempt_check_says_so_and_not_for_whom():
    exempt = make_op(
        "set_field",
        at=5,
        tax_exempt={
            "organisation": "Winchester Hospital",
            "certificate": "E-123456789",
            "approved_by": {"staff_id": "s3", "name": "Mike"},
        },
    )
    view = view_of(to_go(exempt))
    assert view["sums"][-1] == {"label": "Tax exempt", "amount": "0.00"}
    assert view["total"] == "40.00"
    for hidden in ("Hospital", "E-123456789", "Mike"):
        assert hidden not in repr(view), hidden


def test_nothing_to_show_of_an_order_with_no_dish_or_a_voided_one():
    assert view_of(to_go()[:1]) is None  # opened, nothing rung in yet
    assert view_of(to_go(make_op("void_line", at=3, line_id="L1"), make_op("void_line", at=4, line_id="L2"))) is None
    assert view_of(to_go(make_op("void_order", at=3))) is None


def test_a_bar_tab_is_called_by_a_first_name():
    view = view_of(
        [
            make_op("create", at=0, order_type="dine_in", tab=True, customer_name="Priya Raman"),
            make_op("add_line", at=1, line_id="L1", item="Tea", qty=1, priced=TEA),
        ]
    )
    assert (view["where"], view["detail"]) == ("Bar tab", "Priya")


# Which order a screen has open -------------------------------------------------------------------------------


def test_a_screen_says_what_it_has_open_and_a_silent_one_has_nothing():
    clock = Clock()
    devices = DevicesSeen(clock=clock)
    showing = Showing(devices.last_heard, clock=clock)
    assert showing.of("mac1") is None
    assert showing.say("mac1", "o1") is True
    assert showing.say("mac1", "o1") is False  # said again: no news
    assert showing.of("MAC1") == "o1"  # a screen is the same screen whatever the case
    assert showing.say("Mac1", "o2") is True and showing.of("mac1") == "o2"
    assert showing.of("mac2") is None
    # it is still there while the hub hears from it, however long the order stays open
    for _ in range(10):
        clock.pass_ms(15_000)
        devices.heard("mac1")
    assert showing.of("mac1") == "o2"
    # its app was closed with the order open: after a minute of silence it has nothing open
    clock.pass_ms(QUIET_MS)
    assert showing.of("mac1") == "o2"
    clock.pass_ms(1)
    assert showing.of("mac1") is None and showing.known("mac1") is False
    # it is back and never said otherwise: the order is still open on it
    devices.heard("mac1")
    assert showing.of("mac1") == "o2" and showing.known("mac1") is True
    # it left the order
    assert showing.left("mac1") == "o1"  # the one it had open before o2
    assert showing.say("mac1", None) is True
    assert showing.say("mac1", None) is False
    assert showing.of("mac1") is None
    assert showing.left("MAC1") == "o2" and showing.left("mac2") is None
    assert showing.say(" ", "o1") is False  # not a name


def test_with_nobody_keeping_track_of_the_screens_a_word_stands():
    clock = Clock()
    showing = Showing(clock=clock)
    showing.say("mac1", "o1")
    clock.pass_ms(10 * QUIET_MS)
    assert showing.of("mac1") == "o1" and showing.known("mac1") is False


# On the wire -------------------------------------------------------------------------------------------------


def test_the_display_shows_the_order_open_on_its_screen():
    c, _ = hub(to_go(), location="China Sky")
    # nothing open on the screen it is linked to: the restaurant's name to greet with, and no order
    assert shown(c) == {
        "of": "mac1",
        "known": False,
        "head": ["China Sky"],
        "showing": None,
        "order": None,
        "guest": None,
        "left": None,
    }
    assert says(c, "mac1", "o1").json() == {"device": "mac1", "order_id": "o1"}
    answer = shown(c)
    assert answer["known"] is True and answer["showing"] == "o1"
    assert answer["order"]["where"] == "Order #7" and answer["order"]["total"] == "42.80"
    # another screen's display is not shown it
    assert shown(c, "mac2")["order"] is None
    # a dish more on the order: the next read has it, and the total with it
    c.app.state.store.append([make_op("add_line", at=9, line_id="L3", item="Tea", qty=1, priced=TEA)])
    answer = shown(c)
    assert [line["name"] for line in answer["order"]["lines"]] == ["Tea", "Duck", "Tea"]
    assert answer["order"]["total"] == "53.51"  # each part of the tax rounded by itself, as on the check
    # the screen leaves the order
    says(c, "mac1", None)
    answer = shown(c)
    assert answer["order"] is None and answer["showing"] is None
    assert answer["left"] == {"order_id": "o1", "paid_in_full": False, "name": "Linda"}


def test_an_order_paid_and_left_in_one_tap_is_still_thanked_for():
    c, _ = hub(to_go())
    says(c, "mac1", "o1")
    assert shown(c)["order"]["paid_in_full"] is False
    # the payment and the leaving reach the hub together: the display's next read finds the order gone
    c.app.state.store.append([adj("pay", 5, payment_id="P1", method="card", amount="42.80")])
    says(c, "mac1", None)
    answer = shown(c)
    assert answer["order"] is None
    assert answer["left"] == {"order_id": "o1", "paid_in_full": True, "name": "Linda"}  # thanked by name
    # the next order is opened: the one left is still the one before it
    says(c, "mac1", "o-new")
    assert shown(c)["left"] == {"order_id": "o1", "paid_in_full": True, "name": "Linda"}
    # and when that one is left, it is the one left
    says(c, "mac1", None)
    assert shown(c)["left"] == {"order_id": "o-new", "paid_in_full": False, "name": ""}


def test_an_order_the_hub_has_not_been_sent_yet_is_named_and_not_shown():
    c, _ = hub()
    says(c, "mac1", "o-new")
    answer = shown(c)
    # the display knows which order to wait for: it reads again when the hub says that order changed
    assert answer["showing"] == "o-new" and answer["order"] is None


def test_the_answer_is_the_same_until_something_changes():
    c, _ = hub(to_go())
    says(c, "mac1", "o1")
    first = c.get("/guest-display", params={"of": "mac1"})
    again = c.get("/guest-display", params={"of": "mac1"}, headers={"If-None-Match": first.headers["etag"]})
    assert again.status_code == 304
    c.app.state.store.append([make_op("add_line", at=9, line_id="L3", item="Tea", qty=1, priced=TEA)])
    again = c.get("/guest-display", params={"of": "mac1"}, headers={"If-None-Match": first.headers["etag"]})
    assert again.status_code == 200


def test_a_screen_that_falls_silent_shows_nothing_to_the_guest():
    c, clock = hub(to_go())
    says(c, "mac1", "o1")
    clock.pass_ms(QUIET_MS + 1)
    answer = shown(c)
    assert answer["order"] is None and answer["known"] is False


def test_news_of_what_a_screen_shows_goes_out_on_the_feed():
    c, _ = hub(to_go())
    told: list[str] = []
    c.app.state.feed.changed = told.append
    says(c, "mac1", "o1")
    says(c, "mac1", "o1")  # the same again: nothing to tell
    says(c, "mac1", None)
    says(c, "mac2", None)  # it had none open: nothing to tell
    assert told == ["showing", "showing"]


def test_the_restaurants_own_lines_head_the_display():
    settings = SettingStore()
    settings.put("bill", {**settings.get("bill"), "header": ["China Sky", "Winchester"]})
    c, _ = hub(settings=settings, location="somewhere else")
    assert shown(c)["head"] == ["China Sky", "Winchester"]
    c, _ = hub()
    assert shown(c)["head"] == []  # no name was ever given: the display greets without one


def test_a_screen_with_no_name_is_refused():
    c, _ = hub()
    assert c.post("/guest-display/showing", json={"device": "", "order_id": "o1"}).status_code == 422
    assert c.get("/guest-display").status_code == 422


# The guest by name -------------------------------------------------------------------------------------------


def test_a_guest_is_called_by_the_first_name_or_by_the_title_they_gave():
    for typed, called in {
        "Linda Chen": "Linda",
        "linda chen": "Linda",  # typed in a hurry, or by the customer on the website
        "LINDA": "Linda",
        "DeShawn Carter": "DeShawn",  # typed with care: left as it is
        "Mr. Wong": "Mr. Wong",  # not "Mr."
        "mrs wong": "Mrs. Wong",
        "Dr Patel": "Dr. Patel",
        "Miss Li": "Miss Li",
        "Jean-Luc Picard": "Jean-Luc",
        "O'Brien": "O'Brien",
        "王小明": "王小明",
        "  Sam  ": "Sam",
        # what gets typed where a name goes when nobody gave one: better no name than a wrong one
        "": "",
        None: "",
        "Walk in": "",
        "walk-in": "",
        "Guest": "",
        "Table 5": "",
        "#12": "",
        "T5": "",
        "Mr.": "",
        "DoorDash": "",
    }.items():
        assert greeting_name(typed) == called, typed
    assert host_view("Linda Chen") == {"name": "Linda", "back": False}
    assert host_view("Linda Chen", back=True) == {"name": "Linda", "back": True}
    assert host_view("", back=True) == {"name": "", "back": True}  # known here, by a number with no name
    assert host_view("Walk in") is None and host_view(None) is None


LINDA = "6175550142"


def earlier(order_id: str = "o0", *, phone: str = "(617) 555-0142", at: int = -86_400_000):
    """An order the same number placed the day before."""
    return [
        make_op("create", order_id, at=at, order_type="takeout", channel="phone", order_no=3, phone=phone),
        make_op("add_line", order_id, at=at + 1, line_id="L1", item="Tea", qty=1, priced=TEA),
    ]


def test_the_display_greets_by_name_and_welcomes_back_a_number_that_ordered_before(monkeypatch):
    monkeypatch.setattr("pos.api.guest_display.BACK_KEPT_S", 0.0)
    c, _ = hub(to_go())
    says(c, "mac1", "o1")
    assert shown(c)["guest"] == {"name": "Linda", "back": False}  # her first order
    # the same number ordered yesterday, however it was typed then
    c.app.state.store.append(earlier())
    assert shown(c)["guest"] == {"name": "Linda", "back": True}
    # an order that was voided is no visit
    c.app.state.store.append([make_op("void_order", "o0", at=-86_000_000)])
    assert shown(c)["guest"] == {"name": "Linda", "back": False}
    # an order opened after this one does not make her a returning guest of this one
    c.app.state.store.append(earlier("o2", at=60_000))
    assert shown(c)["guest"] == {"name": "Linda", "back": False}
    # nothing of the number, the family name or anything a manager wrote about her
    said = repr(shown(c))
    assert "Chen" not in said and "617" not in said and "0142" not in said


def test_the_guest_is_greeted_before_the_first_dish_is_rung_in():
    c, _ = hub(
        [make_op("create", at=0, order_type="takeout", channel="counter", order_no=8, customer_name="sam o'neil")],
        earlier(phone="781 555 0000"),
    )
    says(c, "mac1", "o1")
    answer = shown(c)
    assert answer["order"] is None  # nothing to show of it yet
    assert answer["guest"] == {"name": "Sam", "back": False}  # no number on it: nobody to welcome back
    # an order that names nobody greets as it greets anyone
    c.app.state.store.append([make_op("set_field", at=5, customer_name="Walk in")])
    assert shown(c)["guest"] is None


def test_whether_a_number_was_here_before_is_kept_for_a_minute():
    c, _ = hub(to_go())
    says(c, "mac1", "o1")
    assert shown(c)["guest"]["back"] is False
    c.app.state.store.append(earlier())
    assert shown(c)["guest"]["back"] is False  # a display reads with every dish: the log is not searched each time


def test_at_a_table_the_guest_is_the_party_who_pays(monkeypatch):
    monkeypatch.setattr("pos.api.guest_display.BACK_KEPT_S", 0.0)
    table = [
        make_op("create", "t-1", at=0, table="12", guests=4, server="Amy", order_type="dine_in"),
        make_op("add_line", "t-1", at=1, line_id="L1", item="Duck", qty=1, priced=DUCK),
    ]
    c, _ = hub(table)
    says(c, "mac1", "t-1")
    assert shown(c)["guest"] is None  # nobody is named on the check
    guests = c.app.state.check_guests
    # the party of a reservation sat down on it: the table is theirs
    guests.put(guest_of("reservation", "b1", "t-1", LINDA, "Linda Papas", 1_000))
    assert shown(c)["guest"] == {"name": "Linda", "back": False}
    assert shown(c)["order"]["where"] == "Table 12"
    # she sat on another check last week
    guests.put(guest_of("waitlist", "p0", "t-0", LINDA, "Linda", 500))
    assert shown(c)["guest"] == {"name": "Linda", "back": True}
    # a second party joins the table: until somebody says who pays, no name is the right one
    guests.put(guest_of("waitlist", "p1", "t-1", "7815550199", "Omar", 2_000))
    assert shown(c)["guest"] is None
    guests.pay("waitlist", "p1", True, by="Amy")
    assert shown(c)["guest"] == {"name": "Omar", "back": False}


# Tip suggestions ---------------------------------------------------------------------------------------------

TIPS_ON = {"tips": True, "tip_percents": [18, 20, 25], "tip_base": "before_tax"}
START = {
    "tips": False,
    "tip_percents": [18, 20, 25],
    "tip_round_ups": [],
    "tip_base": "before_tax",
    "tip_tap": False,
    "no_tip": False,
    "small_under": "10.00",
    "small_amounts": ["1.00", "2.00", "3.00"],
}
"""The tip rules a hub starts with: nothing suggested, three percentages, nothing tapped."""


def check_of(ops, order_id: str = "o1"):
    return check_for(replay(list(ops), order_id), massachusetts(), default_rules())


def test_no_tip_is_suggested_until_the_location_turns_it_on():
    assert DEFAULTS["guest_display"] == {**START, "devices": {}}
    assert tips_of(check_of(to_go()), DEFAULTS["guest_display"]) is None
    assert view_of(to_go())["tips"] is None


def test_tips_are_percentages_of_the_food_and_drink_before_tax_or_of_the_total():
    check = check_of(to_go())  # 40.00 of food, 2.80 of tax
    assert tips_of(check, TIPS_ON) == {
        "base": "before_tax",
        "of": "40.00",
        "rows": [
            {"percent": 18, "amount": "7.20"},
            {"percent": 20, "amount": "8.00"},
            {"percent": 25, "amount": "10.00"},
        ],
        "tap": False,
        "no_tip": False,
    }
    assert tips_of(check, {**TIPS_ON, "tip_base": "after_tax", "tip_percents": [15]}) == {
        "base": "after_tax",
        "of": "42.80",
        "rows": [{"percent": 15, "amount": "6.42"}],
        "tap": False,
        "no_tip": False,
    }
    # what a comp or a discount took off is not tipped on
    comped = check_of(
        to_go(adj("discount", 3, discount_id="D1", reason="comp", kind="comp", line_id="L2", applied_by="Amy"))
    )
    assert tips_of(comped, TIPS_ON)["of"] == "20.00"
    # to the cent, a half cent up
    odd = check_of([*to_go(), make_op("add_line", at=4, line_id="L3", item="Roll", qty=1, priced=ODD)])
    assert [row["amount"] for row in tips_of(odd, TIPS_ON)["rows"]] == ["7.49", "8.33", "10.41"]  # of 41.63


ODD = {"unit_price": "1.63", "tax_class": "prepared_food", "name": "Roll"}


def test_no_tip_is_suggested_on_a_check_that_carries_a_gratuity_or_has_nothing_on_it():
    party = [
        make_op("create", at=0, table="5", guests=6, server="Amy", order_type="dine_in"),
        make_op("add_line", at=1, line_id="L1", item="Duck", qty=6, priced=DUCK),
    ]
    check = check_of(party)
    assert any(charge["gratuity"] for charge in check["charges"])  # 18% for a party of six
    assert tips_of(check, TIPS_ON) is None  # nobody is asked twice
    assert tips_of(check_of(party[:1]), TIPS_ON) is None  # no dish
    everything_comped = check_of(
        [*party[:1], make_op("add_line", at=1, line_id="L1", item="Duck", qty=1, priced=DUCK)]
        + [adj("discount", 3, discount_id="D1", reason="comp", kind="comp", line_id="L1", applied_by="Amy")]
    )
    assert tips_of(everything_comped, TIPS_ON) is None


def test_the_tips_go_when_the_check_is_paid_in_full():
    def view(*more):
        state = replay(list(to_go(*more)), "o1")
        check = check_for(state, massachusetts(), default_rules())
        bill = bill_for(check, state.fields, head=("China Sky",), at=AT)
        return guest_view(bill, state.fields, state.status, tips=tips_of(check, TIPS_ON))

    assert view()["tips"]["of"] == "40.00"
    part = view(adj("pay", 5, payment_id="P1", method="cash", amount="20.00"))
    assert part["tips"]["of"] == "40.00" and part["due"] == "22.80"  # still of the whole check
    assert view(adj("pay", 5, payment_id="P1", method="card", amount="42.80"))["tips"] is None


def test_the_setting_is_checked():
    assert clean_guest_display({}) == DEFAULTS["guest_display"]
    assert clean_guest_display({"tips": True, "tip_percents": [22, 18], "tip_base": "after_tax"}) == {
        **START,
        "tips": True,
        "tip_percents": [18, 22],  # lowest first, however they were typed
        "tip_base": "after_tax",
        "devices": {},
    }
    six = clean_guest_display({"tip_percents": [30, 10, 15, 18, 20, 25]})
    assert six["tip_percents"] == [10, 15, 18, 20, 25, 30]  # up to six
    small = clean_guest_display({"small_under": 15, "small_amounts": ["$5", 1, "2.5"], "tip_tap": True, "no_tip": True})
    assert (small["small_under"], small["small_amounts"]) == ("15.00", ["1.00", "2.50", "5.00"])
    assert small["tip_tap"] is True and small["no_tip"] is True
    assert clean_guest_display({"small_under": "0"})["small_under"] == "0.00"  # never
    # a display's own rules, by its name whatever the case: whole, and checked like the location's
    own = clean_guest_display({"devices": {" iPad1 ": {"tips": True, "tip_percents": [10]}}})
    assert own["devices"] == {"ipad1": {**START, "tips": True, "tip_percents": [10]}}
    for bad in (
        {"tips": "yes"},
        {"tip_percents": []},
        {"tip_percents": [10, 15, 18, 20, 22, 25, 30]},
        {"tip_tap": 1},
        {"no_tip": "no"},
        {"small_under": "ten"},
        {"small_under": "-1"},
        {"small_under": "1000.01"},
        {"small_under": True},
        # more digits than the hub counts with: weighed before it is rounded, which fell over (the call: 500)
        {"small_under": 10**30},
        {"small_under": 1e308},
        {"small_under": "1e400"},
        {"small_under": "9" * 40 + ".99"},
        {"small_under": -(10**30)},
        {"small_amounts": [10**30]},
        {"small_amounts": ["1", "9" * 40]},
        {"devices": {"ipad1": {"small_under": 10**30}}},
        {"small_amounts": []},
        {"small_amounts": ["1", "1.00"]},
        {"small_amounts": ["0"]},
        {"small_amounts": ["1.005"]},
        {"small_amounts": [1, 2, 3, 4, 5, 6, 7]},
        {"devices": ["ipad1"]},
        {"devices": {"": {}}},
        {"devices": {"ipad1": "on"}},
        {"devices": {"ipad1": {"tip_percents": [0]}}},
        {"tip_percents": [18, 18]},
        {"tip_percents": [0]},
        {"tip_percents": [101]},
        {"tip_percents": [17.5]},
        {"tip_percents": [True]},
        {"tip_percents": "18"},
        {"tip_base": "pretax"},
    ):
        try:
            clean_guest_display(bad)
        except ValueError:
            continue
        raise AssertionError(f"{bad} was let through")


def test_a_manager_turns_tip_suggestions_on_and_every_display_follows():
    c, _ = hub(to_go())
    says(c, "mac1", "o1")
    assert c.get("/settings/guest_display").json() == DEFAULTS["guest_display"]
    assert shown(c)["order"]["tips"] is None
    assert c.put("/settings/guest_display", json={"tips": True}).status_code == 401
    boss = manager(c)
    told = []
    c.app.state.feed.changed = told.append
    saved = c.put("/settings/guest_display", json={"tips": True}, headers=boss)
    assert saved.json() == {**START, "tips": True, "devices": {}}
    assert told == ["settings"]  # a display reads again when the settings change
    assert [row["amount"] for row in shown(c)["order"]["tips"]["rows"]] == ["7.20", "8.00", "10.00"]
    # one thing changed, the rest as it was
    assert c.put("/settings/guest_display", json={"tip_percents": [15, 20]}, headers=boss).json() == {
        **START,
        "tips": True,
        "tip_percents": [15, 20],
        "devices": {},
    }
    assert [row["percent"] for row in shown(c)["order"]["tips"]["rows"]] == [15, 20]
    refused = c.put("/settings/guest_display", json={"tip_base": "the moon"}, headers=boss)
    assert refused.status_code == 422 and "tip_base" in refused.json()["detail"]["message"]
    # an amount with more digits than the hub counts with is told what a small check may be, like any other
    for many in (10**30, "9" * 40 + ".99"):
        refused = c.put("/settings/guest_display", json={"small_under": many}, headers=boss)
        assert refused.status_code == 422 and "1,000.00" in refused.json()["detail"]["message"], many
    assert c.put("/settings/guest_display", json={"tips": False}, headers=boss).json()["tips"] is False
    assert shown(c)["order"]["tips"] is None


# More suggestions, dollar amounts on a small check, a display's own rules, a tap -----------------------------

SODA = {"unit_price": "3.50", "tax_class": "prepared_food", "name": "Soda"}
SMALL = [
    make_op("create", order_id="o2", at=0, order_type="takeout", channel="counter", order_no=8, server="Amy"),
    make_op("add_line", order_id="o2", at=1, line_id="L1", item="Soda", qty=1, priced=SODA),
]
"""A soda to go: 3.50 before tax, where 18% is 63 cents."""


def test_a_small_check_suggests_dollar_amounts_instead_of_cents():
    small = check_of(SMALL, "o2")
    rules = {**START, "tips": True}
    assert tips_of(small, rules) == {
        "base": "before_tax",
        "of": "3.50",
        "rows": [
            {"percent": None, "amount": "1.00"},
            {"percent": None, "amount": "2.00"},
            {"percent": None, "amount": "3.00"},
        ],
        "tap": False,
        "no_tip": False,
    }
    # the location says what small is and what to suggest; 0 is never
    assert [row["percent"] for row in tips_of(small, {**rules, "small_under": "3.50"})["rows"]] == [18, 20, 25]
    assert [row["amount"] for row in tips_of(small, {**rules, "small_under": "0.00"})["rows"]] == [
        "0.63",
        "0.70",
        "0.88",
    ]
    assert [row["amount"] for row in tips_of(small, {**rules, "small_amounts": ["0.50", "1.00"]})["rows"]] == [
        "0.50",
        "1.00",
    ]
    # small goes by what the percentages would be of: the total, where the location tips on that
    big = check_of(to_go())  # 40.00 of food, 42.80 with tax
    assert tips_of(big, {**rules, "small_under": "42.00"})["rows"][0]["percent"] is None
    assert tips_of(big, {**rules, "small_under": "42.00", "tip_base": "after_tax"})["rows"][0]["percent"] == 18
    # six percentages, lowest first
    six = tips_of(big, {**rules, "tip_percents": [10, 15, 18, 20, 25, 30]})
    assert [row["amount"] for row in six["rows"]] == ["4.00", "6.00", "7.20", "8.00", "10.00", "12.00"]


def test_a_round_up_takes_the_total_up_to_the_next_dollar_five_or_ten():
    from decimal import Decimal

    from pos.money import round_ups

    def said(total: str, steps) -> list[tuple[int, str, str]]:
        return [(step, f"{to}", f"{tip}") for step, to, tip in round_ups(Decimal(total), steps)]

    assert said("42.80", [1, 5, 10]) == [(1, "43.00", "0.20"), (5, "45.00", "2.20"), (10, "50.00", "7.20")]
    assert said("42.80", [10, 1]) == [(1, "43.00", "0.20"), (10, "50.00", "7.20")]  # smallest first
    # a total that is round already goes to the next one: a tip of nothing is no suggestion
    assert said("40.00", [1, 5, 10]) == [(1, "41.00", "1.00"), (5, "45.00", "5.00"), (10, "50.00", "10.00")]
    # two steps that come to the same total are one suggestion, the smaller step's
    assert said("44.30", [1, 5, 10]) == [(1, "45.00", "0.70"), (10, "50.00", "5.70")]
    assert said("49.01", [1, 5, 10]) == [(1, "50.00", "0.99")]
    assert said("0.00", [1]) == [] and said("12.00", []) == []
    assert said("12.00", [2, 1]) == [(1, "13.00", "1.00")]  # no step but 1, 5 and 10


def test_a_round_up_stands_after_the_percentages_and_goes_by_the_total_with_tax():
    check = check_of(to_go())  # 40.00 of food, 42.80 with tax
    rules = {**TIPS_ON, "tip_round_ups": [1, 5, 10]}
    rows = tips_of(check, rules)["rows"]
    assert rows == [
        {"percent": 18, "amount": "7.20"},
        {"percent": 20, "amount": "8.00"},
        {"percent": 25, "amount": "10.00"},
        {"percent": None, "round_up": 1, "to": "43.00", "amount": "0.20"},
        {"percent": None, "round_up": 5, "to": "45.00", "amount": "2.20"},
        {"percent": None, "round_up": 10, "to": "50.00", "amount": "7.20"},
    ]
    # the total with tax, whatever the percentages are of
    assert tips_of(check, {**rules, "tip_base": "after_tax"})["rows"][3:] == rows[3:]
    # on a small check too, after its dollar amounts: 3.75 with tax
    small = tips_of(check_of(SMALL, "o2"), {**START, "tips": True, "small_amounts": ["1.00"], "tip_round_ups": [1, 5]})
    assert small["rows"] == [
        {"percent": None, "amount": "1.00"},
        {"percent": None, "round_up": 1, "to": "4.00", "amount": "0.25"},
        {"percent": None, "round_up": 5, "to": "5.00", "amount": "1.25"},
    ]
    # none to start
    assert len(tips_of(check, {**START, "tips": True})["rows"]) == 3


def test_a_manager_picks_the_round_ups_and_six_suggestions_are_the_most():
    assert clean_guest_display({"tip_round_ups": [10, 1]})["tip_round_ups"] == [1, 10]  # smallest first
    assert clean_guest_display({})["tip_round_ups"] == []
    assert clean_guest_display({"tip_percents": [18, 20, 25], "tip_round_ups": [1, 5, 10]})["tip_round_ups"] == [
        1,
        5,
        10,
    ]
    own = clean_guest_display({"devices": {"bar": {"tips": True, "tip_round_ups": [5]}}})
    assert own["devices"]["bar"]["tip_round_ups"] == [5]
    for bad in (
        {"tip_round_ups": [2]},
        {"tip_round_ups": [0]},
        {"tip_round_ups": [True]},
        {"tip_round_ups": ["5"]},
        {"tip_round_ups": 5},
        {"tip_round_ups": [5, 5]},
        {"tip_percents": [15, 18, 20, 25], "tip_round_ups": [1, 5, 10]},  # seven suggestions
        {"tip_percents": [18], "small_amounts": ["1.00", "2.00", "3.00", "4.00"], "tip_round_ups": [1, 5, 10]},
        {"devices": {"bar": {"tip_round_ups": [3]}}},
    ):
        try:
            clean_guest_display(bad)
        except ValueError:
            continue
        raise AssertionError(f"{bad} was let through")


def test_a_display_follows_its_own_rules_where_it_has_some():
    setting = {**START, "tips": True, "devices": {"ipad1": {**START, "tips": True, "tip_percents": [10, 15]}}}
    assert rules_for(setting, "iPad1 ")["tip_percents"] == [10, 15]
    assert rules_for(setting, "ipad2") is setting
    assert rules_for(setting, None) is setting and rules_for(setting, "") is setting

    settings = SettingStore()
    settings.put(
        "guest_display",
        clean_guest_display(
            {
                "tips": True,
                "devices": {
                    "ipad1": {"tips": True, "tip_percents": [10, 15, 20, 22], "tip_base": "after_tax"},
                    "bar": {"tips": False},
                },
            }
        ),
    )
    c, _ = hub(to_go(), settings=settings)
    says(c, "mac1", "o1")
    assert [row["percent"] for row in shown(c, by="ipad2")["order"]["tips"]["rows"]] == [18, 20, 25]
    assert [row["percent"] for row in shown(c)["order"]["tips"]["rows"]] == [18, 20, 25]  # an older app's display
    own = shown(c, by="iPad1")["order"]["tips"]
    assert own["base"] == "after_tax" and [row["percent"] for row in own["rows"]] == [10, 15, 20, 22]
    assert shown(c, by="Bar")["order"]["tips"] is None  # the location suggests tips, this display does not
    # the page where a manager sets them lists the displays the hub heard from, and the ones with their own
    rows = c.get("/guest-display/displays").json()["displays"]
    assert [(row["device"], row["of"], row["own"]) for row in rows] == [
        ("Bar", "mac1", True),
        ("iPad1", "mac1", True),
        ("ipad2", "mac1", False),
    ]
    assert all(row["seen_ms"] for row in rows)
    # a manager takes a display's own rules away again: it follows the location's
    boss = manager(c)
    saved = c.put("/settings/guest_display", json={"devices": {"bar": {"tips": False}}}, headers=boss).json()
    assert list(saved["devices"]) == ["bar"] and saved["tips"] is True
    assert [row["percent"] for row in shown(c, by="ipad1")["order"]["tips"]["rows"]] == [18, 20, 25]
    refused = c.put("/settings/guest_display", json={"devices": {"bar": {"tip_percents": []}}}, headers=boss)
    assert refused.status_code == 422 and "bar" in refused.json()["detail"]["message"]


def test_a_display_never_heard_from_is_listed_while_it_has_rules_of_its_own():
    settings = SettingStore()
    settings.put("guest_display", clean_guest_display({"devices": {"patio": {"tips": True}}}))
    c, _ = hub(to_go(), settings=settings)
    assert c.get("/guest-display/displays").json() == {
        "displays": [{"device": "patio", "of": "", "seen_ms": None, "own": True}]
    }


def tapping(**more) -> SettingStore:
    settings = SettingStore()
    settings.put("guest_display", clean_guest_display({"tips": True, "tip_tap": True, "no_tip": True, **more}))
    return settings


def tap(c: TestClient, order_id: str = "o1", by: str = "ipad1", **choice):
    return c.post("/guest-display/tip", json={"of": "mac1", "by": by, "order_id": order_id, **choice})


def test_a_guest_taps_a_tip_and_it_goes_on_the_check():
    c, _ = hub(to_go(), settings=tapping())
    says(c, "mac1", "o1")
    before = shown(c, by="ipad1")["order"]
    assert before["tips"]["tap"] is True and before["tips"]["no_tip"] is True and before["tip"] is None
    assert before["total"] == "42.80"
    poked = []
    c.app.state.feed.poke = lambda: poked.append(1)
    answer = tap(c, percent=20)
    assert answer.status_code == 200
    after = answer.json()["order"]
    assert after == shown(c, by="ipad1")["order"]
    assert after["tips"] is None and after["tip"] == {"amount": "8.00"}  # asked once
    assert {"label": "Tip", "amount": "8.00"} in after["sums"] and after["total"] == "50.80"  # untaxed
    assert poked  # the register hears of it at once
    # on the check it is a gratuity, as an online order's tip is, and no charge rule's: any staff take it off
    state = c.app.state.store.view("o1")
    check = check_for(state, massachusetts(), default_rules())
    [tip] = [charge for charge in check["charges"] if charge["gratuity"]]
    assert (tip["charge_id"], tip["name"], tip["amount"], tip["taxed"]) == ("guest_tip:1", "Tip", "8.00", False)
    assert check["total"] == "50.80" and check["tax"] == "2.80"
    assert state.charges["guest_tip:1"].applied_by == "Guest display"
    # a second tap finds nothing suggested any more
    assert tap(c, percent=25).status_code == 409
    assert check_for(c.app.state.store.view("o1"), massachusetts(), default_rules())["total"] == "50.80"


def test_the_guest_changes_their_mind_until_the_check_is_paid():
    c, _ = hub(to_go(), settings=tapping())
    says(c, "mac1", "o1")
    tap(c, percent=18)
    assert shown(c, by="ipad1")["order"]["tip"] == {"amount": "7.20"}
    changed = tap(c, change=True).json()["order"]
    assert changed["tip"] is None and changed["tips"]["of"] == "40.00" and changed["total"] == "42.80"
    again = tap(c, percent=25).json()["order"]
    assert again["tip"] == {"amount": "10.00"} and again["total"] == "52.80"
    state = c.app.state.store.view("o1")
    assert {cid: charge.active for cid, charge in state.charges.items()} == {"guest_tip:1": False, "guest_tip:2": True}
    # staff took it off on the register (whose clock is behind the hub's), as they take off any charge that
    # is no rule's, with no manager: the display suggests again
    off = payload("t1-off", "remove_charge", 50, charge_id="guest_tip:2")
    taken = c.post("/orders/o1/ops", json=[off]).json()
    assert taken["accepted"] == ["t1-off"] and taken["refused"] == []
    assert shown(c, by="ipad1")["order"]["tips"] is not None
    assert tap(c, change=True).status_code == 200  # nothing to take off: no harm
    # paid in full: nothing is tapped any more
    assert tap(c, percent=20).json()["order"]["tip"] == {"amount": "8.00"}  # the third tip of this check
    c.app.state.store.append([adj("pay", 60, payment_id="P1", method="cash", amount="50.80")])
    paid = shown(c, by="ipad1")["order"]
    assert paid["paid_in_full"] and paid["tips"] is None and paid["tip"] is None
    assert {"label": "Tip", "amount": "8.00"} in paid["sums"]
    refused = tap(c, change=True)
    assert refused.status_code == 409 and refused.json()["detail"]["error"] == "paid"


def test_no_tip_puts_the_suggestions_away_and_writes_nothing():
    c, _ = hub(to_go(), settings=tapping())
    says(c, "mac1", "o1")
    told = []
    c.app.state.feed.changed = told.append
    cursor = c.app.state.store.cursor
    none = tap(c, none=True)
    assert none.status_code == 200 and none.json()["order"]["tips"] is None
    assert none.json()["order"]["tip"] == {"amount": None}
    assert c.app.state.store.cursor == cursor and told == ["showing"]  # nothing on the check; the display reads again
    assert shown(c, by="ipad1")["order"]["total"] == "42.80"
    back = tap(c, change=True).json()["order"]
    assert back["tip"] is None and back["tips"]["no_tip"] is True
    # a display whose rules have no such button does not take it
    c2, _ = hub(to_go(), settings=tapping(no_tip=False))
    says(c2, "mac1", "o1")
    assert shown(c2, by="ipad1")["order"]["tips"]["no_tip"] is False
    refused = tap(c2, none=True)
    assert refused.status_code == 409 and refused.json()["detail"]["error"] == "not_offered"


def test_a_small_check_takes_the_dollar_amount_tapped():
    c, _ = hub(SMALL, settings=tapping())
    says(c, "mac1", "o2")
    assert [row["amount"] for row in shown(c, by="ipad1")["order"]["tips"]["rows"]] == ["1.00", "2.00", "3.00"]
    assert tap(c, "o2", percent=20).status_code == 409  # no percentage is suggested on it
    assert tap(c, "o2", amount="5.00").status_code == 409  # nor five dollars
    taken = tap(c, "o2", amount="2.00").json()["order"]
    assert taken["tip"] == {"amount": "2.00"} and taken["total"] == "5.75"  # 3.50 + 0.25 tax + 2.00


def test_a_guest_taps_a_round_up_and_the_total_is_a_round_figure():
    c, _ = hub(to_go(), settings=tapping(tip_round_ups=[1, 5]))
    says(c, "mac1", "o1")
    assert tap(c, round_up=10).status_code == 409  # not one the display shows
    assert tap(c, amount="0.20").status_code == 409  # a round-up is tapped as one, not as an amount
    taken = tap(c, round_up=5).json()["order"]
    assert taken["tip"] == {"amount": "2.20"} and taken["total"] == "45.00"


def test_a_tap_is_taken_only_for_what_the_display_shows():
    def refused(answer, error: str) -> bool:
        return answer.status_code == 409 and answer.json()["detail"]["error"] == error

    # tips to read, as the location starts: nothing is tapped
    reading = SettingStore()
    reading.put("guest_display", clean_guest_display({"tips": True}))
    c, _ = hub(to_go(), settings=reading)
    says(c, "mac1", "o1")
    assert shown(c, by="ipad1")["order"]["tips"]["tap"] is False
    assert refused(tap(c, percent=20), "no_taps")
    # one display taps, the others read
    own = SettingStore()
    own.put("guest_display", clean_guest_display({"tips": True, "devices": {"ipad1": {"tips": True, "tip_tap": True}}}))
    c, _ = hub(to_go(), SMALL, settings=own)
    says(c, "mac1", "o1")
    assert refused(tap(c, by="ipad2", percent=20), "no_taps")
    assert refused(tap(c, "o2", percent=20), "not_showing")  # not the order that screen has open
    assert refused(tap(c, percent=19), "not_offered")  # not a percentage it suggests
    assert refused(tap(c), "not_offered")  # nothing chosen
    assert refused(tap(c, none=True), "not_offered")  # no such button on this display
    says(c, "mac1", None)
    assert refused(tap(c, percent=20), "not_showing")
    says(c, "mac1", "o-unknown")
    assert refused(tap(c, "o-unknown", percent=20), "not_open")
    says(c, "mac1", "o1")
    assert tap(c, percent=20).status_code == 200
    # a check that already carries a gratuity is not asked, on any display
    party = [
        make_op("create", order_id="o3", at=0, table="5", guests=6, server="Amy", order_type="dine_in"),
        make_op("add_line", order_id="o3", at=1, line_id="L1", item="Duck", qty=6, priced=DUCK),
    ]
    c.app.state.store.append(party)
    says(c, "mac1", "o3")
    assert shown(c, by="ipad1")["order"]["tips"] is None and shown(c, by="ipad1")["order"]["tip"] is None
    assert refused(tap(c, "o3", percent=20), "not_offered")


def test_a_hub_that_stands_by_takes_no_tap():
    from pos.sync.pgstore import ReadOnlyError

    c, _ = hub(to_go(), settings=tapping())
    says(c, "mac1", "o1")

    def standby(ops, owes=()):
        raise ReadOnlyError("this database is a standby")

    c.app.state.store.append = standby
    assert tap(c, percent=20).status_code == 503


def test_the_display_reads_an_amount_as_the_check_does():
    """One reader for amounts (`pos.money.read`): a total that is no amount is nothing to tip on, where the
    display's own parser took "Infinity" for a number and failed working out a percentage of it."""
    check = check_of(to_go())
    after_tax = {**TIPS_ON, "tip_base": "after_tax"}
    assert tips_of(check, after_tax)["of"] == check["total"]
    for no_amount in ("Infinity", "NaN", None, "twelve"):
        assert tips_of({**check, "total": no_amount}, after_tax) is None
        assert tips_of({**check, "subtotal": no_amount, "discount_total": no_amount}, TIPS_ON) is None
