"""An amount of money is dollars and cents, and nothing else gets into a check.

A screen may say `"Infinity"`, `"NaN"`, a thousandth of a cent, `true` or a number nobody ever paid. The hub
refuses each before it is written (the log is never edited afterwards), and reading a log that holds one
anyway never fails: what cannot be read is nothing. The menu's editor and the location's list of charges read
their amounts the same way. A stamp that is no stamp is refused as one (422), not as a fault of the hub.
"""

from __future__ import annotations

from decimal import Decimal

import pytest

from pos.menu import defs as d
from pos.menu.admin import ChangeError, decode
from pos.money import cents, money, read
from pos.orders.adjustments import ChargeRule, DiscountRule, default_rules
from pos.orders.check import check_for
from pos.orders.voids import void_rows
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, replay
from pos.tax import massachusetts

from ..conftest import T0, make_op
from .test_adjustments import approval, client, payload, tea_and_duck

NO_MONEY = ["Infinity", "-Infinity", "NaN", "sNaN", "1e400", "0.001", "12.345", "1e12", True, None, [5], {}, "", "abc"]
"""What is no amount of money, however a screen writes it."""


# --- the one way an amount is read ----------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("said", "amount"),
    [("10", "10.00"), ("10.5", "10.50"), (" 7.25 ", "7.25"), (3, "3.00"), (0.1, "0.10"), (Decimal("4.20"), "4.20")],
)
def test_an_amount_is_dollars_and_cents(said, amount):
    assert str(money(said)) == amount


@pytest.mark.parametrize("said", [*NO_MONEY, "-1", float("inf"), float("nan")])
def test_what_is_no_amount_is_none(said):
    assert money(said) is None


def test_an_amount_below_zero_is_read_only_where_it_may_be():
    assert money("-1.50", signed=True) == Decimal("-1.50") and money("-0.001", signed=True) is None
    assert money("250", most=Decimal(100)) is None and money("-250", signed=True, most=Decimal(100)) is None


def test_half_a_cent_rounds_up():
    assert (cents(Decimal("0.125")), cents(Decimal("0.135")), cents(Decimal("2.5") / 100)) == (
        Decimal("0.13"),
        Decimal("0.14"),
        Decimal("0.03"),
    )


@pytest.mark.parametrize("held", ["Infinity", "NaN", "abc", None, [1], True])
def test_reading_what_a_log_holds_never_fails(held):
    assert read(held) == Decimal(0)
    assert read("12.5") == Decimal("12.5") and read(3) == Decimal(3)


# --- what a screen sends ----------------------------------------------------------------------------------------


@pytest.mark.parametrize("amount", NO_MONEY)
def test_a_payment_of_no_amount_is_refused(amount):
    c = client()
    tea_and_duck(c)
    pay = payload("p", "pay", 10, payment_id="P1", method="cash", amount=amount)
    answer = c.post("/orders/o1/ops", json=[pay])
    assert answer.status_code == 202, answer.text
    assert [(r["error"], r["problems"][0]["code"]) for r in answer.json()["refused"]] == [
        ("invalid_payment", "bad_value")
    ]
    check = c.get("/orders/o1/check")
    assert check.status_code == 200 and check.json()["paid"] == "0.00"


@pytest.mark.parametrize("tendered", ["Infinity", "NaN", "0.001", True, "1e12"])
def test_what_was_tendered_is_an_amount_too(tendered):
    c = client()
    tea_and_duck(c)
    pay = payload("p", "pay", 10, payment_id="P1", method="cash", amount="5.00", tendered=tendered)
    refused = c.post("/orders/o1/ops", json=[pay]).json()["refused"]
    assert [(r["error"], r["problems"][0]["code"]) for r in refused] == [("invalid_payment", "bad_value")]
    assert c.get("/orders/o1/check").json()["paid"] == "0.00"


@pytest.mark.parametrize("kind", ["amount", "percent"])
@pytest.mark.parametrize("value", ["Infinity", "NaN", "0.001", True, "1e12", None])
def test_a_discount_of_no_amount_is_refused(kind, value):
    c = client()
    tea_and_duck(c)
    off = payload(
        "d", "discount", 10, discount_id="D1", reason="service_recovery", kind=kind, value=value, approval=approval(c)
    )
    answer = c.post("/orders/o1/ops", json=[off])
    assert answer.status_code == 202, answer.text
    refused = answer.json()["refused"]
    assert [(r["error"], r["problems"][0]["code"]) for r in refused] == [("invalid_adjustment", "bad_value")]
    assert c.get("/orders/o1/check").json()["discount_total"] == "0.00"


def test_the_rules_refuse_what_is_no_amount_whoever_asks():
    codes = lambda data: [p["code"] for p in default_rules().problems("discount", data, approved=True)]  # noqa: E731
    for value in NO_MONEY:
        assert codes({"reason": "service_recovery", "kind": "amount", "value": value}) == ["bad_value"], value
        assert codes({"reason": "loyalty", "kind": "percent", "value": value}) == ["bad_value"], value
    assert codes({"reason": "loyalty", "kind": "percent", "value": "12.5"}) == []


def test_a_discount_refused_for_a_third_decimal_is_told_about_the_decimals():
    """33.3333% was refused with "a percentage between 0 and 100 is needed", and 2.005 dollars with "an
    amount above zero is needed": both already are (the shift test of 2026-12-25). The words say what a
    value has to be, all of it."""
    said = lambda data: [p["message"] for p in default_rules().problems("discount", data, approved=True)]  # noqa: E731
    percent = "a percentage above 0 and up to 100, with at most two decimals, is needed"
    amount = "an amount above zero, in dollars and cents, is needed"
    for value in ("33.3333", "0", "100.01", "abc", None):
        assert said({"reason": "loyalty", "kind": "percent", "value": value}) == [percent], value
    for value in ("2.005", "0", "-1", "abc", None):
        assert said({"reason": "service_recovery", "kind": "amount", "value": value}) == [amount], value
    assert said({"reason": "loyalty", "kind": "percent", "value": "12.34"}) == []
    assert said({"reason": "loyalty", "kind": "percent", "value": "33.33"}) == ["Loyalty reward is at most 20%"]
    assert said({"reason": "service_recovery", "kind": "amount", "value": "2.01"}) == []


def test_a_stamp_that_is_none_is_refused_as_one():
    c = client()
    for stamp in ("soon-0-t1", "1-x-t1", "-t1", "12-t1", "1.5-0-t1", "nan-0-t1"):
        op = {**payload("a", "create", 0, table="12"), "hlc": stamp}
        answer = c.post("/orders/o1/ops", json=[op])
        assert answer.status_code == 422, (stamp, answer.text)
        assert answer.json()["detail"] == {"error": "bad_stamp", "op_id": "a"}, stamp
    assert c.get("/orders/o1").status_code == 404  # nothing was written


# --- what a log holds already -------------------------------------------------------------------------------------


def held(op_kind: str, at: int, **data) -> Op:
    """An operation an old log holds, whose data has a `kind` of its own."""
    return Op(f"held-{at}", "o1", HLC(T0 + at, 0, "a"), "a", op_kind, data)


def test_a_check_adds_up_whatever_the_log_holds():
    tea = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
    state = replay(
        [
            make_op("create", at=0, table="12"),
            make_op("add_line", at=1, line_id="L1", item="Tea", qty=2, priced=tea),
            make_op("add_line", at=2, line_id="L2", item="Odd", qty=1, priced={**tea, "unit_price": "Infinity"}),
            make_op("add_line", at=3, line_id="L3", item="Odder", qty=1, priced={**tea, "unit_price": "what"}),
            held("discount", 4, discount_id="D1", reason="comp", kind="amount", value="NaN"),
            held("discount", 5, discount_id="D2", reason="comp", kind="percent", value="Infinity"),
            held("charge", 6, charge_id="C1", code="x", name="X", kind="amount", value="Infinity"),
            make_op("pay", at=7, payment_id="P1", method="cash", amount="Infinity"),
            make_op("pay", at=8, payment_id="P2", method="cash", amount="NaN", tendered="sNaN"),
            make_op("pay", at=9, payment_id="P3", method="cash", amount="5.00"),
        ]
    )
    check = check_for(state, massachusetts())
    assert (check["subtotal"], check["paid"]) == ("20.00", "5.00")
    assert Decimal(check["total"]).is_finite() and Decimal(check["due"]).is_finite()


def test_a_line_and_its_void_round_half_a_cent_up():
    odd = {"unit_price": "0.125", "tax_class": "prepared_food", "name": "Odd"}
    ops = [
        make_op("create", at=0, table="12"),
        make_op("add_line", at=1, line_id="L1", item="Odd", qty=1, priced=odd),
        make_op("add_line", at=2, line_id="L2", item="Odd", qty=1, priced=odd),
        make_op("fire", at=3, course="*"),
    ]
    assert check_for(replay(ops), massachusetts())["subtotal"] == "0.26"
    gone = [*ops, make_op("void_line", at=4, line_id="L1", reason="rung-in-wrong", reason_name="Rung in wrong")]
    assert [row["amount"] for row in void_rows(replay(gone))] == ["0.13"]


# --- the menu's editor and the location's charges ------------------------------------------------------------------


VARIANT = {"id": "TEA:pot", "item": "TEA", "code": "pot", "names": {"en": "Pot"}}


@pytest.mark.parametrize("price", ["Infinity", "NaN", "9.999", True, "1e12", [], "-1.00"])
def test_the_menu_takes_no_price_that_is_no_amount(price):
    with pytest.raises(ChangeError):
        decode(d.Variant, {**VARIANT, "base_price": price})


def test_the_menu_reads_its_prices_and_its_measures():
    pot = decode(d.Variant, {**VARIANT, "base_price": "2.50", "recipe_scale": "0.375"})
    assert (pot.base_price, pot.recipe_scale) == (Decimal("2.50"), Decimal("0.375"))
    option = {"id": "rice:none", "group": "rice", "code": "none", "names": {"en": "No rice"}}
    assert decode(d.Option, {**option, "price": "-1.00"}).price == Decimal("-1.00")  # a choice may take money off
    with pytest.raises(ChangeError):
        decode(d.Option, {**option, "price": "-0.005"})
    for measure in ("Infinity", "NaN", True, "1e30"):
        with pytest.raises(ChangeError):
            decode(d.Variant, {**VARIANT, "base_price": "2.50", "recipe_scale": measure})


@pytest.mark.parametrize("value", ["Infinity", "NaN", True, "abc", "0.001"])
def test_a_location_s_charges_and_caps_are_amounts(value):
    with pytest.raises(ValueError, match="valet"):
        ChargeRule.from_json({"code": "valet", "kind": "amount", "value": value})
    with pytest.raises(ValueError, match="thanks"):
        DiscountRule.from_json({"code": "thanks", "name": "Thanks", "max_amount": value})
