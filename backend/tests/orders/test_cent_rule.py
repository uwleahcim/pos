"""How an amount that falls between two cents is rounded (docs/rounding.md).

Seven rules (`pos.money.ROUNDINGS`), one of which the location picks (`cent_rounding`). A check rounds by
the rule the location had when the order began, which the hub writes into the order's `create`
(`pos.orders.cent_rule`): so a manager who changes the rule moves no check that is open and no day that is
closed, and an order from before there was a choice rounds as every check did then.
"""

from __future__ import annotations

from dataclasses import replace
from decimal import Decimal

import pytest

from pos.guest_display import tips_of
from pos.money import ROUNDINGS, STANDARD, cents, clean_cent_rounding, rule_of
from pos.online.place import DEVICE, ops_for
from pos.orders.cent_rule import rule_on, rule_ops
from pos.orders.check import check_for
from pos.orders.taken_off import taken_off_rows
from pos.orders.voids import void_rows
from pos.printing.bill import SAMPLE, bill_for
from pos.printing.layouts import clean_profile, render_paper_with_profile
from pos.printing.script import pages
from pos.printing.ticket import SCRIPT
from pos.settings import DEFAULTS
from pos.sync.hlc import HLC, Clock
from pos.sync.oplog import Op, OpStore, replay
from pos.tax import TaxProfile, massachusetts

from ..conftest import T0, make_op, seed
from ..online.hub import NOW as ONLINE_NOW
from ..online.hub import Hub as OnlineHub
from ..online.orders import order as online_order
from ..online.orders import row as online_row
from ..online.test_place import MINUTES, TAXES, menu
from .test_counter import client, manager, payload, takeout

UP, DOWN, AWAY, TOWARD, EVEN, CEILING, FLOOR = ROUNDINGS
"""The seven, in the order the hub lists them."""
NEAREST = (UP, DOWN, AWAY, TOWARD, EVEN)

HALVES = {
    # an amount exactly half way between two cents, above zero and below it, and what each rule makes of it
    #          2.345    2.355    -2.345    -2.355
    UP: ("2.35", "2.36", "-2.34", "-2.35"),
    DOWN: ("2.34", "2.35", "-2.35", "-2.36"),
    AWAY: ("2.35", "2.36", "-2.35", "-2.36"),
    TOWARD: ("2.34", "2.35", "-2.34", "-2.35"),
    EVEN: ("2.34", "2.36", "-2.34", "-2.36"),
    CEILING: ("2.35", "2.36", "-2.34", "-2.35"),
    FLOOR: ("2.34", "2.35", "-2.35", "-2.36"),
}


def by_hand(thousandths: int, rule: str) -> int:
    """So many thousandths of a dollar in cents by `rule`, worked out on whole numbers alone: what `cents`
    is held to, with nothing of the decimal module's own rounding in it."""
    down, rest = divmod(thousandths, 10)  # `down` is the cent below, whatever the sign
    if rest == 0 or rule == FLOOR:
        return down
    if rule == CEILING:
        return down + 1
    if rest != 5:
        return down + (rest > 5)
    return {
        UP: down + 1,
        DOWN: down,
        AWAY: down + (thousandths > 0),
        TOWARD: down + (thousandths < 0),
        EVEN: down + down % 2,
    }[rule]


# --- the seven rules ------------------------------------------------------------------------------------------


def test_the_rules_are_the_seven_and_the_standard_one_is_what_every_check_went_by():
    assert ROUNDINGS == (
        "half_up",
        "half_down",
        "half_away_from_zero",
        "half_toward_zero",
        "half_even",
        "ceiling",
        "floor",
    )
    assert STANDARD == "half_away_from_zero" and DEFAULTS["cent_rounding"] == {"rule": STANDARD}
    # with no rule named, an amount is rounded as it was before there were rules to name
    for said in ("0.125", "0.135", "0.025", "-0.125", "2.344", "2.346"):
        assert (
            cents(Decimal(said))
            == cents(Decimal(said), STANDARD)
            == Decimal(by_hand(int(Decimal(said) * 1000), AWAY)) / 100
        )


@pytest.mark.parametrize("rule", ROUNDINGS)
def test_each_rule_takes_half_a_cent_its_own_way(rule):
    amounts = ("2.345", "2.355", "-2.345", "-2.355")
    assert tuple(str(cents(Decimal(amount), rule)) for amount in amounts) == HALVES[rule]


@pytest.mark.parametrize("rule", ROUNDINGS)
def test_each_rule_is_held_to_the_same_sums_on_whole_numbers(rule):
    for thousandths in range(-3000, 3001):
        amount = Decimal(thousandths) / 1000
        assert cents(amount, rule) == Decimal(by_hand(thousandths, rule)) / 100, (amount, rule)
    # and however fine the amount is written: a hair over the half, a hair under it
    assert cents(Decimal("0.6250000001"), rule) == Decimal("0.62" if rule == FLOOR else "0.63")
    assert cents(Decimal("0.6249999999"), rule) == Decimal("0.63" if rule == CEILING else "0.62")


def test_off_the_half_the_five_half_rules_agree_and_the_other_two_never_look_for_the_nearest():
    for amount, nearest, up, down in (("2.341", "2.34", "2.35", "2.34"), ("-2.349", "-2.35", "-2.34", "-2.35")):
        assert {str(cents(Decimal(amount), rule)) for rule in NEAREST} == {nearest}
        assert (str(cents(Decimal(amount), CEILING)), str(cents(Decimal(amount), FLOOR))) == (up, down)


def test_above_zero_half_up_is_half_away_from_zero_and_they_part_below_it():
    for thousandths in range(0, 2001):
        amount = Decimal(thousandths) / 1000
        assert cents(amount, UP) == cents(amount, AWAY) and cents(amount, DOWN) == cents(amount, TOWARD)
    assert (cents(Decimal("-0.125"), UP), cents(Decimal("-0.125"), AWAY)) == (Decimal("-0.12"), Decimal("-0.13"))
    assert (cents(Decimal("-0.125"), DOWN), cents(Decimal("-0.125"), TOWARD)) == (Decimal("-0.13"), Decimal("-0.12"))


@pytest.mark.parametrize("rule", ROUNDINGS)
def test_no_rule_moves_an_amount_that_is_whole_cents_already(rule):
    for amount in ("0", "0.01", "17.95", "-3.20", "1000000.00"):
        assert cents(Decimal(amount), rule) == Decimal(amount)


@pytest.mark.parametrize("said", [None, "", "bankers", "HALF_UP", "half up", 5, True, ["floor"], {"rule": "floor"}])
def test_a_word_that_names_no_rule_is_the_standard_one(said):
    assert rule_of(said) == STANDARD == rule_on({"cent_rule": said})
    if isinstance(said, str):  # and rounding by it never fails either
        assert cents(Decimal("0.125"), said) == Decimal("0.13")


def test_the_setting_takes_one_of_the_seven_and_nothing_else():
    assert clean_cent_rounding({}) == {"rule": STANDARD} == clean_cent_rounding({"rule": None})
    for rule in ROUNDINGS:
        assert clean_cent_rounding({"rule": rule, "rules": ["made", "up"], "standard": "floor"}) == {"rule": rule}
    for said in ("bankers", "", "Half_Up", " floor", 3, True, ["floor"]):
        with pytest.raises(ValueError, match="rule must be one of half_up, half_down"):
            clean_cent_rounding({"rule": said})


# --- a check rounds by the rule it was opened under ----------------------------------------------------------------


def adjusted(op_kind: str, at: int, **data) -> Op:
    """A discount or a charge put on the check `at` milliseconds in (its `kind` is the adjustment's own)."""
    return Op(f"a-{at}", "o1", HLC(T0 + at, 0, "a"), "a", op_kind, data)


def one_dish(price: str, rule: str | None, *more, tax_class: str = "prepared_food", **fields):
    """A table's check of one dish at `price`, opened under `rule` (none: before there was a choice)."""
    said = {"table": "12", **fields, **({"cent_rule": rule} if rule is not None else {})}
    dish = {"unit_price": price, "tax_class": tax_class, "name": "Dish"}
    return replay(
        [
            make_op("create", at=0, **said),
            make_op("add_line", at=1, line_id="L1", item="Dish", qty=1, priced=dish),
            *more,
        ]
    )


TEA = {
    # 10.00 at Massachusetts' 6.25% and Winchester's 0.75%: 0.625 and 0.075, both half way
    UP: ("0.63", "0.08", "10.71"),
    DOWN: ("0.62", "0.07", "10.69"),
    AWAY: ("0.63", "0.08", "10.71"),
    TOWARD: ("0.62", "0.07", "10.69"),
    EVEN: ("0.62", "0.08", "10.70"),
    CEILING: ("0.63", "0.08", "10.71"),
    FLOOR: ("0.62", "0.07", "10.69"),
}


@pytest.mark.parametrize("rule", ROUNDINGS)
def test_the_sales_tax_is_rounded_by_the_checks_rule(rule):
    check = check_for(one_dish("10.00", rule), massachusetts())
    assert (*(line["amount"] for line in check["tax_lines"]), check["total"]) == TEA[rule]
    assert check["cent_rule"] == rule and check["tax"] == str(Decimal(TEA[rule][0]) + Decimal(TEA[rule][1]))
    # and off the half: 3.33 is taxed 0.208125 and 0.024975
    odd = check_for(one_dish("3.33", rule), massachusetts())
    taxes = {CEILING: ("0.21", "0.03", "3.57"), FLOOR: ("0.20", "0.02", "3.55")}.get(rule, ("0.21", "0.02", "3.56"))
    assert (*(line["amount"] for line in odd["tax_lines"]), odd["total"]) == taxes


@pytest.mark.parametrize("rule", ROUNDINGS)
def test_tax_rounded_dish_by_dish_is_rounded_by_the_checks_rule_too(rule):
    by_line = TaxProfile.from_json(
        {
            "location": "Elsewhere",
            "rounding": "line",
            "components": [{"code": "meals", "name": "Meals tax", "jurisdiction": "Elsewhere", "rate_pct": "6.25"}],
            "groups": [{"code": "meals", "components": ["meals"]}],
            "rules": [{"tax_class": "default", "group": "meals"}],
        }
    )
    tea = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
    second = make_op("add_line", at=2, line_id="L2", item="Tea", qty=1, priced=tea)
    check = check_for(one_dish("10.00", rule, second), by_line)
    # each pot's 0.625 by itself, then added: 1.26 where a half goes up, 1.24 where it goes down
    assert check["tax"] == {UP: "1.26", AWAY: "1.26", CEILING: "1.26"}.get(rule, "1.24")


OFF = {
    # 15% off 4.90 is 0.735, and off 4.30 it is 0.645
    UP: ("0.74", "0.65"),
    DOWN: ("0.73", "0.64"),
    AWAY: ("0.74", "0.65"),
    TOWARD: ("0.73", "0.64"),
    EVEN: ("0.74", "0.64"),
    CEILING: ("0.74", "0.65"),
    FLOOR: ("0.73", "0.64"),
}


@pytest.mark.parametrize("rule", ROUNDINGS)
@pytest.mark.parametrize("on_the_dish", [False, True])
def test_a_percentage_off_is_rounded_by_the_checks_rule(rule, on_the_dish):
    off = adjusted(
        "discount",
        2,
        discount_id="D1",
        reason="regular",
        kind="percent",
        value="15",
        line_id="L1" if on_the_dish else None,
        applied_by="Amy",
    )
    # (a gift card is not taxed here, so the total is the dish less what came off)
    took = tuple(
        check_for(one_dish(price, rule, off, tax_class="gift_card"), massachusetts()) for price in ("4.90", "4.30")
    )
    assert tuple(check["discount_total"] for check in took) == OFF[rule]
    assert tuple(check["total"] for check in took) == tuple(
        str(Decimal(price) - Decimal(amount)) for price, amount in zip(("4.90", "4.30"), OFF[rule], strict=True)
    )


@pytest.mark.parametrize("rule", ROUNDINGS)
def test_a_percentage_charged_and_the_tips_suggested_are_rounded_by_the_checks_rule(rule):
    # 18% of 12.25 is 2.205
    comes_to = "2.21" if rule in (UP, AWAY, CEILING) else "2.20"
    service = adjusted(
        "charge", 2, charge_id="C1", code="service", name="Service", kind="percent", value="18", tax_class="gratuity"
    )
    charged = check_for(one_dish("12.25", rule, service, tax_class="gift_card"), massachusetts())
    assert (charged["charge_total"], charged["total"]) == (comes_to, str(Decimal("12.25") + Decimal(comes_to)))

    check = check_for(one_dish("12.25", rule, tax_class="gift_card"), massachusetts())
    shown = tips_of(check, {"tips": True, "tip_percents": [18], "tip_base": "before_tax"})
    assert shown is not None and shown["rows"] == [{"percent": 18, "amount": comes_to}] and shown["of"] == "12.25"

    # and the bill says what the screen turned to the guest says, by the same rule
    bill = bill_for(check, {"table": "12"})
    assert bill.cent_rule == rule
    guide = {"id": "tips", "kind": "tip_guide", "percents": [18], "tip_base": "before_tax", "tip_line": False}
    profile = clean_profile({"id": "bill-tips", "name": "Tips", "doc_type": "bill", "elements": [guide]}, set())
    (page,) = pages(render_paper_with_profile(bill, profile, dialect=SCRIPT))
    assert [step["text"] for step in page if step["k"] == "line"] == ["Suggested tip", f"18%: ${comes_to}"]
    # a paper with no check behind it (the layout editor's sample) rounds the standard way
    sample = replace(SAMPLE, subtotal="12.25", total="12.25")
    (page,) = pages(render_paper_with_profile(sample, profile, dialect=SCRIPT))
    assert [step["text"] for step in page if step["k"] == "line"][-1] == "18%: $2.21"


def test_a_discount_is_shared_out_over_the_dishes_to_the_nearest_cent_whatever_the_rule():
    """Sharing an amount out is no rounding of it: by a rule that only goes up, every dish's part would lean
    up and the largest dish would give a cent back for each of the others."""
    dish = {"unit_price": "1.00", "tax_class": "prepared_food", "name": "Dish"}
    more = [make_op("add_line", at=2 + n, line_id=f"L{n}", item="Dish", qty=1, priced=dish) for n in range(2, 8)]
    off = adjusted("discount", 20, discount_id="D1", reason="regular", kind="amount", value="1.00", applied_by="Amy")
    for rule in ROUNDINGS:
        check = check_for(one_dish("1.00", rule, *more, off), massachusetts())
        # seven dishes of a dollar, a dollar off: 0.14 off each, and the two cents over off the last by name
        assert sorted(line["net"] for line in check["lines"]) == ["0.84", *["0.86"] * 6], rule
        assert (check["discount_total"], check["subtotal"]) == ("1.00", "7.00")


def test_a_price_finer_than_a_cent_comes_to_the_same_on_the_check_and_in_the_reports():
    """The hub prices every dish to the cent, so this is a log that holds something else: it is read the
    one way everywhere, by the rule of its check."""
    for rule, comes_to in ((FLOOR, "0.12"), (CEILING, "0.13"), (EVEN, "0.12"), (None, "0.13")):
        sent = make_op("fire", at=2, course="*")
        state = one_dish("0.125", rule, sent)
        assert check_for(state, massachusetts())["lines"][0]["total"] == comes_to
        gone = make_op("void_line", at=3, line_id="L1", reason="rung-in-wrong", reason_name="Rung in wrong")
        assert [row["amount"] for row in void_rows(one_dish("0.125", rule, sent, gone))] == [comes_to]
        off = make_op("void_line", at=3, line_id="L1")
        assert [row["amount"] for row in taken_off_rows(one_dish("0.125", rule, off))] == [comes_to]


def test_an_order_from_before_there_was_a_choice_rounds_as_every_check_did():
    old = check_for(one_dish("10.00", None), massachusetts())
    assert (old["cent_rule"], old["tax"], old["total"]) == (STANDARD, "0.71", "10.71")
    # and so does one whose rule nobody can read: reading a check never fails
    for said in ("bankers", 7, ["floor"], ""):
        odd = replay([make_op("create", at=0, table="12", cent_rule=said)])
        assert check_for(odd, massachusetts())["cent_rule"] == STANDARD


# --- the hub's word, written once ----------------------------------------------------------------------------------


def rounding(c, rule: str) -> dict:
    """A manager picks the rule."""
    saved = c.put("/settings/cent_rounding", json={"rule": rule}, headers=manager(c))
    assert saved.status_code == 200, saved.text
    return saved.json()


def check(c, order_id: str = "o1") -> dict:
    return c.get(f"/orders/{order_id}/check").json()


def carried(c, order_id: str = "o1"):
    return c.get(f"/orders/{order_id}").json()["fields"].get("cent_rule")


def test_the_rule_starts_as_the_standard_one_and_a_manager_picks_another():
    c = client()
    kept = {"rule": STANDARD, "rules": list(ROUNDINGS), "standard": STANDARD}
    assert c.get("/settings/cent_rounding").json() == kept
    assert c.put("/settings/cent_rounding", json={"rule": FLOOR}).status_code == 401  # nobody's word but a manager's
    assert c.get("/settings/cent_rounding").json() == kept
    for rule in ROUNDINGS:
        assert rounding(c, rule) == {**kept, "rule": rule} == c.get("/settings/cent_rounding").json()
    refused = c.put("/settings/cent_rounding", json={"rule": "bankers"}, headers=manager(c))
    assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_value"
    assert "half_even" in refused.json()["detail"]["message"]
    assert c.get("/settings/cent_rounding").json()["rule"] == ROUNDINGS[-1]  # as it was


def test_a_new_order_rounds_by_the_rule_and_an_open_check_keeps_the_one_it_was_opened_under():
    c = client()
    takeout(c, "o1", 0)  # a pot of tea, 10.00
    assert (carried(c), check(c)["cent_rule"], check(c)["total"]) == (STANDARD, STANDARD, "10.71")
    rounding(c, DOWN)
    assert (carried(c), check(c)["cent_rule"], check(c)["total"]) == (STANDARD, STANDARD, "10.71")
    takeout(c, "o2", 10)
    assert (carried(c, "o2"), check(c, "o2")["cent_rule"], check(c, "o2")["total"]) == (DOWN, DOWN, "10.69")
    # the first is closed under its own rule, and stays as it was whatever the rule is afterwards
    paid = payload("o1-pay", "pay", 20, payment_id="P1", method="cash", amount="10.71")
    assert c.post("/orders/o1/ops", json=[paid, payload("o1-close", "close", 21)]).json()["refused"] == []
    rounding(c, EVEN)
    assert (check(c)["status"], check(c)["total"], check(c)["due"]) == ("closed", "10.71", "0.00")
    assert check(c, "o2")["total"] == "10.69"
    takeout(c, "o3", 30)
    assert (carried(c, "o3"), check(c, "o3")["total"]) == (EVEN, "10.70")
    # a table's order too, which the hub gives no number
    c.post("/orders/o4/ops", json=[payload("o4-a", "create", 40, "o4", table="5", guests=2, order_type="dine_in")])
    assert carried(c, "o4") == EVEN


def test_no_screen_says_which_rule_a_check_rounds_by():
    c = client()
    takeout(c, "o1", 0, cent_rule=FLOOR)  # a screen's own word for it is dropped
    assert (carried(c), check(c)["total"]) == (STANDARD, "10.71")
    # and nothing a screen sends afterwards changes it: a field set, the order begun a second time
    said = c.post("/orders/o1/ops", json=[payload("o1-c", "set_field", 5, cent_rule=FLOOR, note="Window seat")])
    assert said.json()["refused"] == []
    order = c.get("/orders/o1").json()
    assert (order["fields"]["cent_rule"], order["fields"]["note"]) == (STANDARD, "Window seat")
    rounding(c, FLOOR)
    again = payload("o1-again", "create", 9, order_type="takeout", channel="counter", cent_rule=FLOOR)
    assert c.post("/orders/o1/ops", json=[again]).json()["refused"] == []
    assert (carried(c), check(c)["total"]) == (STANDARD, "10.71")
    # two orders begun in one go each get the rule; begun twice in one go, an order gets it once
    both = [
        payload("o5-a", "create", 50, "o5", table="5", order_type="dine_in"),
        payload("o5-b", "create", 51, "o5", table="6", order_type="dine_in"),
    ]
    assert c.post("/orders/o5/ops", json=both).json()["refused"] == []
    written = [op.data.get("cent_rule") for op in c.app.state.store.since(0, 100) if op.order_id == "o5"]
    assert written == [FLOOR, None]


def test_an_order_that_began_before_there_was_a_choice_is_given_no_rule_afterwards():
    c = client()
    seed(c, payload("o1-a", "create", 0, order_type="takeout", channel="counter", customer_name="Linda"))
    rounding(c, FLOOR)
    tea = {"unit_price": "10.00", "tax_class": "prepared_food", "name": "Tea"}
    seed(c, payload("o1-b", "add_line", 1, line_id="L1", item="Tea", qty=1, priced=tea))
    again = payload("o1-again", "create", 5, order_type="takeout", channel="counter")
    noted = payload("o1-note", "set_field", 6, note="Extra napkins")
    assert c.post("/orders/o1/ops", json=[again, noted]).json()["refused"] == []
    assert carried(c) is None
    assert (check(c)["cent_rule"], check(c)["total"]) == (STANDARD, "10.71")


def test_the_rule_is_asked_for_only_when_an_order_begins():
    asked = []

    def setting():
        asked.append(1)
        return {"rule": CEILING}

    store = OpStore()
    noted = [make_op("set_field", at=1, note="Hello"), make_op("fire", at=2, course="*")]
    assert rule_ops(setting, store.state, noted) == noted and asked == []
    begun = rule_ops(
        setting, store.state, [make_op("create", at=0, table="1"), make_op("create", "o2", at=1, table="2")]
    )
    assert [op.data["cent_rule"] for op in begun] == [CEILING, CEILING] and asked == [1]
    # a setting nobody can read is the standard rule, written down like any other
    (odd,) = rule_ops(lambda: {"rule": "bankers"}, store.state, [make_op("create", "o3", table="3")])
    assert odd.data["cent_rule"] == STANDARD


def test_an_online_order_rounds_by_the_rule_and_still_comes_to_what_the_customer_was_charged():
    told = online_order(101, [online_row("Sweet & Sour Chicken", 2, choose=("Wonton Soup", "Brown Rice"))])

    def place(rule: str | None):
        clock = Clock(DEVICE, lambda: ONLINE_NOW)
        return ops_for(
            told,
            menu(),
            stamp=clock.now,
            check_of=lambda state: check_for(state, TAXES),
            minutes=MINUTES,
            now_ms=ONLINE_NOW,
            cent_rule=rule,
        )

    charged = f"{Decimal(str(told['total_price'])):.2f}"
    for rule in (None, *ROUNDINGS):
        placed = place(rule)
        state = replay(placed.ops, placed.order_id)
        assert state.fields.get("cent_rule") == rule
        reckoned = check_for(state, TAXES)
        # where the rule comes to a cent other than the website's, the cent is a row of its own
        assert (reckoned["cent_rule"], reckoned["total"]) == (rule or STANDARD, charged)
        assert abs(placed.difference) <= Decimal("0.02")
    assert place(None).difference == place(STANDARD).difference == 0


def test_an_online_order_the_hub_takes_in_is_opened_under_the_rule_the_location_has_then():
    hub = OnlineHub()
    dishes = [online_row("Sweet & Sour Chicken", 2, choose=("Wonton Soup", "Brown Rice"))]
    assert hub.accept(online_order(301, dishes))["placed"] == 1
    saved = hub.client.put("/settings/cent_rounding", json={"rule": FLOOR}, headers=hub.manager())
    assert (saved.status_code, saved.json()["rule"]) == (200, FLOOR)
    assert hub.accept(online_order(302, dishes))["placed"] == 1
    # the one that came before the rule was changed keeps the rule it was opened under
    assert (hub.order(301)["fields"]["cent_rule"], hub.check(301)["cent_rule"]) == (STANDARD, STANDARD)
    assert (hub.order(302)["fields"]["cent_rule"], hub.check(302)["cent_rule"]) == (FLOOR, FLOOR)
