"""What a day's reports said stays said, and a delivery is counted as one.

A delivery is a to-go order that is brought (`handover`), and the reports listed it with the pickups: it is a
kind of its own now, in the day's report, the sales and the rules of the points. A check is taxed by the rates
of its own day of service, whenever it is read, so a rate that changes next month rewrites nothing. A closed
check keeps the automatic charges it was closed with (the gratuity of a large party), whatever the location's
list says later. And the old fixed delivery fee of that list is never charged on top of the fee picked by
distance.
"""

from __future__ import annotations

from datetime import date
from decimal import Decimal

from pos.orders.adjustments import PricingRules, default_rules
from pos.orders.check import check_for, closing_charges, day_of
from pos.orders.day import kind_of, order_day
from pos.orders.guests import visit_of
from pos.orders.points import Rule
from pos.orders.sales import sale_of
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, replay
from pos.tax import TaxProfile, massachusetts

from ..conftest import managers_pin
from .test_adjustments import DUCK, client, payload
from .test_day import EGGROLL, WINGS, Hub, at
from .test_typed import LOBSTER, typed_menu
from .test_voids import send

TEN = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}


def log(*ops: tuple[str, dict], start: int = at(18), order_id: str = "o1") -> list[Op]:
    """An order's log, an operation a second, from six in the evening of Monday 2026-11-16."""
    return [
        Op(f"{order_id}-{n}", order_id, HLC(start + n * 1000, 0, "t1"), "t1", kind, data)
        for n, (kind, data) in enumerate(ops)
    ]


# --- a delivery is a kind of its own ---------------------------------------------------------------------------


def test_a_delivery_counts_as_a_delivery_and_a_pickup_as_to_go():
    brought = [("create", {"order_type": "takeout", "handover": "delivery", "phone": "781-555-0142"})]
    fetched = [("create", {"order_type": "takeout", "phone": "781-555-0142"})]
    dish = ("add_line", {"line_id": "L1", "item": "Tea", "priced": TEN})
    taxes = massachusetts()
    for made, kind in ((brought, "delivery"), (fetched, "takeout")):
        state = replay(log(*made, dish))
        assert kind_of(state, check_for(state, taxes)) == kind
        assert sale_of(state, taxes, None).kind == kind
        assert visit_of(state, taxes, None).kind == kind
    # so the rules of the points can leave deliveries out, as they always said they could
    assert not Rule(since=date(2026, 1, 1), per_dollar=Decimal(1), delivery=False).earns_kind("delivery")


def test_the_day_s_report_lists_deliveries_apart():
    h = Hub(now=at(17))
    h.to_go("d1", at(18), handover="delivery", address="12 Elm St, Winchester")
    h.ring("d1", "L1", EGGROLL, at(18, 1), qty=2)
    h.to_go("p1", at(18, 5))
    h.ring("p1", "L1", EGGROLL, at(18, 6))
    kinds = {row["kind"]: (row["count"], row["amount"]) for row in h.report("2026-11-16")["kinds"]}
    assert kinds == {"delivery": (1, "7.00"), "takeout": (1, "3.50")}


def test_the_old_fixed_delivery_fee_is_never_charged_on_top_of_the_one_picked():
    rules = default_rules()
    fee = {"by": "miles", "up_to": "2", "amount": "3.00", "taxed": False}
    dish = ("add_line", {"line_id": "L1", "item": "Tea", "priced": TEN})
    # an order of the old kind, from before a delivery was a to-go order that is brought: its fixed fee stands
    old = check_for(replay(log(("create", {"order_type": "delivery"}), dish)), massachusetts(), rules)
    assert [(c["charge_id"], c["amount"]) for c in old["charges"]] == [("delivery_fee", "4.00")]
    # the same with a fee picked for it: that fee, once
    both = {"order_type": "delivery", "handover": "delivery", "delivery_fee": fee}
    picked = check_for(replay(log(("create", both), dish)), massachusetts(), rules)
    assert [(c["charge_id"], c["amount"]) for c in picked["charges"]] == [("fee:delivery", "3.00")]
    # and today's delivery never had the fixed one
    today = {"order_type": "takeout", "handover": "delivery", "delivery_fee": fee}
    now = check_for(replay(log(("create", today), dish)), massachusetts(), rules)
    assert [(c["charge_id"], c["amount"]) for c in now["charges"]] == [("fee:delivery", "3.00")]


def test_nor_is_it_once_the_check_is_closed():
    # the hub writes down what a check closes with: the fixed fee it never charged is not among it
    rules = default_rules()
    fee = {"by": "miles", "up_to": "2", "amount": "3.00", "taxed": False}
    dish = ("add_line", {"line_id": "L1", "item": "Tea", "priced": TEN})
    both = ("create", {"order_type": "delivery", "handover": "delivery", "delivery_fee": fee})
    kept = closing_charges(replay(log(both, dish)), rules)
    assert kept == []
    shut = check_for(replay(log(both, dish, ("close", {"charges": kept}))), massachusetts(), rules)
    assert [(c["charge_id"], c["amount"]) for c in shut["charges"]] == [("fee:delivery", "3.00")]
    assert shut["total"] == check_for(replay(log(both, dish)), massachusetts(), rules)["total"]
    # an order of the old kind with no fee picked closes with its fixed fee, and keeps it
    old = ("create", {"order_type": "delivery"})
    kept = closing_charges(replay(log(old, dish)), rules)
    assert [(row["code"], row["value"]) for row in kept] == [("delivery_fee", "4.00")]
    shut = check_for(replay(log(old, dish, ("close", {"charges": kept}))), massachusetts(), rules)
    assert [(c["charge_id"], c["amount"]) for c in shut["charges"]] == [("delivery_fee", "4.00")]


# --- a check is taxed by the rates of its own day -------------------------------------------------------------------


def rising() -> TaxProfile:
    """Massachusetts' 7%, with one more point of local tax from 2026-11-20 on."""
    return TaxProfile.from_json(
        {
            "location": "Winchester",
            "rounding": "check",
            "components": [
                {"code": "meals", "name": "Meals tax", "jurisdiction": "Massachusetts", "rate_pct": "7.00"},
                {
                    "code": "more",
                    "name": "More",
                    "jurisdiction": "Winchester",
                    "rate_pct": "1.00",
                    "starts": "2026-11-20",
                },
            ],
            "groups": [{"code": "meals", "components": ["meals", "more"]}],
            "rules": [{"tax_class": "default", "group": "meals"}],
        }
    )


def test_a_check_is_taxed_by_the_rates_of_the_day_it_was_served():
    dish = ("add_line", {"line_id": "L1", "item": "Tea", "priced": {**TEN, "unit_price": "100.00"}})
    before = replay(log(("create", {"table": "12"}), dish))
    assert day_of(before) == order_day(before) == date(2026, 11, 16)
    assert check_for(before, rising())["tax"] == "7.00"  # read today, long after the rate went up
    after = replay(log(("create", {"table": "12"}), dish, start=at(18, day=21)))
    assert check_for(after, rising())["tax"] == "8.00"
    # rung on the 16th for the 21st: it is served, and taxed, on the 21st
    ahead = {"order_type": "takeout", "promised_at": at(18, day=21)}
    assert check_for(replay(log(("create", ahead), dish)), rising())["tax"] == "8.00"
    # and whoever asks for another day's rates gets them
    assert check_for(before, rising(), on=date(2026, 12, 1))["tax"] == "8.00"


def test_an_earlier_day_s_report_keeps_the_tax_it_had():
    h = Hub(now=at(17))
    h.c.app.state.taxes = rising()
    h.table("o1", at(18))
    h.ring("o1", "L1", EGGROLL, at(18, 1), qty=2)  # 7.00
    assert h.check("o1")["tax"] == "0.49"
    report = h.report("2026-11-16")
    assert (report["sales"]["net"], report["sales"]["tax"]) == ("7.00", "0.49")


# --- the two reports of what came off give one figure ---------------------------------------------------------


def test_a_check_voided_whole_gives_nothing_away_in_either_report():
    """Two parties of six, each with a reward on the check and a lobster at the price typed for it; the
    second check is then voided whole. It is no sale (docs/day-report.md), so the day's report has neither
    its discount nor its gratuity nor its typed price in any total. The Voids and comps report added all
    three into its own, and the two reports of one day gave two figures for "discounts"."""
    h = Hub(now=at(17), defs=typed_menu())
    for order_id, who in (("kept", "Amy"), ("gone", "Ben")):
        h.table(order_id, at(18), guests=6)
        h.ring(order_id, "L1", WINGS, at(18, 1), qty=4, by=who)
        h.ring(order_id, "L2", {**LOBSTER, "price": "42.00"}, at(18, 2), by=who)
        h.op(order_id, "fire", at(18, 3))
        reward = {"discount_id": f"D-{order_id}", "reason": "loyalty", "kind": "percent", "value": "20"}
        h.op(order_id, "discount", at(18, 5), applied_by=who, **reward)
    h.op("gone", "void_order", at(18, 30), reason="rung-in-wrong")
    day = h.report("2026-11-16")
    off = h.c.get("/reports/adjustments", params={"since": day["since_ms"]}, headers=h.manager()).json()
    # nothing is hidden: every row is still listed, and says where its check stands
    for rows in (off["discounts"], off["charges"], off["typed"]):
        assert [(row["order_id"], row["status"]) for row in rows] == [("gone", "void"), ("kept", "open")]
    # and every total is the day's own
    sales = day["sales"]
    assert off["discount_total"] == sales["discounts"] == "15.56"  # a fifth of four wings and a lobster
    assert off["by_reason"] == [{"key": "loyalty", "amount": "15.56"}]
    assert off["by_staff"] == [{"key": "Amy", "amount": "15.56"}]
    assert off["by_approver"] == [{"key": "", "amount": "15.56"}]
    assert Decimal(off["charge_total"]) == Decimal(sales["charges"]) + Decimal(sales["gratuity"]) == Decimal("11.20")
    assert (off["typed_count"], off["typed_total"]) == (day["typed"]["count"], day["typed"]["amount"]) == (1, "42.00")
    assert off["typed_by_staff"] == [{"key": "Amy", "amount": "42.00", "count": 1}]
    # the check voided whole is said once, as what it is
    assert day["voided_checks"] == {"count": 1, "amount": "77.80"}


# --- a closed check keeps the charges it was closed with ----------------------------------------------------


def party(c, guests: int = 6) -> None:
    ops = [
        payload("a", "create", 0, table="12", guests=guests, order_type="dine_in"),
        payload("b", "add_line", 1, line_id="L1", item="Duck", qty=5, priced=DUCK),  # 100.00
    ]
    assert send(c, *ops)["refused"] == []


def gratuity(c) -> list[tuple[str, str]]:
    return [(row["value"], row["amount"]) for row in c.get("/orders/o1/check").json()["charges"]]


def with_gratuity(percent: str | None) -> PricingRules:
    rules = default_rules().as_json()
    rules["charges"] = [{**c, "value": percent} for c in rules["charges"] if c["code"] == "auto_gratuity" and percent]
    return PricingRules.from_json(rules)


def test_a_closed_check_keeps_the_gratuity_it_was_closed_with():
    c = client()
    party(c)
    assert gratuity(c) == [("18", "18.00")]
    assert send(c, payload("shut", "close", 10, charges=[{"code": "auto_gratuity", "value": "1"}]))["refused"] == []
    assert gratuity(c) == [("18", "18.00")]  # what the hub saw, not what a screen says it was
    c.app.state.pricing = with_gratuity("20")
    assert gratuity(c) == [("18", "18.00")]
    c.app.state.pricing = with_gratuity(None)
    assert gratuity(c) == [("18", "18.00")]
    # opened again it is a check like any other, by the list as it is now, and closes with that
    assert send(c, payload("again", "reopen", 20, **managers_pin(c)))["refused"] == []
    assert gratuity(c) == []
    c.app.state.pricing = with_gratuity("20")
    assert gratuity(c) == [("20", "20.00")]
    assert send(c, payload("shut2", "close", 30))["refused"] == []
    c.app.state.pricing = with_gratuity("18")
    assert gratuity(c) == [("20", "20.00")]


def test_a_check_closed_with_no_gratuity_gets_none_later():
    c = client()
    party(c, guests=4)
    assert send(c, payload("shut", "close", 10))["refused"] == []
    rules = default_rules().as_json()
    rules["charges"] = [{**c, "min_party": 2} for c in rules["charges"]]
    c.app.state.pricing = PricingRules.from_json(rules)
    assert gratuity(c) == []


def test_a_gratuity_taken_off_before_closing_stays_off():
    c = client()
    party(c)
    off = payload("off", "remove_charge", 5, charge_id="auto_gratuity", approval=_adjust(c))
    assert send(c, off)["refused"] == []
    assert send(c, payload("shut", "close", 10))["refused"] == []
    assert gratuity(c) == []


def _adjust(c) -> str:
    return c.post("/approvals", json={"device": "t1", "pin": "9999", "order_id": "o1"}).json()["approval"]
