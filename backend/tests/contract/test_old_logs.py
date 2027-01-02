"""An order whose log is older than the door is answered as declared all the same (`pos.api.old_logs`;
docs/operations.md, "A log from before the door").

`test_door.py` ends with the replay of such a log: whatever it holds, nothing falls over. Here is what a
screen is then answered. Every kind is replayed with each odd value under each of its keys (`held_already`,
the same four thousand logs), and the order's answer and its check are read against what their routes
declare, as `tests/answers.py` reads every answer of every test. And the order as the hub holds it is what it
was before: the hub's own readers go by it (`tests/shipday/test_send.py`,
`tests/printing/test_restaurants_clock.py`).

The second half is every other reader of an order: the floor, the kitchen, the reports, a check's history,
and what a service does to such an order next. None of them may fall over what a log holds. The kitchen's
two screens declare what they answer, and so do the list of orders ahead and the prep list, so those are
read against it as well, each log with a kitchen's worth of order around it. The day's report and the
sales report declare their answers too, and are read with each log as every kind of check they tell apart;
and Dishes sold, with a dish of the menu on each log's check. The adjustments, the kitchen's times and the
suggestions taken are read with each log's check holding something for every list they have. A check's
history, the guest list, a customer's card, the drivers' runs and Shipday's board declare what they answer
as well, so the reads through every order hold them to it; the history is read step by step besides, and
the card and a guest's visits with each log alone, since a hub of thousands shows only the latest few.
Two settings say something of the orders, the floor editor's plan (the tables in use) and the layouts'
page (the checks a layout can be tried on): both are among the reads through every order, and each has a
test of its own. And the page Keys and connections names the last text that failed by its order's number,
which has a test of its own too. The host's book and the waitlist read no order themselves, but the bonus
they say is due a party's number is counted off every order the number is on: they are read with every log
carrying a party's number.
"""

from __future__ import annotations

import json
from collections.abc import Iterator, Mapping
from datetime import datetime, timedelta
from types import NoneType
from typing import Any

import pytest
from fastapi.testclient import TestClient
from pydantic import TypeAdapter, ValidationError

from pos import localtime
from pos.addresses import _went_to
from pos.api import old_logs
from pos.api.adjustments import adjustments_of
from pos.api.answers.adjustments import Adjustments
from pos.api.answers.ahead import OrdersAhead, PrepList
from pos.api.answers.check import Check
from pos.api.answers.customers import CardOrder
from pos.api.answers.day import DayReport
from pos.api.answers.dishes import DishesSold, FoodCostWeeks, WeekFoodCost
from pos.api.answers.guests import GuestRow, GuestVisit
from pos.api.answers.history import HistoryStep
from pos.api.answers.kitchen import KitchenPass, KitchenScreen, KitchenTimes
from pos.api.answers.layouts import LayoutTicket
from pos.api.answers.order import Order
from pos.api.answers.sales import SalesSheet, SalesSpan
from pos.api.answers.suggestions import SuggestionsTaken
from pos.api.old_logs import FIELD_KINDS, check_answer, order_answer
from pos.api.ops import sellable
from pos.api.print_layouts import _existing_ticket_summary
from pos.api.shipday import unsent_of
from pos.customers import CustomerNotes, customer_card, name_of
from pos.menu.service import MenuService, load_definitions
from pos.messaging import Message, text_for
from pos.orders.adjustments import default_rules
from pos.orders.ahead import ahead_row, orders_ahead
from pos.orders.check import check_for
from pos.orders.day import day_report
from pos.orders.dishes import dishes_report, food_cost_of, food_cost_weeks, sizes_said
from pos.orders.guests import guest_report, visit_of
from pos.orders.history import history
from pos.orders.points import Points
from pos.orders.runs import runs_report
from pos.orders.sales import MAX_DAYS, comparison, day_sheet, sale_of, sales_reports
from pos.orders.suggested import suggestions_report
from pos.printing.prep import prep_list
from pos.printing.printers import Printer
from pos.printing.screen import kitchen_screen
from pos.printing.service import PrintService
from pos.printing.took import kitchen_of, kitchen_times
from pos.reservations import Reservations
from pos.shipday.match import on_pos
from pos.shipday.send import NO_ADDRESS, NO_PHONE, body_for, cannot, number_for
from pos.sync.hlc import HLC
from pos.sync.oplog import COST, KINDS, ORDER_FIELDS, Op, OpStore, OrderState, phone_digits, replay
from pos.tax import massachusetts
from pos.waitlist import Waitlist

from .. import test_floor_plan as floor_plan
from .. import test_texts as texts
from ..answers import wrong
from ..conftest import T0, managers_pin, office
from ..orders.test_adjustments import payload
from ..orders.test_counter import NOW, client
from ..orders.test_menu_orders import DINNER, GTC_QUART
from .test_door import an_order, held_already, op

SAID_BESIDE = {"moves": True, "exempts": True, "bags": True, "on_hold": True}
"""What `GET /orders/{id}/check` says beside the check: what this hub can do (`pos.api.orders`)."""

THINGS = {name for name, kinds in FIELD_KINDS.items() if dict in kinds} | {"request", "priced"}
"""The keys under which a log holds a thing with keys of its own. Such a thing is not read inside."""

TEA = {"item": "Tea", "priced": {"name": "Tea", "unit_price": "2.00"}}
NO_POINTS = Points.of(None)
"""The rules of the points on a hub where nobody ever set a rate."""
MIKE = {"staff_id": "s3", "name": "Mike"}


def as_answered(state: OrderState) -> list[str]:
    """What the order's answer and its check hold that their routes do not declare; none when both fit."""
    check = check_answer(check_for(state, massachusetts(), default_rules()))
    order = json.loads(json.dumps(order_answer(state)))
    return wrong(Order, order) + wrong(Check, json.loads(json.dumps({**check, **SAID_BESIDE})))


@pytest.mark.any_operation
def test_whatever_a_log_holds_the_order_and_its_check_are_answered_as_declared():
    """All that still shows is a thing with keys of its own that is empty or holds something odd inside.
    And answering changes nothing of the order as the hub holds it."""
    tried, inside = 0, 0
    for case, ops in held_already():
        state = replay(ops, ops[0].order_id)
        held = json.dumps(state.snapshot(), sort_keys=True)
        found = as_answered(state)
        assert json.dumps(state.snapshot(), sort_keys=True) == held, case
        tried += 1
        if found:
            key, odd = case.split(" = ")
            assert key.split(".")[1] in THINGS and odd in ("{}", "{'a': 1}"), f"{case}: {found[0]}"
            inside += 1
    assert tried > 4000
    assert 0 < inside < tried / 40  # 76 of 4,042 when this was written, and 1,268 before the answers were fitted


@pytest.mark.any_operation
def test_a_field_of_another_kind_is_left_out_of_the_answer_and_stays_on_the_order():
    ops = [
        op("o1", 0, "create", table="12", guests=2, note="by the window", customer_name="Ana", server="Amy"),
        op("o1", 1, "set_field", guests="four", note=7, table=["12"]),  # none is what its field is
        op("o1", 2, "set_field", for_later=1, promised_at=True, shipday_sent="yes"),  # 1 is no yes, yes no time
        # a name may be cleared with nothing, and a server may not: a server is words
        op("o1", 3, "set_field", customer_name=None, server=None),
        op("o1", 4, "set_field", split={"by": "seat"}, online=[], ticket_no=["anything"]),
    ]
    state = replay(ops, "o1")
    assert order_answer(state)["fields"] == {
        "customer_name": None,
        "split": {"by": "seat"},
        "ticket_no": ["anything"],  # declared to take anything: nothing writes it today
    }
    assert as_answered(state) == []
    # the order as the hub holds it says what the log says, and the hub goes on reading it there: a
    # delivery that says it was sent in a way nobody can read is still not sent again (`pos.shipday`)
    assert state.fields["shipday_sent"] == "yes" and state.fields["promised_at"] is True
    assert (state.fields["guests"], state.fields["note"], state.fields["table"]) == ("four", 7, ["12"])
    # what is written after is answered, and a table that is a number is a screen's word of old
    later = order_answer(replay([*ops, op("o1", 5, "set_field", guests=4, table=12)], "o1"))["fields"]
    assert (later["guests"], later["table"]) == (4, 12)
    # a thing is not read inside: an older hub may have written less under the same key
    kept = order_answer(replay([*ops, op("o1", 5, "set_field", shipday_sent={"number": "7"})], "o1"))
    assert kept["fields"]["shipday_sent"] == {"number": "7"}


@pytest.mark.any_operation
def test_a_note_a_reason_and_who_approved_are_answered_by_kind():
    ops = [
        op("o1", 0, "create", table="12"),
        op("o1", 1, "add_line", line_id="L1", note=7, request=["no ice"], **TEA),  # no note, and nothing asked
        op("o1", 2, "add_line", line_id="L2", note="no ice", request=GTC_QUART, **TEA),
        op("o1", 3, "fire", course="*"),
        op("o1", 4, "void_line", line_id="L1", reason=7, approved_by={"staff_id": 3}),
        op("o1", 5, "void_line", line_id="L2", reason="rung-in-wrong", approved_by={**MIKE, "pin": "1234"}),
        op("o1", 6, "discount", discount_id="D1", reason="loyalty", kind="percent", value="10", approved_by="Mike"),
        op("o1", 7, "discount", discount_id="D2", reason="loyalty", kind="percent", value="10", approved_by=MIKE),
        op("o1", 8, "charge", charge_id="C1", code="auto_gratuity", approved_by=MIKE),
        op("o1", 9, "charge", charge_id="C2", code="auto_gratuity", approved_by=["Mike"]),
    ]
    state = replay(ops, "o1")
    order = order_answer(state)
    first, second = order["lines"]["L1"], order["lines"]["L2"]
    assert (first["note"], first["request"], first["void_reason"]) == ("", None, None)
    assert (first["voided"]["reason"], first["voided"]["approved_by"]) == (None, None)
    assert (second["note"], second["request"], second["void_reason"]) == ("no ice", GTC_QUART, "rung-in-wrong")
    # who approved is who by id and by name, and nothing else that was written beside them
    assert (second["voided"]["reason"], second["voided"]["approved_by"]) == ("rung-in-wrong", MIKE)
    assert [order["discounts"][d]["approved_by"] for d in ("D1", "D2")] == [None, MIKE]
    assert [order["charges"][c]["approved_by"] for c in ("C1", "C2")] == [MIKE, None]
    check = check_answer(check_for(state, massachusetts(), default_rules()))
    assert {row["discount_id"]: row["approved_by"] for row in check["discounts"]} == {"D1": None, "D2": MIKE}
    assert as_answered(state) == []
    # and the order as the hub holds it is as the log says
    assert (state.lines["L1"].note, state.lines["L1"].request, state.lines["L1"].void_reason) == (7, ["no ice"], 7)
    assert (state.lines["L1"].voided or {})["reason"] == 7
    assert (state.discounts["D1"].approved_by, state.charges["C2"].approved_by) == ("Mike", ["Mike"])


@pytest.mark.any_operation
def test_a_payment_says_its_amount_to_the_cent_on_the_check_and_counts_as_it_did():
    ops = [
        op("o1", 0, "create", table="12", split={"by": "even", "ways": 2}),
        op("o1", 1, "add_line", line_id="L1", item="Tea", priced={"name": "Tea", "unit_price": "20.00"}),
        op("o1", 2, "pay", payment_id="P1", method="cash", amount="7", tendered="10"),
        op("o1", 3, "pay", payment_id="P2", method="cash", amount=["1.00"]),  # no amount: it counts for nothing
        op("o1", 4, "pay", payment_id="P3", method="cash", amount="1.5", check=2),  # for the second check
    ]
    state = replay(ops, "o1")
    reckoned = check_for(state, massachusetts(), default_rules())
    assert [p["amount"] for p in reckoned["payments"]] == ["7", "0", "1.5"]  # as the log keeps them
    check = check_answer(check_for(state, massachusetts(), default_rules()))
    assert [p["amount"] for p in check["payments"]] == ["7.00", "0.00", "1.50"]
    assert [[p["amount"] for p in one["payments"]] for one in check["checks"]] == [["7.00"], ["1.50"]]
    assert (check["paid"], reckoned["paid"]) == ("8.50", "8.50")
    assert state.payments["P1"].amount == "7"
    assert as_answered(state) == []


def test_the_kind_of_every_field_is_read_off_what_the_orders_answer_declares():
    assert FIELD_KINDS.keys() == ORDER_FIELDS - {"ticket_no"}  # which is declared to take anything
    assert FIELD_KINDS["table"] == {str, int}
    assert FIELD_KINDS["guests"] == {int} and FIELD_KINDS["for_later"] == {bool}
    assert FIELD_KINDS["customer_name"] == {str, NoneType}
    assert FIELD_KINDS["split"] == {dict, NoneType} and FIELD_KINDS["bag_names"] == {dict, NoneType}
    assert FIELD_KINDS["shipday_sent"] == {dict}


@pytest.mark.parametrize("hint", [float, list[str], bytes])
def test_a_field_declared_as_something_this_has_no_word_for_stops_the_hub_from_starting(hint: Any):
    with pytest.raises(TypeError, match="pos.api.old_logs"):
        old_logs._kinds(hint)
    with pytest.raises(TypeError, match="pos.api.old_logs"):
        old_logs._kinds(hint | None)


@pytest.mark.any_operation
def test_every_route_that_answers_an_order_answers_an_old_one_as_declared():
    """Through the hub, where every answer is read against what its route declares (`tests/answers.py`): the
    order, the list of orders whole and brief, the order a number opened last, and the check."""
    log = OpStore(physical=lambda: NOW)
    old = [
        op("o1", 0, "create", order_type="takeout", phone="781 555 1234", customer_name=7, note=["x"], guests="2"),
        op("o1", 1, "add_line", line_id="L1", note=7, request="no ice", **TEA),
        op("o1", 2, "fire", course="*"),
        op("o1", 3, "void_line", line_id="L1", reason=7, approved_by="Mike"),
        op("o1", 4, "add_line", line_id="L2", **TEA),
        op("o1", 5, "discount", discount_id="D1", reason="loyalty", kind="percent", value="10", approved_by="Mike"),
        op("o1", 6, "pay", payment_id="P1", method="cash", amount="1"),
    ]
    log.append(old)  # past the door, as a hub from before it stored them
    c = client(store=log)
    order = c.get("/orders/o1").json()
    assert order["fields"] == {"order_type": "takeout", "phone": "781 555 1234"}
    assert order["lines"]["L1"]["note"] == "" and order["lines"]["L1"]["voided"]["approved_by"] is None
    assert [o["order_id"] for o in c.get("/orders", params={"hours": 24}).json()["orders"]] == ["o1"]
    (brief,) = c.get("/orders", params={"brief": 1, "hours": 24}).json()["orders"]
    assert brief["fields"] == order["fields"] and brief["due"] == c.get("/orders/o1/check").json()["due"]
    assert c.get("/orders/last", params={"phone": "781-555-1234"}).json()["order"]["fields"] == order["fields"]
    check = c.get("/orders/o1/check").json()
    assert [p["amount"] for p in check["payments"]] == ["1.00"]
    assert [row["approved_by"] for row in check["discounts"]] == [None]


# --- every other reader of an order -----------------------------------------------------------------------

TO_GO = {
    "order_type": "delivery",
    "channel": "phone",
    "phone": "781 555 1234",
    "customer_name": "Ana",
    "promised_at": T0 + 3_600_000,
    "for_later": True,
    "address": "1 Main St",
    "handover": "delivery",
    "driver": "Dan",
    "driver_id": "s5",
    "stage": "new",
    "order_no": 7,
}
"""What makes a delivery for later of the table in `an_order`: the lists of what is still to come, the
drivers' runs and the pack sheet read no table's check."""

LISTS = (
    "/floor",
    "/kitchen/pass",
    "/kitchen/screen?stations=wok",
    "/orders/ahead",
    "/orders/ahead/prep",
    "/reports/adjustments",
    "/reports/day",
    "/reports/dishes",
    "/reports/dishes/weeks",
    "/reports/guests",
    "/reports/guests/payers",
    "/reports/guests/points",
    "/reports/kitchen",
    "/reports/sales",
    "/reports/sales/sheet",
    "/reports/suggestions",
    "/reports/today",
    "/reports/guests/7815551234",
    "/deliveries/runs",
    "/shipday",
    "/print/jobs",
    "/customers/lookup?phone=7815551234",
    "/contests?staff_id=s1",
    "/settings/floor_plan",
    "/settings/print_layouts",
)
"""The reads that go through every order of the day. (The order's own answer and its check are the first
half of this file.)"""

OWN = ("/orders/{o}/history", "/orders/{o}/again", "/orders/{o}/points")
"""And the reads of one order that go by more than its check: what happened on it, its dishes to ring in
again, and what points could be spent on it."""


def to_go(ops: list[Op]) -> list[Op]:
    """The same log as a delivery's, under an id of its own."""
    o = f"{ops[0].order_id}g"
    its = [Op(f"{each.op_id}g", o, each.hlc, each.device, each.kind, each.data) for each in ops]
    return [its[0], Op(f"{o}-d", o, HLC(T0, 1, "a"), "a", "set_field", TO_GO), *its[1:]]


def falls(c: TestClient, path: str, head: dict[str, str]) -> str | None:
    """What reading `path` fell over, or None: the hub answered. (An answer that is not what its route
    declares fails here too, as in any test: `tests/answers.py`.)"""
    try:
        answer = c.get(path, headers=head)
    except Exception as failed:  # noqa: BLE001
        return repr(failed)
    return f"{answer.status_code} {answer.text[:200]}" if answer.status_code >= 500 else None


def of_kind(kind: str) -> Iterator[tuple[str, list[Op]]]:
    return ((case, ops) for case, ops in held_already() if case.startswith(f"{kind}."))


@pytest.mark.any_operation
def test_a_checks_history_reads_whatever_a_log_holds():
    """Told step by step from the operations themselves (`pos.orders.history`), where the other readers
    go by the order the replay made of them. Every step is one of the shapes the history declares
    (`pos.api.answers.history`), each log as a table's check and as a delivery: what a step passes on of the
    log is declared to be of any kind, and what the hub works out itself is of the kind declared."""
    steps = TypeAdapter(list[HistoryStep])
    for case, ops in held_already():
        for each in (ops, to_go(ops)):
            try:
                told = history(each, each[0].order_id)
            except Exception as failed:  # noqa: BLE001
                pytest.fail(f"{case}: {failed!r}")
            try:
                steps.validate_python(json.loads(json.dumps(told)), strict=True, extra="forbid")
            except ValidationError as misfit:
                pytest.fail(f"{case}: {misfit.errors()[:3]}")


@pytest.mark.any_operation
def test_a_history_names_its_check_only_by_what_can_be_read():
    """The check a history is of, where its table, its number, whose it is and where it went are of no kind
    a screen can read: said as nothing, as a report says them. The steps still say what the log holds."""
    log = OpStore(physical=lambda: NOW)
    odd = {"table": ["12"], "order_no": "seven", "customer_name": 7, "server": {"a": 1}, "guests": "two"}
    log.append([op("o1", 0, "create", **odd, order_type=3, merged_into=True), op("o1", 1, "add_line", **TEA)])
    log.append([op("o2", 0, "create", table=12, guests=2, server="Amy"), op("o2", 1, "add_line", **TEA)])
    c = client(store=log)
    head = office(c)
    told = c.get("/orders/o1/history", headers=head).json()
    assert told["order"] == {
        "order_id": "o1",
        "status": "open",
        "table": None,
        "order_no": None,
        "customer_name": "",
        "order_type": "dine_in",
        "server": "",
        "guests": None,
        "opened_ms": T0,
        "merged_into": None,
    }
    assert told["steps"][0]["fields"]["table"] == ["12"], "the step says what the log holds"
    assert log.view("o1").fields["order_no"] == "seven", "and the order is as the hub holds it"
    plain = c.get("/orders/o2/history", headers=head).json()["order"]
    assert (plain["table"], plain["guests"], plain["server"]) == (12, 2, "Amy")


@pytest.mark.any_operation
def test_a_customers_card_and_a_guests_visits_say_an_orders_number_only_where_it_is_one():
    """Every log as a delivery from one number, alone in a hub: the orders on that customer's card
    (`GET /customers/lookup`) and the visits of that guest read closely (`GET /reports/guests/{phone}`),
    each against what it declares. Both said the order's number as the log holds it; a number that is words
    or a list is now no number, as on the drivers' runs."""
    taxes, rules, defs = massachusetts(), default_rules(), load_definitions("restaurant")
    orders, visits, row = TypeAdapter(list[CardOrder]), TypeAdapter(list[GuestVisit]), TypeAdapter(GuestRow)
    later = NOW + 2 * 24 * 60 * 60 * 1000  # the order is promised for an hour on: read once that day is past
    read = 0
    for case, ops in held_already():
        its = to_go(ops)
        log = OpStore(physical=lambda: NOW)
        log.append(its)
        card = customer_card(log, CustomerNotes(), TO_GO["phone"], total=lambda state: "0.00")
        visit = visit_of(log.view(its[0].order_id), taxes, rules)
        try:
            orders.validate_python(json.loads(json.dumps(card["recent"])), strict=True, extra="forbid")
            if visit is None:
                continue
            assert type(visit.order_no) in (int, NoneType), f"{case}: a visit's number is {visit.order_no!r}"
            guest = guest_report(
                visit.phone, [visit], log.index(phone=visit.phone), None, defs=defs, now_ms=later, points=NO_POINTS
            )
            assert guest is not None, f"{case}: the guest of the visit is no guest"
            visits.validate_python(json.loads(json.dumps(guest["latest"])), strict=True, extra="forbid")
            row.validate_python(json.loads(json.dumps(guest["guest"])), strict=True, extra="forbid")
            read += 1
        except ValidationError as misfit:
            pytest.fail(f"{case}: {misfit.errors()[:3]}")
    assert read > 3000, "nearly every log is a visit with a dish on it"


@pytest.mark.any_operation
def test_a_ticket_to_try_a_layout_on_is_called_only_by_what_can_be_read():
    """Every log, as a table's check and as a delivery, as the layouts' page lists it to try a layout on
    (`GET /settings/print_layouts`, `existing_tickets`): against what is declared, and with nothing of
    another kind written out in its title or under it. It put a server, an address, a table and a guest
    count in words whatever the log held ("Server True")."""
    ticket = TypeAdapter(LayoutTicket)
    said = 0
    for case, ops in held_already():
        for its in (ops, to_go(ops)):
            log = OpStore(physical=lambda: NOW)
            log.append(its)
            summary = _existing_ticket_summary(log.view(its[0].order_id))
            if summary is None:
                continue  # voided whole, or no dish on it
            said += 1
            try:
                ticket.validate_python(json.loads(json.dumps(summary)), strict=True, extra="forbid")
            except ValidationError as misfit:
                pytest.fail(f"{case}: {misfit.errors()[:3]}")
            words = f"{summary['title']} {summary['subtitle']}"
            assert not any(odd in words for odd in ("True", "False", "[", "{")), f"{case}: {words!r}"
    assert said > 7000, "nearly every log has a dish on it"


@pytest.mark.any_operation
def test_the_floor_editor_is_not_stopped_by_a_check_on_what_is_no_table():
    """A table in use cannot be taken off the plan, and a table the plan does not have is taken off by
    every plan. An open check whose log holds no words and no number for its table was busy under what the
    log holds, written out ("True"), so no plan could be saved while it was open."""
    log = OpStore(physical=lambda: NOW)
    log.append(
        [op("o1", 0, "create", table=True), op("o2", 0, "create", table=["12"]), op("o3", 0, "create", table="A7")]
    )
    c = client(store=log)
    assert c.get("/settings/floor_plan").json()["busy"] == ["A7"]
    drawn = floor_plan.as_drawn()
    saved = c.put("/settings/floor_plan", json=drawn, headers=office(c))
    assert saved.status_code == 200 and saved.json()["edited"] is True, saved.text
    # the table that is one is held as before
    drawn["tables"] = [table for table in drawn["tables"] if table["id"] != "A7"]
    refused = c.put("/settings/floor_plan", json=drawn, headers=office(c))
    assert refused.status_code == 409 and refused.json()["detail"]["tables"] == ["A7"]
    assert log.view("o1").fields["table"] is True, "and the order is as the hub holds it"


@pytest.mark.any_operation
def test_a_text_that_failed_is_named_by_its_order_s_number_or_by_none():
    """Keys and connections names the last text to a customer that failed by its order's number
    (`GET /hub/keys`, `texts.last_failed`). It read the number off the log as it stands, so an order whose
    log holds a list for its number was named by the list. A number that is one is said as before, and any
    other is none, as the order's own answer says it."""
    api, _ = texts.wired(texts.FakeTwilio((400, 21610)))  # Twilio refuses every text
    auth = texts.token(api)
    assert api.put("/hub/keys/texts", json=texts.TYPED, headers=auth).status_code == 200
    log, messenger = api.app.state.store, api.app.state.messenger
    for at, number in enumerate((7, True, 2.5, "x", [], {})):
        o = f"o{at}"
        log.append([op(o, 0, "create", order_type="takeout", order_no=number)])
        messenger.send(Message(f"+1781555{at:04d}", f"Order {o} is ready for pickup.", "en", o, "ready"))
        messenger.run_due()
        failed = api.get("/hub/keys", headers=auth).json()["texts"]["last_failed"]
        assert (failed["order_id"], failed["order_no"]) == (o, 7 if at == 0 else None)
        assert log.state(o).fields["order_no"] == number, "and the order is as the hub holds it"


@pytest.mark.any_operation
@pytest.mark.parametrize("kind", sorted(KINDS))
def test_no_reader_of_orders_falls_over_what_a_log_holds(kind: str):
    """Every log of one kind in one hub, each as a table's check and as a delivery: the reads that go
    through all of them, and then each table's own. When a list falls, the logs are read one hub each to say
    which did it."""
    held = [(case, each) for case, ops in of_kind(kind) for each in (ops, to_go(ops))]
    log = OpStore(physical=lambda: NOW)
    for _, ops in held:
        log.append(ops)
    c = client(store=log)
    head = office(c)
    for path in LISTS:
        fell = falls(c, path, head)
        if fell is None:
            continue
        alone = []
        for case, ops in held:
            one = OpStore(physical=lambda: NOW)
            one.append(ops)
            each = client(store=one)
            if falls(each, path, office(each)) is not None:
                alone.append(f"{case} ({ops[0].order_id})")
            if len(alone) == 3:
                break
        pytest.fail(f"GET {path} fell over a log that holds something odd: {fell}\nAlone, over: {alone or 'none'}")
    read = set()
    for case, ops in held:
        if case in read or ops[0].order_id.endswith("g"):
            continue  # each case once, stamped after the order's own: that is some four thousand reads already
        read.add(case)
        for path in OWN:
            fell = falls(c, path.replace("{o}", ops[0].order_id), head)
            assert fell is None, f"GET {path} of a log with {case}: {fell}"


@pytest.mark.any_operation
@pytest.mark.parametrize("kind", sorted(KINDS))
def test_the_bonus_in_the_hosts_book_is_counted_off_whatever_the_number_s_orders_hold(kind: str):
    """The host's book and the waitlist say the bonus that is due a party's number where the screen asks
    (`?bonus=true`, docs/points.md), and that is counted off every order the number is on. Every log of
    one kind in one hub, each as a table's check and as a delivery, which carries the number: the book, the
    list and the tables the number booked are answered, and as their routes declare."""
    log = OpStore(physical=lambda: NOW)
    for _, ops in of_kind(kind):
        log.append(ops)
        log.append(to_go(ops))
    c = client(store=log)
    head = office(c)
    c.app.state.reservations = Reservations(now_ms=lambda: NOW)
    c.app.state.waitlist = Waitlist(now_ms=lambda: NOW)
    rules = {"per_dollar": "1", "back": 50, "first_visit": 30}
    assert c.put("/settings/points", json=rules, headers=head).status_code == 200
    ana = {"staff_id": "s1", "name": "Ana", "size": 2, "phone": TO_GO["phone"]}
    today = localtime.service_day_of(NOW).isoformat()
    booked = c.post("/reservations", json={**ana, "day": today, "time": "23:30"}, params={"bonus": "true"})
    waiting = c.post("/waitlist", json=ana, params={"bonus": "true"})
    assert (booked.status_code, waiting.status_code) == (200, 200), (booked.text, waiting.text)
    for path in ("/reservations?bonus=true", "/waitlist?bonus=true", "/reservations/caller?phone=7815551234"):
        fell = falls(c, path, head)
        assert fell is None, f"GET {path} fell over a log that holds something odd: {fell}"
    table, party = booked.json()["booking"], waiting.json()["party"]
    # every order of hers is of today, so she is not back and has been here on no earlier day: a first visit
    assert (table["back_due"], table["first_due"]) == (party["back_due"], party["first_due"]) == (0, 30)


NO_PAPER = ("nothing_on_check", "nothing_on_order", "not_to_go")
"""Why an order prints no bill, no pack sheet or no labels, in the hub's own words for it."""


@pytest.mark.any_operation
@pytest.mark.parametrize("kind", sorted(KINDS))
def test_the_papers_of_an_order_print_and_read_back_as_declared_whatever_its_log_holds(kind: str):
    """Every case of one kind in one hub, as a table's check and as a delivery, each once (stamped after the
    order's own): the table's bill, the delivery's pack sheet and the labels of its two bags are printed.
    Then the print log is read page by page, and every print with its paper as it came out."""
    log = OpStore(physical=lambda: NOW)
    tables: dict[str, str] = {}
    for case, ops in of_kind(kind):
        if case not in tables:
            tables[case] = ops[0].order_id
            log.append(ops)
            log.append(to_go(ops))
    printers = [Printer("wok", "10.0.0.9", id="wok"), Printer("takeout", "10.0.0.10", id="bag")]
    c = client(store=log, printing=PrintService(printers, direct=False))
    head = office(c)
    printed = 0
    for case, o in tables.items():
        papers = (
            (f"/orders/{o}/bill", {}),
            (f"/orders/{o}g/pack-sheet", {}),
            (f"/orders/{o}g/bag-labels", {"bags": 2}),
        )
        for path, body in papers:
            went = c.post(path, json=body)
            # an order with no dish left on it prints nothing and says so, as one that is no longer to go
            nothing = went.status_code == 409 and went.json()["detail"]["error"] in NO_PAPER
            assert went.status_code == 202 or nothing, f"POST {path} of a log with {case}: {went.text}"
            printed += went.status_code == 202
    read, before = 0, None
    while True:
        page = c.get("/print/log", params={"limit": 200, **({"before": before} if before else {})}, headers=head).json()
        for entry in page["prints"]:
            paper = c.get("/print/log/paper", params={"job": entry["job_id"]}, headers=head)
            assert paper.status_code == 200 and paper.json()["pages"], f"the paper of {entry['title']!r}: {paper.text}"
            read += 1
        before = page["next"]
        if before is None:
            break
    assert read == printed


@pytest.mark.any_operation
def test_a_dish_whose_note_is_no_words_still_goes_to_the_kitchen():
    """A ticket is printed as the operation that sends it is stored: one that fell over a note would answer
    the screen 500, and a screen that is told 500 asks again for as long as it takes."""
    log = OpStore(physical=lambda: NOW)
    log.append([*an_order("o1"), op("o1", 10, "add_line", line_id="L9", item="Tea", note=7)])
    c = client(store=log, printing=PrintService([Printer("kitchen", "10.0.0.11", id="k")], direct=False))
    sent = c.post("/orders/o1/ops", json=[payload("o1-f", "fire", 20, "o1", course="*")])
    assert sent.status_code == 202 and sent.json()["accepted"] == ["o1-f"], sent.text
    assert sent.json()["print_jobs"] == ["o1-f:k"]
    notes = {line["line_id"]: line["note"] for t in c.get("/kitchen/pass").json()["tickets"] for line in t["lines"]}
    assert notes == {"L1": "", "L9": "7"}  # in words, as the prep sheet says it: the kitchen loses no note


@pytest.mark.any_operation
def test_the_history_passes_over_what_the_replay_passes_over():
    odd = [
        op("o1", 10, "add_line", line_id=["x"], item="Tea"),  # no dish
        op("o1", 11, "discount", discount_id="D1", reason="loyalty", kind="percent", value="10", line_id=True),
        op("o1", 12, "charge", charge_id=2.5, code="auto_gratuity"),
        op("o1", 13, "pay", method="cash", amount="1.00"),  # no payment: it names none
        op("o1", 14, "pay", payment_id={"a": 1}, method="cash", amount="1.00"),
    ]
    after = op("o1", 20, "pay", payment_id="P1", method="cash", amount="1.00")
    plain = history([*an_order("o1"), after], "o1")
    assert history([*an_order("o1"), *odd, after], "o1") == plain
    assert [step["what"] for step in plain] == ["opened", "added", "discount", "sent", "paid"]


@pytest.mark.any_operation
def test_the_report_of_adjustments_names_nobody_where_nobody_can_be_read():
    log = OpStore(physical=lambda: NOW)
    discount = {"reason": "loyalty", "kind": "percent", "value": "10"}
    log.append(
        [
            op("o1", 0, "create", table="12"),
            op("o1", 1, "add_line", line_id="L1", **TEA),
            op("o1", 2, "discount", discount_id="D1", approved_by="Mike", **discount),  # a word, not who
            op("o2", 0, "create", table="14"),
            op("o2", 1, "add_line", line_id="L1", **TEA),
            op("o2", 2, "discount", discount_id="D1", approved_by=MIKE, **discount),
        ]
    )
    c = client(store=log)
    report = c.get("/reports/adjustments", headers=office(c)).json()
    assert {row["order_id"]: row["approved_by"] for row in report["discounts"]} == {"o1": None, "o2": MIKE}
    assert {row["key"]: row["amount"] for row in report["by_approver"]} == {"": "0.20", "Mike": "0.20"}


@pytest.mark.any_operation
def test_the_floor_says_how_many_and_whose_only_where_it_can_be_read():
    log = OpStore(physical=lambda: NOW)
    log.append(
        [
            op("o1", 0, "create", table="12", guests=True, server=7, server_id=["s1"]),
            op("o2", 0, "create", table="14", guests=4, server="Amy", server_id="s1"),
        ]
    )
    status = client(store=log).get("/floor").json()["status"]
    assert [(t["guests"], t["server"], t["server_id"]) for t in status["12"]] == [(None, None, None)]
    assert [(t["guests"], t["server"], t["server_id"]) for t in status["14"]] == [(4, "Amy", "s1")]


WOK_TEA = {
    "name": "Tea",
    "unit_price": "2.00",
    "kitchen": [
        {
            "station": "wok",
            "qty": 1,
            "label": "Tea",
            "labels": ["hot", "no sugar"],
            "depths": [0, 1],
            "header": "Tea set",
            "note": "quick",
        }
    ],
}
"""A dish as the menu prices one the wok cooks, with the words its ticket says."""

BEING_MADE = {
    "order_type": "takeout",
    "channel": "phone",
    "customer_name": "Ana",
    "order_no": 7,
    "promised_at": T0 + 1_200_000,
    "quoted_minutes": 20,
    "bag_names": {"1": "Mom"},
    "online": {"store": "Main St", "test": True},
}
"""What makes of a table's check a phone order the kitchen is making now, with all a ticket says of one."""


def in_the_kitchen(odd: Op, *, to_go: bool) -> list[Op]:
    """An order with a kitchen's worth on it and `odd` among its operations: a dish the wok cooks, with
    choices, a note, a seat and an allergy told for it, sent; whatever `odd` rang in sent after it; and the
    first dish made."""
    o = odd.order_id
    return [
        op(o, 0, "create", table="12", guests=2, server="Amy"),
        *([Op(f"{o}-m", o, HLC(T0, 1, "a"), "a", "set_field", BEING_MADE)] if to_go else []),
        op(o, 1, "add_line", line_id="L1", item="Tea", priced=WOK_TEA, seat=1, course="1", note="cold"),
        op(o, 2, "allergy", seat=1, allergens=["peanut"], note="carries a pen"),
        op(o, 3, "fire", course="*"),
        odd,
        op(o, 20, "fire", course="*"),
        op(o, 21, "done", station="wok", line_ids=["L1"], done=True),
    ]


SCREENS = (
    (KitchenScreen, ("wok",), False),  # a station's
    (KitchenScreen, ("takeout", "wok"), False),  # the packer's, where a to-go order stands whole
    (KitchenPass, (), True),
)


@pytest.mark.any_operation
def test_the_kitchens_screens_answer_as_declared_whatever_a_log_holds():
    """Every log as a table's check and as a phone order being made, in front of a station's screen, the
    packer's and the pass, as `kitchen_screen` lists them for the two calls."""
    tried = listed = 0
    for case, ops in held_already():
        for to_go in (False, True):
            state = replay(in_the_kitchen(ops[-1], to_go=to_go), ops[0].order_id)
            for answer, stations, passing in SCREENS:
                screen = kitchen_screen([state], stations, now_ms=T0 + 100, takeout="takeout", passing=passing)
                said = wrong(answer, json.loads(json.dumps(screen)))
                assert not said, f"{case}, {'a phone order' if to_go else 'a table'}, {stations or 'the pass'}: {said}"
                listed += bool(screen["tickets"] or screen["recent"])
            tried += 1
    assert tried > 8000 and listed > 2.5 * tried  # and nearly every one of them is on all three


@pytest.mark.any_operation
def test_a_ticket_says_how_many_and_which_number_only_where_that_is_a_whole_number():
    log = OpStore(physical=lambda: NOW)
    log.append([*an_order("o1"), op("o1", 10, "set_field", guests=True, order_no=True)])
    log.append([*an_order("o2"), op("o2", 10, "set_field", guests=4, order_no=12)])
    tickets = {ticket["order_id"]: ticket for ticket in client(store=log).get("/kitchen/pass").json()["tickets"]}
    assert (tickets["o1"]["guests"], tickets["o1"]["order_no"]) == (None, None)
    assert (tickets["o2"]["guests"], tickets["o2"]["order_no"]) == (4, 12)


TOMORROW = T0 + 24 * 60 * 60 * 1000

FOR_TOMORROW = {
    "order_type": "takeout",
    "channel": "catering",
    "phone": "781 555 1234",
    "customer_name": "Ana",
    "promised_at": TOMORROW,
    "for_later": True,
    "quoted_minutes": 90,
    "handover": "delivery",
    "address": "1 Main St",
    "event_guests": 40,
    "event_note": "side door",
    "order_no": 7,
}
"""What makes of a table's check a catering order for tomorrow, with all the list of orders ahead says of
one."""


def still_to_come(o: str, *odd: Op) -> list[Op]:
    """A catering order for tomorrow with `odd` among its operations: a dish the wok cooks, with choices
    and a note, a deposit paid, and sent."""
    return [
        op(o, 0, "create", table="12", guests=2, server="Amy"),
        Op(f"{o}-t", o, HLC(T0, 1, "a"), "a", "set_field", FOR_TOMORROW),
        op(o, 1, "add_line", line_id="L1", item="Tea", priced=WOK_TEA, seat=1, note="cold"),
        op(o, 2, "pay", payment_id="P0", method="cash", amount="1.00"),
        op(o, 3, "fire", course="*"),
        *odd,
    ]


@pytest.mark.any_operation
def test_the_orders_ahead_and_the_prep_list_answer_as_declared_whatever_a_log_holds():
    """Every log as a catering order for tomorrow, in front of the list of orders ahead and that day's prep
    list: alone, and beside another order for the same minute, since both lists sort the two by their
    numbers."""
    taxes, rules = massachusetts(), default_rules()
    day = localtime.service_day_of(TOMORROW)
    beside = replay(still_to_come("o0"), "o0")
    tried = listed = 0
    for case, ops in held_already():
        state = replay(still_to_come(ops[0].order_id, ops[-1]), ops[0].order_id)
        for states in ([state, beside], [state]):
            try:
                ahead = orders_ahead(states, now_ms=T0 + 100, taxes=taxes, rules=rules)
                prep = prep_list(states, day, now_ms=T0 + 100, takeout="takeout", station_names={"wok": "Wok"})
            except Exception as failed:  # noqa: BLE001
                pytest.fail(f"{case}: {failed!r}")
            said = wrong(OrdersAhead, json.loads(json.dumps(ahead))) + wrong(PrepList, json.loads(json.dumps(prep)))
            assert not said, f"{case}: {said}"
        listed += bool(ahead["days"]) + bool(prep["orders"])
        tried += 1
    assert tried > 4000 and listed > 1.8 * tried  # and nearly every one of them is on both


@pytest.mark.any_operation
def test_a_number_nobody_can_read_is_no_number_on_the_lists_of_what_is_to_come():
    """Three orders for the same minute, which the lists then put in the order of their numbers: one whose
    number is words, one whose number is `true`, one with a number."""
    log = OpStore(physical=lambda: NOW)
    for o, number in (("o1", "x"), ("o2", True), ("o3", 12)):
        log.append(still_to_come(o, op(o, 10, "set_field", order_no=number)))
    c = client(store=log)
    numbers = [("o1", None), ("o2", None), ("o3", 12)]
    prep = c.get("/orders/ahead/prep", params={"day": localtime.service_day_of(TOMORROW).isoformat()})
    assert prep.status_code == 200, prep.text
    assert [(order["order_id"], order["order_no"]) for order in prep.json()["orders"]] == numbers
    (day,) = c.get("/orders/ahead").json()["days"]
    assert [(order["order_id"], order["order_no"]) for order in day["orders"]] == numbers


PTA = {"organisation": "Winchester PTA", "certificate": "E-1", "approved_by": MIKE, "by": "Amy"}
"""The mark of a check that is charged no tax, as the hub writes one after a manager's PIN
(`pos.orders.exempt`)."""

ON_THE_DAY = {
    "an open table": {"table": "12", "guests": 2},
    "closed with something due": {"table": "12", "guests": 2},
    "charged no tax": {"table": "12", "guests": 2},
    "a bar tab": {"tab": True, "customer_name": "Ana"},
    "a phone order": {"order_type": "takeout", "channel": "phone", "customer_name": "Ana", "order_no": 7},
    "voided whole": {"table": "12", "guests": 2},
    "rung in for tomorrow": FOR_TOMORROW,
    "left open from the day before": {"table": "12", "guests": 2},
}
"""Every kind of check the day's report tells apart, and what such a check is opened with."""


def on_the_day(o: str, kind: str, *odd: Op) -> list[Op]:
    """A check of one of the kinds in `ON_THE_DAY` with `odd` among its operations: a dish somebody rang
    in, a discount, sent, and a dollar paid."""
    return [
        op(o, 0, "create", server="Amy", **ON_THE_DAY[kind]),
        op(o, 1, "add_line", line_id="L1", by="Amy", by_id="s1", **TEA),
        op(o, 2, "discount", discount_id="D0", reason="loyalty", kind="percent", value="10"),
        *([op(o, 3, "set_field", tax_exempt=PTA)] if kind == "charged no tax" else []),
        op(o, 4, "fire", course="*"),
        op(o, 5, "pay", payment_id="P0", method="cash", amount="1.00"),
        *odd,
        *([op(o, 30, "close")] if kind == "closed with something due" else []),
        *([op(o, 30, "void_order")] if kind == "voided whole" else []),
    ]


@pytest.mark.any_operation
def test_the_days_report_answers_as_declared_whatever_a_log_holds():
    """Every log as each kind of check the day's report tells apart, beside a check of that kind that holds
    nothing odd, since the report puts the two in order. The check left open from the day before is read
    in the report of the day after, where it is listed as an earlier one."""
    taxes, rules, defs = massachusetts(), default_rules(), load_definitions("restaurant")
    days = {kind: (localtime.service_day_of(T0), T0 + 100) for kind in ON_THE_DAY}
    days["left open from the day before"] = (localtime.service_day_of(TOMORROW), TOMORROW + 100)
    beside = {kind: replay(on_the_day("o0", kind), "o0") for kind in ON_THE_DAY}
    tried = named = 0
    for case, ops in held_already():
        o = ops[0].order_id
        for kind, (day, now_ms) in days.items():
            states = [replay(on_the_day(o, kind, ops[-1]), o), beside[kind]]
            try:
                report = day_report(states, day, taxes=taxes, rules=rules, defs=defs, now_ms=now_ms)
            except Exception as failed:  # noqa: BLE001
                pytest.fail(f"{case}, {kind}: {failed!r}")
            said = wrong(DayReport, json.loads(json.dumps({**report, "clock": None})))
            assert not said, f"{case}, {kind}: {said}"
            of = ("open", "unpaid", "paid_over", "earlier")
            lists = [*(report[name] for name in of), report["tax_exempt"]["checks"]]
            named += any(row["order_id"] == o for rows in lists for row in rows)
        tried += 1
    assert tried > 4000 and named > 5.5 * tried  # and nearly every one is named on a list, as six of the kinds


@pytest.mark.any_operation
def test_the_days_lists_call_a_check_only_by_what_can_be_read():
    """Two open checks: one whose table, number, name and server are no words and no number, one as a
    screen rings it."""
    log = OpStore(physical=lambda: NOW)
    log.append([op("o1", 0, "create", table=["12"], order_no=True, customer_name=7, server={"name": "Amy"})])
    log.append([op("o2", 0, "create", table="14", order_no=12, customer_name="Ana", server="Amy")])
    c = client(store=log)
    report = c.get("/reports/day", headers=office(c))
    assert report.status_code == 200, report.text
    called = [
        [row[key] for key in ("order_id", "table", "order_no", "customer_name", "server")]
        for row in report.json()["open"]
    ]
    assert called == [["o1", None, None, None, None], ["o2", "14", 12, "Ana", "Amy"]]


@pytest.mark.any_operation
def test_the_sales_and_their_sheet_answer_as_declared_whatever_a_log_holds():
    """Every log as each kind of check of `ON_THE_DAY`, beside a check of that kind that holds nothing odd,
    in the sales of the two days from the one that is running: as a span of the sales report and as the
    table for a spreadsheet."""
    taxes, rules, defs = massachusetts(), default_rules(), load_definitions("restaurant")
    days, now_ms = (localtime.service_day_of(T0), localtime.service_day_of(TOMORROW)), TOMORROW + 100
    beside = {kind: sale_of(replay(on_the_day("o0", kind), "o0"), taxes, rules) for kind in ON_THE_DAY}
    tried = sold = 0
    for case, ops in held_already():
        o = ops[0].order_id
        for kind in ON_THE_DAY:
            try:
                sales = [sale_of(replay(on_the_day(o, kind, ops[-1]), o), taxes, rules), beside[kind]]
                (span,) = sales_reports(sales, [days], defs=defs, now_ms=now_ms)
                sheet = day_sheet(sales, *days, defs=defs, now_ms=now_ms)
            except Exception as failed:  # noqa: BLE001
                pytest.fail(f"{case}, {kind}: {failed!r}")
            said = wrong(SalesSpan, json.loads(json.dumps({**span, "clock": None})))
            said += wrong(SalesSheet, json.loads(json.dumps({**sheet, "max_days": MAX_DAYS, "now_ms": now_ms})))
            assert not said, f"{case}, {kind}: {said}"
            sold += span["checks"] == 2
        tried += 1
    assert tried > 4000 and sold > 6.5 * tried  # and nearly every one is a sale beside the other, as seven kinds


@pytest.mark.any_operation
def test_the_sales_by_server_count_a_check_whose_server_is_no_words_with_those_that_name_nobody():
    log = OpStore(physical=lambda: NOW)
    log.append(
        [op("o1", 0, "create", table="12", server=True, server_id=["s1"]), op("o1", 1, "add_line", line_id="L1", **TEA)]
    )
    log.append(
        [op("o2", 0, "create", table="14", server="Amy", server_id="s1"), op("o2", 1, "add_line", line_id="L1", **TEA)]
    )
    c = client(store=log)
    sales = c.get("/reports/sales", headers=office(c))
    assert sales.status_code == 200, sales.text
    rows = [(row["staff_id"], row["name"], row["checks"], row["gross"]) for row in sales.json()["span"]["servers"]]
    assert rows == [("s1", "Amy", 1, "2.00"), (None, "", 1, "2.00")]


def a_quart_of_chicken() -> dict[str, Any]:
    """A dish of the menu as the hub writes one into the log: a quart of General Tso's chicken, extra spicy
    with brown rice, priced by the menu, and nine dollars to make."""
    menu = MenuService(load_definitions("restaurant"), now=lambda: DINNER)
    priced, problems = sellable(menu, {**GTC_QUART, "qty": 1}, counted_out=False)
    assert priced is not None, problems
    return {"item": priced["name"], "priced": {**priced, COST: "9.00"}}


@pytest.mark.any_operation
def test_dishes_sold_and_the_food_cost_answer_as_declared_whatever_a_log_holds():
    """Every log as a table's check with a dish of the menu beside its tea, next to such a check that holds
    nothing odd: in front of Dishes sold for the two days from the one that is running, what Today says of
    their food cost, and that dish week after week. The location aims for a food cost and the dish's
    category for one of its own, which the dish is over, so that every part of the answers is said.

    Dishes sold reads a check's dishes and the day it counts on, whatever kind of check it is, so each log
    goes in front of it once."""
    taxes, rules, defs = massachusetts(), default_rules(), load_definitions("restaurant")
    chicken = a_quart_of_chicken()
    code = chicken["priced"]["item"]
    aims: dict[str, Any] = {"aim": 30, "aims": {defs.items[code].category: 20}}
    days, now_ms = (localtime.service_day_of(T0), localtime.service_day_of(TOMORROW)), TOMORROW + 100

    def with_the_dish(o: str, *odd: Op) -> list[Op]:
        ops = on_the_day(o, "an open table", *odd)
        rung = {"line_id": "L2", "by": "Amy", "by_id": "s1", **chicken}
        return [*ops[:2], Op(f"{o}-c", o, HLC(T0 + 1, 1, "a"), "a", "add_line", rung), *ops[2:]]

    beside = sale_of(replay(with_the_dish("o0"), "o0"), taxes, rules)
    assert beside is not None
    tried = costed = 0
    for case, ops in held_already():
        o = ops[0].order_id
        try:
            sale = sale_of(replay(with_the_dish(o, ops[-1]), o), taxes, rules)
            sales = [beside] if sale is None else [sale, beside]
            report = dishes_report(sales, days, comparison(*days), defs=defs, now_ms=now_ms, **aims)
            week = food_cost_of(report)
            after = days[1] + timedelta(days=1)
            weeks = food_cost_weeks(sales, after, defs=defs, now_ms=now_ms, weeks=1, dish=code, **aims)
        except Exception as failed:  # noqa: BLE001
            pytest.fail(f"{case}: {failed!r}")
        dishes = {**report, "max_days": MAX_DAYS, "now_ms": now_ms}
        by_week = {"weeks": weeks, "dish": code, "sizes": sizes_said(weeks), "now_ms": now_ms}
        said = wrong(DishesSold, json.loads(json.dumps(dishes)))
        said += wrong(FoodCostWeeks, json.loads(json.dumps(by_week)))
        said += wrong(WeekFoodCost, json.loads(json.dumps(week))) if week is not None else []
        assert not said, f"{case}: {said}"
        costed += week is not None
        tried += 1
    assert tried > 4000 and costed == tried  # and every one of them has a food cost to say


HALIBUT = {
    "item": "Halibut",
    "priced": {"name": "Halibut", "unit_price": "28.00", "typed": {"menu_name": "Market fish", "name": "Halibut"}},
}
"""A dish sold at a typed price, as the hub writes one into the log (`pos.orders.typed`)."""

CALLED = {
    "a table": {"table": "12", "guests": 2},
    "a phone order": {"order_type": "takeout", "channel": "phone", "customer_name": "Ana", "order_no": 7},
}
"""The two ways a list of what came off calls a check: by its table, or by its number and whose it is."""


def with_something_off(o: str, kind: str, chicken: dict[str, Any], *odd: Op) -> list[Op]:
    """A check of one of the kinds in `CALLED` with something for every list of the adjustments and `odd`
    among its operations: a discount a manager approved, a charge, a dish taken off before it was sent, one
    sold at a typed price, one voided after the kitchen had it with a reason and a manager's word, and a
    tea taken with the chicken from what it suggests."""

    def then(at: int, n: int, kind: str, **data: Any) -> Op:
        return Op(f"{o}-{at}.{n}", o, HLC(T0 + at, n, "a"), "a", kind, data)

    amy = {"by": "Amy", "by_id": "s1"}
    return [
        op(o, 0, "create", server="Amy", **CALLED[kind]),
        op(o, 1, "add_line", line_id="L1", **amy, **TEA),
        op(o, 2, "discount", discount_id="D0", reason="loyalty", kind="percent", value="10", approved_by=MIKE),
        then(2, 1, "add_line", line_id="L2", **amy, **TEA),
        then(2, 2, "void_line", line_id="L2", by="Bo", by_id="s2"),
        then(2, 3, "add_line", line_id="L3", **amy, **HALIBUT),
        then(2, 4, "charge", charge_id="C0", code="auto_gratuity"),
        then(2, 5, "add_line", line_id="L5", **amy, **chicken),
        then(2, 6, "add_line", line_id="L6", **amy, went_with=chicken["priced"]["item"], **TEA),
        op(o, 3, "fire", course="*"),
        op(o, 4, "add_line", line_id="L4", **amy, **TEA),
        op(o, 5, "fire", course="*"),
        op(
            o, 6, "void_line", line_id="L4", reason="mistake", reason_name="Rung in by mistake", approved_by=MIKE, **amy
        ),
        *odd,
    ]


@pytest.mark.any_operation
def test_the_adjustments_the_kitchens_times_and_the_suggestions_answer_as_declared_whatever_a_log_holds():
    """Every log as a table's check and as a phone order, each with something for every list of the
    adjustments, next to such a check that holds nothing odd: in front of the adjustments, the suggestions
    taken in the two days from the one that is running, and the kitchen's times of those days, which also
    read the log with a kitchen's worth of order around it (`in_the_kitchen`)."""
    taxes, rules, defs = massachusetts(), default_rules(), load_definitions("restaurant")
    chicken = a_quart_of_chicken()
    days, now_ms = (localtime.service_day_of(T0), localtime.service_day_of(TOMORROW)), TOMORROW + 100
    beside = {kind: replay(with_something_off("o0", kind, chicken), "o0") for kind in CALLED}
    listed = dict.fromkeys(("discounts", "charges", "voids", "taken_off", "typed", "taken", "tickets"), 0)
    tried = 0
    for case, ops in held_already():
        o = ops[0].order_id
        for kind in CALLED:
            try:
                state = replay(with_something_off(o, kind, chicken, ops[-1]), o)
                adjusted = {**adjustments_of([state, beside[kind]], taxes, rules), "cursor": 1}
                sales = [sale for each in (state, beside[kind]) if (sale := sale_of(each, taxes, rules)) is not None]
                taken = {**suggestions_report(sales, days, defs=defs, now_ms=now_ms), "max_days": MAX_DAYS}
                cooked = replay(in_the_kitchen(ops[-1], to_go=kind != "a table"), o)
                kitchens = [kitchen for each in (cooked, state) if (kitchen := kitchen_of(each)) is not None]
                times = kitchen_times(kitchens, days, comparison(*days), now_ms=now_ms, takeout="takeout", late_min=10)
            except Exception as failed:  # noqa: BLE001
                pytest.fail(f"{case}, {kind}: {failed!r}")
            said = wrong(Adjustments, json.loads(json.dumps(adjusted)))
            said += wrong(SuggestionsTaken, json.loads(json.dumps(taken)))
            said += wrong(KitchenTimes, json.loads(json.dumps({**times, "max_days": MAX_DAYS, "now_ms": now_ms})))
            assert not said, f"{case}, {kind}: {said}"
            for name in ("discounts", "charges", "voids", "taken_off", "typed"):
                listed[name] += any(row["order_id"] == o for row in adjusted[name])
            listed["taken"] += taken["taken"] > 0
            listed["tickets"] += times["span"]["made"]["tickets"] > 0
            tried += 1
    # nearly every reading has the log's own check on every list (an odd one may take a dish off it again)
    assert tried > 8000 and all(count > tried * 0.9 for count in listed.values()), (tried, listed)


@pytest.mark.any_operation
def test_the_adjustments_call_a_check_only_by_what_can_be_read():
    """A void, a dish taken off and a dish sold at a typed price on a check whose table, number and
    customer no screen can read, the void for a reason and with a manager's word that are no words either."""
    log = OpStore(physical=lambda: NOW)
    log.append(
        [
            op("o1", 0, "create", table=["12"], order_no="seven", customer_name=7),
            op("o1", 1, "add_line", line_id="L1", by="Amy", **TEA),
            op("o1", 2, "add_line", line_id="L2", by="Amy", **TEA),
            op("o1", 3, "void_line", line_id="L2", by="Amy"),  # before it was sent: taken off
            op("o1", 4, "add_line", line_id="L3", by="Amy", **HALIBUT),
            op("o1", 5, "fire", course="*"),
            op("o1", 6, "void_line", line_id="L1", reason=7, reason_name="Mistake", by="Amy", approved_by={"name": 7}),
            op("o2", 0, "create", table=12),  # a table by a number is a table, as on the order itself
            op("o2", 1, "add_line", line_id="L1", by="Amy", **TEA),
            op("o2", 2, "discount", discount_id="D1", reason="loyalty", kind="percent", value="10"),
        ]
    )
    c = client(store=log)
    report = c.get("/reports/adjustments", headers=office(c)).json()
    nothing = {"table": None, "order_no": None, "customer_name": None}
    (void,), (off,), (typed,), (check,) = (
        report[name] for name in ("voids", "taken_off", "typed", "taken_off_by_check")
    )
    assert {name: void[name] for name in ("table", "order_no")} == {"table": None, "order_no": None}
    assert (void["reason"], void["reason_name"], void["approved_by"]) == (None, "Mistake", None)
    assert report["voids_by_approver"] == [{"key": "", "amount": "2.00", "count": 1}]
    for row in (off, typed, check):
        assert {name: row[name] for name in nothing} == nothing
    assert [(row["order_id"], row["table"]) for row in report["discounts"]] == [("o2", 12)]


@pytest.mark.any_operation
@pytest.mark.parametrize("delivery", [False, True], ids=["a table", "a delivery"])
def test_a_service_goes_on_with_an_order_whose_log_holds_what_nobody_can_read(delivery: bool):
    """Rung in on, sent, discounted, voided, printed, paid, closed, opened again and voided: every step is
    stored or refused in words, and none falls."""
    old = [
        *an_order("o1"),
        op("o1", 10, "set_field", guests=True, note=7, server=["Amy"], promised_at="soon"),
        op("o1", 11, "add_line", line_id="L9", item="Tea", note=7, request="no ice", seat="2"),
        op("o1", 12, "set_line", line_id="L1", note=["cold"]),
        op("o1", 13, "add_line", line_id=7, item="Tea"),
        op("o1", 14, "discount", discount_id="D7", reason="loyalty", kind="percent", value="10", line_id=True),
        op("o1", 15, "charge", charge_id="C7", code="auto_gratuity", approved_by="Mike"),
        op("o1", 16, "allergy", seat="1", allergens="peanut", note=7),
    ]
    log = OpStore(physical=lambda: NOW)
    log.append(to_go(old) if delivery else old)
    o = "o1g" if delivery else "o1"
    printers = [Printer("wok", "10.0.0.9", id="wok"), Printer("takeout", "10.0.0.10", id="bag")]
    c = client(store=log, printing=PrintService(printers, direct=False))
    head = office(c)
    steps: list[tuple[str, dict[str, Any]]] = [
        ("set_field", {"note": "by the window"}),
        ("add_line", {"line_id": "N2", "item": "?", "request": GTC_QUART, "qty": 1}),
        ("set_line", {"line_id": "L9", "seat": 1}),
        ("allergy", {"seat": 1, "allergens": ["peanut"], "note": "carries a pen"}),
        ("fire", {"course": "*"}),
        ("done", {"station": "wok", "line_ids": ["N2"], "done": True}),
        ("remove_discount", {"discount_id": "D0"}),
        ("discount", {"discount_id": "N1", "reason": "loyalty", "kind": "percent", "value": "10"}),
        ("remove_charge", {"charge_id": "C7"}),
        ("void_line", {"line_id": "L9", "reason": "rung-in-wrong", **managers_pin(c, o)}),
        ("pay", {"payment_id": "NP1", "method": "cash", "amount": "1.00"}),
        ("close", {}),
        ("reopen", managers_pin(c, o)),
        ("void_order", {"reason": "rung-in-wrong", **managers_pin(c, o)}),
    ]
    for at, (kind, data) in enumerate(steps, start=40):
        went = c.post(f"/orders/{o}/ops", json=[payload(f"{o}-n{at}", kind, at, o, **data)])
        assert went.status_code == 202, f"{kind}: {went.text}"
        assert went.json()["accepted"] == [f"{o}-n{at}"], f"{kind}: {went.text}"
        for path in ("/kitchen/pass", "/floor", "/reports/adjustments", f"/orders/{o}/history"):
            assert falls(c, path, head) is None, f"GET {path} after {kind}"
        if kind == "void_line":  # while it is open: the bill, and a delivery's pack sheet
            assert c.post(f"/orders/{o}/bill", json={}).status_code == 202
            assert c.post(f"/orders/{o}/pack-sheet", json={}).status_code == (202 if delivery else 409)


UNREADABLE: tuple[tuple[Any, str], ...] = (
    (None, "none"),
    (True, "true"),
    (77177, "77177"),
    (2.71717, "2.71717"),
    (["zqv"], "zqv"),
    ({"zqk": 1}, "zqk"),
    ("zqw", "zqw"),
)
"""A value of each kind JSON has, and the letters to look for on a paper to know it got onto one: each
written out in letters or digits that nothing of these orders says of itself."""

CALLED_BY = {
    "a table": [{"table": "12", "guests": 2, "server": "Amy"}],
    "a delivery": [{"server": "Amy"}, {**TO_GO, "promised_at": None, "for_later": False}],
    "a tab": [{"tab": True, "customer_name": "Ana", "server": "Amy"}],
    "catering": [{"server": "Amy"}, {**FOR_TOMORROW, "promised_at": None, "for_later": False}],
}
"""The four orders a paper calls differently, each made now so that its tickets print when it is sent."""

PAPERS = {
    "a table": {"bill", "ticket"},
    "a delivery": {"bill", "ticket", "pack", "labels"},
    "a tab": {"bill", "ticket"},
    "catering": {"bill", "ticket", "pack", "labels"},
}


def said_on(step: Mapping[str, Any]) -> Iterator[str]:
    """Every word a step of a paper prints, with those of the steps it holds."""
    yield from (step[key] for key in ("text", "left", "right", "data") if isinstance(step.get(key), str))
    for inner in (*step.get("steps", ()), *(each for cell in step.get("cells", ()) for each in cell["steps"])):
        yield from said_on(inner)


def words_in(value: Any) -> Iterator[str]:
    """Every string in an answer, at any depth."""
    if isinstance(value, str):
        yield value
    elif isinstance(value, Mapping):
        yield from (word for each in value.values() for word in words_in(each))
    elif isinstance(value, list):
        yield from (word for each in value for word in words_in(each))


@pytest.mark.any_operation
@pytest.mark.parametrize("form", sorted(CALLED_BY))
def test_no_paper_and_no_kitchens_screen_calls_an_order_by_what_is_no_words(form: str):
    """Each field of an order holds, in an order of its own, each value that is not of its kind
    (`FIELD_KINDS`), and null even where a screen may clear the field that way: a name cleared is nobody
    called None. The order is sent to the kitchen, and its bill, its pack sheet and its labels are printed.
    No paper says the value, in its name in the print log or on itself, and neither does a ticket of the
    kitchen's screen or the pass."""
    log = OpStore(physical=lambda: NOW)
    looked_for: dict[str, tuple[str, str]] = {}
    for name, kinds in sorted(FIELD_KINDS.items()):
        for value, letters in UNREADABLE:
            if value is not None and type(value) in kinds:
                continue  # of its kind: a paper may well say it
            o = f"w{len(looked_for)}"
            first, *more = CALLED_BY[form]
            log.append(
                [
                    op(o, 0, "create", **first),
                    *(Op(f"{o}-s{n}", o, HLC(T0, 1 + n, "a"), "a", "set_field", each) for n, each in enumerate(more)),
                    op(o, 1, "add_line", line_id="L1", item="Tea", priced=WOK_TEA, seat=1, note="cold"),
                    op(o, 2, "set_field", **{name: value}),
                ]
            )
            looked_for[o] = (letters, f"{name} = {value!r}")
    printers = [Printer("wok", "10.0.0.9", id="wok"), Printer("takeout", "10.0.0.10", id="bag")]
    c = client(store=log, printing=PrintService(printers, direct=False))
    head = office(c)
    for o in looked_for:
        sent = c.post(f"/orders/{o}/ops", json=[payload(f"{o}-f", "fire", 20, o, course="*")])
        assert sent.status_code == 202, f"{looked_for[o][1]}: {sent.text}"
        for path, body in (
            (f"/orders/{o}/bill", {}),
            (f"/orders/{o}/pack-sheet", {}),
            (f"/orders/{o}/bag-labels", {"bags": 2}),
        ):
            went = c.post(path, json=body, headers=head)
            nothing = went.status_code == 409 and went.json()["detail"]["error"] in NO_PAPER
            assert went.status_code == 202 or nothing, f"POST {path} with {looked_for[o][1]}: {went.text}"
    sorts, before = set(), None
    while True:
        page = c.get("/print/log", params={"limit": 200, **({"before": before} if before else {})}, headers=head).json()
        for entry in page["prints"]:
            letters, case = looked_for[entry["order_id"]]
            paper = c.get("/print/log/paper", params={"job": entry["job_id"]}, headers=head).json()
            on_paper = (word for steps in paper["pages"] for step in steps for word in said_on(step))
            said = [entry["title"], entry["head"], *on_paper]
            found = [word for word in said if letters in word.lower()]
            assert not found, f"a {entry['sort']} of {form} with {case}: {said}"
            sorts.add(entry["sort"])
        before = page["next"]
        if before is None:
            break
    assert sorts >= PAPERS[form]  # (and a table's pack sheet, where what it holds for a kind makes it leave in a bag)
    listed = 0
    for path in ("/kitchen/screen?stations=wok", "/kitchen/pass"):
        for ticket in c.get(path, headers=head).json()["tickets"]:
            letters, case = looked_for[ticket["order_id"]]
            said = list(words_in({key: value for key, value in ticket.items() if key != "lines"}))
            found = [word for word in said if letters in word.lower()]
            assert not found, f"{path} of {form} with {case}: {said}"
            listed += 1
    assert listed > len(looked_for)  # nearly every one of them is on both


# --- and what is said of an order to somebody outside the kitchen -----------------------------------------

AT_THE_DOOR = {
    **TO_GO,
    "promised_at": None,
    "for_later": False,
    "email": "ana@example.com",
    "event_note": "side door",
    "locale": "en",
}
"""A delivery for now with everything a text, the delivery service and the guest list say of one."""

SAID_OUTSIDE = {
    "a table": [{"table": "12", "guests": 2, "server": "Amy", "customer_name": "Ana", "phone": "781 555 1234"}],
    "a delivery": [{"server": "Amy"}, AT_THE_DOOR],
    "a delivery on its way": [{"server": "Amy"}, {**AT_THE_DOOR, "stage": "out"}],
}
"""The orders those call differently: a table's check with its guest's name and number on it, a delivery
that waits for its driver, and one that left with him (the only one the drivers' runs list)."""


def each_unreadable(form: str) -> tuple[OpStore, dict[str, tuple[str, str, str]]]:
    """A log with an order of `form` for each field of an order and each value that is not of its kind
    (and null, even where a screen may clear the field that way), each under a customer's number of its
    own; and for each order the letters to look for, the case in words, and that number as digits."""
    log = OpStore(physical=lambda: NOW)
    looked_for: dict[str, tuple[str, str, str]] = {}
    for name, kinds in sorted(FIELD_KINDS.items()):
        for value, letters in UNREADABLE:
            if value is not None and type(value) in kinds:
                continue  # of its kind: it may well be said
            at = len(looked_for)
            o, phone = f"w{at}", f"781 555 {at:04d}"
            first, *more = SAID_OUTSIDE[form]
            log.append(
                [
                    op(o, 0, "create", **{**first, **({"phone": phone} if "phone" in first else {})}),
                    *(
                        Op(f"{o}-s{n}", o, HLC(T0, 1 + n, "a"), "a", "set_field", {**each, "phone": phone})
                        for n, each in enumerate(more)
                    ),
                    op(o, 1, "add_line", line_id="L1", item="Tea", priced=WOK_TEA, seat=1, note="cold"),
                    op(o, 2, "set_field", **{name: value}),
                ]
            )
            looked_for[o] = (letters, f"{name} = {value!r}", phone_digits(phone))
    return log, looked_for


@pytest.mark.any_operation
@pytest.mark.parametrize("form", sorted(SAID_OUTSIDE))
def test_no_text_no_delivery_service_and_no_list_of_guests_calls_an_order_by_what_is_no_words(form: str):
    """What `test_no_paper_and_no_kitchens_screen_calls_an_order_by_what_is_no_words` holds of the papers,
    of everything else that puts an order's fields into words for somebody: the text to its customer, what
    Shipday is sent and Shipday's board, the customer's card and the name the hub calls a number by, the
    guest list's visit, where a delivery went (the list of addresses), the list of orders ahead, the
    drivers' runs, the papers a layout is tried on, and the guest's display. Each read them as the log
    holds them, written out (`str(fields.get("phone") or "")`), so a text went to a customer called "True"
    about order "#None". They read them through the three readers a paper uses (`pos.sync.oplog`), and
    none says the value now."""
    taxes, rules = massachusetts(), default_rules()
    log, looked_for = each_unreadable(form)
    c = client(store=log, printing=PrintService([Printer("wok", "10.0.0.9", id="wok")], direct=False))
    head = office(c)
    layouts = {each["doc_type"]: each for each in c.get("/settings/print_layouts").json()["defaults"]}
    assert {"pack", "labels"} <= set(layouts)
    when = datetime(2026, 12, 9, 18, 30)
    texts_sent = sent_to_shipday = on_a_run = 0
    for o, (letters, case, phone) in looked_for.items():
        state = log.view(o)
        assert state is not None
        said: list[str] = []
        for kind in ("ready", "delayed", "out"):
            text = text_for(kind, state, location="China Sky", unpaid=True, at=when)
            if text is not None:
                said += [text.to, text.body, text.name]
                texts_sent += 1
        check = check_for(state, taxes, rules)
        number = number_for(o, state.fields.get("order_no"))
        shipday = body_for(state, check, number=number, pickup_name="China Sky", pickup_address="2 Oak St")
        said += words_in(shipday)
        sent_to_shipday += cannot(state) is None
        seen = on_pos(state)
        if seen is not None:
            said += [seen.name, seen.address, seen.stage]
            said += words_in(unsent_of(c.app, [seen], set()))
        said += words_in(customer_card(log, CustomerNotes(), phone, total=lambda state: "0.00"))
        said.append(name_of(log, phone))
        visit = visit_of(state, taxes, rules)
        if visit is not None:
            said += [visit.name, visit.table]
        went = _went_to(state)
        if went is not None:
            said.append(went[0])
        said += words_in(ahead_row(state, taxes, rules))
        runs = runs_report([(o, log.for_order(o))], localtime.service_day_of(T0))
        said += words_in(runs)
        on_a_run += bool(runs["drivers"])
        for sort in ("pack", "labels"):
            tried = c.post("/print/layouts/preview", json={"profile": layouts[sort], "order_id": o}, headers=head)
            assert tried.status_code == 200, f"a {sort} of {form} with {case}: {tried.text}"
            said += (word for steps in tried.json()["pages"] for step in steps for word in said_on(step))
        assert c.post("/guest-display/showing", json={"device": "mac1", "order_id": o}).status_code == 200
        shown = c.get("/guest-display", params={"of": "mac1"}).json()
        said += words_in({key: value for key, value in shown.items() if key in ("guest", "order")})
        found = [word for word in said if letters in word.lower()]
        assert not found, f"{form} with {case}: {found}"
    if form == "a delivery":
        assert texts_sent > 500 and sent_to_shipday > 150, "nearly every one is texted and could be sent"
    if form == "a delivery on its way":
        assert on_a_run > 150, "nearly every one is on a driver's run"


def test_a_text_is_sent_to_a_number_in_words_or_not_at_all_and_says_only_what_can_be_read():
    """The three things a text says of its order, each as the log may hold it. A name that is no words is
    nobody's: "Hi there", as where a screen cleared it, and not "Hi True". An order's number that is no
    whole number is "#?", where a cleared one was "#None". And what is no number in words is no number to
    send to: a yes was handed to Twilio as the number "True"."""

    def text(**fields: Any) -> Message | None:
        order = replay([op("o1", 0, "create", **{**AT_THE_DOOR, **fields})])
        return text_for("ready", order, location="China Sky")

    plain = text()
    assert plain is not None and (plain.to, plain.name) == ("781 555 1234", "Ana")
    assert plain.body == "Hi Ana, order #7 is ready for pickup at China Sky."
    cleared = text(customer_name=None, order_no=None)
    assert cleared is not None and cleared.name == ""
    assert cleared.body == "Hi there, order #? is ready for pickup at China Sky."
    for odd in (True, 7.5, ["Ana"], {"name": "Ana"}):
        named = text(customer_name=odd, order_no=odd, locale=odd)
        assert named is not None and named.name == "" and named.locale == "en"
        assert named.body == "Hi there, order #? is ready for pickup at China Sky.", named.body
        assert text(phone=odd) is None, f"a text to {odd!r}"
    assert text(phone=None) is None and text(phone="  ") is None


def test_shipday_is_sent_only_what_can_be_read_and_a_check_without_it_is_not_sent():
    """Shipday was sent a customer called "True" at the address "['1 Main St']", and a check whose address
    was a list counted as one that has an address. What cannot be read is nothing: no name ("Customer"), no
    note, and a check with no address or no number in words is not sent until somebody types one."""
    taxes, rules = massachusetts(), default_rules()

    def order(**fields: Any) -> OrderState:
        return replay(
            [
                op("o1", 0, "create", **{**AT_THE_DOOR, **fields}),
                op("o1", 1, "add_line", line_id="L1", item="Tea", priced=WOK_TEA),
            ]
        )

    def sent(state: OrderState) -> dict[str, Any]:
        check = check_for(state, taxes, rules)
        return body_for(state, check, number="7-ABCD", pickup_name="China Sky", pickup_address="2 Oak St")

    plain = order()
    assert cannot(plain) is None
    body = sent(plain)
    assert (body["customerName"], body["customerAddress"], body["deliveryInstruction"]) == (
        "Ana",
        "1 Main St",
        "side door",
    )
    assert body["customerPhoneNumber"] == "+17815551234"
    for odd in (True, 7.5, ["1 Main St"], {"line": "1 Main St"}):
        assert cannot(order(address=odd)) == NO_ADDRESS, f"an address of {odd!r}"
        assert cannot(order(phone=odd)) == NO_PHONE, f"a number of {odd!r}"
        body = sent(order(customer_name=odd, event_note=odd))
        assert body["customerName"] == "Customer" and "deliveryInstruction" not in body, body
