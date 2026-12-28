"""A check is paid once (docs/voids.md, "A check that is paid already").

Amy takes $6.96 in cash for table A4 and closes it. Ben's screen shows A4 a moment longer as it was, and he
writes down the same money. Until 2026-12-28 the hub took both: the check read as paid twice, the day's money
counted $13.92 in the drawer where there was $6.96, and both screens said it was done (the shift test of
2026-12-25). Since every table's payment is written down as it closes, that is any table two people close.

The hub, its clock and the steps are those of tests/orders/test_closed_check_reopens.py.
"""

# ruff: noqa: F811 (every test takes the fixture `hub` by its name)
from __future__ import annotations

import pytest

from ..conftest import office
from ..printing.test_other_stations import ROLL
from .test_closed_check_reopens import (  # noqa: F401 (the fixtures)
    Hub,
    a4,
    clock,
    dish,
    hub,
    in_the_same_instant,
    step,
    store,
)

SEAT = {"by": "seat"}


def pays(who: str, at: int, amount: str, *, method: str = "cash", closes: bool = True, **said) -> list[dict]:
    """What a screen sends when a table paid: the payment, and the close with it."""
    name = who.lower()
    said = {"payment_id": f"P-{name}-{at}", "method": method, "amount": amount, **said}
    payment = step(f"pay-{name}-{at}", "pay", at, who, **said)
    return [payment, *([step(f"shut-{name}-{at}", "close", at + 1, who, nothing_due=True)] if closes else [])]


def taken_today(hub: Hub) -> dict:
    return hub.c.get("/reports/day", headers=office(hub.c)).json()["money"]


# --- the plain case ---------------------------------------------------------------------------------------


def test_the_money_for_one_table_is_written_down_once(hub: Hub):
    a4(hub)
    due = hub.check()["due"]
    assert hub.send(11, *pays("Amy", 10, due))["refused"] == []
    answer = hub.send(13, *pays("Ben", 12, due))
    assert answer["refused"] == [
        {
            "op_id": "pay-ben-12",
            "error": "invalid_payment",
            "problems": [
                {"code": "paid_already", "message": f"This check is paid already: ${due} in cash, taken by Amy."}
            ],
        }
    ]
    check = hub.check()
    assert (check["paid"], check["due"], len(check["payments"])) == (due, "0.00", 1)
    assert hub.order()["status"] == "closed"
    money = taken_today(hub)
    assert (money["taken_total"], money["over"]) == (due, "0.00")


@pytest.mark.parametrize("closes", [True, False])
def test_two_screens_that_take_the_money_in_the_same_instant_write_it_down_once(hub: Hub, monkeypatch, closes: bool):
    a4(hub)
    due = hub.check()["due"]
    first, second = pays("Amy", 10, due, method="elsewhere", closes=closes), pays("Ben", 10, due, closes=closes)
    answers = in_the_same_instant(hub, monkeypatch, first, second, 12)
    assert answers["first"]["refused"] == []
    (told,) = answers["second"]["refused"]
    assert told["op_id"] == "pay-ben-10"
    assert told["problems"][0]["message"] == f"This check is paid already: ${due} paid elsewhere, taken by Amy."
    assert (hub.check()["paid"], hub.order()["status"]) == (due, "closed" if closes else "open")


def test_a_check_paid_in_parts_takes_each_of_them(hub: Hub):
    a4(hub)
    assert hub.check()["due"] == "6.96"
    assert hub.send(11, *pays("Amy", 10, "5.00", closes=False))["refused"] == []
    assert hub.send(13, *pays("Ben", 12, "1.96"))["refused"] == []
    assert (hub.check()["paid"], hub.check()["due"], hub.order()["status"]) == ("6.96", "0.00", "closed")
    # a third finds it paid, and hears of the payment that covered it
    (told,) = hub.send(15, *pays("Amy", 14, "1.96"))["refused"]
    assert told["problems"][0]["message"] == "This check is paid already: $1.96 in cash, taken by Ben."


# --- one of the checks a table is split into --------------------------------------------------------------


def split_in_two(hub: Hub, how: str = "dish") -> list[str]:
    """Table A4 with a beer on check 1 and a roll on check 2 (or its total in two parts), and what each owes."""
    a4(hub)
    split = {"by": "even", "ways": 2} if how == "even" else {"by": how}
    ops = [dish("roll", "L2", 4, request=ROLL), step("split", "set_field", 5, split=split)]
    if how == "dish":
        ops.append(step("on-2", "set_line", 6, line_id="L2", checks=[2]))
    assert hub.send(6, *ops)["refused"] == []
    return [check["due"] for check in hub.check()["checks"]]


@pytest.mark.parametrize(("how", "called"), [("dish", "Check 2"), ("even", "Part 2")])
def test_one_check_of_a_table_is_paid_once_too(hub: Hub, how: str, called: str):
    """The table still owes for check 1, so the table's own rule lets a second payment for check 2 through."""
    first, second = split_in_two(hub, how)
    assert hub.send(11, *pays("Amy", 10, second, check=2, closes=False))["refused"] == []
    (told,) = hub.send(13, *pays("Ben", 12, second, check=2, closes=False))["refused"]
    assert told == {
        "op_id": "pay-ben-12",
        "error": "invalid_payment",
        "problems": [
            {"code": "paid_already", "message": f"{called} is paid already: ${second} in cash, taken by Amy."}
        ],
    }
    assert [check["due"] for check in hub.check()["checks"]] == [first, "0.00"]
    # the other one pays, and the table closes with it
    assert hub.send(15, *pays("Ben", 14, first, check=1))["refused"] == []
    assert (hub.check()["due"], hub.order()["status"]) == ("0.00", "closed")


def test_a_bags_check_is_called_by_its_bag(hub: Hub):
    opened = step("open", "create", 1, order_type="takeout", channel="counter", customer_name="Linda", split=SEAT)
    hub.send(3, opened, dish("beer", "L1", 2, seat=1), dish("roll", "L2", 3, seat=2, request=ROLL))
    due = hub.check()["checks"][1]["due"]
    assert hub.send(11, *pays("Amy", 10, due, check=2, closes=False))["refused"] == []
    (told,) = hub.send(13, *pays("Ben", 12, due, check=2, closes=False))["refused"]
    assert told["problems"][0]["message"] == f"Bag 2 is paid already: ${due} in cash, taken by Amy."


def test_a_check_paid_for_in_parts_is_told_of_the_payment_that_covered_it(hub: Hub):
    _, due = split_in_two(hub)
    assert hub.send(11, *pays("Amy", 10, "1.00", check=2, closes=False))["refused"] == []
    rest = f"{float(due) - 1:.2f}"
    assert hub.send(13, *pays("Ben", 12, rest, check=2, method="elsewhere", closes=False))["refused"] == []
    (told,) = hub.send(15, *pays("Amy", 14, rest, check=2, closes=False))["refused"]
    assert told["problems"][0]["message"] == f"Check 2 is paid already: ${rest} paid elsewhere, taken by Ben."


def test_money_written_down_for_the_table_makes_room_for_a_checks_own(hub: Hub):
    """Ben wrote down the money for the table and named no check, so it stands on check 1. Amy takes check 1's:
    both have been handed over, and the table owes them both."""
    first, second = split_in_two(hub)
    assert hub.send(11, *pays("Ben", 10, second, closes=False))["refused"] == []
    assert hub.check()["checks"][0]["due"] == "0.00"
    assert hub.send(13, *pays("Amy", 12, first, check=1))["refused"] == []
    assert (hub.check()["due"], hub.order()["status"]) == ("0.00", "closed")


def test_a_check_that_comes_to_nothing_takes_no_money(hub: Hub):
    split_in_two(hub)
    asked = {"device": "t1", "pin": "9999", "order_id": "o1", "purpose": "adjust"}
    pin = hub.c.post("/approvals", json=asked).json()["approval"]
    comp = step("comp", "discount", 8, "Mike", discount_id="D1", line_id="L2", reason="comp", kind="comp", approval=pin)
    assert hub.send(8, comp)["refused"] == []
    (told,) = hub.send(11, *pays("Amy", 10, "5.00", check=2, closes=False))["refused"]
    assert told["problems"] == [{"code": "nothing_owed", "message": "Nothing is owed on check 2."}]


def test_a_check_that_is_not_there_any_more_is_the_tables(hub: Hub):
    """Amy took the money for check 2 as somebody put the table back on one check: it counts for the table."""
    first, second = split_in_two(hub)
    assert hub.send(9, step("one", "set_field", 9, "Ben", split=None))["refused"] == []
    assert hub.send(11, *pays("Amy", 10, second, check=2, closes=False))["refused"] == []
    assert (hub.check()["paid"], hub.check()["due"]) == (second, first)


# --- what is still taken ----------------------------------------------------------------------------------


def test_money_taken_while_no_hub_answered_is_never_lost(hub: Hub):
    """Two people took it, each on their own screen: both amounts may be in the drawer."""
    a4(hub)
    due = hub.check()["due"]
    assert hub.send(11, *pays("Amy", 10, due))["refused"] == []
    assert hub.send(60, *pays("Ben", 12, due, offline=True))["refused"] == []
    check = hub.check()
    assert (check["paid"], check["due"], len(check["payments"])) == ("13.92", "0.00", 2)
    assert taken_today(hub)["over"] == due


def test_money_taken_as_a_dish_left_the_check_is_kept(hub: Hub):
    """Two beers, one gone to table B2 as Amy took the money for both: she has the money, and gives back what
    is over or takes the beer back."""
    a4(hub)
    hub.send(5, dish("beer-2", "L2", 4), step("send-2", "fire", 5, course="*"))
    for_both = hub.check()["due"]
    came = {"from": {"order_id": "o1", "line_id": "L2"}, "item": "Tsingtao", "qty": 1}
    b2 = step("b2", "create", 8, "Ben", "o2", table="B2", guests=2, order_type="dine_in")
    moved = step("moved", "add_line", 9, "Ben", "o2", line_id="M1", **came)
    assert hub.send(9, b2, moved)["refused"] == []
    assert hub.check()["due"] == "6.96"
    assert hub.send(11, *pays("Amy", 10, for_both))["refused"] == []
    assert (hub.check()["total"], hub.check()["paid"], hub.order()["status"]) == ("6.96", for_both, "closed")


def test_the_same_payment_sent_again_is_that_payment(hub: Hub):
    a4(hub)
    due = hub.check()["due"]
    paid, shut = pays("Amy", 10, due)
    assert hub.send(11, paid, shut)["refused"] == []
    again = {**paid, "op_id": "pay-amy-again"}
    assert hub.send(13, again)["refused"] == []
    assert (hub.check()["paid"], len(hub.check()["payments"])) == (due, 1)


def test_an_order_is_rung_in_paid_and_sent_in_one(hub: Hub):
    opened = step("open", "create", 1, order_type="takeout", channel="counter", customer_name="Linda")
    rung = dish("beer", "L1", 2)
    answer = hub.send(5, opened, rung, *pays("Amy", 3, "6.96", closes=False), step("send", "fire", 4, course="*"))
    assert answer["refused"] == [] and len(answer["print_jobs"]) == 1
    assert (hub.check()["paid"], hub.check()["due"]) == ("6.96", "0.00")


# --- nothing to pay ---------------------------------------------------------------------------------------


def test_a_check_a_manager_took_everything_off_takes_no_money(hub: Hub):
    a4(hub)
    asked = {"device": "t1", "pin": "9999", "order_id": "o1", "purpose": "adjust"}
    pin = hub.c.post("/approvals", json=asked).json()["approval"]
    comp = step("comp", "discount", 8, "Mike", discount_id="D1", reason="comp", kind="comp", approval=pin)
    assert hub.send(8, comp)["refused"] == []
    assert hub.check()["due"] == "0.00"
    (told,) = hub.send(11, *pays("Amy", 10, "6.96"))["refused"]
    assert told["problems"] == [{"code": "nothing_owed", "message": "Nothing is owed on this check."}]
    assert hub.check()["payments"] == [] and hub.order()["status"] == "closed"


def test_a_dish_with_no_price_yet_leaves_the_money_to_the_screen(hub: Hub):
    """The hub cannot say that nothing is owed for a dish it cannot price."""
    from pos.orders.adjustments import default_rules
    from pos.orders.paid_once import paid_ops
    from pos.sync.hlc import HLC
    from pos.sync.oplog import Op
    from pos.tax import massachusetts

    from ..conftest import T0

    a4(hub)

    def said(at: int, kind: str, **data) -> Op:
        return Op(f"op-{at}", "o1", HLC(T0 + at, 0, "amy"), "amy", kind, data)

    unpriced = said(5, "add_line", line_id="L9", item="Special", qty=1)
    first = said(6, "pay", payment_id="P1", method="cash", amount="6.96")
    more = said(7, "pay", payment_id="P2", method="cash", amount="9.00")
    kept, refused = paid_ops(massachusetts(), default_rules(), hub.store, [unpriced, first, more])
    assert refused == [] and kept == [unpriced, first, more]
