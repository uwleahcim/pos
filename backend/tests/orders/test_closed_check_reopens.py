"""A closed check that takes a dish opens again by itself (docs/voids.md, "A closed check that takes a dish").

Amy takes the money and closes table A4. Ben still has A4's check on his screen, or his handheld was out of
reach, and rings in a dessert and sends it. The kitchen cooks it. Until 2026-12-25 the check stayed closed
with the dessert on it and money owed, on no floor map and in no list of open checks, and nobody was told
(the shift test of that day: four testers found it). The owner chose what happens: the hub opens the check
again by itself, so it is back on the floor with what is owed, and no dish is lost.

The tests ring a table through the hub the way two screens do. `at` is a moment in milliseconds after `T0`:
a screen stamps its steps with one, and the hub's clock is set to one when a call reaches it, so a step
stamped at 5 that arrives at 21 is a handheld that was out of reach. The two tests of two calls in the same
instant do not wait for chance: they let the second call come while the first is between its judging and
its storing, and go on once that call is over or waits its turn (as tests/orders/test_discounts_at_once.py).
"""

from __future__ import annotations

import os
import threading
from types import TracebackType

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.orders.closed import BY, DEVICE, reopen_ops
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import MAX_DRIFT_MS, Op, OpStore, replay
from pos.tax import massachusetts

from ..conftest import T0, managers_pin, server
from ..printing.test_other_stations import BEER, ROLL
from ..printing.test_stations import menu_with_takeout

DSN = os.environ.get("POS_TEST_DATABASE_URL")


class Hands:
    """The hub's clock, set by hand."""

    def __init__(self) -> None:
        self.now = T0

    def __call__(self) -> int:
        return self.now


@pytest.fixture
def clock() -> Hands:
    return Hands()


@pytest.fixture(params=["memory", "postgres"])
def store(request, clock: Hands):
    if request.param == "memory":
        yield OpStore(physical=clock)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    pg = PgOpStore(DSN, physical=clock)
    yield pg
    pg.close()


class Hub:
    """A hub on one log, with a kitchen printer whose tickets are kept and not sent, and the clock that
    says when each call reaches it."""

    def __init__(self, store, clock: Hands) -> None:
        self.store, self.clock = store, clock
        self.c = self.started()

    def started(self) -> TestClient:
        """The hub, started on the log as it is: once for the test, and again for a hub that was restarted."""
        return TestClient(
            create_app(
                self.store,
                menu=menu_with_takeout(),
                taxes=massachusetts(),
                printing=PrintService([Printer("kitchen", "10.0.0.9")], direct=False, now=self.clock),
                settings=SettingStore(),
            )
        )

    def send(self, at: int, *ops: dict) -> dict:
        """These steps reach the hub at `at`, from the screen and the person the first of them names."""
        self.clock.now = T0 + at
        who = {"Amy": ("s1", "server"), "Ben": ("s2", "bartender")}.get(ops[0]["data"].get("by", ""))
        headers = server(self.c, who[0], ops[0]["data"]["by"], who[1]) if who else {}
        answer = self.c.post(f"/orders/{ops[0]['order_id']}/ops", json=list(ops), headers=headers)
        assert answer.status_code == 202, answer.text
        return answer.json()

    def manager(self) -> dict[str, str]:
        token = self.c.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
        return {"authorization": f"Bearer {token}"}

    def order(self, order_id: str = "o1") -> dict:
        return self.c.get(f"/orders/{order_id}").json()

    def check(self, order_id: str = "o1") -> dict:
        return self.c.get(f"/orders/{order_id}/check").json()

    def on_the_floor(self) -> set[str]:
        return {check["order_id"] for checks in self.c.get("/floor").json()["status"].values() for check in checks}

    def open_checks(self) -> set[str]:
        return {order["order_id"] for order in self.c.get("/orders?status=open&brief=true").json()["orders"]}

    def history(self, order_id: str = "o1") -> list[dict]:
        answer = self.c.get(f"/orders/{order_id}/history", headers=self.manager())
        assert answer.status_code == 200, answer.text
        return answer.json()["steps"]

    def log(self, order_id: str = "o1") -> list[Op]:
        return self.store.for_order(order_id)

    def reopenings(self, order_id: str = "o1") -> list[Op]:
        """The hub's own openings of the check, as the log holds them."""
        return [op for op in self.log(order_id) if op.kind == "reopen" and op.device == DEVICE]


@pytest.fixture
def hub(store, clock: Hands) -> Hub:
    return Hub(store, clock)


def step(op_id: str, kind: str, at: int, by: str = "Amy", order_id: str = "o1", /, **data) -> dict:
    """One step as a screen sends it: stamped `at`, on the screen of whoever did it."""
    device = by.lower()
    return {
        "op_id": op_id,
        "order_id": order_id,
        "hlc": str(HLC(T0 + at, 0, device)),
        "device": device,
        "kind": kind,
        "data": {**data, "by": by},
    }


def dish(op_id: str, line_id: str, at: int, by: str = "Amy", request: dict = BEER, **more) -> dict:
    return step(op_id, "add_line", at, by, **{"line_id": line_id, "item": "?", "qty": 1, "request": request, **more})


def a4(hub: Hub, **fields) -> None:
    """Table A4 with a beer, sent to the bar."""
    fields = {"table": "A4", "guests": 2, "order_type": "dine_in", **fields}
    answer = hub.send(
        3, step("open", "create", 1, **fields), dish("beer", "L1", 2), step("send", "fire", 3, course="*")
    )
    assert answer["refused"] == []


def paid_and_closed(hub: Hub, at: int = 10) -> None:
    """Amy takes the money for the whole check and closes it."""
    due = hub.check()["due"]
    pay = step(f"pay-{at}", "pay", at, payment_id=f"P{at}", method="cash", amount=due)
    assert hub.send(at + 1, pay, step(f"close-{at}", "close", at + 1))["refused"] == []
    assert hub.order()["status"] == "closed"
    assert hub.check()["due"] == "0.00"
    assert "o1" not in hub.on_the_floor() | hub.open_checks()


def dessert(at: int, op_id: str = "roll") -> list[dict]:
    """Ben rings in a roll on A4's check and sends it."""
    return [
        dish(op_id, f"L-{op_id}", at, "Ben", request=ROLL),
        step(f"{op_id}-send", "fire", at + 1, "Ben", course="*"),
    ]


# --- the plain case ---------------------------------------------------------------------------------------


def test_a_dish_rung_in_on_a_closed_check_opens_it_again(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(21, *dessert(20))
    assert answer["refused"] == []
    assert answer["accepted"] == ["roll", "roll-send"]  # the screen's own steps; the hub's is named below
    assert len(answer["print_jobs"]) == 1  # the kitchen still gets its ticket
    order, check = hub.order(), hub.check()
    assert order["status"] == "open"
    assert order["lines"]["L-roll"]["status"] == "active" and order["lines"]["L-roll"]["fired"] is True
    assert check["status"] == "open" and check["due"] != "0.00"
    assert check["due"] == str(round(float(check["total"]) - float(check["paid"]), 2))  # what the roll comes to
    assert "o1" in hub.on_the_floor()
    assert "o1" in hub.open_checks()
    (opened,) = hub.reopenings()
    assert answer["reopened"] == [
        {
            "order_id": "o1",
            "op_id": opened.op_id,
            "after": "roll",
            "message": "This check was already closed. It is open again, with what is owed.",
        }
    ]


def test_the_history_says_the_hub_opened_it_again_and_which_step_did_it(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    hub.send(21, *dessert(20))
    told = hub.history()
    assert [s["what"] for s in told] == ["opened", "added", "sent", "paid", "closed", "added", "sent", "reopened"]
    again = told[-1]
    assert (again["by"], again["device"], again["at_ms"]) == (BY, DEVICE, T0 + 21)  # the hub, when the dish arrived
    assert again["approved_by"] == ""  # no manager was asked
    assert again["after"] == {
        "op_id": "roll",
        "what": "added",
        "by": "Ben",
        "by_id": "s2",
        "device": "ben",
        "dish": "California roll",
        "qty": 1,
    }
    assert "after" not in told[4]  # the close itself reads as it always did


def test_a_manager_who_opens_a_closed_check_reads_as_before(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    again = step("again", "reopen", 20, "Mike", after={"op_id": "roll", "kind": "add_line"}, **managers_pin(hub.c))
    assert hub.send(20, again)["refused"] == []
    assert hub.order()["status"] == "open"
    (stored,) = [op for op in hub.log() if op.kind == "reopen"]
    assert "after" not in stored.data  # the hub's word: a screen's is dropped
    assert hub.history()[-1]["what"] == "reopened" and "after" not in hub.history()[-1]
    assert hub.reopenings() == []


# --- by what the hub holds when the step arrives, not by its stamp ----------------------------------------


def test_a_dish_stamped_before_the_close_that_arrives_after_it_opens_the_check_too(hub: Hub):
    """Ben's handheld was out of reach: the roll was rung in at 5, the check was closed at 11, and the roll
    reaches the hub at 21."""
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(21, *dessert(5))
    assert answer["refused"] == [] and len(answer["print_jobs"]) == 1
    assert [entry["after"] for entry in answer["reopened"]] == ["roll"]
    assert hub.order()["status"] == "open"
    assert "o1" in hub.on_the_floor() and "o1" in hub.open_checks()
    assert float(hub.check()["due"]) > 0
    # the log reads the dish before the close, and the hub's opening after it: when it arrived
    assert [s["what"] for s in hub.history()][-4:] == ["sent", "paid", "closed", "reopened"]
    assert hub.history()[-1]["after"]["op_id"] == "roll"


def test_the_hub_opens_it_after_every_close_whatever_the_closing_screens_clocks_said(hub: Hub):
    """Two screens closed the check, one of them with a clock a minute ahead of the hub's. The hub's opening
    is read after both, though the hub's own clock says an earlier time."""
    a4(hub)
    paid_and_closed(hub)
    hub.send(12, {**step("close-fast", "close", 60_000), "hlc": str(HLC(T0 + 60_000, 7, "amy"))})
    hub.send(21, *dessert(20))
    (opened,) = hub.reopenings()
    assert opened.hlc == HLC(T0 + 60_000, 8, DEVICE)
    assert hub.order()["status"] == "open"


def test_it_reads_the_same_on_every_replay_and_after_a_restart(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    hub.send(21, *dessert(5))
    order, check, told = hub.order(), hub.check(), hub.history()
    floor, listed = hub.on_the_floor(), hub.open_checks()
    log = hub.log()
    # the log read in the order it arrived, the other way round, and with every step there twice
    assert replay(log).snapshot() == replay(reversed(log)).snapshot() == replay(log + log).snapshot()
    assert replay(log).status == "open"
    hub.c = hub.started()  # the hub stopped and started again on the same log
    assert hub.order() == order and hub.order()["status"] == "open"
    assert hub.check() == check
    assert hub.history() == told
    assert (hub.on_the_floor(), hub.open_checks()) == (floor, listed)


def test_a_restarted_hub_on_the_database_reads_it_open(store, clock: Hands):
    """The same with a second hold on the database, as a hub that was restarted has (PostgreSQL only: the
    log in memory is gone with its hub)."""
    if isinstance(store, OpStore):
        pytest.skip("a log in memory does not outlive its hub")
    from pos.sync.pgstore import PgOpStore

    hub = Hub(store, clock)
    a4(hub)
    paid_and_closed(hub)
    hub.send(21, *dessert(5))
    told = hub.history()
    again = PgOpStore(DSN, physical=clock)
    try:
        restarted = Hub(again, clock)
        assert restarted.order()["status"] == "open"
        assert "o1" in restarted.on_the_floor() and "o1" in restarted.open_checks()
        assert restarted.history() == told
        assert len(restarted.reopenings()) == 1
    finally:
        again.close()


# --- sent twice -------------------------------------------------------------------------------------------


def test_the_same_step_sent_twice_opens_the_check_once(hub: Hub):
    """The outbox sends a step again until a hub says it has it."""
    a4(hub)
    paid_and_closed(hub)
    first = hub.send(21, *dessert(20))
    again = hub.send(24, *dessert(20))
    assert again["accepted"] == [] and again["refused"] == [] and again["print_jobs"] == []
    assert "reopened" not in again
    assert again["cursor"] == first["cursor"]  # nothing was written
    assert len(hub.reopenings()) == 1
    assert hub.order()["status"] == "open"


def test_sent_again_after_the_check_was_closed_once_more_it_stays_closed(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    hub.send(21, *dessert(20))
    paid_and_closed(hub, at=30)  # Amy takes the money for the roll and closes again
    again = hub.send(40, *dessert(20))
    assert again["accepted"] == [] and "reopened" not in again
    assert hub.order()["status"] == "closed"
    assert len(hub.reopenings()) == 1
    assert [s["what"] for s in hub.history()][-3:] == ["reopened", "paid", "closed"]


# --- two calls in the same instant ------------------------------------------------------------------------


class Turnstile:
    """The hub's lock for a close and what lands on a closed check, which also says when somebody has to wait
    at it (`waits`)."""

    def __init__(self, waits: threading.Event) -> None:
        self._lock = threading.Lock()
        self._waits = waits

    def __enter__(self) -> None:
        if not self._lock.acquire(blocking=False):
            self._waits.set()
            self._lock.acquire()

    def __exit__(self, kind: type[BaseException] | None, err: BaseException | None, at: TracebackType | None) -> None:
        self._lock.release()

    def locked(self) -> bool:
        return self._lock.locked()


def in_the_same_instant(hub: Hub, monkeypatch, first: list[dict], second: list[dict], at: int) -> dict[str, dict]:
    """`first` reaches the hub, and while it stands between its judging and its storing, `second` comes
    whole. What each was answered."""
    moved = threading.Event()  # the second call is over, or it waits for the first
    hub.c.app.state.closing = Turnstile(moved)
    # (two batches that both send wait for each other earlier, and a move and a word on its dish earlier still)
    hub.c.app.state.holding = Turnstile(moved)
    hub.c.app.state.moving = Turnstile(moved)
    answers: dict[str, dict] = {}
    calls: list[threading.Thread] = []

    def second_call() -> None:
        answers["second"] = hub.send(at, *second)
        moved.set()

    def judged(*args, **more):
        out = reopen_ops(*args, **more)
        if not calls:
            # the first call has read the check and judged its batch against it: now the second call comes,
            # before the first is stored (its own judging passes straight on)
            calls.append(threading.Thread(target=second_call))
            calls[0].start()
            assert moved.wait(60), "the second call neither answered nor waited"
        return out

    monkeypatch.setattr("pos.api.ops.reopen_ops", judged)
    answers["first"] = hub.send(at, *first)
    calls[0].join(60)
    assert not calls[0].is_alive()
    return answers


def amy_closes(hub: Hub, at: int) -> list[dict]:
    pay = step("pay", "pay", at, payment_id="P1", method="cash", amount=hub.check()["due"])
    return [pay, step("close", "close", at + 1)]


@pytest.mark.parametrize("first", ["the dish", "the close"])
def test_a_close_and_a_dish_in_the_same_instant_never_leave_the_dish_on_a_closed_check(hub: Hub, monkeypatch, first):
    """Amy closes A4 at 10 and Ben rings in a roll at 12, and both calls are at the hub at once. Whichever
    the hub takes first, the roll is on an open check: taken first it was there when Amy's close, tapped
    before it, came; taken second it landed on a closed check and opened it."""
    a4(hub)
    closing, ringing = amy_closes(hub, 10), dessert(12)
    batches = (ringing, closing) if first == "the dish" else (closing, ringing)
    answers = in_the_same_instant(hub, monkeypatch, *batches, at=13)
    assert all(answer["refused"] == [] for answer in answers.values())
    assert sum(len(answer["print_jobs"]) for answer in answers.values()) == 1  # one ticket for the roll
    assert hub.order()["status"] == "open"
    assert "o1" in hub.on_the_floor() and "o1" in hub.open_checks()
    assert hub.order()["lines"]["L-roll"]["fired"] is True
    (opened,) = hub.reopenings()
    assert opened.data["after"]["op_id"] == "roll"
    assert [s["what"] for s in hub.history()][-4:] == ["closed", "added", "sent", "reopened"]


def test_two_dishes_for_one_closed_check_in_the_same_instant_open_it_once(hub: Hub, monkeypatch):
    a4(hub)
    paid_and_closed(hub)
    roll = [dish("roll", "L-roll", 20, "Ben", request=ROLL)]
    beer = [dish("beer-2", "L3", 20, "Amy")]
    answers = in_the_same_instant(hub, monkeypatch, roll, beer, at=21)
    assert all(answer["refused"] == [] for answer in answers.values())
    assert [len(answer.get("reopened", [])) for answer in (answers["first"], answers["second"])] == [1, 0]
    assert len(hub.reopenings()) == 1
    order = hub.order()
    assert order["status"] == "open"
    assert {line_id for line_id, line in order["lines"].items() if line["status"] == "active"} == {"L1", "L-roll", "L3"}
    assert [s["what"] for s in hub.history()].count("reopened") == 1


def test_two_sends_for_one_closed_check_in_the_same_instant_open_it_once(hub: Hub, monkeypatch):
    """The same with two screens that each ring in a dish and send it: one ticket each, one opening."""
    a4(hub)
    paid_and_closed(hub)
    beer = [dish("beer-2", "L3", 20, "Amy"), step("beer-2-send", "fire", 21, "Amy", course="*")]
    answers = in_the_same_instant(hub, monkeypatch, dessert(20), beer, at=21)
    assert [len(answer["print_jobs"]) for answer in answers.values()] == [1, 1]
    assert len(hub.reopenings()) == 1 and hub.order()["status"] == "open"
    assert {line_id for line_id, line in hub.order()["lines"].items() if line["fired"]} == {"L1", "L-roll", "L3"}


def test_what_can_close_or_open_a_check_is_judged_and_stored_as_one_step(hub: Hub):
    """From reading how the check stands until the store has the batch, the hub holds one lock, for a batch
    that closes a check, could open one again or pays it (test_paid_once.py). A note and a station's word
    wait for nothing."""
    state = hub.c.app.state
    held: list[bool] = []
    append = state.store.append

    def watched(ops, **more):
        held.append(state.closing.locked())
        return append(ops, **more)

    state.store.append = watched
    a4(hub)  # a dish and its fire
    assert held == [True]
    due = hub.check()["due"]
    hub.send(10, step("pay", "pay", 10, payment_id="P1", method="cash", amount=due))
    hub.send(11, step("note", "set_field", 11, note="by the window"))
    hub.send(12, step("made", "done", 12, station="bar", line_ids=["L1"]))
    assert held[1:] == [True, False, False]
    hub.send(13, step("close", "close", 13))
    assert held[-1] is True
    assert not state.closing.locked()
    hub.send(21, *dessert(20))
    assert held[-1] is True and not state.closing.locked()


# --- what else opens a closed check, and what does not ----------------------------------------------------


def test_more_of_a_dish_opens_it(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(20, step("three", "set_line", 20, "Ben", line_id="L1", qty=3))
    assert [entry["after"] for entry in answer["reopened"]] == ["three"]
    assert hub.order()["status"] == "open" and float(hub.check()["due"]) > 0
    # (the bar has the one that was paid for, so the other two are a dish added: test_more_of_a_sent_dish.py)
    assert hub.history()[-1]["after"] == {
        "op_id": "three",
        "what": "added",
        "by": "Ben",
        "by_id": "s2",
        "device": "ben",
        "dish": "Tsingtao",
        "qty": 2,
    }


def test_a_dish_brought_over_from_another_check_opens_it(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    b2 = step("open-2", "create", 14, "Ben", "o2", table="B2", guests=2, order_type="dine_in")
    roll = step("roll", "add_line", 15, "Ben", "o2", line_id="M1", item="?", qty=1, request=ROLL)
    assert hub.send(15, b2, roll)["refused"] == []
    came = {"order_id": "o2", "line_id": "M1"}
    answer = hub.send(21, step("over", "add_line", 20, "Ben", line_id="L9", item="?", **{"from": came}))
    assert answer["refused"] == [] and [entry["after"] for entry in answer["reopened"]] == ["over"]
    assert hub.order()["status"] == "open" and float(hub.check()["due"]) > 0
    after = hub.history()[-1]["after"]
    assert (after["what"], after["dish"], after["qty"]) == ("moved_in", "California roll", 1)


def test_a_send_that_reaches_the_kitchen_opens_it(hub: Hub):
    """The check was closed with a roll on it that nobody had sent: the send comes after the close, the
    kitchen makes the roll, and the table is somebody's again."""
    a4(hub)
    hub.send(6, dish("roll", "L2", 5, "Ben", request=ROLL))
    paid_and_closed(hub)
    answer = hub.send(20, step("late-send", "fire", 20, "Ben", course="*"))
    assert len(answer["print_jobs"]) == 1
    assert [entry["after"] for entry in answer["reopened"]] == ["late-send"]
    assert hub.order()["status"] == "open"
    after = hub.history()[-1]["after"]
    assert (after["what"], after["by"], after["device"]) == ("sent", "Ben", "ben") and "dish" not in after


def test_a_send_that_sends_nothing_opens_nothing(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(20, step("again", "fire", 20, "Ben", course="*"))
    assert answer["print_jobs"] == [] and "reopened" not in answer
    assert hub.order()["status"] == "closed" and hub.reopenings() == []


def test_a_charge_opens_it_and_so_does_a_discount_taken_off(hub: Hub):
    a4(hub)
    off = step("loyal", "discount", 5, discount_id="D1", reason="loyalty", kind="percent", value="10", applied_by="Amy")
    assert hub.send(5, off)["refused"] == []
    paid_and_closed(hub)
    answer = hub.send(20, step("back", "remove_discount", 20, "Ben", discount_id="D1"))
    assert [entry["after"] for entry in answer["reopened"]] == ["back"]
    assert hub.order()["status"] == "open" and float(hub.check()["due"]) > 0
    assert hub.history()[-1]["after"]["what"] == "discount_removed"
    paid_and_closed(hub, at=30)
    answer = hub.send(40, step("tip", "charge", 40, "Ben", charge_id="C1", code="auto_gratuity"))
    assert answer["refused"] == [] and [entry["after"] for entry in answer["reopened"]] == ["tip"]
    assert hub.order()["status"] == "open" and float(hub.check()["due"]) > 0
    assert hub.history()[-1]["after"]["what"] == "charge"


def test_a_payment_on_a_closed_check_leaves_it_closed(hub: Hub):
    """Money taken late, or a second time, owes nothing more: the check is paid further, and stays closed."""
    a4(hub)
    hub.send(5, step("close", "close", 5))  # closed with the beer still owed
    assert float(hub.check()["due"]) > 0
    due = hub.check()["due"]
    answer = hub.send(20, step("late-pay", "pay", 20, "Ben", payment_id="P9", method="card", amount=due))
    assert answer["accepted"] == ["late-pay"] and "reopened" not in answer
    assert hub.order()["status"] == "closed" and hub.check()["due"] == "0.00"
    assert hub.reopenings() == []


def test_what_takes_something_off_or_owes_nothing_new_leaves_it_closed(hub: Hub):
    """A discount, a dish taken off, fewer of a dish, a note, the guests, a seat, an allergy and a station's
    word put nothing on the check to be paid for or cooked."""
    a4(hub)
    hub.send(6, dish("roll", "L2", 5, "Ben", request=ROLL, qty=2))  # two rolls, never sent
    paid_and_closed(hub)
    quiet = [
        step("loyal", "discount", 20, discount_id="D1", reason="loyalty", kind="percent", value="10", applied_by="Amy"),
        step("fewer", "set_line", 21, line_id="L2", qty=1),
        step("off", "void_line", 22, line_id="L2"),
        step("note", "set_line", 23, line_id="L1", note="no ice", seat=2),
        step("party", "set_field", 24, guests=8, note="birthday"),
        step("nuts", "allergy", 25, seat=1, allergens=["peanut"]),
        step("made", "done", 26, station="bar", line_ids=["L1"]),
        step("shut", "close", 27),
    ]
    for one in quiet:
        answer = hub.send(30, one)
        assert answer["refused"] == [] and "reopened" not in answer, one["op_id"]
        assert hub.order()["status"] == "closed", one["op_id"]
    assert hub.reopenings() == []
    assert "o1" not in hub.on_the_floor() | hub.open_checks()


def test_a_dish_the_check_already_holds_opens_nothing(hub: Hub):
    """The same dish under another step's id (a tap sent twice by a screen that had restarted)."""
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(20, dish("beer-again", "L1", 20, "Ben"))
    assert answer["accepted"] == ["beer-again"] and "reopened" not in answer
    assert hub.order()["status"] == "closed"


def test_a_dish_rung_in_and_taken_off_again_before_it_reached_the_hub_opens_nothing(hub: Hub):
    """Ben's handheld was out of reach. He rang in a roll by mistake and took it off again, and made the
    two rolls three and then two again. All of it arrives after Amy closed the check. Nothing of it is on
    the check when it has been read, nothing is owed and nothing is cooked: the check stays closed, and is
    not back on the floor for nothing."""
    a4(hub)
    hub.send(6, dish("rolls", "L2", 5, "Ben", request=ROLL, qty=2))  # two rolls, never sent
    paid_and_closed(hub)
    answer = hub.send(
        30,
        dish("slip", "L3", 20, "Ben", request=ROLL),
        step("slip-off", "void_line", 21, "Ben", line_id="L3"),
        step("three", "set_line", 22, "Ben", line_id="L2", qty=3),
        step("two", "set_line", 23, "Ben", line_id="L2", qty=2),
    )
    assert answer["refused"] == [] and answer["print_jobs"] == []
    assert answer["accepted"] == ["slip", "slip-off", "three", "two"]  # stored, as everything a screen did
    assert "reopened" not in answer and hub.reopenings() == []
    assert hub.order()["status"] == "closed" and hub.check()["due"] == "0.00"
    assert "o1" not in hub.on_the_floor() | hub.open_checks()


def test_what_is_still_on_the_check_of_such_a_batch_opens_it_and_is_named(hub: Hub):
    """The same handheld, and a beer rung in after the roll that came off: the beer is on the check, and the
    hub's opening says the beer, not the roll that is gone."""
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(
        30,
        dish("slip", "L3", 20, "Ben", request=ROLL),
        step("slip-off", "void_line", 21, "Ben", line_id="L3"),
        dish("beer-2", "L4", 22, "Ben"),
    )
    assert [entry["after"] for entry in answer["reopened"]] == ["beer-2"]
    assert hub.order()["status"] == "open" and float(hub.check()["due"]) > 0
    assert hub.history()[-1]["after"]["dish"] == "Tsingtao"


def test_a_late_close_stands_over_a_dish_another_screen_rang_in_and_took_off_since(hub: Hub):
    """The other way round. Amy's handheld was out of reach when she closed A4 at 11. Ben rang in a roll at
    20 and took it off at 22. Her close arrives at 30: nothing is on the check that she could not have
    seen, and it is closed."""
    a4(hub)
    hub.send(21, dish("roll", "L-roll", 20, "Ben", request=ROLL))
    hub.send(23, step("roll-off", "void_line", 22, "Ben", line_id="L-roll"))
    answer = hub.send(30, step("close", "close", 11))
    assert answer["accepted"] == ["close"] and "reopened" not in answer
    assert hub.order()["status"] == "closed" and hub.reopenings() == []


def test_a_voided_check_stays_shut(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    gone = step("gone", "void_order", 15, "Mike", reason="rung-in-wrong", **managers_pin(hub.c))
    assert hub.send(15, gone)["refused"] == []
    answer = hub.send(21, *dessert(20))
    assert [entry["error"] for entry in answer["refused"]] == ["order_voided"]
    assert "reopened" not in answer and hub.order()["status"] == "void"
    assert hub.reopenings() == []


def test_a_batch_that_closes_the_check_after_its_own_dish_leaves_it_closed(hub: Hub):
    """Ben's handheld was out of reach while he rang in a roll, sent it and closed the check himself: the
    whole of it arrives after Amy closed the check at another screen. Ben closed it with the roll in view,
    and it stays closed."""
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(21, *dessert(5), step("ben-close", "close", 7, "Ben"))
    assert answer["refused"] == [] and len(answer["print_jobs"]) == 1
    assert "reopened" not in answer and hub.reopenings() == []
    assert hub.order()["status"] == "closed"


# --- a close that arrives late ----------------------------------------------------------------------------


def test_a_close_that_arrives_late_does_not_stand_against_a_dish_rung_in_since(hub: Hub):
    """The other way round: Amy's handheld was the one out of reach. She closed A4 at 11; Ben, whose screen
    had the hub and showed the check open, rang in a roll at 20. Her close reaches the hub at 30: whoever
    closed could not have seen the roll, and the check is open."""
    a4(hub)
    hub.send(21, *dessert(20))
    answer = hub.send(30, step("close", "close", 11))
    assert answer["accepted"] == ["close"]
    (opened,) = hub.reopenings()
    assert answer["reopened"] == [
        {
            "order_id": "o1",
            "op_id": opened.op_id,
            "after": "roll",
            "message": "Something was added at another screen meanwhile. This check is open again, with what is owed.",
        }
    ]
    assert hub.order()["status"] == "open" and "o1" in hub.on_the_floor()
    told = hub.history()
    assert [s["what"] for s in told][-4:] == ["closed", "added", "sent", "reopened"]
    assert told[-1]["after"]["op_id"] == "roll" and told[-1]["at_ms"] == T0 + 30


def test_a_screens_own_close_stands_over_what_that_screen_rang_in_whatever_the_stamps_say(hub: Hub):
    """A screen has what it took itself: its close is never one that could not have seen its own dish. (No
    screen of ours stamps a close before a dish it rang in earlier; a log written by hand may.)"""
    a4(hub)
    hub.send(21, dish("more", "L2", 20, "Amy"), step("more-send", "fire", 21, "Amy", course="*"))
    answer = hub.send(30, step("close", "close", 11, "Amy"))
    assert answer["accepted"] == ["close"] and "reopened" not in answer
    assert hub.order()["status"] == "closed" and hub.reopenings() == []


def test_a_close_stamped_after_the_dish_closes_the_check(hub: Hub):
    """A person who closes a check with the dish on it has closed it, however late the close arrives."""
    a4(hub)
    hub.send(21, *dessert(20))
    answer = hub.send(30, step("close", "close", 25))
    assert "reopened" not in answer and hub.reopenings() == []
    assert hub.order()["status"] == "closed"


def test_an_old_closed_check_with_a_late_dish_on_it_is_not_opened_by_a_payment(hub: Hub):
    """A check from before the hub did this: closed, with a dish that landed after the close. A payment
    that comes for it now pays it, and the hub opens nothing over what an earlier day left."""
    a4(hub)
    paid_and_closed(hub)
    hub.clock.now = T0 + 21
    old = [Op(o["op_id"], "o1", HLC.parse(o["hlc"]), o["device"], o["kind"], o["data"]) for o in dessert(20)]
    old[0] = Op("roll", "o1", old[0].hlc, "ben", "add_line", {"line_id": "L2", "item": "Roll", "qty": 1, "by": "Ben"})
    hub.store.append(old)  # as the log took it then: no opening
    assert hub.order()["status"] == "closed"
    answer = hub.send(40, step("late-pay", "pay", 40, payment_id="P9", method="cash", amount="5.00"))
    assert answer["accepted"] == ["late-pay"] and "reopened" not in answer
    assert hub.order()["status"] == "closed"


# --- the checks that are at no table ----------------------------------------------------------------------


def test_a_closed_bar_tab_that_takes_a_drink_is_among_the_open_checks_again(hub: Hub):
    hub.send(3, step("open", "create", 1, tab=True, customer_name="Dana", order_type="dine_in"), dish("beer", "L1", 2))
    hub.send(11, step("close", "close", 11))
    assert "o1" not in hub.open_checks()
    answer = hub.send(21, dish("another", "L2", 20, "Ben"))
    assert [entry["after"] for entry in answer["reopened"]] == ["another"]
    assert hub.order()["status"] == "open" and "o1" in hub.open_checks()
    assert "o1" not in hub.on_the_floor()  # a tab is at no table


def test_a_closed_to_go_order_that_takes_a_dish_is_open_again(hub: Hub):
    opened = step("open", "create", 1, order_type="takeout", customer_name="Lee", channel="phone")
    hub.send(3, opened, dish("beer", "L1", 2), step("send", "fire", 3, course="*"))
    hub.send(11, step("gone", "set_field", 10, stage="picked_up"), step("close", "close", 11))
    assert hub.order()["status"] == "closed"
    answer = hub.send(21, dish("roll", "L2", 20, "Ben", request=ROLL), step("roll-send", "fire", 21, "Ben", course="*"))
    assert [entry["after"] for entry in answer["reopened"]] == ["roll"] and len(answer["print_jobs"]) == 1
    assert hub.order()["status"] == "open" and "o1" in hub.open_checks()


def test_a_check_whose_table_was_seated_again_comes_back_beside_the_new_party(hub: Hub):
    """The floor lets a table hold two checks. The closed check that takes a dish is back at its table, and
    the party that sat down there since keeps its own."""
    a4(hub)
    paid_and_closed(hub)
    seated = step("open-2", "create", 15, "Amy", "o2", table="A4", guests=3, order_type="dine_in")
    hub.send(15, seated)
    hub.send(21, *dessert(20))
    at_a4 = [check["order_id"] for check in hub.c.get("/floor").json()["status"]["A4"]]
    assert sorted(at_a4) == ["o1", "o2"]
    assert hub.order("o2")["status"] == "open" and hub.order("o2")["lines"] == {}


# --- below the door ---------------------------------------------------------------------------------------


def test_a_check_closed_before_the_hubs_clock_was_put_back_opens_again_all_the_same(hub: Hub):
    """The hub's clock was put back by more than a stamp may run ahead of it, and the check was closed before
    that. No screen's stamps go back with the hub's clock, and the log takes a stamp no later than one it
    holds (docs/order-log-integrity.md, "A stamp ahead of the hub's time"): so Ben's roll is stored at once,
    and the hub's opening, stamped right after the close, is a stamp the log takes too. Until the log took
    such stamps the hub wrote no opening here, and the check stayed closed with the roll on it."""
    a4(hub)
    paid_and_closed(hub)
    # the next party sits down at A4: the newest stamp the log holds, 40
    hub.send(40, step("open-2", "create", 40, "Amy", "o2", table="A4", guests=3, order_type="dine_in"))
    put_back = 40 - 2 * MAX_DRIFT_MS  # where the hub's clock stands now: ten minutes before all of it
    answer = hub.send(put_back, *dessert(5))  # rung in on a handheld before the close
    assert answer["accepted"] == ["roll", "roll-send"] and [each["after"] for each in answer["reopened"]] == ["roll"]
    (opened,) = hub.reopenings()
    assert opened.hlc == HLC(T0 + 11, 1, DEVICE)  # after the close, and no later than the log has taken already
    assert hub.order()["status"] == "open" and "o1" in hub.on_the_floor() and "o1" in hub.open_checks()
    # closed again, and a roll rung in after that close: both stamped after the hub's clock, as every screen's are
    assert hub.send(put_back + 1, step("close-2", "close", 30))["accepted"] == ["close-2"]
    assert hub.order()["status"] == "closed"
    answer = hub.send(put_back + 2, *dessert(31, "more"))
    assert [each["after"] for each in answer["reopened"]] == ["more"] and hub.order()["status"] == "open"
    assert hub.reopenings()[-1].hlc == HLC(T0 + 30, 1, DEVICE)


# --- a check closed on an earlier day ---------------------------------------------------------------------

HOUR = 60 * 60_000
DAY = 24 * HOUR
FOUR = HOUR
"""`T0` is three in the morning at the restaurant, on the night of Thursday, January 14: the night, and with it
the day the check was closed on, ends an hour later (`pos.localtime.NIGHT_ENDS`)."""
STAYS = (
    "This check was closed on Thursday, January 14, and stays closed. What was added is on it and in that day's "
    "report. Nothing went to the kitchen."
)


def test_a_dish_that_arrives_days_later_leaves_the_check_closed_and_is_not_cooked(hub: Hub):
    """Ben's handheld was switched off with a roll not sent, and is switched on three days later. The check
    stays off tonight's floor map, where another party sits at its table."""
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(3 * DAY, *dessert(20))
    assert (answer["accepted"], answer["refused"]) == (["roll", "roll-send"], [])  # nothing rung in is lost
    assert "reopened" not in answer and hub.reopenings() == []
    assert answer["stays_closed"] == [{"order_id": "o1", "after": "roll", "message": STAYS}]
    assert answer["print_jobs"] == []  # its guests went home on Thursday
    assert hub.order()["status"] == "closed" and hub.order()["lines"]["L-roll"]["status"] == "active"
    assert "o1" not in hub.on_the_floor() | hub.open_checks()


def to_go(hub: Hub, *dishes: dict) -> None:
    """Lee's to-go order, rung in and sent on Thursday."""
    opened = step("open", "create", 1, order_type="takeout", customer_name="Lee", channel="phone")
    assert hub.send(3, opened, *dishes, step("send", "fire", 3, course="*"))["refused"] == []


SCREENS = ("/kitchen/screen?stations=sushi", "/kitchen/pass")


def cooks_see(hub: Hub, path: str) -> list[list[str]]:
    """The dishes on each ticket of a kitchen's screen, as it reads now."""
    answer = hub.c.get(path)
    assert answer.status_code == 200, answer.text
    return [[line["line_id"] for line in ticket["lines"]] for ticket in answer.json()["tickets"]]


@pytest.mark.parametrize("path", SCREENS)
def test_a_dish_on_a_to_go_order_closed_days_ago_is_on_no_screen_of_the_kitchen_either(hub: Hub, path: str):
    """Ben's handheld still shows Thursday's order, and on Sunday he rings a roll in on it. An order to go may be
    paid for and closed before it is made, so a screen shows a closed one too: it asks which day that was."""
    to_go(hub, dish("beer", "L1", 2))
    paid_and_closed(hub)
    sunday = 3 * DAY + 9 * HOUR
    answer = hub.send(sunday + 1, *dessert(sunday))
    assert [entry["after"] for entry in answer["stays_closed"]] == ["roll"] and answer["print_jobs"] == []
    assert cooks_see(hub, path) == []


@pytest.mark.parametrize("path", SCREENS)
def test_a_to_go_order_closed_before_it_was_made_is_on_the_screens_until_its_day_ends(hub: Hub, path: str):
    to_go(hub, dish("roll", "L1", 2, request=ROLL))
    paid_and_closed(hub)
    assert cooks_see(hub, path) == [["L1"]]
    hub.clock.now = T0 + FOUR - 1
    assert cooks_see(hub, path) == [["L1"]]
    hub.clock.now = T0 + FOUR
    assert cooks_see(hub, path) == []


def test_what_is_owed_for_it_stands_in_its_own_days_report(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    before = hub.check()["total"]
    hub.send(3 * DAY, *dessert(20))
    report = hub.c.get("/reports/day", params={"day": "2027-01-14"}, headers=hub.manager()).json()
    ((order_id, due),) = [(check["order_id"], check["due"]) for check in report["unpaid"]]
    assert (order_id, due) == ("o1", hub.check()["due"])
    assert float(due) == round(float(hub.check()["total"]) - float(before), 2) > 0


@pytest.mark.parametrize(("arrives", "opens"), [(FOUR - 1, True), (FOUR, False)])
def test_the_day_a_check_was_closed_on_lasts_until_four_in_the_morning(hub: Hub, arrives: int, opens: bool):
    """A bar that pours past midnight closes a check at ten to twelve and rings a dish in on it at ten past:
    that is one evening."""
    a4(hub)
    paid_and_closed(hub)
    answer = hub.send(arrives, *dessert(20))
    assert ("reopened" in answer, "stays_closed" in answer) == (opens, not opens)
    assert (hub.order()["status"], len(answer["print_jobs"])) == (("open", 1) if opens else ("closed", 0))


def test_a_manager_opens_it_like_any_closed_check(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    hub.send(3 * DAY, *dessert(20))
    again = step("again", "reopen", 3 * DAY + 5, "Mike", **managers_pin(hub.c))
    assert hub.send(3 * DAY + 5, again)["refused"] == []
    assert hub.order()["status"] == "open" and "o1" in hub.open_checks()


def test_more_of_a_dish_opens_nothing_days_later_either_and_what_is_gone_again_is_not_said(hub: Hub):
    a4(hub)
    paid_and_closed(hub)
    gone = [dish("roll", "L-roll", 20, "Ben", request=ROLL), step("off", "void_line", 21, "Ben", line_id="L-roll")]
    answer = hub.send(3 * DAY, *gone)
    assert "stays_closed" not in answer and "reopened" not in answer
    more = hub.send(3 * DAY + 1, step("two", "set_line", 22, "Ben", line_id="L1", qty=2))
    assert [entry["after"] for entry in more["stays_closed"]] == ["two"]
    assert hub.order()["status"] == "closed" and hub.reopenings() == []


def test_a_close_from_days_ago_does_not_shut_in_a_dish_rung_in_today(hub: Hub):
    """The handheld that closed the check was the one switched off, so the hub held the check open all the
    while, and today somebody rang a dish in on it. That dish is today's."""
    a4(hub)
    hub.send(3 * DAY, dish("roll", "L-roll", 3 * DAY, "Ben", request=ROLL))
    answer = hub.send(3 * DAY + 10, step("close", "close", 10))
    assert [entry["after"] for entry in answer["reopened"]] == ["roll"] and "stays_closed" not in answer
    assert hub.order()["status"] == "open" and "o1" in hub.on_the_floor()


def test_an_order_for_a_day_to_come_opens_again_however_long_ago_it_was_closed(hub: Hub):
    """Paid and closed on Thursday, wanted on Wednesday: the kitchen has not made it yet."""
    wanted = {"promised_at": T0 + 5 * DAY + 15 * HOUR, "quoted_minutes": 30}
    opened = step("open", "create", 1, order_type="takeout", customer_name="Lee", channel="phone", **wanted)
    hub.send(3, opened, dish("beer", "L1", 2), step("send", "fire", 3, course="*"))
    paid_and_closed(hub)
    answer = hub.send(3 * DAY, *dessert(20))
    assert [entry["after"] for entry in answer["reopened"]] == ["roll"] and "stays_closed" not in answer
    assert hub.order()["status"] == "open"


@pytest.mark.parametrize(("arrives", "tickets"), [(FOUR - 1, 1), (9 * HOUR, 0)])
def test_a_night_that_was_rung_in_without_a_hub_prints_no_tickets_the_next_day(hub: Hub, arrives: int, tickets: int):
    """The hub was off all evening: the cooks worked from handwritten notes, the guests paid and left. What the
    screens send when it is on again at noon is a heap of tickets for food that was eaten last night."""
    a4_whole = [
        step("open", "create", 1, table="A4", guests=2, order_type="dine_in", offline=True),
        dish("beer", "L1", 2, offline=True),
        step("send", "fire", 3, course="*", offline=True),
        step("pay", "pay", 10, payment_id="P1", method="cash", amount="6.96", offline=True),
        step("close", "close", 11, offline=True),
    ]
    answer = hub.send(arrives, *a4_whole)
    assert answer["refused"] == [] and len(answer["print_jobs"]) == tickets
    assert hub.order()["status"] == "closed" and "stays_closed" not in answer
