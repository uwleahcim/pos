"""Audit of 2026-12-24, the hub's request paths, 3, on the hub as a restaurant runs it: the order log and
the day's count both in PostgreSQL.

The day's last number is kept in an INTEGER column (`order_number.last_no`). A number a screen had sent with
a table's check was stored, the look through the day's orders handed it to the database as the number to
count on from, and the database refused it: every takeout and delivery order was answered 500 from the
hub's next start until four in the morning, and starting the hub again did not help, the step being in the
log. The rules themselves are held on both versions of the count in tests/orders/test_number_door.py; here
is the hub whole, started again on its database.
"""

from __future__ import annotations

from collections.abc import Iterator
from contextlib import contextmanager
from datetime import date
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.orders.numbers import PgOrderNumbers
from pos.sync.hlc import HLC
from pos.sync.oplog import Op
from pos.sync.pgstore import PgOpStore

from ..migrations.conftest import Scratch, needs_database

pytestmark = needs_database

HOUR = 3_600_000
DAY = date(2027, 1, 15)
OPENS, _ = localtime.service_day(DAY)
NOON = OPENS + 8 * HOUR

PAST_THE_COLUMN = 2**31  # one more than an INTEGER holds


@contextmanager
def a_hub(database: Scratch, monkeypatch: pytest.MonkeyPatch, *, at: int = NOON) -> Iterator[TestClient]:
    """The hub started on a database, every store it has in PostgreSQL, at a time of day the test says. A
    fault is answered as a screen would be answered (500), not raised into the test."""
    with monkeypatch.context() as patch:
        patch.setenv("DATABASE_URL", database.url)
        patch.setenv("POS_MENU", "example")
        store = PgOpStore(database.url, physical=lambda: at)
        app = create_app(store)
        try:
            assert isinstance(app.state.numbers, PgOrderNumbers)
            yield TestClient(app, raise_server_exceptions=False)
        finally:
            app.state.printing.stop()  # (as tests/migrations/conftest.py `a_hub_on` ends a hub)
            app.state.close_stores()
            store.close()


def sent(client: TestClient, order_id: str, kind: str, at: int, **data: Any) -> Any:
    step = {
        "op_id": f"{order_id}-{kind}-{at}",
        "order_id": order_id,
        "hlc": str(HLC(at, 0, "mac1")),
        "device": "mac1",
        "kind": kind,
        "data": data,
    }
    return client.post(f"/orders/{order_id}/ops", json=[step])


def to_go(client: TestClient, order_id: str, at: int, order_type: str = "takeout") -> tuple[int, Any]:
    """A to-go order a screen opens: how the hub answered, and the number the order has."""
    answer = sent(client, order_id, "create", at, order_type=order_type, channel="counter")
    view = client.app.state.store.view(order_id)  # type: ignore[attr-defined]
    return answer.status_code, view.fields.get("order_no") if view is not None else None


def kept(database: Scratch) -> list[int]:
    return [row[0] for row in database.run("SELECT last_no FROM order_number")]


def test_a_number_sent_with_a_tables_check_stops_no_to_go_order_when_the_hub_starts_again(
    scratch: Scratch, monkeypatch: pytest.MonkeyPatch
):
    """The audit's steps: a table's check opened with `order_no` 2147483648 is taken; the count is forgotten
    (what a restart does); a takeout and a delivery order are opened. They were answered 500."""
    with a_hub(scratch, monkeypatch) as client:
        taken = sent(client, "d1", "create", NOON, table="5", order_no=PAST_THE_COLUMN)
        assert taken.status_code == 202 and taken.json()["refused"] == []
        client.app.state.numbers.forget()  # type: ignore[attr-defined]
        assert to_go(client, "t1", NOON + 1) == (202, 1)
        assert to_go(client, "t2", NOON + 2, "delivery") == (202, 2)
        assert "order_no" not in client.app.state.store.view("d1").fields  # type: ignore[attr-defined]
    with a_hub(scratch, monkeypatch) as client:  # and the hub started again
        assert to_go(client, "t3", NOON + 3) == (202, 3)
    assert kept(scratch) == [3]


@pytest.mark.any_operation
@pytest.mark.parametrize("odd", [PAST_THE_COLUMN, 900_000, True], ids=repr)
def test_a_log_that_holds_such_a_step_already_numbers_its_to_go_orders_again(
    scratch: Scratch, monkeypatch: pytest.MonkeyPatch, odd: Any
):
    """A hub of the build before took the step, and it is in the log for good. Started again on this build,
    the day goes on from the last number a hub gave."""
    with a_hub(scratch, monkeypatch) as client:
        assert to_go(client, "t1", NOON) == (202, 1)
        assert to_go(client, "t2", NOON + 1) == (202, 2)
        client.app.state.store.append(  # type: ignore[attr-defined]
            [
                Op("d1-a", "d1", HLC(NOON + 2, 0, "mac1"), "mac1", "create", {"table": "5", "order_no": odd}),
                Op("d2-a", "d2", HLC(NOON + 3, 0, "mac1"), "mac1", "create", {"table": "6"}),
                Op("d2-b", "d2", HLC(NOON + 4, 0, "mac1"), "mac1", "set_field", {"order_no": odd}),
            ]
        )
    scratch.run("DELETE FROM order_number")  # (a backup put back, a build that counted in memory: no row)
    with a_hub(scratch, monkeypatch) as client:
        assert to_go(client, "t3", NOON + 5) == (202, 3)
        assert to_go(client, "t4", NOON + 6, "delivery") == (202, 4)
    assert kept(scratch) == [4]
