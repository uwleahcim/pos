"""The index of the log: which orders there are, where each stands and whether it changed, without replaying
anything. The screens ask for the open orders every two seconds, so those reads must cost the same however
long the history is. Both stores keep one; the PostgreSQL tests need POS_TEST_DATABASE_URL."""

from __future__ import annotations

import os

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.orders.callers import last_order
from pos.orders.numbers import OrderNumbers
from pos.sync import oplog
from pos.sync.oplog import OpStore, OrderEntry, OrderState
from pos.sync.views import DISH_BYTES, Views

from .conftest import T0, make_op

DSN = os.environ.get("POS_TEST_DATABASE_URL")
NOW = T0 + 100 * 3_600_000  # the stores' clock: a hundred hours after the first stamp


def _postgres():
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    return PgOpStore(DSN, physical=lambda: NOW)


@pytest.fixture(params=["memory", "postgres"])
def store(request):
    if request.param == "memory":
        yield OpStore(physical=lambda: NOW)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    pg = _postgres()
    yield pg
    pg.close()


@pytest.fixture
def pg():
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    store = _postgres()
    yield store
    store.close()


@pytest.fixture
def replays(monkeypatch):
    """How many orders were replayed from their operations, in either store."""
    from pos.sync import pgstore

    count = [0]
    real = oplog.replay

    def counted(ops, order_id=None):
        count[0] += 1
        return real(ops, order_id)

    monkeypatch.setattr(oplog, "replay", counted)
    monkeypatch.setattr(pgstore, "replay", counted)
    return count


def day(store, orders: int, *, closed: bool = True, at: int = 0, prefix: str = "o") -> None:
    """`orders` checks of two dishes each, opened one second apart from `at` ms after T0."""
    for i in range(orders):
        order_id, t = f"{prefix}{i}", at + i * 1_000
        ops = [
            make_op("create", order_id, at=t, table=i + 1),
            make_op("add_line", order_id, at=t + 1, line_id="L1", item="Tsingtao", qty=2),
            make_op("add_line", order_id, at=t + 2, line_id="L2", item="Rolls"),
        ]
        if closed:
            ops.append(make_op("close", order_id, at=t + 3))
        store.append(ops)


def test_the_index_knows_where_each_order_stands(store):
    assert store.index() == [] and store.entry("o1") is None and store.view("o1") is None
    store.append([make_op("create", "o1", at=0, table=4), make_op("add_line", "o1", at=1, line_id="L1", item="Tea")])
    store.append([make_op("create", "o2", at=5_000, table=7), make_op("close", "o2", at=6_000)])
    store.append([make_op("create", "o3", at=7_000, table=9), make_op("void_order", "o3", at=8_000)])

    assert [(e.order_id, e.status) for e in store.index()] == [("o1", "open"), ("o2", "closed"), ("o3", "void")]
    one = store.entry("o1")
    assert isinstance(one, OrderEntry) and (one.first_ms, one.last_ms, one.version) == (T0, T0 + 1, 2)
    assert [e.order_id for e in store.index(status="open")] == ["o1"]
    assert [e.order_id for e in store.index(status="closed")] == ["o2"]
    assert [e.order_id for e in store.index(opened_since=T0 + 5_000)] == ["o2", "o3"]
    assert [e.order_id for e in store.index(active_since=T0 + 6_001)] == ["o3"]
    assert [e.order_id for e in store.index(status="closed", active_since=T0 + 2)] == ["o2"]
    assert store.index(status="open", opened_since=T0 + 1) == []

    # an order's row moves when the order does, and only then
    two = store.entry("o2")
    store.append([make_op("reopen", "o2", at=9_000)])
    assert store.entry("o1") == one and store.entry("o2") != two
    assert (store.entry("o2").status, store.entry("o2").last_ms, store.entry("o2").version) == ("open", T0 + 9_000, 7)
    assert [e.order_id for e in store.index(status="open")] == ["o1", "o2"]
    # an operation stamped before the ones already there (a terminal back from an outage) counts all the same
    store.append([make_op("add_line", "o1", at=-5, line_id="L0", item="Soup")])
    assert (store.entry("o1").first_ms, store.entry("o1").last_ms, store.entry("o1").version) == (T0 - 5, T0 + 1, 8)


def test_an_order_is_replayed_once_per_change(store, replays):
    day(store, 3, closed=False)
    entries = store.index(status="open")
    replays[0] = 0
    first = store.views(entries)
    assert [s.order_id for s in first] == ["o0", "o1", "o2"] and len(first[0].lines) == 2
    again = store.views(store.index(status="open"))
    assert all(a is b for a, b in zip(first, again, strict=True))  # the very same replays: nothing was read again
    assert store.view("o1") is first[1]
    assert replays[0] <= 3  # the memory store had them from working out the index

    store.append([make_op("add_line", "o1", at=50_000, line_id="L3", item="Tea")])
    replays[0] = 0
    after = store.views(store.index(status="open"))
    assert after[0] is first[0] and after[2] is first[2]
    assert after[1] is not first[1] and len(after[1].lines) == 3 and len(first[1].lines) == 2
    assert replays[0] <= 2  # the changed order (and its index row), nothing else

    # `state` stays the caller's own copy: changing it changes nothing anyone else reads
    own = store.state("o1")
    assert own is not after[1] and own.snapshot() == after[1].snapshot()
    oplog.apply(own, make_op("close", "o1", at=60_000))
    assert store.view("o1").status == "open"
    # rows read before a change still get the order as it stands now
    assert len(store.views(entries)[1].lines) == 3


def test_reading_the_open_orders_does_not_grow_with_the_history(pg, replays):
    """A month of closed checks behind tonight's open ones: the polls replay the open ones once, then nothing."""
    from pos.sync.pgstore import PgOpStore

    day(pg, 60, at=0)
    day(pg, 4, closed=False, at=90 * 3_600_000, prefix="open")
    pg.close()
    again = PgOpStore(DSN, physical=lambda: NOW)  # the hub restarts: nothing is kept in memory
    try:
        client = TestClient(create_app(again))
        replays[0] = 0
        listed = client.get("/orders", params={"status": "open"}).json()["orders"]
        assert sorted(o["order_id"] for o in listed) == ["open0", "open1", "open2", "open3"]
        assert replays[0] == 4
        floor = client.get("/floor").json()
        assert sorted(check["order_id"] for checks in floor["status"].values() for check in checks) == [
            "open0",
            "open1",
            "open2",
            "open3",
        ]
        assert client.get("/orders/open2").json()["fields"] == {"table": 3}
        assert client.get("/orders/open2/check").json()["lines"][0]["name"] == "Tsingtao"
        assert client.get("/orders", params={"status": "open"}).json()["orders"] == listed
        assert replays[0] == 4  # the floor, one order, its check and the list again: all from the same replays
    finally:
        again.close()


def test_open_checks_are_remembered_however_many_there_are(store, replays):
    """Checks nobody closes pile up, and every screen reads all of them at every change: more of them than
    the memory keeps of other orders are still read from the log once and no more (a hub with 3,000 open
    checks and room for 2,048 read 952 of them again at every asking, for every screen)."""
    store._views = Views(keep=4)  # room for four orders that are not open
    day(store, 6, closed=False)
    first = store.views(store.index(status="open"))
    replays[0] = 0
    again = store.views(store.index(status="open"))
    assert replays[0] == 0
    assert all(a is b for a, b in zip(first, again, strict=True))  # the very same replays


def test_the_list_the_floor_and_the_kitchen_read_no_open_check_twice(store, replays):
    store._views = Views(keep=4)
    day(store, 6, closed=False)
    store.append([make_op("fire", f"o{i}", at=20_000 + i, course="*") for i in range(6)])
    client = TestClient(create_app(store))
    reads = [("/orders", {"hours": 24, "brief": True}), ("/floor", {}), ("/kitchen/screen", {"stations": "wok"})]
    for path, params in reads:
        assert client.get(path, params=params).status_code == 200
    assert len(client.get("/orders", params={"status": "open"}).json()["orders"]) == 6
    replays[0] = 0
    for path, params in reads * 2:
        assert client.get(path, params=params).status_code == 200
    assert replays[0] == 0


def test_the_memory_of_open_checks_has_a_ceiling_by_what_they_weigh(pg, replays):
    """Past the ceiling the least recently read are let go and are read from the log again when asked for:
    slower, and no more memory. A check weighs by its dishes, so the ceiling is one of bytes, not of checks."""
    one = Views.weight(oplog.replay(_two_dishes("x")))
    assert one == Views.weight(OrderState("none")) + 2 * DISH_BYTES
    pg._views = Views(keep=4, open_bytes=3 * one)  # room for three open checks of two dishes
    day(pg, 6, closed=False)
    first = pg.views(pg.index(status="open"))
    assert len(pg._views) == 3
    replays[0] = 0
    again = pg.views(pg.index(status="open"))
    assert replays[0] == 3 and sum(a is b for a, b in zip(first, again, strict=True)) == 3
    assert [s.snapshot() for s in again] == [s.snapshot() for s in first]
    # a bigger check takes the room of more than one small one
    pg.append([make_op("add_line", "o5", at=30_000 + i, line_id=f"M{i}", item="Tea") for i in range(4)])
    pg.views(pg.index(status="open"))
    assert len(pg._views) == 1
    replays[0] = 0
    assert [len(s.lines) for s in pg.views(pg.index(status="open"))] == [2, 2, 2, 2, 2, 6]
    assert replays[0] == 5  # the check of six dishes alone fills the room of three of two


def test_a_check_that_was_closed_is_not_remembered_as_an_open_one(pg):
    """The open checks are kept beside the others and past their number, so what is among them has to leave
    when it is no longer open, also when nobody asks for it again: the index's list of the open orders says
    which are."""
    pg._views = Views(keep=4)
    day(pg, 6, closed=False)
    assert len(pg.views(pg.index(status="open"))) == 6 and len(pg._views) == 6
    pg.append([make_op("close", f"o{i}", at=40_000 + i) for i in range(5)])
    assert len(pg.views(pg.index(status="open"))) == 1
    assert len(pg._views) == 1  # the five closed ones are let go, though nobody read them again
    assert len(pg.views(pg.index())) == 6
    assert len(pg._views) == 5  # the open one, and four of the others as before


def _two_dishes(order_id: str) -> list:
    return [
        make_op("create", order_id, table=1),
        make_op("add_line", order_id, at=1, line_id="L1", item="Tsingtao", qty=2),
        make_op("add_line", order_id, at=2, line_id="L2", item="Rolls"),
    ]


def test_a_log_written_before_the_index_is_indexed_when_the_hub_starts(pg):
    import psycopg

    from pos.sync.pgstore import PgOpStore

    day(pg, 3)
    pg.append([make_op("create", "late", at=9_000, table=2)])
    want = pg.index()
    pg.close()
    with psycopg.connect(DSN) as conn:  # as a build without the index left it
        conn.execute("DROP TABLE orders, schema_migrations")
    again = PgOpStore(DSN, physical=lambda: NOW)
    try:
        assert again.index() == want and [e.order_id for e in again.index(status="open")] == ["late"]
    finally:
        again.close()
    with psycopg.connect(DSN) as conn:  # an older build ran for a while after the index was made
        conn.execute("DELETE FROM orders WHERE order_id = 'o1'")
        conn.execute("UPDATE orders SET status = 'open', version = 1 WHERE order_id = 'o2'")
    healed = PgOpStore(DSN, physical=lambda: NOW)
    try:
        assert healed.index() == want
    finally:
        healed.close()


def test_the_day_s_lookups_read_the_day_only(pg, replays):
    """The order number picks up where the day was and a caller's last order is today's: neither replays the
    days before."""
    from datetime import date

    from pos import localtime

    day(pg, 30, at=0)  # an earlier day
    start = 72 * 3_600_000
    today: date = localtime.day_of(T0 + start)
    for i, phone in enumerate(["781 555 0101", "781 555 0102"]):
        pg.append([make_op("create", f"t{i}", at=start + i, order_no=i + 1, phone=phone, order_type="takeout")])
    pg._views = Views()  # as after a restart
    replays[0] = 0
    assert OrderNumbers(pg, now_ms=lambda: T0 + start + 2).next() == 3
    assert replays[0] == 2
    assert last_order(pg, "(781) 555-0102", day=today).order_id == "t1"
    assert last_order(pg, "781 555 0199", day=today) is None
    assert replays[0] == 2


def test_the_index_keeps_each_order_s_phone_number_by_its_digits(store):
    """A caller's earlier orders are found from the index, however old and however the number was typed."""
    store.append(
        [
            make_op("create", "a", at=0, order_type="takeout", phone="+1 (781) 555-0101"),
            make_op("create", "b", at=1_000, order_type="takeout", phone="781 555 0101"),
            make_op("create", "c", at=2_000, order_type="takeout", phone="781-555-0102"),
            make_op("create", "d", at=3_000, table="12"),
        ]
    )
    assert [e.order_id for e in store.index(phone="7815550101")] == ["a", "b"]
    assert store.entry("d").phone == "" and store.index(phone="7815550199") == []
    # a number given later, and one taken off again
    store.append(
        [make_op("set_field", "d", at=4_000, phone="781 555 0102"), make_op("set_field", "a", at=5_000, phone="")]
    )
    assert [e.order_id for e in store.index(phone="7815550102")] == ["c", "d"]
    assert [e.order_id for e in store.index(phone="7815550101")] == ["b"]
    assert [e.order_id for e in store.index(phone="7815550102", status="open", opened_since=T0 + 2_500)] == ["d"]


def test_an_index_made_before_phone_numbers_were_kept_is_worked_out_again_once(pg):
    import psycopg

    from pos.sync.pgstore import PgOpStore

    day(pg, 3)
    pg.append([make_op("create", "t1", at=10_000, order_type="takeout", phone="781 555 0101")])
    want = pg.index()
    with psycopg.connect(DSN) as conn:  # the index as an older build made it, before there were migrations
        conn.execute("ALTER TABLE orders DROP COLUMN phone")
        conn.execute("DROP TABLE schema_migrations")
    updated = PgOpStore(DSN, physical=lambda: NOW)
    try:
        assert updated._indexed  # read from the index, not around it
        assert updated.index() == want
        assert [e.order_id for e in updated.index(phone="7815550101")] == ["t1"]
    finally:
        updated.close()


@pytest.mark.any_operation  # times that are no time at all, to see the index keeps them as none
def test_the_index_keeps_the_time_each_order_is_promised_for(store):
    """The orders rung for a day are found from the index, whatever has happened to them since: an order
    paid and closed the day it was rung is still a sale of the day it is for (the day's report)."""
    hour = 3_600_000
    wanted = (T0 + 48 * hour, T0 + 72 * hour)  # from, and up to
    store.append(
        [
            make_op("create", "a", at=0, order_type="takeout", promised_at=T0 + 50 * hour),
            make_op("create", "b", at=1_000, order_type="takeout", promised_at=T0 + 60 * hour),
            make_op("create", "c", at=2_000, order_type="takeout"),
            make_op("create", "d", at=3_000, table="12"),
            make_op("create", "e", at=4_000, order_type="takeout", promised_at=T0 + 47 * hour),
        ]
    )
    assert [e.order_id for e in store.index(promised=wanted)] == ["a", "b"]
    assert (store.entry("a").promised_ms, store.entry("c").promised_ms) == (T0 + 50 * hour, None)
    # closed is found like open; a time moved, given later or taken off moves the order; the end is not in it
    store.append(
        [
            make_op("close", "a", at=5_000),
            make_op("set_field", "b", at=6_000, promised_at=T0 + 72 * hour),
            make_op("set_field", "c", at=7_000, promised_at=T0 + 48 * hour),
        ]
    )
    assert [e.order_id for e in store.index(promised=wanted)] == ["a", "c"]
    assert [e.order_id for e in store.index(promised=wanted, status="open")] == ["c"]
    assert [e.order_id for e in store.index(promised=wanted, active_since=T0 + 6_500)] == ["c"]
    store.append([make_op("set_field", "c", at=8_000, promised_at=None)])
    assert [e.order_id for e in store.index(promised=wanted)] == ["a"]
    assert store.index(promised=(T0 + 80 * hour, T0 + 90 * hour)) == []
    # what is no time at all is kept as none, and the order is indexed all the same
    for i, nonsense in enumerate([True, "soon", -5, 0, 10**30]):
        store.append([make_op("create", f"n{i}", at=9_000 + i, order_type="takeout", promised_at=nonsense)])
        assert store.entry(f"n{i}").promised_ms is None
    assert [oplog.promised_ms(n) for n in (float("inf"), float("nan"), None, 1.5e12)] == [None, None, None, 1.5e12]
    assert [e.order_id for e in store.index(promised=(0, 10**15))] == ["a", "b", "e"]


def test_an_index_made_before_promised_times_were_kept_is_worked_out_again_once(pg):
    import psycopg

    from pos.sync.pgstore import PgOpStore

    hour = 3_600_000
    day(pg, 3)
    pg.append(
        [
            make_op("create", "t1", at=10_000, order_type="takeout", promised_at=T0 + 50 * hour),
            make_op("close", "t1", at=11_000),
        ]
    )
    want = pg.index()
    with psycopg.connect(DSN) as conn:  # the index as an older build made it, before there were migrations
        conn.execute("ALTER TABLE orders DROP COLUMN promised_ms")
        conn.execute("DROP TABLE schema_migrations")
    updated = PgOpStore(DSN, physical=lambda: NOW)
    try:
        assert updated._indexed  # read from the index, not around it
        assert updated.index() == want
        assert [e.order_id for e in updated.index(promised=(T0 + 48 * hour, T0 + 72 * hour))] == ["t1"]
    finally:
        updated.close()
    again = PgOpStore(DSN, physical=lambda: NOW)  # the next start has nothing to do
    try:
        assert again.index() == want
    finally:
        again.close()


# --- audit of 2026-11-29, 4.2: a past day's orders, a batch that is refused, many writers at once -----------


def test_the_index_reads_the_orders_opened_before_a_moment(store):
    day(store, 5)  # opened at T0, a second later, and so on
    assert [e.order_id for e in store.index(opened_until=T0 + 2_000)] == ["o0", "o1"]  # up to it, not at it
    assert [e.order_id for e in store.index(opened_since=T0 + 1_000, opened_until=T0 + 3_000)] == ["o1", "o2"]
    assert store.index(opened_until=T0) == []
    store.append([make_op("create", "open", at=1_500, table=30)])
    assert [e.order_id for e in store.index(status="open", opened_until=T0 + 2_000)] == ["open"]
    assert [e.order_id for e in store.index(status="closed", opened_until=T0 + 2_000)] == ["o0", "o1"]


def test_an_older_day_s_list_reads_that_day_and_not_every_day_since(store):
    """`GET /orders?day=` read every order opened from that day to this one, and threw the later ones away."""
    from datetime import date

    from pos import localtime

    first = localtime.service_day_of(T0)  # the day whose service the first order was opened in
    start, end = localtime.service_day(first)
    assert start <= T0 < T0 + 4_000 < end < T0 + 24 * 3_600_000
    day(store, 4, at=0)  # that day's
    for later in range(1, 4):  # and three days of orders since
        day(store, 6, at=later * 24 * 3_600_000, prefix=f"d{later}-")
    read: list[int] = []  # how many orders each look at the index for a day's orders brought back
    real = store.index

    def counted(**how):
        found = real(**how)
        if "opened_since" in how:
            read.append(len(found))
        return found

    store.index = counted
    c = TestClient(create_app(store))
    listed = c.get("/orders", params={"day": date.isoformat(first), "brief": True}).json()["orders"]
    assert sorted(order["order_id"] for order in listed) == ["o0", "o1", "o2", "o3"]
    assert read == [4]


def test_a_batch_with_an_operation_the_store_refuses_stores_none_of_it(store):
    """The store in memory took the operations before the one it refused, and then said no to the batch:
    the screen sends the batch again and the store (as PostgreSQL always did) must not hold half of it."""
    from dataclasses import replace

    from pos.sync.hlc import HLC
    from pos.sync.oplog import ClockDriftError

    good = make_op("create", "o1", at=0, table=4)
    unknown = replace(make_op("add_line", "o1", at=1, line_id="L1", item="Tea"), kind="no_such_thing")
    with pytest.raises(ValueError, match="unknown op kind"):
        store.append([good, unknown])
    assert good.op_id not in store and len(store) == 0 and store.index() == [] and store.for_order("o1") == []
    ahead = replace(make_op("add_line", "o1", at=1, line_id="L1", item="Tea"), hlc=HLC(NOW + 3_600_000, 0, "a"))
    with pytest.raises(ClockDriftError):
        store.append([good, ahead])
    assert good.op_id not in store and len(store) == 0 and store.cursor == 0
    assert store.append([good]) == [good] and store.cursor == 1


def test_many_writers_at_once_leave_the_store_in_memory_whole():
    """Eight screens send the same operations at the same moment (each sends again what was not answered):
    every operation is stored once, and the cursor and the index agree with the log."""
    import sys
    import threading

    store = OpStore(physical=lambda: NOW)
    ops = [make_op("create", f"o{n % 40}", at=n, table=n) for n in range(2_000)]
    together = threading.Barrier(8)
    was = sys.getswitchinterval()
    sys.setswitchinterval(1e-6)  # the threads change places as often as Python lets them
    try:

        def send() -> None:
            together.wait(10)
            for at in range(0, len(ops), 5):
                store.append(ops[at : at + 5])

        threads = [threading.Thread(target=send) for _ in range(8)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(60)
    finally:
        sys.setswitchinterval(was)
    stored = store.since(0)
    assert len(stored) == len({op.op_id for op in stored}) == len(ops) == store.cursor
    for order_id in store.order_ids():
        newest = max(at for at, op in enumerate(stored, start=1) if op.order_id == order_id)
        assert store.entry(order_id).version == newest
        assert [op.op_id for op in store.for_order(order_id)] == [op.op_id for op in stored if op.order_id == order_id]


class _Told:
    """A pool that remembers what its connections were told, in the order they were told it, and who it was
    that told them (`who`, set by whoever knows)."""

    def __init__(self, pool) -> None:
        self._pool = pool
        self.who = "the store"
        self.told: list[tuple[str, str]] = []

    def close(self) -> None:
        self._pool.close()

    def connection(self, *args, **kwargs):
        from contextlib import contextmanager

        pool = self

        class Listening:
            def __init__(self, conn) -> None:
                self._conn = conn

            def execute(self, sql, *more, **how):
                pool.told.append((pool.who, " ".join(str(sql).split())))
                return self._conn.execute(sql, *more, **how)

            def __getattr__(self, name):
                return getattr(self._conn, name)

        @contextmanager
        def held():
            with self._pool.connection(*args, **kwargs) as conn:
                yield Listening(conn)

        return held()


def test_the_log_s_tables_are_made_by_one_hub_at_a_time(pg, monkeypatch):
    """Two programs that start on one database at the same moment (the hub and `hubctl`, two workers) both
    made the tables, each before it held the lock that keeps the writers apart: PostgreSQL lets one of two
    `CREATE TABLE IF NOT EXISTS` at once fail. The tables are the migrations' to make now, under a lock of
    their own (tests/migrations/test_runner.py has two programs at once); the store makes none, on a
    database that is up to date and on one that is not, and levels its index under the writers' lock."""
    import re

    import psycopg

    from pos import migrations

    listening = _Told(pg._pool)
    pg._pool = listening
    bring = migrations.migrate

    def brought(source, steps=None):
        """The migrations at work for the store: what is said meanwhile is theirs, said by name and not
        guessed from how a statement begins."""
        listening.who = "the migrations"
        try:
            return bring(source, steps)
        finally:
            listening.who = "the store"

    monkeypatch.setattr(migrations, "migrate", brought)
    makes = re.compile(r"\b(CREATE|ALTER|DROP)\s+(TABLE|(UNIQUE\s+)?INDEX|TYPE)\b", re.IGNORECASE)
    for behind in (False, True):
        if behind:
            with psycopg.connect(DSN) as conn:  # a standby of an older hub, promoted since this one started
                conn.execute("DROP TABLE orders, schema_migrations")
        listening.told.clear()
        pg._indexed = False
        assert pg._ensure_index() is True
        ours = [said for who, said in listening.told if who == "the store"]
        theirs = [said for who, said in listening.told if who == "the migrations"]
        assert ours and not [said for said in ours if makes.search(said)]  # wherever in a statement it stood
        # (and a table being made is heard here: on the database that was behind, the migrations made them)
        assert bool([said for said in theirs if makes.search(said)]) is behind
        lock = next(at for at, said in enumerate(ours) if "pg_advisory_xact_lock" in said)
        level = next(at for at, said in enumerate(ours) if said.startswith("SELECT o.order_id"))
        assert lock < level
    assert pg.index() == []  # and the index that was dropped is there again
