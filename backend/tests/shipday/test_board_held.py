"""Audit of 2026-11-29, 4.3: Shipday, asked in a way it and a person at a terminal can both live with.

Told that it is asked too often about one order, the hub went on asking about the others, and counted the
answer as a try, so that an order was given up as gone and a delivery was never said ready. A person's tap
waited for what became of other orders and for how far away each delivery is. A list of deliveries Shipday
had just given was thrown away when it did not answer for the drivers after it. And a screen that read in
the middle of a round was told the trouble was over with the list from before it."""

from __future__ import annotations

import httpx

from pos.shipday.board import HOLD_FIRST_MS, LEAVING_TRIES, READY_AGAIN_MS, READY_TRIES, ShipdayBoard

from .fake import TOM, WEI, FakeShipday, at, carrier, minutes_away, order

SECOND, MINUTE = 1000, 60_000


class Bench:
    """A board, the Shipday it asks, and a clock moved by hand."""

    def __init__(self) -> None:
        self.now = at(18)
        self.shipday = FakeShipday()
        self.board = ShipdayBoard(self.shipday.source(), now=lambda: self.now)

    def round(self, after: int = 0, **how) -> dict:
        self.now += after
        return self.board.round(**how)

    def orders(self) -> dict[int, dict]:
        return {each["id"]: each for each in self.board.said()["orders"]}

    def done(self) -> dict[int, dict]:
        return {each["id"]: each for each in self.board.said()["done"]}

    def since(self, mark: int) -> list[str]:
        return self.shipday.calls[mark:]


def on_their_way(*numbers: int) -> list[dict]:
    return [order(n, f"A-{n}", state="PICKED_UP", driver=TOM) for n in numbers]


# --- asked too often --------------------------------------------------------------------------------------------


def test_told_it_is_asked_too_often_about_an_order_that_left_the_hub_asks_about_no_other_in_that_round():
    b = Bench()
    b.shipday.orders = on_their_way(1, 2, 3)
    b.round()
    b.shipday.orders = []
    b.shipday.fails = {"GET /orders/": 429}
    mark = len(b.shipday.calls)
    b.round(20 * SECOND)
    assert [call for call in b.since(mark) if call.startswith("GET /orders/")] == ["GET /orders/A-1"]


def test_too_often_is_no_answer_about_an_order_so_none_is_given_up_as_gone_over_it():
    b = Bench()
    b.shipday.orders = on_their_way(1, 2)
    b.round()
    b.shipday.orders = []
    b.shipday.fails = {"GET /orders/": 429}
    for _ in range(LEAVING_TRIES + 2):
        b.round(HOLD_FIRST_MS + SECOND)
    assert b.done() == {}, "not kept as gone: Shipday said nothing of them"
    b.shipday.fails = {}
    for n in (1, 2):
        b.shipday.finished[f"A-{n}"] = order(n, f"A-{n}", state="ALREADY_DELIVERED", driver=TOM, delivered=at(18, 5))
    b.round(HOLD_FIRST_MS + SECOND)
    assert {n: each["state"] for n, each in b.done().items()} == {1: "ALREADY_DELIVERED", 2: "ALREADY_DELIVERED"}


def test_after_too_often_what_became_of_the_orders_is_asked_again_only_after_a_rest():
    b = Bench()
    b.shipday.orders = on_their_way(1)
    b.round()
    b.shipday.orders = []
    b.shipday.fails = {"GET /orders/": 429}
    b.round(20 * SECOND)
    b.round(20 * SECOND)
    assert b.shipday.asked("/orders/A-1") == 1, "the list is read meanwhile, and that order left alone"
    assert b.shipday.asked("/orders") == 3 and b.board.said()["trouble"] is None
    b.round(HOLD_FIRST_MS)
    assert b.shipday.asked("/orders/A-1") == 2


def test_too_often_about_an_order_that_left_also_spares_shipday_the_asking_how_far_away_the_others_are():
    b = Bench()
    b.shipday.orders = [*on_their_way(1), order(2, "A-2", state="PICKED_UP", driver=WEI, tracked="track-two")]
    b.shipday.progress["track-two"] = minutes_away(12)
    b.round()
    b.shipday.orders = b.shipday.orders[1:]
    b.shipday.fails = {"GET /orders/": 429}
    mark = len(b.shipday.calls)
    b.round(2 * MINUTE)  # how far away the second is, is due again
    assert [call for call in b.since(mark) if "progress" in call] == []
    assert b.orders()[2]["eta_ms"] is not None, "and what was last said of it stays"


def said_ready(b: Bench, *idents: int) -> list[int | None]:
    """What the hub was answered when, after a round, it said these ready by itself."""
    told: list[int | None] = []
    b.board.on_round = lambda: told.extend(b.board.ready_by_itself(ident) for ident in idents)
    b.round(READY_AGAIN_MS + SECOND)
    b.board.on_round = None
    return told


def test_too_often_while_saying_a_delivery_ready_is_no_try_and_it_is_said_when_shipday_takes_it():
    b = Bench()
    b.shipday.orders = [order(1, "A-1", state="NOT_STARTED_YET", driver=TOM)]
    b.shipday.fails = {"PUT /orders/": 429}
    for _ in range(READY_TRIES + 2):
        assert said_ready(b, 1) == [None]
    b.shipday.fails = {}
    assert said_ready(b, 1) == [b.now], "not given up: too often said nothing of this delivery"
    assert b.shipday.ready == {1: True}


def test_too_often_while_saying_one_ready_leaves_the_others_for_later():
    b = Bench()
    b.shipday.orders = [order(n, f"A-{n}", state="NOT_STARTED_YET", driver=TOM) for n in (1, 2, 3)]
    b.shipday.fails = {"PUT /orders/": 429}
    mark = len(b.shipday.calls)
    assert said_ready(b, 1, 2, 3) == [None, None, None]
    assert [call for call in b.since(mark) if call.startswith("PUT")] == ["PUT /orders/1/meta"]
    b.shipday.fails = {}
    assert said_ready(b, 1, 2, 3) == [b.now, b.now, b.now]


# --- a person's tap ---------------------------------------------------------------------------------------------


def with_one_leaving_and_one_far_away() -> tuple[Bench, int]:
    b = Bench()
    b.shipday.carriers = [carrier(TOM), carrier(WEI)]
    b.shipday.orders = [
        order(1, "A-1", state="PICKED_UP", driver=TOM, tracked="track-one"),
        order(2, "A-2"),
        *on_their_way(3),
    ]
    b.shipday.progress["track-one"] = minutes_away(12)
    b.round()
    b.shipday.orders = b.shipday.orders[:2]  # the third was delivered
    b.shipday.finished["A-3"] = order(3, "A-3", state="ALREADY_DELIVERED", driver=TOM, delivered=at(18, 2))
    b.now += 2 * MINUTE  # and how far away the first is, is due again
    return b, len(b.shipday.calls)


def test_a_person_s_change_waits_for_the_list_and_the_change_and_nothing_else():
    b, mark = with_one_leaving_and_one_far_away()
    assert b.board.give(2, WEI["id"], by="Amy")["done"] is True
    assert b.since(mark) == ["GET /orders", "PUT /orders/assign/2/502", "GET /orders"]


def test_marking_a_delivery_delivered_asks_what_became_of_that_one_and_of_no_other():
    b, mark = with_one_leaving_and_one_far_away()
    b.shipday.now = b.now
    assert b.board.mark(1, "ALREADY_DELIVERED", "PICKED_UP", by="Amy")["done"] is True
    assert b.since(mark) == ["GET /orders", "PUT /orders/1/status", "GET /orders", "GET /orders/A-1"]
    assert b.done()[1]["state"] == "ALREADY_DELIVERED", "among the finished ones as the person's screen is answered"


def test_what_a_person_s_change_did_not_ask_the_hub_s_own_round_asks_right_after():
    b, mark = with_one_leaving_and_one_far_away()
    b.board._wake.clear()
    b.board.give(2, WEI["id"], by="Amy")
    assert b.board._wake.is_set(), "the loop does not wait out its pause"
    assert 3 not in b.done() and 3 not in b.orders()
    b.round()
    assert b.done()[3]["state"] == "ALREADY_DELIVERED"
    assert b.shipday.asked("/orders/A-3") == 1 and b.shipday.asked("/order/progress/track-one") == 2


def test_a_person_who_asks_out_of_turn_gets_the_list_and_the_drivers_alone():
    b, mark = with_one_leaving_and_one_far_away()
    assert b.round(forced=True)["answered"] is True
    assert b.since(mark) == ["GET /orders", "GET /carriers"]
    assert b.orders()[1]["eta_ms"] is not None, "what was last said of how far away it is stays"


def test_a_person_who_asks_while_shipday_is_given_a_rest_does_not_have_it_asked_a_dozen_things():
    b, mark = with_one_leaving_and_one_far_away()
    b.shipday.fail = 429
    b.round()
    b.shipday.fail = None
    mark = len(b.shipday.calls)
    assert b.round(SECOND, forced=True)["answered"] is True
    assert b.since(mark) == ["GET /orders", "GET /carriers"]


# --- the drivers do not answer ----------------------------------------------------------------------------------


def test_the_deliveries_shipday_listed_are_kept_when_it_does_not_answer_for_the_drivers():
    b = Bench()
    b.shipday.carriers = [carrier(TOM)]
    b.shipday.orders = [order(1, "A-1")]
    b.round()
    b.shipday.orders = [order(1, "A-1", state="STARTED", driver=TOM), order(2, "A-2")]
    b.shipday.carriers = [carrier(TOM), carrier(WEI)]
    b.shipday.fails = {"GET /carriers": httpx.ConnectError("no route")}
    came = b.round(20 * SECOND)
    assert (came["asked"], came["answered"], came["reason"]) == (True, False, "unreachable")
    assert {n: each["state"] for n, each in b.orders().items()} == {1: "STARTED", 2: "NOT_ASSIGNED"}
    said = b.board.said()
    assert [driver["id"] for driver in said["drivers"]] == [TOM["id"]], "the drivers as last read"
    assert said["trouble"]["reason"] == "unreachable" and said["trouble"]["since_ms"] == b.now
    since = b.now
    b.round(20 * SECOND)
    assert b.board.said()["trouble"]["since_ms"] == since, "one trouble, since when it began"
    b.shipday.fails = {}
    assert b.round(20 * SECOND)["answered"] is True
    assert b.board.said()["trouble"] is None and len(b.board.said()["drivers"]) == 2


def test_too_often_for_the_drivers_keeps_the_deliveries_and_gives_shipday_its_rest():
    b = Bench()
    b.shipday.orders = [*on_their_way(1), order(2, "A-2", state="PICKED_UP", driver=WEI, tracked="track-two")]
    b.shipday.progress["track-two"] = minutes_away(12)
    b.shipday.fails = {"GET /carriers": 429}
    mark = len(b.shipday.calls)
    assert b.round()["reason"] == "limit"
    assert b.since(mark) == ["GET /orders", "GET /carriers"], "nothing more is asked in that round"
    assert list(b.orders()) == [1, 2]
    assert b.round(30 * SECOND)["asked"] is False, "held back for the first minute"


# --- a screen in the middle of a round --------------------------------------------------------------------------


def test_a_screen_that_reads_in_the_middle_of_a_round_is_not_told_the_trouble_is_over_with_the_old_list():
    b = Bench()
    b.shipday.orders = on_their_way(1, 2)
    b.round()
    b.shipday.fail = 500
    b.round(20 * SECOND)
    assert b.board.said()["trouble"] is not None
    b.shipday.fail = None
    b.shipday.orders = on_their_way(2)
    b.shipday.finished["A-1"] = order(1, "A-1", state="ALREADY_DELIVERED", driver=TOM, delivered=at(18, 1))
    read: list[tuple[bool, list[int]]] = []

    def meanwhile(call: str) -> None:
        if call == "GET /orders/A-1":  # the hub is asking what became of the first: a screen reads now
            said = b.board.said()
            read.append((said["trouble"] is None, [each["id"] for each in said["orders"]]))

    b.shipday.on_call = meanwhile
    b.round(20 * SECOND)
    assert read == [(False, [1, 2])], "the picture from before the round, whole"
    said = b.board.said()
    assert said["trouble"] is None and [each["id"] for each in said["orders"]] == [2] and 1 in b.done()
