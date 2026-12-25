"""Counter mode and takeout (architecture section 12, phase 1): order numbers from the hub, pay before the
kitchen sees the order, quote times a manager sets per channel, future orders that print at their lead
time, and the ready text behind a messenger that only logs."""

from __future__ import annotations

import time
from collections.abc import Callable
from datetime import date, datetime

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.messaging import LogMessenger, text_for
from pos.orders.numbers import OrderNumbers
from pos.orders.quotes import clean_quotes, clean_rush, rush_now
from pos.printing.jobs import JobStore
from pos.printing.printers import Printer
from pos.printing.reading import lead_delay, ticket_for
from pos.printing.service import PrintService
from pos.printing.ticket import render
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import OpStore, replay
from pos.tax import massachusetts

from ..conftest import T0, make_op, office, own_dishes, servers_void
from ..printing.fake_printer import decode

TEA = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
NOW = T0 + 100  # the backend's clock in these tests
DAY = localtime.day_of(T0)  # the location's day at that moment
HOUR = 60 * 60_000


def payload(op_id: str, op_kind: str, at: int, order_id: str = "o1", **data):
    return {
        "op_id": op_id,
        "order_id": order_id,
        "hlc": str(HLC(T0 + at, 0, "t1")),
        "device": "t1",
        "kind": op_kind,
        "data": data,
    }


def client(
    *,
    store: OpStore | None = None,
    printing: PrintService | None = None,
    messenger: LogMessenger | None = None,
    numbers: OrderNumbers | None = None,
    today: Callable[[], date] = lambda: DAY,
    settings: SettingStore | None = None,
) -> TestClient:
    store = store if store is not None else OpStore(physical=lambda: NOW)  # an empty store is falsy
    return TestClient(
        create_app(
            store,
            menu=MenuService(load_definitions("restaurant")),
            taxes=massachusetts(),
            printing=printing or PrintService([]),
            messenger=messenger,
            location="China Sky",
            numbers=numbers or OrderNumbers(store),
            today=today,
            settings=settings if settings is not None else SettingStore(),
        )
    )


def takeout(c: TestClient, order_id: str, at: int, **fields) -> dict:
    fields = {"order_type": "takeout", "channel": "counter", "customer_name": "Linda", **fields}
    ops = [
        payload(f"{order_id}-a", "create", at, order_id, **fields),
        payload(f"{order_id}-b", "add_line", at + 1, order_id, line_id="L1", item="Tea", qty=1, priced=TEA),
    ]
    r = c.post(f"/orders/{order_id}/ops", json=own_dishes(c, ops)).json()
    assert r["refused"] == []
    return r


def test_takeout_orders_are_numbered_by_the_hub_through_the_day():
    store = OpStore(physical=lambda: NOW)
    c = client(store=store)
    takeout(c, "o1", 0, order_no=99)  # a terminal's own number is dropped
    c.post("/orders/o2/ops", json=[payload("o2-a", "create", 2, "o2", table="5", guests=2, order_type="dine_in")])
    takeout(c, "o3", 4, channel="phone", phone="+16175551234")
    orders = {o["order_id"]: o["fields"] for o in c.get("/orders", params={"hours": 24}).json()["orders"]}
    assert (orders["o1"]["order_no"], orders["o1"]["stage"]) == (1, "new")
    assert "order_no" not in orders["o2"]  # a table order is known by its table
    assert orders["o3"]["order_no"] == 2
    # A restart (or the standby hub taking over) picks the day up where it was; a new day starts again at 1.
    assert OrderNumbers(store).next() == 3
    assert OrderNumbers(store, now_ms=lambda: localtime.start_ms(date(2030, 1, 1)) + 12 * HOUR).next() == 1


def test_pay_before_fire_records_the_payment_and_what_is_due():
    c = client()
    takeout(c, "o1", 0)
    check = c.get("/orders/o1/check").json()
    assert (check["total"], check["paid"], check["due"]) == ("10.71", "0.00", "10.71")

    bad = [
        payload("p0", "pay", 2, payment_id="P0", method="cash", amount="0"),
        payload("p1", "pay", 3, payment_id="P1", method="bitcoin", amount="10.71"),
        payload("p2", "pay", 4, payment_id="P2", method="cash", amount="10.71", tendered="5.00"),
        payload("p3", "pay", 5, method="cash", amount="10.71"),
    ]
    r = c.post("/orders/o1/ops", json=bad).json()
    assert r["accepted"] == []
    assert [(x["op_id"], x["problems"][0]["code"]) for x in r["refused"]] == [
        ("p0", "bad_value"),
        ("p1", "bad_method"),
        ("p2", "bad_value"),
        ("p3", "bad_request"),
    ]
    paid = [
        payload("p4", "pay", 6, payment_id="P4", method="cash", amount="10.71", tendered="20.00", by="Amy"),
        payload("f", "fire", 7, course="*"),
    ]
    assert c.post("/orders/o1/ops", json=paid).json()["accepted"] == ["p4", "f"]
    # the same payment sent twice (a terminal retry under a new op id) is one payment
    again = payload("p5", "pay", 8, payment_id="P4", method="cash", amount="10.71")
    assert c.post("/orders/o1/ops", json=[again]).json()["accepted"] == ["p5"]
    check = c.get("/orders/o1/check").json()
    assert (check["paid"], check["due"]) == ("10.71", "0.00")
    assert check["payments"] == [
        {"payment_id": "P4", "method": "cash", "amount": "10.71", "tendered": "20.00", "note": "", "by": "Amy"}
    ]
    assert c.get("/orders/o1").json()["payments"]["P4"]["method"] == "cash"
    # paid elsewhere (a phone order settled through another system) leaves nothing due either
    takeout(c, "o2", 10, channel="phone")
    c.post("/orders/o2/ops", json=[payload("p6", "pay", 12, "o2", payment_id="P6", method="elsewhere", amount="10.71")])
    assert c.get("/orders/o2/check").json()["due"] == "0.00"


def test_quote_times_are_set_by_a_manager_and_read_by_every_terminal():
    c = client()
    quotes = c.get("/settings/quotes").json()
    assert quotes["minutes"] == {"counter": 15, "phone": 20, "online": 25, "delivery": 45, "catering": 60}
    assert quotes["pay_at_pickup"] == ["phone"]

    body = {"minutes": {"counter": 10, "phone": 25}, "pay_at_pickup": ["online", "phone"]}
    assert c.put("/settings/quotes", json=body).status_code == 401
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    auth = {"authorization": f"Bearer {token}"}
    saved = c.put("/settings/quotes", json=body, headers=auth).json()
    assert saved["minutes"] == {"counter": 10, "phone": 25, "online": 25, "delivery": 45, "catering": 60}
    assert saved["pay_at_pickup"] == ["online", "phone"]
    assert c.get("/settings/quotes").json() == saved
    r = c.put("/settings/quotes", json={"minutes": {"drone": 5}}, headers=auth)
    assert r.status_code == 422 and "drone" in r.json()["detail"]["message"]

    with pytest.raises(ValueError):
        clean_quotes({"minutes": {"counter": -1}})
    with pytest.raises(ValueError):
        clean_quotes({"pay_at_pickup": ["kiosk"]})
    store = SettingStore()
    assert store.put("quotes", {"minutes": {"phone": 30}})["minutes"]["counter"] == 15


def manager(c: TestClient) -> dict[str, str]:
    token = c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    return {"authorization": f"Bearer {token}"}


def test_a_rush_adds_minutes_to_every_quote_until_the_night_is_over():
    settings = SettingStore()
    c = client(settings=settings)
    assert c.get("/settings/quotes").json()["rush"] is None
    assert c.put("/settings/rush", json={"minutes": 20}).status_code == 401
    server = c.post("/admin/session", json={"device": "t1", "pin": "1111"})
    assert server.status_code == 403  # a server's PIN opens no manager session, so no rush either
    auth = manager(c)
    before = int(time.time() * 1000)
    quotes = c.put("/settings/rush", json={"minutes": 20}, headers=auth).json()
    rush = quotes["rush"]
    assert (rush["minutes"], rush["by"]) == (20, "Mike")
    # it ends when the night does: the next four in the morning on the restaurant's clock, at most a day off
    ends = datetime.fromtimestamp(rush["until"] / 1000, localtime.zone())
    assert (ends.hour, ends.minute) == (4, 0) and before < rush["until"] <= before + 24 * HOUR
    assert quotes["minutes"]["phone"] == 20  # the channel's own minutes are as they were: the app adds the rush
    assert c.get("/settings/quotes").json() == quotes
    # saving the quote times, from an app that knows of the rush or one that does not, leaves the rush on
    c.put("/settings/quotes", json={"minutes": {"phone": 25}, "pay_at_pickup": ["phone"]}, headers=auth)
    assert c.get("/settings/quotes").json()["rush"] == rush
    # a new number replaces it, 0 takes it off
    assert c.put("/settings/rush", json={"minutes": 10}, headers=auth).json()["rush"]["minutes"] == 10
    assert c.put("/settings/rush", json={"minutes": 0}, headers=auth).json()["rush"] is None
    for bad in (121, -5):
        assert c.put("/settings/rush", json={"minutes": bad}, headers=auth).status_code == 422
    # the night it was set for is over: nothing is added the next day, and nobody had to take it off
    settings.put("rush", {"minutes": 20, "until": before - 1, "by": "Mike"})
    assert c.get("/settings/quotes").json()["rush"] is None
    assert rush_now({"minutes": 20, "until": 2000, "by": "Mike"}, 1999) == {"minutes": 20, "until": 2000, "by": "Mike"}
    assert rush_now({"minutes": 20, "until": 2000}, 2000) is None and rush_now({}, 0) is None
    with pytest.raises(ValueError):
        clean_rush({"minutes": 2.5})


def test_a_big_order_rule_is_kept_with_the_quotes_and_an_older_app_does_not_wipe_it():
    c = client()
    assert c.get("/settings/quotes").json()["big_orders"] == {"dishes": 0, "minutes": 0}
    auth = manager(c)
    body = {"minutes": {"phone": 25}, "pay_at_pickup": ["phone"], "big_orders": {"dishes": 8, "minutes": 10}}
    assert c.put("/settings/quotes", json=body, headers=auth).json()["big_orders"] == {"dishes": 8, "minutes": 10}
    # an app from before the rule sends the minutes alone: the rule stays
    older = {"minutes": {"phone": 30}, "pay_at_pickup": ["phone"]}
    saved = c.put("/settings/quotes", json=older, headers=auth).json()
    assert (saved["minutes"]["phone"], saved["big_orders"]) == (30, {"dishes": 8, "minutes": 10})
    off = c.put("/settings/quotes", json={**older, "big_orders": {"dishes": 0, "minutes": 0}}, headers=auth).json()
    assert off["big_orders"] == {"dishes": 0, "minutes": 0}
    for bad in ({"dishes": -1, "minutes": 10}, {"dishes": 8, "minutes": 999}):
        assert c.put("/settings/quotes", json={**older, "big_orders": bad}, headers=auth).status_code == 422
    with pytest.raises(ValueError):
        clean_quotes({"big_orders": {"dishes": "many"}})


def test_the_time_buttons_of_a_to_go_order_are_kept_with_the_quotes_and_an_older_app_does_not_wipe_them():
    c = client()
    # the restaurant's own to start: 15 minutes, 30 minutes, an hour
    assert c.get("/settings/quotes").json()["presets"] == [15, 30, 60]
    auth = manager(c)
    body = {"minutes": {"phone": 25}, "pay_at_pickup": ["phone"], "presets": [45, 20, 20, 90]}
    # each once, the soonest first
    assert c.put("/settings/quotes", json=body, headers=auth).json()["presets"] == [20, 45, 90]
    assert c.get("/settings/quotes").json()["presets"] == [20, 45, 90]
    # an app from before the buttons sends the minutes alone: the buttons stay
    older = {"minutes": {"phone": 30}, "pay_at_pickup": ["phone"]}
    saved = c.put("/settings/quotes", json=older, headers=auth).json()
    assert (saved["minutes"]["phone"], saved["presets"]) == (30, [20, 45, 90])
    # none at all: ASAP and Later alone
    assert c.put("/settings/quotes", json={**older, "presets": []}, headers=auth).json()["presets"] == []
    for bad in ([0], [-5], [15, 30, 45, 60, 90], [24 * 60 + 1]):
        assert c.put("/settings/quotes", json={**older, "presets": bad}, headers=auth).status_code == 422, bad
    assert c.get("/settings/quotes").json()["presets"] == []
    with pytest.raises(ValueError):
        clean_quotes({"presets": "soon"})
    # a set stored before the buttons has the standard ones
    assert SettingStore().put("quotes", {"minutes": {"phone": 30}})["presets"] == [15, 30, 60]


def test_the_time_settled_as_an_order_is_first_sent_is_its_quote_not_a_delay():
    messenger = LogMessenger()
    c = client(messenger=messenger)
    takeout(c, "o1", 0, channel="phone", phone="+16175551234", promised_at=NOW + 20 * 60_000, quoted_minutes=20)
    # a big order: the terminal moves the time ten minutes as it sends the order, and tells the customer itself
    later = NOW + 30 * 60_000
    sent = [
        payload("s1", "set_field", 3, promised_at=later, quoted_minutes=30),
        payload("s2", "fire", 4, course="*"),
    ]
    r = c.post("/orders/o1/ops", json=sent).json()
    assert r["refused"] == [] and r["texts"] == [] and messenger.sent == []
    fields = c.get("/orders/o1").json()["fields"]
    assert (fields["promised_at"], fields["quoted_minutes"]) == (later, 30)
    # moved again once the kitchen has it: that is a delay, and the customer hears of it
    r = c.post("/orders/o1/ops", json=[payload("s3", "set_field", 6, promised_at=later + 600_000)]).json()
    assert [m["kind"] for m in r["texts"]] == ["delayed"]
    # an order the customer named the time for says so, and keeps saying so
    takeout(c, "o2", 10, channel="phone", promised_at=NOW + 2 * HOUR, quoted_minutes=20, for_later=True)
    assert c.get("/orders/o2").json()["fields"]["for_later"] is True


def test_a_future_order_prints_at_its_lead_time_and_a_void_at_once():
    promised = NOW + HOUR  # an hour from now, quoted 20 minutes: the ticket prints in 40
    state = replay([make_op("create", at=0, order_type="takeout", promised_at=promised, quoted_minutes=20)], "o1")
    assert lead_delay(state, NOW) == 40 * 60
    soon = replay([make_op("create", at=0, order_type="takeout", promised_at=NOW + 10 * 60_000)], "o1")
    assert lead_delay(soon, NOW) == 0  # due in ten minutes with the default lead: cook it now
    assert lead_delay(replay([make_op("create", at=0, order_type="takeout")], "o1"), NOW) == 0

    clock = [NOW]
    store = JobStore()
    service = PrintService([Printer("kitchen", "k:9100")], store=store, direct=False, now=lambda: clock[0])
    c = client(printing=service)
    takeout(c, "o1", 0, promised_at=promised, quoted_minutes=20)
    fired = c.post("/orders/o1/ops", json=[payload("f", "fire", 2, course="*")]).json()
    # nothing is on paper, and nothing is made, until its time: the hub keeps which dishes wait
    assert fired["print_jobs"] == []
    waiting = c.get("/print/jobs").json()
    assert waiting == {"jobs": [], "held": [{"order_id": "o1", "starts_ms": promised - 20 * 60_000, "lines": 1}]}
    assert c.post("/print/jobs/claim", json={"relay": "r1", "printers": ["k:9100"]}).json()["job"] is None
    clock[0] += 39 * 60_000 + 1  # within a minute of its time: cook it
    claimed = c.post("/print/jobs/claim", json={"relay": "r1", "printers": ["k:9100"]}).json()["job"]
    assert claimed["job_id"] == "f:kitchen" and claimed["due_in"] == 0
    assert c.get("/print/jobs").json()["held"] == []
    # The ticket carries the number, the name and the promised time, big, for the shelf.
    text = decode(store.get("f:kitchen").data).text
    assert "#1  LINDA" in text and f"READY BY {datetime.fromtimestamp(promised / 1000, localtime.zone()):%H:%M}" in text
    assert "Counter" in text and not any("No table" in t for t in text)
    # A void of a dish that is on paper does not wait.
    c.app.state.settings = servers_void()  # no manager at hand: this is about when the void prints
    c.post("/orders/o1/ops", json=[payload("v", "void_line", 3, line_id="L1", reason="kitchen-error")])
    assert [j.job_id for j in store.pending()] == ["v:kitchen"]


def test_the_ticket_names_a_table_order_as_before():
    state = replay(
        [
            make_op("create", at=0, table="12", guests=4, order_type="dine_in"),
            make_op("add_line", at=1, line_id="L1", item="Tea", qty=1, priced=TEA),
            make_op("fire", at=2, course="*"),
        ],
        "o1",
    )
    ticket = ticket_for(state, list(state.lines.values()), station="kitchen", ticket_no=3)
    assert ticket is not None and ticket.order_no is None and ticket.customer == ""
    text = decode(render(ticket)).text
    assert any("Table 12  4 guests" in t for t in text) and not any("READY BY" in t for t in text)


def test_the_ready_text_goes_once_in_the_customers_language_and_a_delay_sends_the_new_time():
    messenger = LogMessenger()
    c = client(messenger=messenger)
    takeout(c, "o1", 0, channel="phone", phone="+16175551234", locale="zh")
    r = c.post("/orders/o1/ops", json=[payload("r1", "set_field", 2, stage="ready")]).json()
    assert [m["to"] for m in r["texts"]] == ["+16175551234"]
    assert messenger.sent[-1].body == "Linda您好，订单 #1 已准备好，请到China Sky取餐。请在取餐时付款。"
    assert messenger.sent[-1].kind == "ready" and messenger.sent[-1].locale == "zh"
    # marked ready again, or picked up: no second text
    c.post("/orders/o1/ops", json=[payload("r2", "set_field", 3, stage="ready")])
    c.post("/orders/o1/ops", json=[payload("r3", "set_field", 4, stage="picked_up")])
    assert len(messenger.sent) == 1

    # Paid first, in English, no name: nothing about paying.
    takeout(c, "o2", 10, channel="phone", phone="+16175550000", customer_name="")
    c.post("/orders/o2/ops", json=[payload("p", "pay", 11, "o2", payment_id="P1", method="elsewhere", amount="10.71")])
    c.post("/orders/o2/ops", json=[payload("r4", "set_field", 12, "o2", stage="ready")])
    assert messenger.sent[-1].body == "Hi there, order #2 is ready for pickup at China Sky."

    # A future order pushed back an hour: the new time, once; moved earlier or without a phone: nothing.
    later = NOW + 2 * HOUR
    takeout(c, "o3", 20, channel="phone", phone="+16175559999", promised_at=NOW + HOUR, quoted_minutes=20)
    r = c.post("/orders/o3/ops", json=[payload("d1", "set_field", 22, "o3", promised_at=later)]).json()
    assert [m["kind"] for m in r["texts"]] == ["delayed"]
    at = f"{datetime.fromtimestamp(later / 1000, localtime.zone()):%H:%M}"
    assert messenger.sent[-1].body == f"Hi Linda, order #3 at China Sky will be ready at {at}. Sorry for the wait."
    c.post("/orders/o3/ops", json=[payload("d2", "set_field", 23, "o3", promised_at=NOW + HOUR)])
    takeout(c, "o4", 30, promised_at=NOW + HOUR)
    c.post("/orders/o4/ops", json=[payload("d3", "set_field", 32, "o4", promised_at=later)])
    c.post("/orders/o4/ops", json=[payload("r5", "set_field", 33, "o4", stage="ready")])
    assert len(messenger.sent) == 3

    listed = c.get("/messages", headers=office(c)).json()
    assert listed["provider"] == "LogMessenger" and [m["order_id"] for m in listed["messages"]] == ["o3", "o2", "o1"]

    assert text_for("ready", replay([make_op("create", order_id="o9", at=0)], "o9"), location="x") is None  # no phone
