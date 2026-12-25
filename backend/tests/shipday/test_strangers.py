"""What a stranger can put into Shipday's answer does not stop the hub (the audit of 2026-12-10, fourth pass,
finding 2).

A customer's name, a note and a driver's name are typed by somebody the restaurant never met, and JSON
carries half of an emoji and a number of any size like anything else. Half an emoji in a name had `GET
/shipday` answered 500 for as long as Shipday listed the delivery. In a driver's name, on a delivery
matched to a check, PostgreSQL refused the step that writes the driver on the check, at every round, and no
delivery listed after it was followed either. In memory the step was kept, and the check, the list of
orders and the day's runs could not be written as an answer from then on.

Every test here that writes on a check runs on both logs."""

from __future__ import annotations

import json
import logging

import psycopg
import pytest

from pos.api import shipday as wire
from pos.shipday import board as board_of
from pos.shipday.read import order_of
from pos.sync.oplog import OpStore

from .. import both
from .fake import ELM, TOM, WEI, carrier, order
from .test_api import TEA, Hub, check_of, cooking, give, heard, raj, stands

HALF = "\ud83d"  # the first half of an emoji: what is left of one that was cut through the middle
DSN = both.DSN


@pytest.fixture(params=["memory", "postgres"])
def hub(request):
    """A hub with Shipday's key, on the log in memory and then on the one in PostgreSQL."""
    if request.param == "memory":
        yield Hub(key=True)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    h = Hub(key=True, log=lambda physical: PgOpStore(DSN, physical=physical))
    yield h
    h.store.close()


def linda(h: Hub, order_id: str = "o-8") -> None:
    """Linda Chen's delivery on the POS, with the kitchen: a second one, listed after Raj Patel's."""
    h.delivery(order_id, "Linda Chen", "781 555 0101", ELM)
    h.op(order_id, "add_line", line_id="L1", item="Tea", qty=1, priced=TEA)
    h.op(order_id, "fire", course="*")


def lindas(state: str, **more) -> dict:
    """Linda's delivery as Shipday has it, with Wei driving: matched to her check by the phone number."""
    return order(
        7002, "S-78", name="Linda C.", address="12 Elm St", phone="+17815550101", state=state, driver=WEI, **more
    )


def answers(h: Hub, *paths: str) -> None:
    """Each of these calls is answered, with an answer that can be written."""
    for path in paths:
        answer = h.c.get(path)
        assert answer.status_code == 200, f"{path}: {answer.status_code}"
        json.dumps(answer.json(), ensure_ascii=False).encode("utf-8")


def test_half_an_emoji_in_what_shipday_lists_is_in_nothing_the_hub_answers(hub):
    h = hub
    cooking(h)
    left = h.now + 40_000
    theirs = raj("PICKED_UP", picked_up=left)
    theirs["customer"]["name"] = f"Raj P.{HALF}"
    theirs["customer"]["address"] = f"4 Oak{HALF} Road"
    theirs["deliveryInstruction"] = f"Side door {HALF}"
    theirs["orderNumber"] = f"S-77{HALF}"
    heard(h, theirs)
    shown = h.shown()["orders"][0]  # was a 500
    assert (shown["name"], shown["address"], shown["note"], shown["number"]) == (
        "Raj P.",
        "4 Oak Road",
        "Side door",
        "S-77",
    )
    assert stands(h) == ("open", "out", "Tom Reyes")


def test_a_driver_whose_name_ends_in_half_an_emoji_takes_the_check_out_and_the_next_one_too(hub, caplog):
    h = hub
    cooking(h)
    linda(h)
    left = h.now + 40_000
    theirs = raj("PICKED_UP", picked_up=left)
    theirs["assignedCarrier"]["name"] = f"Tom Reyes {HALF}"
    with caplog.at_level(logging.ERROR):
        heard(h, theirs, lindas("PICKED_UP", picked_up=left))
        heard(h, theirs, lindas("PICKED_UP", picked_up=left))
    assert "went wrong" not in caplog.text, caplog.text
    # PostgreSQL refused the step at every round and nothing after it was followed. In memory it was kept as
    # it came, and none of the answers below could be written again
    assert stands(h) == ("open", "out", "Tom Reyes")
    assert stands(h, "o-8") == ("open", "out", "Wei Zhang")
    answers(h, "/shipday", "/orders/o-7", "/orders?hours=24", "/deliveries/runs")
    assert check_of(h)["fields"]["shipday"]["number"] == "S-77"


def test_a_row_that_cannot_be_read_is_left_out_and_the_rows_beside_it_are_read(monkeypatch, caplog):
    """The readers raise at nothing that is known. This is the net under them: the reading of one row is
    made to raise, as `int` raised at "²"."""
    h = Hub(key=True)

    def cannot(raw):
        if raw.get("orderId") == 7001:
            raise ValueError(f"invalid literal for int() with base 10: {raw['customer']['name']!r}")
        return order_of(raw)

    monkeypatch.setattr(board_of, "order_of", cannot)
    with caplog.at_level(logging.ERROR, logger="pos.shipday"):
        heard(h, raj("STARTED"), lindas("STARTED"))
        heard(h, raj("STARTED"), lindas("STARTED"))
    shown = h.shown()
    assert [each["id"] for each in shown["orders"]] == [7002] and shown["trouble"] is None
    said = [r.getMessage() for r in caplog.records if "could not be read" in r.getMessage()]
    assert len(said) == 1, "once for the two rounds: it is listed again at every one"
    assert said[0].startswith("shipday: a row of its answer could not be read (ValueError)\n")
    assert "Raj" not in caplog.text, "the error's words quote the row, and are not written"
    assert "a round went wrong" not in caplog.text


@pytest.mark.parametrize("fails", [ValueError("no such thing as 'Raj P.'"), psycopg.DataError("Raj P. will not go in")])
def test_a_delivery_whose_check_cannot_be_written_on_does_not_hold_up_the_next(hub, fails, monkeypatch, caplog):
    """No delivery that cannot be followed is known any more, so the following of one is made to fail: by
    the hub's own rules, and as PostgreSQL refused the driver's name."""
    h = hub
    cooking(h)
    linda(h)
    following = wire.ops_following

    def cannot(delivery, state, **how):
        if delivery["id"] == 7001:
            raise fails
        return following(delivery, state, **how)

    monkeypatch.setattr(wire, "ops_following", cannot)
    left = h.now + 40_000
    with caplog.at_level(logging.ERROR):
        heard(h, raj("PICKED_UP", picked_up=left), lindas("PICKED_UP", picked_up=left))
        heard(h, raj("PICKED_UP", picked_up=left), lindas("PICKED_UP", picked_up=left))
    assert stands(h) == ("open", "new", None)
    assert stands(h, "o-8") == ("open", "out", "Wei Zhang"), "it waited behind the first at every round"
    said = [r.getMessage() for r in caplog.records if "went wrong" in r.getMessage()]
    assert len(said) == 1, "once in the hour for the two rounds"
    number = check_of(h)["fields"]["order_no"]
    assert said[0].startswith(
        f"shipday: moving its check as Shipday says went wrong for its order 7001, check #{number} "
        f"({type(fails).__name__})\n"
    )
    assert "Raj" not in caplog.text, "the error's words can quote a customer, and are not written"

    monkeypatch.setattr(wire, "ops_following", following)  # and it is tried again at every round
    heard(h, raj("PICKED_UP", picked_up=left), lindas("PICKED_UP", picked_up=left))
    assert stands(h) == ("open", "out", "Tom Reyes")


def test_a_database_that_is_away_ends_the_turn_as_before(monkeypatch, caplog):
    h = Hub(key=True)
    cooking(h)
    linda(h)
    asked: list[int] = []

    def away(delivery, state, **how):
        asked.append(delivery["id"])
        raise psycopg.OperationalError("the connection is closed")

    monkeypatch.setattr(wire, "ops_following", away)
    left = h.now + 40_000
    with caplog.at_level(logging.ERROR):
        heard(h, raj("PICKED_UP", picked_up=left), lindas("PICKED_UP", picked_up=left))
    assert asked == [7001], "nobody is tried after the first: none of them can be written on"
    assert "shipday: following it on the POS went wrong" in caplog.text
    assert h.shown()["trouble"] is None and len(h.shown()["orders"]) == 2  # the picture is read and shown


def test_each_delivery_is_said_once_in_an_hour_and_no_more_than_so_many(caplog):
    ticks = [0.0]
    alone = wire.Alone(ticks=lambda: ticks[0])

    def fail(ident: int, what: str = "moving its check as Shipday says") -> None:
        with alone.turn(what, {"id": ident, "pos": {"order_no": 12}}):
            raise KeyError("stage")

    with caplog.at_level(logging.ERROR):
        fail(7001)
        fail(7001)
        fail(7001, "telling Shipday that it is ready")  # another thing gone wrong is news
        ticks[0] = 3601.0
        fail(7001)
        assert len(caplog.records) == 3
        caplog.clear()
        for ident in range(8000, 8000 + wire.PASSED_AN_HOUR + 50):
            fail(ident)
        assert len(caplog.records) == wire.PASSED_AN_HOUR - 1  # with the one said a moment ago
    with pytest.raises(RuntimeError), alone.turn("moving its check as Shipday says", {"id": 1}):
        raise RuntimeError("not one delivery's alone")  # what is not of the named kinds is nobody's to pass by


def test_a_number_of_any_size_in_shipday_s_list_reads_as_nothing(hub):
    """`Infinity` and a whole number of four hundred digits are JSON to the parser the hub reads with."""
    h = hub
    cooking(h)
    theirs = raj("PICKED_UP", picked_up=h.now + 40_000)
    theirs["costing"] = {"totalCost": 1e30, "deliveryFee": float("inf"), "tip": 10**400}
    theirs["activityLog"]["placementTime"] = 99999999999999999
    theirs["activityLog"]["deliveryTime"] = "²"
    theirs["orderItems"] = [{"name": "Tea", "quantity": "²"}, {"name": "Rice", "quantity": 10**400}]
    odd = order(7003, "S-79", state="STARTED", driver=TOM)
    odd["orderId"] = "9" * 4000
    heard(h, theirs, odd, lindas("STARTED"))
    shown = h.shown()  # the round ended at the first of these, and the screen kept the old picture
    assert [each["id"] for each in shown["orders"]] == [7001, 7002]
    first = shown["orders"][0]
    assert (first["total"], first["fee"], first["tip"], first["placed_ms"], first["items"]) == (
        None,
        None,
        None,
        None,
        2,
    )
    assert stands(h) == ("open", "out", "Tom Reyes")


def test_a_drivers_row_and_what_shipday_says_no_with_are_cleaned_too():
    h = Hub(key=True)
    h.shipday.orders = [order(7001, "A-1")]
    h.shipday.carriers = [carrier({**TOM, "name": f"Tom{HALF} Reyes"}), carrier(WEI)]
    h.board.round()
    h.now += 5_000
    assert [driver["name"] for driver in h.shown()["drivers"]] == ["Tom Reyes", "Wei Zhang"]
    h.shipday.refuses = (400, {"message": f"Carrier is {HALF}off shift."})
    refused = give(h)
    assert (refused["reason"], refused["told"]) == ("rejected", "Carrier is off shift.")


def test_the_log_in_memory_is_the_one_the_other_tests_of_shipday_run_on():
    assert isinstance(Hub().store, OpStore)
