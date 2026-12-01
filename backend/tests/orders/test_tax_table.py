"""What a check tells a screen so its own estimate taxes the way the hub does (docs/architecture.html, section
9; apps/pos_app/lib/local_order.dart): which rates tax which class of dish here, how the cents are rounded,
the class each charge is taxed as, and which classes a guest's points take nothing off."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

from pos.orders.check import check_for, day_of
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, replay
from pos.tax import TaxProfile, massachusetts

from ..conftest import T0

TEA = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
BEER = {"unit_price": "8.00", "tax_class": "alcohol", "name": "Beer"}

BAR_TOWN = {
    "location": "Bar Town",
    "rounding": "line",
    "components": [
        {"code": "state", "name": "State sales tax", "jurisdiction": "State", "rate_pct": "6.875"},
        {"code": "liquor", "name": "Liquor tax", "jurisdiction": "State", "rate_pct": "2.5"},
        {"code": "old", "name": "A tax that ended", "jurisdiction": "Town", "rate_pct": "1", "ends": "2020-01-01"},
    ],
    "groups": [
        {"code": "food", "components": ["state", "old"]},
        {"code": "drink", "components": ["state", "liquor"]},
    ],
    "rules": [
        {"tax_class": "default", "group": "food"},
        {"tax_class": "alcohol", "group": "drink"},
        {"tax_class": "alcohol", "group": "food", "order_type": "takeout"},
        {"tax_class": "gratuity", "group": None, "reason": "paid over to staff"},
    ],
}


def op(does: str, at: int, **data) -> Op:
    return Op(op_id=f"op-{at}", order_id="o1", hlc=HLC(T0 + at, 0, "t1"), device="t1", kind=does, data=data)


def state(*ops):
    return replay([op("create", 0, table="12", order_type="dine_in"), *ops])


def test_the_table_says_which_rates_tax_which_class_for_this_kind_of_order_today():
    taxes = TaxProfile.from_json(BAR_TOWN)
    table = taxes.table("dine_in", date(2026, 11, 30))
    assert table == {
        "rounding": "line",
        "rates": [
            {"component": "state", "name": "State sales tax", "jurisdiction": "State", "rate_pct": "6.875"},
            {"component": "liquor", "name": "Liquor tax", "jurisdiction": "State", "rate_pct": "2.5"},
        ],
        # a class with no rule of its own is taxed as `default`; one that is exempt names no rate
        "classes": {"default": ["state"], "alcohol": ["state", "liquor"], "gratuity": []},
    }
    # the rule for the kind of order wins over the one for every kind
    assert taxes.table("takeout", date(2026, 11, 30))["classes"]["alcohol"] == ["state"]
    # and a rate counts on the days it is in force
    assert [r["component"] for r in taxes.table("dine_in", date(2019, 6, 1))["rates"]] == ["state", "liquor", "old"]


def test_a_profile_with_no_default_taxes_only_the_classes_it_names():
    taxes = TaxProfile.from_json({**BAR_TOWN, "rules": BAR_TOWN["rules"][1:2]})
    assert taxes.table("dine_in", date(2026, 11, 30))["classes"] == {"alcohol": ["state", "liquor"]}


def test_a_check_carries_the_table_and_what_each_row_is_taxed_as():
    taxes = TaxProfile.from_json(BAR_TOWN)
    held = state(
        op("add_line", 1, line_id="L1", item="Tea", qty=1, priced=TEA),
        op("add_line", 2, line_id="L2", item="Beer", qty=1, priced=BEER),
        op("charge", 3, charge_id="c1", name="Corkage", kind="amount", value="5.00", tax_class="alcohol"),
        op("charge", 4, charge_id="c2", name="Tip", kind="amount", value="3.00", tax_class="gratuity"),
        op("set_field", 5, phone="781 555 0101"),
        op(
            "discount",
            6,
            discount_id="d1",
            reason="points",
            kind="amount",
            value="4.00",
            points=80,
            worth="5",
            guest="7815550101",
            not_on=["alcohol"],
        ),
    )
    check = check_for(held, taxes)
    assert check["tax_table"] == taxes.table("dine_in", day_of(held))
    assert [(c["charge_id"], c["tax_class"], c["taxed"]) for c in check["charges"]] == [
        ("c1", "alcohol", True),
        ("c2", "gratuity", False),
    ]
    assert [(d["reason"], d["not_on"]) for d in check["discounts"]] == [("points", ["alcohol"])]
    # the points came off the tea alone: 6.00 of tea, 8.00 of beer and 5.00 of corkage are taxed
    assert check["tax"] == str(Decimal("0.41") + Decimal("0.55") + Decimal("0.34") + Decimal("0.20") + Decimal("0.13"))


def test_a_discount_that_is_off_nothing_in_particular_says_nothing_of_classes():
    held = state(
        op("add_line", 1, line_id="L1", item="Tea", qty=1, priced=TEA),
        op("discount", 2, discount_id="d1", reason="loyalty", kind="percent", value="10"),
    )
    assert "not_on" not in check_for(held, massachusetts())["discounts"][0]
