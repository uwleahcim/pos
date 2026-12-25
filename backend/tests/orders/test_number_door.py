"""Audit of 2026-12-24, the hub's request paths, 3: the number of the day is the hub's word and never a
screen's.

The hub numbered a to-go order when its `create` came, and kept whatever number came with anything else: a
table's `create`, and any change of an order's fields (`set_field`). So a screen could write a number onto
a check, and the day's count went on from the highest number it found on the day's orders. A number past
what the database counts to stopped every to-go order of the day once the hub had started again; a big
one moved the day's count up to it; any other renumbered an order the hub had numbered.

Two cures, held here on both versions of the count (in memory and in PostgreSQL):

- at the door (`pos.api.ops.number_orders`) what a screen says of `order_no` is dropped, whatever the kind
  of order and whether it opens the order or changes it;
- the look through the day's orders (`pos.orders.numbers.OrderNumbers._highest`) passes over a number no
  hub gave. A step with such a number that a log holds already stays in it for good, so the look must hold
  with it there.

The hub's own writers keep their numbers: an online order is numbered as a to-go order is
(tests/online), an order from the old POS keeps the old POS's number (tests/oldpos), and what a standby
has of its primary came with the database, not through this door (tests/failover/test_order_numbers.py).
"""

from __future__ import annotations

from datetime import date
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.api.ops import number_orders
from pos.menu.service import MenuService, load_definitions
from pos.orders.numbers import MOST, OrderNumbers, PgOrderNumbers
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, OpStore
from pos.tax import massachusetts

from .. import both

kept_in = both.versions("order_number", hubs={"default_numbers": (OrderNumbers, PgOrderNumbers)})
"""Every test here is run on both versions of the count, and every hub it builds counts in the one the test
is about (tests/both.py)."""

HOUR = 3_600_000
DAY = date(2027, 1, 15)
OPENS, CLOSES = localtime.service_day(DAY)  # 4 in the morning of the 15th to 4 in the morning of the 16th
NOON = OPENS + 8 * HOUR

PAST_THE_COLUMN = 2**31  # one more than PostgreSQL's INTEGER holds, where the day's last number is kept


class Hub:
    """A hub whose clock the test holds. `again()` is the hub started again on the same orders: what it
    counted in memory is gone, and the day is looked through again."""

    def __init__(self, at: int = NOON) -> None:
        self.at = at
        self.store = OpStore(physical=lambda: self.at)
        self.again()
        self._n = 0

    def again(self) -> None:
        self.client = TestClient(
            create_app(
                self.store,
                menu=MenuService(load_definitions("restaurant")),
                taxes=massachusetts(),
                printing=PrintService([]),
                location="China Sky",
                today=lambda: localtime.day_of(self.at),
                settings=SettingStore(),
            )
        )

    def send(self, order_id: str, kind: str, **data: Any) -> dict[str, Any]:
        """One step a screen sends, as the hub answers it: taken (202), with nothing refused."""
        self._n += 1
        step = {
            "op_id": f"{order_id}-{self._n}",
            "order_id": order_id,
            "hlc": str(HLC(self.at, self._n, "t1")),
            "device": "t1",
            "kind": kind,
            "data": data,
        }
        answer = self.client.post(f"/orders/{order_id}/ops", json=[step])
        assert answer.status_code == 202, answer.text
        assert answer.json()["refused"] == [] and answer.json()["accepted"] == [step["op_id"]]
        return answer.json()

    def to_go(self, order_id: str, **said: Any) -> Any:
        """A to-go order opened now: the number it has."""
        self.send(order_id, "create", **{"order_type": "takeout", "channel": "counter", **said})
        return self.number(order_id)

    def number(self, order_id: str) -> Any:
        return self.fields(order_id).get("order_no")

    def fields(self, order_id: str) -> dict[str, Any]:
        fields: dict[str, Any] = self.client.get(f"/orders/{order_id}").json()["fields"]
        return fields

    def stored(self, order_id: str) -> list[dict[str, Any]]:
        """What the log holds of an order's steps."""
        return [op.data for op in self.store.for_order(order_id)]


# --- at the door: a screen's word for the number is dropped ---------------------------------------------------


def test_a_number_past_what_the_database_counts_to_stops_no_to_go_order_after_a_restart():
    """The audit's own case. The table's check was taken with the number on it (202); once the hub had
    started again every takeout and delivery order was answered 500 until four in the morning."""
    hub = Hub()
    hub.send("d1", "create", table="5", order_no=PAST_THE_COLUMN)
    assert "order_no" not in hub.fields("d1")
    hub.again()
    assert hub.to_go("t1") == 1
    assert hub.to_go("t2", order_type="delivery") == 2


def test_a_big_number_on_a_tables_check_does_not_move_the_days_count():
    hub = Hub()
    assert hub.to_go("t1") == 1
    hub.send("d1", "create", table="5", order_no=900_000)
    hub.again()
    assert hub.to_go("t2") == 2  # and not 900001


@pytest.mark.parametrize("opened", [{"table": "5"}, {"table": "5", "order_type": "dine_in"}, {}])
def test_a_tables_check_is_stored_without_the_number_a_screen_sent(opened: dict[str, Any]):
    hub = Hub()
    hub.send("d1", "create", note="window", order_no=7, **opened)
    (create,) = hub.stored("d1")
    assert "order_no" not in create and create["note"] == "window"  # the rest of what it said is kept
    assert hub.number("d1") is None and hub.fields("d1")["note"] == "window"


def test_a_to_go_order_gets_the_hubs_number_whatever_its_screen_guessed():
    hub = Hub()
    assert hub.to_go("t1", order_no=900_000) == 1
    assert hub.to_go("t2", order_no=PAST_THE_COLUMN) == 2
    assert [data["order_no"] for data in (*hub.stored("t1"), *hub.stored("t2"))] == [1, 2]


def test_a_screen_cannot_give_an_order_another_number():
    """A change of an order's fields is numbered by nobody: a number in it is the screen's, and is left out.
    The rest of the change is kept."""
    hub = Hub()
    assert (hub.to_go("t1"), hub.to_go("t2")) == (1, 2)
    hub.at += 1_000
    hub.send("t1", "set_field", order_no=2, note="extra napkins")
    assert hub.stored("t1")[-1] == {"note": "extra napkins"}
    assert hub.number("t1") == 1 and hub.fields("t1")["note"] == "extra napkins"
    hub.send("t2", "set_field", order_no=PAST_THE_COLUMN)
    assert hub.stored("t2")[-1] == {}  # the step is taken, so its screen lets go of it, and it says nothing
    hub.again()
    assert hub.to_go("t3") == 3


def test_a_change_cannot_put_a_number_on_a_tables_check():
    hub = Hub()
    hub.send("d1", "create", table="5")
    hub.at += 1_000
    hub.send("d1", "set_field", order_no=900_000, guests=4)
    assert hub.number("d1") is None and hub.fields("d1")["guests"] == 4
    hub.again()
    assert hub.to_go("t1") == 1


def test_the_hubs_own_numbering_drops_a_number_that_came_with_a_step():
    """`number_orders` itself, the one place a number gets onto a step on its way in: the screens' door and
    the online orders both go through it."""

    def step(n: int, kind: str, **data: Any) -> Op:
        return Op(f"s{n}", f"o{n}", HLC(NOON, n, "t1"), "t1", kind, data)

    log = OpStore(physical=lambda: NOON)
    numbers = both.store(lambda: OrderNumbers(log), lambda dsn: PgOrderNumbers(dsn, log))
    cleared, number = number_orders(
        numbers,
        [
            step(1, "create", table="5", order_no=44),
            step(2, "create", order_type="takeout", order_no=44, stage="ready"),
            step(3, "set_field", order_no=44, stage="ready"),
            step(4, "add_line", line_id="L1", order_no=44),  # no field of the order: the replay never reads it
            step(5, "create", order_type="delivery"),
        ],
    )
    # the number is dropped here, at the door, whatever the log does next
    assert [op.data for op in cleared] == [
        {"table": "5"},
        {"order_type": "takeout", "stage": "ready"},
        {"stage": "ready"},
        {"line_id": "L1", "order_no": 44},
        {"order_type": "delivery"},
    ]
    # and the hub's own is taken as the log stores each step that is new, which asks as here
    # (tests/orders/test_number_stored.py)
    assert number is not None
    numbered = [number(op, None) for op in cleared]
    assert [op.data for op in numbered] == [
        {"table": "5"},
        {"order_type": "takeout", "order_no": 1, "stage": "ready"},
        {"stage": "ready"},
        {"line_id": "L1", "order_no": 44},
        {"order_type": "delivery", "order_no": 2, "stage": "new"},
    ]


# --- a log that holds such a step already ---------------------------------------------------------------------


def numbered(order_id: str, number: Any, *, at: int = NOON, **said: Any) -> Op:
    """The `create` of an order as a log holds it, with a number on it."""
    return Op(f"{order_id}-a", order_id, HLC(at, 0, "hub-a"), "hub-a", "create", {**said, "order_no": number})


NOT_A_HUBS = [PAST_THE_COLUMN, 2**70, 900_000, MOST + 1, True, "12", 12.0, None, [12], 0, -3]
"""Numbers no hub gave: past the most a day can come to, or no whole number at all."""


@pytest.mark.any_operation
@pytest.mark.parametrize("odd", NOT_A_HUBS, ids=repr)
def test_a_number_no_hub_gave_that_the_log_holds_already_is_passed_over(odd: Any):
    """The step is in the log for good. After a restart the day goes on from the highest number a hub
    gave, as if the step said nothing."""
    hub = Hub()
    hub.store.append(
        [
            numbered("t1", 1, order_type="takeout"),
            numbered("t2", 2, order_type="takeout"),
            numbered("d1", odd, table="5"),
            numbered("t3", odd, order_type="takeout"),
        ]
    )
    hub.again()
    assert hub.to_go("t4") == 3


@pytest.mark.any_operation
@pytest.mark.parametrize("odd", NOT_A_HUBS, ids=repr)
def test_a_day_whose_only_number_is_no_hubs_starts_at_1(odd: Any):
    """`True` alone made the day's first order number 2 in memory, and was no number at all to PostgreSQL."""
    hub = Hub()
    hub.store.append([numbered("d1", odd, table="5")])
    hub.again()
    assert hub.to_go("t1") == 1


def test_a_change_that_the_log_holds_with_a_number_on_it_is_passed_over_too():
    """A number came onto a table's check with a change of its fields, and the log holds that step."""
    hub = Hub()
    hub.store.append(
        [
            Op("d1-a", "d1", HLC(NOON, 0, "t1"), "t1", "create", {"table": "5"}),
            Op("d1-b", "d1", HLC(NOON, 1, "t1"), "t1", "set_field", {"order_no": PAST_THE_COLUMN}),
        ]
    )
    hub.again()
    assert (hub.to_go("t1"), hub.to_go("t2")) == (1, 2)


def test_the_most_a_day_can_come_to_still_counts():
    """The edge of what is passed over: `MOST` is a number, the one after it is not."""
    hub = Hub()
    hub.store.append([numbered("t1", MOST, order_type="takeout")])
    hub.again()
    assert hub.to_go("t2") == MOST + 1


def test_the_old_poss_numbers_and_the_hubs_own_are_all_under_the_most():
    from pos.oldpos.reader import MOST_ORDERS

    assert MOST_ORDERS < MOST == 99_999
