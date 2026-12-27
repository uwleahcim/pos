"""The hub's clock went back, and what is rung in next is still taken (docs/order-log-integrity.md, "A stamp
ahead of the hub's time").

A hub box that started with its clock ten minutes fast and was then put right (a time server, a virtual
machine that resumes), or a backup hub whose clock is behind the usual one's: every screen goes on stamping
from the last stamp a hub took from it, as a hybrid logical clock does, and that stamp is now more than five
minutes ahead of the hub's clock. The hub held every such stamp against its wall clock alone and refused it
(422 `clock_drift`) until the clock had caught up: nothing rung in reached the kitchen for ten minutes less
five, and for an hour less five after a step of an hour. The hub's own steps were refused the same way: it
stamps a guest's tip after everything on the check, and then turned its own stamp away.

These hold that a stamp is taken when it is no later than one the log already holds, in both stores; that
what is later than all of them is still held against the clock's five minutes, so a screen whose clock is
far ahead is refused as before; and that a stamp taken for the log's sake gives nothing after it any room.
"""

from __future__ import annotations

import os

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.devices import DevicesSeen
from pos.guest_display import Showing
from pos.orders.adjustments import default_rules
from pos.printing.service import PrintService
from pos.sync.hlc import HLC
from pos.sync.oplog import MAX_DRIFT_MS, ClockDriftError, Op, OpStore
from pos.tax import massachusetts

from .conftest import T0
from .test_guest_display import Clock as Heard
from .test_guest_display import says, tap, tapping, to_go

DSN = os.environ.get("POS_TEST_DATABASE_URL")
BEFORE = T0 + 3_600_000  # what the hub's clock said while the first steps were taken
BACK = 10 * 60_000  # how far it is put back
DAY = 24 * 3_600_000


class Hands:
    """The hub's clock, moved by hand."""

    def __init__(self) -> None:
        self.now = BEFORE

    def __call__(self) -> int:
        return self.now


@pytest.fixture
def clock() -> Hands:
    return Hands()


def _postgres(clock: Hands):
    from pos.sync.pgstore import PgOpStore

    return PgOpStore(DSN, physical=clock)


@pytest.fixture(params=["memory", "postgres"])
def store(request, clock: Hands):
    if request.param == "memory":
        yield OpStore(physical=clock)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    pg = _postgres(clock)
    yield pg
    pg.close()


def step(op_id: str, wall_ms: int, counter: int = 0, *, order_id: str = "o1", kind: str = "set_field", **data) -> Op:
    """A step a screen stamped at `wall_ms`, the `counter`-th of that millisecond."""
    return Op(op_id=op_id, order_id=order_id, hlc=HLC(wall_ms, counter, "t1"), device="t1", kind=kind, data=data)


def sent(op: Op) -> dict:
    """The step as a screen sends it."""
    return {
        "op_id": op.op_id,
        "order_id": op.order_id,
        "hlc": str(op.hlc),
        "device": op.device,
        "kind": op.kind,
        "data": op.data,
    }


def test_what_a_screen_stamps_next_is_taken_after_the_hubs_clock_went_back(store, clock: Hands):
    opened = step("open", BEFORE, kind="create", table="12")
    assert store.append([opened]) == [opened]
    clock.now -= BACK
    # the screen's clock does not go back with the hub's: the same millisecond, counted up
    rung = step("guests", BEFORE, 1, guests=4)
    assert store.append([rung]) == [rung]
    # and an earlier stamp of another screen's, still ahead of the hub's clock, is as good
    late = step("late", BEFORE - 1_000, order_id="o2", kind="create", table="14")
    assert store.append([late]) == [late]
    assert store.cursor == 3 and store.state("o1").fields["guests"] == 4


def test_a_stamp_later_than_any_the_log_holds_is_held_against_the_clock_as_before(store, clock: Hands):
    with pytest.raises(ClockDriftError):  # a screen whose own clock is a day ahead, and a log that holds nothing
        store.append([step("ahead", BEFORE + DAY, kind="create", table="12")])
    opened = step("open", BEFORE, kind="create", table="12")
    store.append([opened])
    with pytest.raises(ClockDriftError):  # and one that holds something
        store.append([step("ahead", BEFORE + DAY, guests=4)])
    clock.now -= BACK
    # one millisecond past the newest stamp the log holds is past what the hub has ever taken, and more
    # than five minutes ahead of its clock: refused, as every stamp that far ahead was
    with pytest.raises(ClockDriftError):
        store.append([step("past", BEFORE + 1, guests=4)])
    # within the clock's five minutes it is taken, as it always was
    near = step("near", clock.now + MAX_DRIFT_MS, guests=2)
    assert store.append([near]) == [near]
    assert store.cursor == 2


def test_a_stamp_taken_for_the_logs_sake_gives_the_next_one_no_room(store, clock: Hands):
    """What the log holds can be at most five minutes ahead of where the hub's own clock has stood: a stamp
    past the clock's five minutes is taken only when it is no later than one already there, so it moves
    nothing. Stamps cannot carry the hub's reckoning forward five minutes at a time."""
    edge = step("edge", BEFORE + MAX_DRIFT_MS, kind="create", table="12")
    assert store.append([edge]) == [edge]  # five minutes ahead of the clock: taken, as always
    for n in range(1, 4):
        with pytest.raises(ClockDriftError):  # and nothing past it, however often it is tried
            store.append([step(f"walk{n}", BEFORE + MAX_DRIFT_MS + n, guests=n)])
    clock.now -= BACK
    again = step("again", BEFORE + MAX_DRIFT_MS, 1, guests=4)
    assert store.append([again]) == [again]
    with pytest.raises(ClockDriftError):
        store.append([step("walk", BEFORE + MAX_DRIFT_MS + 1, guests=5)])
    assert store.cursor == 2


def test_a_batch_with_one_stamp_too_far_ahead_stores_none_of_it(store, clock: Hands):
    store.append([step("open", BEFORE, kind="create", table="12")])
    clock.now -= BACK
    with pytest.raises(ClockDriftError) as refused:
        store.append([step("fine", BEFORE, 1, guests=4), step("past", BEFORE + 60_000, guests=5)])
    assert refused.value.op.op_id == "past"  # the screen stamps again from the one that is named
    assert store.cursor == 1 and "fine" not in store


def test_a_hub_that_starts_with_its_clock_behind_reads_the_newest_stamp_from_the_log(clock: Hands):
    """The hub restarted with an earlier clock, and the backup hub whose clock is behind the usual one's:
    what the log holds is asked of the database, also what another hub stored a moment ago."""
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    usual, behind = Hands(), Hands()
    behind.now = BEFORE - BACK
    first, second = _postgres(usual), _postgres(behind)
    try:
        first.append([step("open", BEFORE, kind="create", table="12")])
        rung = step("guests", BEFORE, 1, guests=4)
        assert second.append([rung]) == [rung]
        # the usual hub takes a later step, and the other hears of it from the log
        usual.now += 60_000
        first.append([step("more", BEFORE + 60_000, guests=5)])
        after = step("after", BEFORE + 60_000, 1, guests=6)
        assert second.append([after]) == [after]
        with pytest.raises(ClockDriftError):
            second.append([step("past", BEFORE + 60_001, guests=7)])
        assert second.cursor == 4
    finally:
        first.close()
        second.close()


def test_a_screen_refused_for_its_clock_stamps_again_from_its_last_taken_stamp_and_is_taken(clock: Hands):
    """What the app does (docs/outbox.md, "The clock"): told `clock_drift`, it stamps what waits again, each
    step after the last stamp a hub took from it. That stamp is in the log."""
    c = TestClient(create_app(OpStore(physical=clock)))
    taken = step("open", BEFORE, kind="create", table="12")
    assert c.post("/orders/o1/ops", json=[sent(taken)]).status_code == 202
    clock.now -= BACK
    # rung in before the screen has heard the hub's new time: stamped by the old one, later than anything
    # the log holds
    first = c.post("/orders/o1/ops", json=[sent(step("guests", BEFORE + 5_000, guests=4))])
    assert first.status_code == 422 and first.json()["detail"] == {"error": "clock_drift", "op_id": "guests"}
    again = c.post("/orders/o1/ops", json=[sent(step("guests", BEFORE, 1, guests=4))])
    assert again.status_code == 202 and again.json()["accepted"] == ["guests"] and again.json()["refused"] == []
    assert c.get("/orders/o1").json()["fields"]["guests"] == 4


def test_a_tip_a_guest_taps_after_the_hubs_clock_went_back_goes_on_the_check(clock: Hands):
    """The hub stamps its own step after everything a screen wrote on the check (`Clock.observe`), and then
    held that stamp against its wall clock: the tap was answered 500 until the clock had caught up."""
    store = OpStore(physical=clock)
    clock.now = T0 + 100
    store.append(to_go())
    heard = Heard()  # the clock the screens are heard on: it stands still
    devices = DevicesSeen(clock=heard)
    app = create_app(
        store,
        taxes=massachusetts(),
        pricing=default_rules(),
        printing=PrintService([]),
        devices=devices,
        showing=Showing(devices.last_heard, clock=heard),
        settings=tapping(),
    )
    c = TestClient(app, raise_server_exceptions=False)
    says(c, "mac1", "o1")
    clock.now -= BACK
    answer = tap(c, percent=20)
    assert answer.status_code == 200 and answer.json()["order"]["tip"] == {"amount": "8.00"}
    newest = store.view("o1").last
    assert newest is not None and newest.wall_ms == T0 + 2  # after the check's last dish, not by the clock
