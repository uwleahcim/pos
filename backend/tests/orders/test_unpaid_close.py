"""A check with money owed closes only with a manager's PIN and a reason (docs/voids.md, "Closing a check
with money owed").

Until 2026-12-27 Close was one tap for anybody, whatever was owed: the check left the floor map and nobody
was told. The shift test showed how a table gets away with a dessert that way: Ben's dessert reaches the hub,
and Amy taps Close a moment later without having seen it. The owner chose what happens (2026-12-27): a
manager's PIN and a reason, or the check stays open. A to-go order that is handed over to be paid later
closes as it always did.

The hub, its clock and the steps are those of tests/orders/test_closed_check_reopens.py.
"""

# ruff: noqa: F811 (every test takes the fixture `hub` by its name)
from __future__ import annotations

from decimal import Decimal

import pytest

from pos.orders.adjustments import ChargeRule
from pos.orders.voids import STANDARD_UNPAID_REASONS, clean_voids

from ..conftest import managers_pin, server
from .test_closed_check_reopens import (  # noqa: F401 (the fixtures)
    Hands,
    Hub,
    a4,
    clock,
    dessert,
    dish,
    hub,
    in_the_same_instant,
    step,
    store,
)


def close(at: int = 11, by: str = "Amy", **data) -> dict:
    """The close as a screen sends it: with what a manager was asked for, or its word that nothing is due."""
    return step(f"close-{at}", "close", at, by, **(data or {"nothing_due": True}))


def pay(hub: Hub, at: int, amount: str) -> dict:
    return step(f"pay-{at}", "pay", at, payment_id=f"P{at}", method="cash", amount=amount)


# --- the plain case ---------------------------------------------------------------------------------------


def test_a_check_with_money_owed_stays_open_and_the_screen_is_told_what_is_owed(hub: Hub):
    a4(hub)
    due = hub.check()["due"]
    said = f"${Decimal(due):,} is still owed on this check. Take the payment, or close it with a manager's PIN."
    answer = hub.send(11, close())
    assert answer["accepted"] == []
    assert answer["refused"] == [
        {
            "op_id": "close-11",
            "error": "invalid_close",
            "problems": [
                {
                    "code": "needs_approval",
                    "message": said,
                }
            ],
        }
    ]
    assert hub.order()["status"] == "open" and "o1" in hub.on_the_floor()
    assert [op for op in hub.log() if op.kind == "close"] == []


def test_with_a_managers_pin_and_a_reason_it_closes_and_the_log_says_who_and_why(hub: Hub):
    a4(hub)
    due = hub.check()["due"]
    answer = hub.send(11, close(reason="left", **managers_pin(hub.c)))
    assert answer["refused"] == [] and answer["accepted"] == ["close-11"]
    assert hub.order()["status"] == "closed" and "o1" not in hub.on_the_floor()
    (closed,) = [op for op in hub.log() if op.kind == "close"]
    assert closed.data["owed"] == due
    assert (closed.data["reason"], closed.data["reason_name"]) == ("left", "Left without paying")
    assert closed.data["approved_by"]["name"] == "Mike" and "approval" not in closed.data


def test_the_history_and_the_days_report_say_who_and_why(hub: Hub):
    a4(hub)
    due = hub.check()["due"]
    hub.send(11, close(reason="left", **managers_pin(hub.c)))
    told = hub.history()[-1]
    assert (told["what"], told["by"], told["approved_by"]) == ("closed", "Amy", "Mike")
    assert (told["owed"], told["reason"]) == (due, "Left without paying")
    (row,) = hub.c.get("/reports/day", headers=hub.manager()).json()["unpaid"]
    assert (row["order_id"], row["due"]) == ("o1", due)
    assert row["closed_with"] == {"owed": due, "reason": "Left without paying", "by": "Amy", "approved_by": "Mike"}


def test_a_check_that_is_paid_closes_with_nothing_asked_and_says_nothing_of_it(hub: Hub):
    a4(hub)
    assert hub.send(10, pay(hub, 10, hub.check()["due"]))["refused"] == []
    assert hub.send(11, close())["refused"] == []
    (closed,) = [op for op in hub.log() if op.kind == "close"]
    assert closed.data.keys() & {"owed", "reason", "reason_name", "approved_by", "nothing_due"} == set()
    told = hub.history()[-1]
    assert told["what"] == "closed" and "owed" not in told


def test_a_payment_in_the_same_batch_counts(hub: Hub):
    a4(hub)
    due = hub.check()["due"]
    assert hub.send(12, pay(hub, 11, due), close(12))["refused"] == []
    assert hub.order()["status"] == "closed"


def test_a_check_paid_in_part_still_owes_the_rest(hub: Hub):
    a4(hub)
    answer = hub.send(12, pay(hub, 11, "1.00"), close(12))
    assert answer["accepted"] == ["pay-11"]
    assert [each["error"] for each in answer["refused"]] == ["invalid_close"]
    assert hub.order()["status"] == "open"


def test_a_check_with_nothing_on_it_closes(hub: Hub):
    hub.send(1, step("open", "create", 1, table="A4", order_type="dine_in"))
    assert hub.send(11, close())["refused"] == []
    assert hub.order()["status"] == "closed"


def test_a_check_that_is_closed_already_is_asked_nothing(hub: Hub):
    a4(hub)
    hub.send(11, close(reason="left", **managers_pin(hub.c)))
    assert hub.send(20, close(20, "Ben"))["refused"] == []
    assert hub.order()["status"] == "closed"


def test_a_screen_whose_app_was_not_rebuilt_yet_closes_as_it_did(hub: Hub):
    """It has no way to say that a table paid and nowhere to pick a reason: refused, no table could be closed
    there. The day's report lists the check with nobody's word on it."""
    a4(hub)
    assert hub.send(11, step("bare", "close", 11))["refused"] == []
    assert hub.order()["status"] == "closed"
    (row,) = hub.c.get("/reports/day", headers=hub.manager()).json()["unpaid"]
    assert row["order_id"] == "o1" and row["closed_with"] is None


# --- what is no word for it -------------------------------------------------------------------------------


def test_a_reason_that_is_not_on_the_list_and_none_at_all_are_refused(hub: Hub):
    a4(hub)
    for at, said in ((11, {}), (12, {"reason": "no-such"}), (13, {"reason": 7})):
        (refused,) = hub.send(at, close(at, **said, **managers_pin(hub.c)))["refused"]
        assert [each["code"] for each in refused["problems"]] == ["unknown_reason"]
    assert hub.order()["status"] == "open"


def test_a_servers_pin_and_an_approval_for_another_check_do_not_do(hub: Hub):
    a4(hub)
    body = {"device": "t1", "pin": "1111", "order_id": "o1", "purpose": "void"}
    assert hub.c.post("/approvals", json=body).status_code == 403
    words = [managers_pin(hub.c, "o2")["approval"], server(hub.c)["authorization"].split()[1], "nonsense"]
    for at, token in enumerate(words, start=11):
        (refused,) = hub.send(at, close(at, reason="left", approval=token))["refused"]
        assert [each["code"] for each in refused["problems"]] == ["needs_approval"]
    assert hub.order()["status"] == "open"


def test_what_a_screen_says_of_it_by_itself_is_not_kept(hub: Hub):
    """Nor on a check that owes nothing, where nobody was asked anything."""
    said = {"approved_by": {"staff_id": "s3", "name": "Mike"}, "owed": "0.00", "reason_name": "Fine", "reason": "left"}
    a4(hub)
    (refused,) = hub.send(11, close(**said))["refused"]
    assert [each["code"] for each in refused["problems"]] == ["needs_approval"]
    due = hub.check()["due"]
    hub.send(13, pay(hub, 12, due), close(13, **said))
    (closed,) = [op for op in hub.log() if op.kind == "close"]
    assert closed.data.keys() & {*said, "approval"} == set()


def test_a_location_that_lets_servers_void_still_asks_for_a_manager_here(hub: Hub):
    """The owner's word is about this one by itself: the switch "A manager approves each void" is not it."""
    a4(hub)
    hub.c.app.state.settings.put("voids", clean_voids({"approval": "none", "reasons": [{"name": "Wrong"}]}))
    assert [each["error"] for each in hub.send(11, close(reason="left"))["refused"]] == ["invalid_close"]


# --- two screens at once ----------------------------------------------------------------------------------


@pytest.mark.parametrize("first", ["the dish", "the close"])
def test_a_dessert_and_a_close_in_the_same_instant_never_leave_the_dessert_unpaid(hub: Hub, monkeypatch, first):
    """The table has paid for what it had. Whichever of the two the hub stores first, the check is on the
    floor afterwards with the dessert owed."""
    a4(hub)
    hub.send(10, pay(hub, 10, hub.check()["due"]))
    calls = [dessert(20), [close(21)]]
    if first == "the close":
        calls.reverse()
    in_the_same_instant(hub, monkeypatch, calls[0], calls[1], 21)
    assert hub.order()["status"] == "open" and "o1" in hub.on_the_floor()
    assert hub.check()["due"] != "0.00"


# --- the closes that are not this -------------------------------------------------------------------------


def test_a_to_go_order_handed_over_to_be_paid_later_closes_as_it_did(hub: Hub):
    opened = step("open", "create", 1, order_type="takeout", customer_name="Lee", channel="phone")
    hub.send(3, opened, dish("beer", "L1", 2), step("send", "fire", 3, course="*"))
    answer = hub.send(12, step("gone", "set_field", 11, stage="picked_up"), close(12))
    assert answer["refused"] == [] and hub.order()["status"] == "closed"
    (closed,) = [op for op in hub.log() if op.kind == "close"]
    assert "owed" not in closed.data


def test_a_to_go_order_still_here_is_asked_like_a_table(hub: Hub):
    opened = step("open", "create", 1, order_type="takeout", customer_name="Lee", channel="phone")
    hub.send(3, opened, dish("beer", "L1", 2), step("send", "fire", 3, course="*"))
    assert [each["error"] for each in hub.send(12, close(12))["refused"]] == ["invalid_close"]


def test_a_tables_check_that_says_it_was_picked_up_is_asked_all_the_same(hub: Hub):
    a4(hub)
    answer = hub.send(12, step("gone", "set_field", 11, stage="picked_up"), close(12))
    assert [each["error"] for each in answer["refused"]] == ["invalid_close"]


def test_a_check_emptied_into_another_closes_and_a_dish_left_on_it_keeps_it_open(hub: Hub):
    """Two tables put together: the check whose dishes went over closes, empty. A corkage put on that check
    by hand stays behind as it always did and is no reason to keep an empty check on the floor. A dish another
    screen rang in on it meanwhile is."""
    a4(hub)
    hub.c.app.state.pricing.charges["corkage"] = ChargeRule("corkage", "Corkage", "amount", Decimal("15.00"))
    assert hub.send(4, step("cork", "charge", 4, charge_id="C1", code="corkage"))["refused"] == []
    hub.send(5, step("open2", "create", 5, "Amy", "o2", table="A5", order_type="dine_in"))
    over = step(
        "over",
        "add_line",
        6,
        "Amy",
        "o2",
        line_id="M1",
        item="?",
        qty=1,
        **{"from": {"order_id": "o1", "line_id": "L1"}},
    )
    assert hub.send(6, over)["refused"] == []
    gone = step("gone", "move_line", 7, line_id="L1", to={"order_id": "o2", "line_id": "M1"})
    answer = hub.send(9, gone, step("into", "set_field", 8, merged_into="o2"), close(9))
    assert answer["refused"] == [] and hub.order()["status"] == "closed"


def test_a_dish_rung_in_on_the_check_that_was_merged_away_keeps_it_open(hub: Hub):
    a4(hub)
    hub.send(5, step("open2", "create", 5, "Amy", "o2", table="A5", order_type="dine_in"))
    over = step(
        "over",
        "add_line",
        6,
        "Amy",
        "o2",
        line_id="M1",
        item="?",
        qty=1,
        **{"from": {"order_id": "o1", "line_id": "L1"}},
    )
    hub.send(6, over)
    hub.send(7, *dessert(6))
    gone = step("gone", "move_line", 7, line_id="L1", to={"order_id": "o2", "line_id": "M1"})
    answer = hub.send(9, gone, step("into", "set_field", 8, merged_into="o2"), close(9))
    # (it was not emptied, so neither step of the merge is taken: test_moves_in_one_step.py)
    assert [each["problems"][0]["code"] for each in answer["refused"]] == ["dishes_left", "dishes_left"]
    assert hub.order()["status"] == "open" and "o1" in hub.on_the_floor()


# --- the reasons, as a manager sets them ------------------------------------------------------------------


def test_the_reasons_are_the_locations_to_change(hub: Hub):
    kept = hub.c.get("/settings/voids").json()
    assert [each["name"] for each in kept["unpaid_reasons"]] == [each["name"] for each in STANDARD_UNPAID_REASONS]
    ours = {**kept, "unpaid_reasons": [kept["unpaid_reasons"][0], {"name": "On the house account"}]}
    saved = hub.c.put("/settings/voids", json=ours, headers=hub.manager()).json()
    assert saved["reasons"] == kept["reasons"]
    ident = saved["unpaid_reasons"][1]["id"]
    a4(hub)
    hub.send(11, close(reason=ident, **managers_pin(hub.c)))
    assert hub.history()[-1]["reason"] == "On the house account"


def test_an_app_that_does_not_know_them_saves_the_void_rules_and_leaves_them_alone(hub: Hub):
    kept = hub.c.get("/settings/voids").json()
    ours = {**kept, "unpaid_reasons": [{"name": "House account"}]}
    hub.c.put("/settings/voids", json=ours, headers=hub.manager())
    older = {"approval": "none", "reasons": [{"name": "Wrong"}]}
    saved = hub.c.put("/settings/voids", json=older, headers=hub.manager()).json()
    assert saved["approval"] == "none"
    assert [each["name"] for each in saved["unpaid_reasons"]] == ["House account"]


@pytest.mark.parametrize("reasons", [[], [{"name": ""}], [{"name": "Left"}, {"name": "left"}], [{"name": "x"}] * 13])
def test_a_list_nobody_can_pick_from_is_not_saved(hub: Hub, reasons):
    kept = hub.c.get("/settings/voids").json()
    answer = hub.c.put("/settings/voids", json={**kept, "unpaid_reasons": reasons}, headers=hub.manager())
    assert answer.status_code == 422 and answer.json()["detail"]["error"] == "bad_value"
    assert hub.c.get("/settings/voids").json() == kept
