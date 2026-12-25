"""Audit of 2026-11-29, workstream 7, item 1: the day's order numbers are counted in PostgreSQL.

The count was in the hub's memory, found again after a restart by a look through the day's orders. Two
programs on one database each counted for themselves, and a hub that took over went on from what it had
seen. The last number of each day of service is a row now (`order_number`), raised by whoever takes a
number, one at a time."""

from __future__ import annotations

import threading
from datetime import date, timedelta

import pytest

from pos import db, localtime
from pos.api.ops import number_orders
from pos.orders.numbers import OrderNumbers, PgOrderNumbers, default_numbers
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, OpStore
from pos.sync.pgstore import PgOpStore, ReadOnlyError

from ..migrations.conftest import BEFORE, STANDBY, Scratch, a_hub_on, has_followed, needs_database, the_build_before

pytestmark = needs_database

HOUR = 3_600_000
DAY = date(2027, 1, 15)
OPENS, CLOSES = localtime.service_day(DAY)  # 4 in the morning of the 15th to 4 in the morning of the 16th
NOON = OPENS + 8 * HOUR


def numbered(n: int, wall_ms: int = NOON) -> Op:
    """The `create` of a to-go order as a hub stored it, with the number it gave."""
    data = {"order_type": "takeout", "channel": "counter", "order_no": n, "stage": "new"}
    return Op(f"o{n}-{wall_ms}-a", f"o{n}-{wall_ms}", HLC(wall_ms + n, 0, "hub-a"), "hub-a", "create", data)


class Hub:
    """One program counting on the database: its own clock, its own look at the orders."""

    def __init__(self, scratch: Scratch, orders: OpStore | None = None, *, at: int = NOON, url: str | None = None):
        self.at = at
        self.orders = orders if orders is not None else OpStore(physical=lambda: self.at)
        self.numbers = PgOrderNumbers(url or scratch.url, self.orders, now_ms=lambda: self.at)

    def close(self) -> None:
        self.numbers.close()


def kept(scratch: Scratch) -> dict[date, int]:
    return dict(scratch.run("SELECT service_day, last_no FROM order_number"))  # type: ignore[arg-type]


def test_the_numbers_run_1_2_3_and_the_day_has_one_row(scratch: Scratch):
    hub = Hub(scratch)
    try:
        assert [hub.numbers.next() for _ in range(3)] == [1, 2, 3]
    finally:
        hub.close()
    assert kept(scratch) == {DAY: 3}


def test_a_hub_that_starts_again_counts_on_from_the_row_and_not_from_1(scratch: Scratch):
    """The orders themselves say nothing here (an order whose number was taken and that was refused then
    left no order behind): the row is what knows."""
    first = Hub(scratch)
    try:
        assert [first.numbers.next() for _ in range(4)] == [1, 2, 3, 4]
    finally:
        first.close()
    again = Hub(scratch)  # a new program, nothing in its memory, no orders to look through
    try:
        assert again.numbers.next() == 5
    finally:
        again.close()


def test_the_first_number_after_the_update_follows_the_orders_the_build_before_numbered(scratch: Scratch):
    """The hub is updated at two in the afternoon: twelve orders of the day carry a number from the build
    that counted in memory, and the table that came with the update has no row."""
    orders = OpStore(physical=lambda: NOON)
    orders.append([numbered(n) for n in range(1, 13)])
    hub = Hub(scratch, orders)
    try:
        assert kept(scratch) == {}
        assert [hub.numbers.next(), hub.numbers.next()] == [13, 14]
    finally:
        hub.close()
    assert kept(scratch) == {DAY: 14}


def test_after_going_back_a_version_and_forward_again_no_number_is_given_twice(scratch: Scratch):
    """`hubctl rollback`, an afternoon on the build that counts in memory, `hubctl update`: the row is where
    the newer build left it, and the orders have gone on past it."""
    orders = OpStore(physical=lambda: NOON)
    newer = Hub(scratch, orders)
    try:
        assert [newer.numbers.next() for _ in range(5)] == [1, 2, 3, 4, 5]
        orders.append([numbered(n) for n in range(1, 6)])
    finally:
        newer.close()
    orders.append([numbered(n) for n in range(6, 10)])  # the build before, counting in memory: 6 to 9
    again = Hub(scratch, orders)
    try:
        assert kept(scratch) == {DAY: 5}
        assert again.numbers.next() == 10
    finally:
        again.close()


def test_a_backup_put_back_over_a_day_that_went_on_counts_from_whichever_is_higher(scratch: Scratch):
    """Two ways a row and the orders can disagree after `hubctl restore`, and the answer to both: the higher."""
    orders = OpStore(physical=lambda: NOON)
    orders.append([numbered(n) for n in range(1, 4)])
    scratch.run("SELECT 1")  # (the scratch database is there before its first store)
    hub = Hub(scratch, orders)
    try:
        scratch.run("INSERT INTO order_number VALUES (%s, 8)", (DAY,))  # numbers taken whose orders were refused
        assert hub.numbers.next() == 9
        scratch.run("UPDATE order_number SET last_no = 2")  # a row from before the day's third order
        hub.numbers.forget()
        assert hub.numbers.next() == 4
    finally:
        hub.close()


def test_a_new_day_of_service_starts_at_1_and_the_day_before_keeps_its_row(scratch: Scratch):
    hub = Hub(scratch, at=CLOSES - HOUR)  # three in the morning: still the 15th's service
    try:
        assert [hub.numbers.next(), hub.numbers.next()] == [1, 2]
        hub.at = CLOSES + HOUR  # five in the morning: the 16th
        assert hub.numbers.next() == 1
        hub.at = CLOSES - 1  # (a clock that steps back into the night before counts on there)
        assert hub.numbers.next() == 3
    finally:
        hub.close()
    assert kept(scratch) == {DAY: 3, DAY + timedelta(days=1): 1}


def test_programs_that_ask_at_the_same_moment_are_never_given_the_same_number(scratch: Scratch):
    """Six programs on one database (workers of a cloud, two hubs that both believe they are in charge), each
    with its own memory, fifty numbers each as fast as they can: three hundred different numbers, 1 to 300.
    The day's orders say 40 and there is no row, so every one of them begins with its own look."""
    orders = OpStore(physical=lambda: NOON)
    orders.append([numbered(n) for n in range(1, 41)])
    hubs = [Hub(scratch, orders) for _ in range(6)]
    given: list[list[int]] = [[] for _ in hubs]
    go = threading.Barrier(len(hubs))

    def take(nth: int) -> None:
        go.wait(timeout=30)
        for _ in range(50):
            given[nth].append(hubs[nth].numbers.next())

    workers = [threading.Thread(target=take, args=(nth,)) for nth in range(len(hubs))]
    try:
        for worker in workers:
            worker.start()
        for worker in workers:
            worker.join(timeout=120)
        assert not any(worker.is_alive() for worker in workers)
    finally:
        for hub in hubs:
            hub.close()
    everything = sorted(n for mine in given for n in mine)
    assert everything == list(range(41, 341))
    assert all(mine == sorted(mine) for mine in given)  # and nobody was ever handed a lower one than before
    assert kept(scratch) == {DAY: 340}


@pytest.mark.parametrize(
    "door",
    [
        "refuses writes",
        pytest.param(
            "a real standby",
            marks=pytest.mark.skipif(not STANDBY, reason="set POS_TEST_STANDBY_URL to a streaming standby"),
        ),
    ],
)
def test_a_hub_that_may_not_write_gives_no_number_and_says_it_is_the_standby(scratch: Scratch, door: str):
    primary = Hub(scratch)
    try:
        assert [primary.numbers.next() for _ in range(3)] == [1, 2, 3]
        if door == "a real standby":
            assert STANDBY is not None
            following = Scratch(scratch.name, STANDBY)
            assert has_followed(following)
            url = following.url
        else:
            url = scratch.read_only
        standby = Hub(scratch, url=url)
        try:
            for _ in range(2):  # and the same the next time: nothing was remembered wrongly
                with pytest.raises(ReadOnlyError, match="standby"):
                    standby.numbers.next()
        finally:
            standby.close()
        assert kept(scratch) == {DAY: 3}
        assert primary.numbers.next() == 4  # the hub in charge counts on as if nobody had asked
    finally:
        primary.close()


def test_a_hub_that_was_refused_a_number_looks_through_the_days_orders_again(scratch: Scratch):
    """It had looked through the day's orders and counted from the row since. Then its database took no
    writes for a while (the other hub was in charge), and the day's orders went on past the row meanwhile
    (numbered by a build that counts in memory, or the row came back with a backup). In charge again it
    went on from the row without another look, and gave a number an order of the day already had.
    PR #261, review."""
    orders = OpStore(physical=lambda: NOON)
    hub = Hub(scratch, orders)
    writes, reads = hub.numbers._pool, db.pool(scratch.read_only)
    try:
        assert [hub.numbers.next(), hub.numbers.next()] == [1, 2]
        hub.numbers._pool = reads
        with pytest.raises(ReadOnlyError, match="standby"):
            hub.numbers.next()
        orders.append([numbered(n) for n in range(1, 8)])  # what the day came to while it could not count
        hub.numbers._pool = writes
        assert [hub.numbers.next(), hub.numbers.next()] == [8, 9]
    finally:
        hub.numbers._pool = writes
        reads.close()
        hub.close()
    assert kept(scratch) == {DAY: 9}


def test_a_standby_of_a_hub_from_before_this_table_says_it_is_the_standby_too(scratch: Scratch):
    """Its database has no `order_number` (the primary has not been updated) and takes no writes: the answer
    is "the standby" (503, try the other hub), not "no such table" (a fault of this hub where there is none)."""
    scratch.run(BEFORE)
    shape = scratch.shape()
    hub = Hub(scratch, url=scratch.read_only)
    try:
        for _ in range(2):
            with pytest.raises(ReadOnlyError, match="standby"):
                hub.numbers.next()
    finally:
        hub.close()
    assert scratch.written() == [] and scratch.shape() == shape


def test_the_same_hub_once_it_took_over_brings_the_table_and_counts_on_from_the_orders(scratch: Scratch, monkeypatch):
    """Promoted while it ran: the first number finds no table, the database is brought up to date, and the
    day goes on after the numbers the hub before gave."""
    scratch.run(BEFORE)
    orders = OpStore(physical=lambda: NOON)
    orders.append([numbered(n) for n in range(1, 8)])
    with the_build_before(monkeypatch):  # it started as a standby: nothing was applied then
        hub = Hub(scratch, orders)
    try:
        assert scratch.written() == [] and "order_number" not in scratch.tables()
        assert hub.numbers.next() == 8
    finally:
        hub.close()
    assert kept(scratch) == {DAY: 8}


def test_a_standby_looks_through_no_orders_for_a_number_it_cannot_give(scratch: Scratch):
    """A screen that tries the standby with every order of a busy night costs it one small question each
    time, not a look through the night."""

    class Following(OpStore):
        role = "replica"
        looked = 0

        def index(self, **when):  # type: ignore[no-untyped-def]
            self.looked += 1
            return super().index(**when)

    orders = Following(physical=lambda: NOON)
    hub = Hub(scratch, orders, url=scratch.read_only)
    try:
        with pytest.raises(ReadOnlyError):
            hub.numbers.next()
        assert orders.looked == 0
    finally:
        hub.close()


# The hub itself ---------------------------------------------------------------------------------------------


def takeout(client, order_id: str, at: int):  # type: ignore[no-untyped-def]
    op = {
        "op_id": f"{order_id}-a",
        "order_id": order_id,
        "hlc": str(HLC(at, 0, "mac1")),
        "device": "mac1",
        "kind": "create",
        "data": {"order_type": "takeout", "channel": "counter"},
    }
    return client.post(f"/orders/{order_id}/ops", json=[op])


def test_a_hub_on_a_database_counts_in_it_and_a_hub_without_one_in_memory(scratch: Scratch, monkeypatch):
    assert type(default_numbers(OpStore())) is OrderNumbers  # no DATABASE_URL: a test, a laptop
    with a_hub_on(scratch, monkeypatch) as client:
        assert isinstance(client.app.state.numbers, PgOrderNumbers)
        now = client.app.state.store.now_ms()
        assert takeout(client, "t1", now).json()["refused"] == []
        assert takeout(client, "t2", now + 1).json()["refused"] == []
        assert [client.app.state.store.view(order).fields["order_no"] for order in ("t1", "t2")] == [1, 2]
    assert list(kept(scratch).values()) == [2]
    with a_hub_on(scratch, monkeypatch) as client:  # the hub after a restart
        now = client.app.state.store.now_ms()
        assert takeout(client, "t3", now + 2).json()["refused"] == []
        assert client.app.state.store.view("t3").fields["order_no"] == 3


def test_an_order_sent_to_a_standby_hub_is_refused_as_before_and_takes_no_number(scratch: Scratch, monkeypatch):
    """The number is asked for before the order is written. On a standby that asking is refused now, and the
    screen must hear what it heard when the order itself was: 503 `read_only`, try the other hub."""
    with a_hub_on(scratch, monkeypatch) as client:
        now = client.app.state.store.now_ms()
        assert takeout(client, "t1", now).json()["refused"] == []
        app = client.app
        standby = PgOpStore(scratch.read_only)
        numbers = PgOrderNumbers(scratch.read_only, standby)
        try:
            real = (app.state.store, app.state.numbers)
            app.state.store, app.state.numbers = standby, numbers
            refused = takeout(client, "t2", now + 1)
            assert (refused.status_code, refused.json()["detail"]) == (503, {"error": "read_only"})
            app.state.store, app.state.numbers = real
        finally:
            numbers.close()
            standby.close()
        assert takeout(client, "t3", now + 2).json()["refused"] == []
        assert app.state.store.view("t3").fields["order_no"] == 2
    assert list(kept(scratch).values()) == [2]


# A number is taken by an order that is stored -----------------------------------------------------------------


class PowerCut(RuntimeError):
    """The hub stopped in the middle of storing an order."""


def test_a_number_whose_order_was_not_stored_after_all_is_the_next_orders(scratch: Scratch, monkeypatch):
    """The number and the order are one transaction: a step that is cut short after the number was taken
    (the power, a fault) leaves the day's row where it was. Taken in a statement of its own, the number
    was gone, and the day read 1, 3."""
    with a_hub_on(scratch, monkeypatch) as client:
        now = client.app.state.store.now_ms()
        assert takeout(client, "t1", now).json()["refused"] == []
        whole = PgOpStore._index_orders

        def cut(self, conn, order_ids):  # type: ignore[no-untyped-def]
            raise PowerCut("after the order and its number, before the step was done")

        with monkeypatch.context() as patch:
            patch.setattr(PgOpStore, "_index_orders", cut)
            with pytest.raises(PowerCut):
                takeout(client, "t2", now + 1)
        assert PgOpStore._index_orders is whole
        assert list(kept(scratch).values()) == [1] and "t2-a" not in client.app.state.store
        assert takeout(client, "t2", now + 1).json()["accepted"] == ["t2-a"]  # the screen sends it again
        assert takeout(client, "t3", now + 2).json()["refused"] == []
        assert [client.app.state.store.view(order).fields["order_no"] for order in ("t1", "t2", "t3")] == [1, 2, 3]
    assert list(kept(scratch).values()) == [3]


def test_an_order_refused_for_its_clock_leaves_the_days_row_alone(scratch: Scratch, monkeypatch):
    with a_hub_on(scratch, monkeypatch) as client:
        now = client.app.state.store.now_ms()
        assert takeout(client, "t1", now).json()["refused"] == []
        for _ in range(3):
            refused = takeout(client, "t2", now + HOUR)  # a screen whose clock is an hour ahead, asking again
            assert (refused.status_code, refused.json()["detail"]["error"]) == (422, "clock_drift")
        assert list(kept(scratch).values()) == [1]
        assert takeout(client, "t2", now + 1).json()["refused"] == []
        assert client.app.state.store.view("t2").fields["order_no"] == 2


def test_one_order_stored_by_six_programs_at_the_same_moment_takes_one_number(scratch: Scratch):
    """The same `create` reaches six programs on one database at once (a screen that sent it again, to the
    same hub and to the other one): one of them stores it, and one number is taken. Then each stores an
    order of its own, all at once: six numbers, none twice, none left out."""

    class Program:
        def __init__(self) -> None:
            self.orders = PgOpStore(scratch.url, physical=lambda: NOON)
            self.numbers = PgOrderNumbers(scratch.url, self.orders, now_ms=lambda: NOON)

        def store(self, create: Op) -> list[Op]:
            ops, number = number_orders(self.numbers, [create])
            return self.orders.append(ops, number=number)

        def close(self) -> None:
            self.numbers.close()
            self.orders.close()

    def to_go(order_id: str) -> Op:
        data = {"order_type": "takeout", "channel": "counter"}
        return Op(f"{order_id}-a", order_id, HLC(NOON, 0, "mac1"), "mac1", "create", data)

    def at_once(creates: list[Op]) -> list[list[Op]]:
        stored: list[list[Op]] = [[] for _ in programs]
        go = threading.Barrier(len(programs))

        def run(nth: int) -> None:
            go.wait(timeout=30)
            stored[nth] = programs[nth].store(creates[nth])

        workers = [threading.Thread(target=run, args=(nth,)) for nth in range(len(programs))]
        for worker in workers:
            worker.start()
        for worker in workers:
            worker.join(timeout=120)
        assert not any(worker.is_alive() for worker in workers)
        return stored

    programs = [Program() for _ in range(6)]
    try:
        same = at_once([to_go("t1")] * 6)
        assert sorted(len(mine) for mine in same) == [0, 0, 0, 0, 0, 1]
        assert kept(scratch) == {DAY: 1} and programs[0].orders.view("t1").fields["order_no"] == 1
        own = at_once([to_go(f"u{nth}") for nth in range(6)])
        assert sorted(mine[0].data["order_no"] for mine in own) == [2, 3, 4, 5, 6, 7]
        assert kept(scratch) == {DAY: 7}
    finally:
        for program in programs:
            program.close()
