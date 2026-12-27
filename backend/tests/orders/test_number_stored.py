"""A to-go order's number is taken by the order that is stored, and by nothing else (docs/counter-mode.md,
"Order numbers").

The hub took the day's next number first and stored the order after. An order that was then not stored had
taken its number all the same. Two ways were seen in the shift test of 2026-12-25: a new order sent again
while its first copy was still on its way (the screen sends again after three seconds; the hub found both
copies new, gave each a number and stored one), and an order refused for its clock, which took a number at
every try. The shelf read 41, 42, 44, and somebody looked for a 43 that never was.

Now the log gives the number as it stores the order (`OpStore.append`, `number`): only an operation that is
new is asked about, inside the step that stores it. These hold that for the calls a screen makes, on both
versions of the count, and for both logs; tests/failover/test_order_numbers.py holds it for a hub whose
log and count are one database, where the number and the order are one transaction.
"""

from __future__ import annotations

import os
from datetime import date
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.api.ops import number_orders
from pos.menu.service import MenuService, load_definitions
from pos.orders.numbers import OrderNumbers, PgOrderNumbers
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import ClockDriftError, Op, OpStore
from pos.tax import massachusetts

from .. import both

kept_in = both.versions("order_number", hubs={"default_numbers": (OrderNumbers, PgOrderNumbers)})
"""Every test here is run on both versions of the count, and every hub it builds counts in the one the test
is about (tests/both.py). The tests of the log are run on both logs as well (`log`): four turns each, and
the one with both in PostgreSQL is a hub's, where the number is taken on the log's own connection."""

DSN = os.environ.get("POS_TEST_DATABASE_URL")
HOUR = 3_600_000
DAY = date(2027, 1, 15)
OPENS, _ = localtime.service_day(DAY)
EVENING = OPENS + 17 * HOUR  # 9 in the evening


class OnItsWay(OpStore):
    """A log that is asked about an operation before another call has stored it: `unseen` are the
    operations it holds and says it does not, as it said when the second copy of the call asked."""

    unseen: frozenset[str] = frozenset()

    def __contains__(self, op_id: str) -> bool:
        return op_id not in self.unseen and super().__contains__(op_id)


def hub(store: OpStore) -> TestClient:
    return TestClient(
        create_app(
            store,
            menu=MenuService(load_definitions("restaurant")),
            taxes=massachusetts(),
            printing=PrintService([]),
            location="China Sky",
            today=lambda: DAY,
            settings=SettingStore(),
        )
    )


def to_go(order_id: str, at: int = EVENING) -> dict[str, Any]:
    """The `create` of a to-go order as a screen sends it, stamped at `at`."""
    return {
        "op_id": f"{order_id}-a",
        "order_id": order_id,
        "hlc": str(HLC(at, 0, "t1")),
        "device": "t1",
        "kind": "create",
        "data": {"order_type": "takeout", "channel": "counter", "customer_name": "Linda"},
    }


def sent(c: TestClient, create: dict[str, Any]) -> Any:
    return c.post(f"/orders/{create['order_id']}/ops", json=[create])


def number_of(c: TestClient, order_id: str) -> int:
    return c.get(f"/orders/{order_id}").json()["fields"]["order_no"]


def test_a_new_order_sent_again_while_its_first_copy_is_on_its_way_takes_one_number():
    store = OnItsWay(physical=lambda: EVENING)
    c = hub(store)
    first = to_go("o1")
    assert sent(c, first).json()["accepted"] == ["o1-a"]
    # the screen's second copy asked the log before the first was stored, and is stored after it
    store.unseen = frozenset({"o1-a"})
    again = sent(c, first)
    assert again.status_code == 202 and again.json()["accepted"] == [] and again.json()["refused"] == []
    store.unseen = frozenset()
    assert sent(c, to_go("o2")).json()["accepted"] == ["o2-a"]
    assert (number_of(c, "o1"), number_of(c, "o2")) == (1, 2)


def test_an_order_refused_for_its_clock_takes_no_number():
    c = hub(OpStore(physical=lambda: EVENING))
    assert sent(c, to_go("o1")).json()["accepted"] == ["o1-a"]
    ahead = to_go("o2", EVENING + HOUR)  # the screen's clock is an hour ahead of the hub's
    for _ in range(3):  # and it asks again, as a screen does
        refused = sent(c, ahead)
        assert refused.status_code == 422 and refused.json()["detail"]["error"] == "clock_drift"
    assert sent(c, to_go("o2")).json()["accepted"] == ["o2-a"]  # stamped again by the hub's clock
    assert sent(c, to_go("o3")).json()["accepted"] == ["o3-a"]
    assert [number_of(c, order_id) for order_id in ("o1", "o2", "o3")] == [1, 2, 3]


# Beside the door's other rules ------------------------------------------------------------------------------
#
# The number is taken after every rule of the door has had its say: after what a screen said of the number
# was dropped (tests/orders/test_number_door.py), and after the hub put its own `reopen` into the batch
# (tests/orders/test_closed_check_reopens.py). These hold the three together.

BEER = {"variant_id": "TSINGTAO:bottle"}


def step(order_id: str, n: int, kind: str, **data: Any) -> dict[str, Any]:
    """The `n`th step of an order as a screen sends it, stamped `n` ms into the evening."""
    stamp = str(HLC(EVENING + n, 0, "t1"))
    return {"op_id": f"{order_id}-{n}", "order_id": order_id, "hlc": stamp, "device": "t1", "kind": kind, "data": data}


def beer(order_id: str, n: int) -> dict[str, Any]:
    return step(order_id, n, "add_line", line_id=f"L{n}", item="?", qty=1, request=BEER)


def test_an_order_and_its_first_dish_sent_again_while_on_their_way_take_one_number():
    """The app's first call for a to-go order carries its dishes too, so it is judged and stored one call
    at a time (the dish could land on a closed check): the second copy still found its `create` new before
    it waited its turn."""
    store = OnItsWay(physical=lambda: EVENING + 10)
    c = hub(store)
    batch = [step("o1", 0, "create", order_type="takeout", channel="counter"), beer("o1", 1)]
    first = c.post("/orders/o1/ops", json=batch).json()
    assert first["accepted"] == ["o1-0", "o1-1"] and first["refused"] == []
    store.unseen = frozenset({"o1-0", "o1-1"})
    again = c.post("/orders/o1/ops", json=batch)
    assert again.status_code == 202 and again.json()["accepted"] == [] and again.json()["refused"] == []
    store.unseen = frozenset()
    assert sent(c, to_go("o2", EVENING + 5)).json()["accepted"] == ["o2-a"]
    assert (number_of(c, "o1"), number_of(c, "o2")) == (1, 2)
    assert len(c.get("/orders/o1").json()["lines"]) == 1  # and the beer is on the check once


def test_an_order_the_hub_opens_again_in_the_batch_that_opens_it_takes_one_number():
    """A handheld out of reach: a to-go order was opened, closed, and a beer rung in after that. The hub
    puts a `reopen` of its own into the batch, and the log is asked about that step too: the order's
    `create` takes the day's next number, the hub's step takes none, and neither does the batch sent again."""
    store = OnItsWay(physical=lambda: EVENING + 10)
    c = hub(store)
    batch = [
        step("o1", 0, "create", order_type="takeout", channel="counter", order_no=44),  # (a screen's guess)
        beer("o1", 1),
        step("o1", 2, "close"),
        beer("o1", 3),
    ]
    first = c.post("/orders/o1/ops", json=batch).json()
    assert first["accepted"] == ["o1-0", "o1-1", "o1-2", "o1-3"] and first["refused"] == []
    (opened,) = first["reopened"]
    assert opened["after"] == "o1-3" and c.get("/orders/o1").json()["status"] == "open"
    held = {op.op_id: op for op in store.for_order("o1")}
    assert held["o1-0"].data["order_no"] == 1 and "order_no" not in held[opened["op_id"]].data
    store.unseen = frozenset(held)
    again = c.post("/orders/o1/ops", json=batch).json()
    assert again["accepted"] == [] and "reopened" not in again
    store.unseen = frozenset()
    assert sent(c, to_go("o2", EVENING + 5)).json()["accepted"] == ["o2-a"]
    assert (number_of(c, "o1"), number_of(c, "o2")) == (1, 2)


def test_a_screens_guess_on_an_order_refused_for_its_clock_is_dropped_and_moves_nothing():
    c = hub(store := OpStore(physical=lambda: EVENING))
    assert sent(c, to_go("o1")).json()["accepted"] == ["o1-a"]
    ahead = to_go("o2", EVENING + HOUR)
    ahead["data"]["order_no"] = 900_000
    for _ in range(3):
        assert sent(c, ahead).status_code == 422
    on_time = {**to_go("o2"), "data": ahead["data"]}
    assert sent(c, on_time).json()["accepted"] == ["o2-a"]
    assert [op.data["order_no"] for op in store.for_order("o2")] == [2]
    assert sent(c, to_go("o3")).json()["accepted"] == ["o3-a"]
    assert [number_of(c, order_id) for order_id in ("o1", "o2", "o3")] == [1, 2, 3]


# The log ----------------------------------------------------------------------------------------------------


@pytest.fixture(params=["memory", "postgres"])
def log(request):
    if request.param == "memory":
        yield OpStore(physical=lambda: EVENING)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    pg = PgOpStore(DSN, physical=lambda: EVENING)
    yield pg
    pg.close()


def create(order_id: str, at: int = EVENING, **data: Any) -> Op:
    data = {"order_type": "takeout", "channel": "counter", **data}
    return Op(f"{order_id}-a", order_id, HLC(at, 0, "t1"), "t1", "create", data)


def count_on(store: Any) -> OrderNumbers:
    """The count of a hub on that order log, in the version the test is about."""
    return both.store(lambda: OrderNumbers(store), lambda dsn: PgOrderNumbers(dsn, store))


def stored_by(log: Any, count: OrderNumbers, batch: list[Op]) -> list[Op]:
    """A batch as a hub stores it: through the door, which hands the log what numbers a new order."""
    ops, number = number_orders(count, batch)
    return log.append(ops, number=number)


def test_the_log_gives_a_number_to_an_order_it_did_not_hold_and_to_no_other(log):
    count = count_on(log)
    first, table = create("o1"), create("o2", order_type="dine_in", table="12")
    stored = stored_by(log, count, [first, table])
    assert [(op.op_id, op.data.get("order_no"), op.data.get("stage")) for op in stored] == [
        ("o1-a", 1, "new"),
        ("o2-a", None, None),  # a table's check is known by its table
    ]
    assert log.state("o1").fields["order_no"] == 1
    # the same order again, alone and beside a new one: it is held, so nothing is asked for it
    assert stored_by(log, count, [first]) == []
    second = create("o3")
    stored = stored_by(log, count, [first, second, second])
    assert [(op.op_id, op.data["order_no"]) for op in stored] == [("o3-a", 2)]
    assert count.next() == 3  # and the day's count stands where the orders do


def test_a_batch_the_log_refuses_is_given_no_number(log):
    count = count_on(log)
    ahead = create("o1", EVENING + HOUR)
    with pytest.raises(ClockDriftError):
        stored_by(log, count, [ahead])
    assert count.next() == 1


def test_a_batch_that_opens_no_to_go_order_has_nothing_to_ask_for():
    """Most batches open none: the log is handed nothing, and asks nothing of what it holds."""
    count = count_on(OpStore(physical=lambda: EVENING))
    table = create("o1", order_type="dine_in", table="12")
    dish = Op("o1-b", "o1", HLC(EVENING + 1, 0, "t1"), "t1", "add_line", {"line_id": "L1", "item": "Tea"})
    assert number_orders(count, [table, dish]) == ([table, dish], None)
