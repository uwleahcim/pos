"""A table tapped while it looked free gets no second check (pos.orders.free_table, docs/one-tap-one-check.md).

Mike, 2026-12-08: "if the hub connection isn't working and someone taps the empty table multiple times, it
results in opening multiple checks for the table". A screen stops its own repeated taps. Two screens cannot
stop each other: a map that is a few seconds old shows a table free that another screen has just opened. So
the check a screen opens by a tap on a table it saw free says so (`free`), and the hub, which knows, does
not take it when the table has an open check: it names that check, and the screen opens it.

A second check somebody asked for ("New check at this table"), a party seated beside another and a table
moved onto a seated one do not say `free`, and are stored as they always were.
"""

from __future__ import annotations

import os
import threading

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu.service import MenuService, load_definitions
from pos.printing.service import PrintService
from pos.sync.oplog import OpStore
from pos.tax import massachusetts

from ..conftest import T0, managers_pin
from ..printing.test_other_stations import BEER
from .test_adjustments import TEA, client, payload
from .test_voids import send

DSN = os.environ.get("POS_TEST_DATABASE_URL")

WORDS = "This table already has an open check."


def tap(c: TestClient, order_id: str, table: str = "12", at: int = 10, **more) -> dict:
    """A screen opens `order_id` by a tap on `table`, which its map showed free; what the hub answers."""
    opened = payload(f"{order_id}-a", "create", at, order_id, table=table, order_type="dine_in", free=True, **more)
    return send(c, opened, order_id=order_id)


def beside(c: TestClient, order_id: str, table: str = "12", at: int = 10) -> dict:
    """A check opened at `table` by somebody who knows it has one: "New check at this table"."""
    opened = payload(f"{order_id}-a", "create", at, order_id, table=table, order_type="dine_in")
    return send(c, opened, order_id=order_id)


def taken(answer: dict) -> list[tuple[str, str | None]]:
    """Of each operation an answer refused: its word and the check it names."""
    return [(refused["error"], refused.get("order_id")) for refused in answer["refused"]]


def at_table(c: TestClient, table: str = "12") -> list[str]:
    """The open checks the floor map draws at a table, the first opened first."""
    return [check["order_id"] for check in c.get("/floor").json()["status"].get(table, [])]


def test_a_free_table_is_opened_as_it_always_was():
    c = client()
    answer = tap(c, "o1")
    assert answer["accepted"] == ["o1-a"] and answer["refused"] == []
    assert at_table(c) == ["o1"]
    # what the screen saw is the screen's word: the log does not keep it
    (kept,) = c.app.state.store.for_order("o1")
    assert "free" not in kept.data and kept.data["table"] == "12"


def test_a_table_that_has_an_open_check_gets_no_second_one_and_the_screen_is_told_which_it_has():
    c = client()
    tap(c, "o1")
    answer = tap(c, "o2", at=20)
    assert answer["accepted"] == [] and taken(answer) == [("table_taken", "o1")]
    assert answer["refused"][0]["problems"] == [{"code": "table_taken", "message": WORDS}]
    assert at_table(c) == ["o1"]
    assert c.get("/orders/o2").status_code == 404  # the hub has never heard of it
    # asked again (the answer was lost on the way), it is told the same
    assert taken(tap(c, "o2", at=20)) == [("table_taken", "o1")]


def test_a_second_check_somebody_asked_for_is_opened():
    c = client()
    tap(c, "o1")
    assert beside(c, "o2", at=20)["refused"] == []
    assert at_table(c) == ["o1", "o2"]
    # and a third screen that saw the table free is told of the one opened first
    assert taken(tap(c, "o3", at=30)) == [("table_taken", "o1")]


def test_another_table_is_another_table():
    c = client()
    tap(c, "o1")
    assert tap(c, "o2", table="14", at=20)["refused"] == []
    assert at_table(c) == ["o1"] and at_table(c, "14") == ["o2"]


def test_a_check_that_is_closed_or_voided_holds_no_table():
    c = client()
    tap(c, "o1")
    assert send(c, payload("shut", "close", 15))["refused"] == []
    assert tap(c, "o2", at=20)["refused"] == []
    gone = payload("gone", "void_order", 25, "o2", reason="guest-changed-mind", **managers_pin(c, "o2"))
    assert send(c, gone, order_id="o2")["refused"] == []
    assert tap(c, "o3", at=30)["refused"] == []
    assert at_table(c) == ["o3"]


def test_whether_a_check_is_open_is_read_off_the_check():
    """As the floor map reads it: a list of the open checks that still has one closed a moment ago does not
    keep its table. The screen would be shown a closed check for a table that is free."""
    c = client()
    tap(c, "o1")
    assert send(c, payload("shut", "close", 15))["refused"] == []
    store = c.app.state.store
    every = store.index
    store.index = lambda **asked: every()  # whatever is asked for: every check, the closed one too
    assert tap(c, "o2", at=20)["refused"] == []
    del store.index
    assert at_table(c) == ["o2"]


def test_what_was_rung_in_with_it_is_never_lost():
    """A screen that had no hub for a while sends the check and what was rung in on it together: a beer is
    not thrown away over whose table it is. The table has two checks then, and the map says so."""
    c = client()
    tap(c, "o1")
    together = [
        payload("o2-a", "create", 20, "o2", table="12", order_type="dine_in", free=True),
        payload("o2-b", "add_line", 21, "o2", line_id="L1", item="?", request=BEER),
    ]
    answer = send(c, *together, order_id="o2")
    assert answer["accepted"] == ["o2-a", "o2-b"] and answer["refused"] == []
    assert at_table(c) == ["o1", "o2"]
    assert list(c.get("/orders/o2").json()["lines"]) == ["L1"]
    assert all("free" not in op.data for op in c.app.state.store.for_order("o2"))


def test_a_check_the_hub_has_heard_of_is_not_turned_away():
    """Its dish came first (the screen sent the check again, behind it): the check is the dish's."""
    c = client()
    tap(c, "o1")
    tea = payload("o2-b", "add_line", 21, "o2", line_id="L1", item="Tea", qty=1, priced=TEA)
    assert send(c, tea, order_id="o2")["refused"] == []
    assert tap(c, "o2", at=20)["refused"] == []
    assert at_table(c) == ["o1", "o2"]


def test_only_a_tables_check_is_asked():
    c = client()
    tap(c, "o1")
    # a bar tab and a to-go order are at no table, whatever a screen says of them
    tab = payload("o2-a", "create", 20, "o2", tab=True, customer_name="Linda", order_type="dine_in", free=True)
    assert send(c, tab, order_id="o2")["refused"] == []
    to_go = payload("o3-a", "create", 21, "o3", table="12", order_type="takeout", free=True)
    assert send(c, to_go, order_id="o3")["refused"] == []


def test_a_word_nobody_can_read_is_no_word():
    """`free` said as anything but yes is left out at the door (pos.api.door): the check is opened."""
    c = client()
    tap(c, "o1")
    odd = payload("o2-a", "create", 20, "o2", table="12", order_type="dine_in", free="yes")
    assert send(c, odd, order_id="o2")["refused"] == []
    no = payload("o3-a", "create", 21, "o3", table="12", order_type="dine_in", free=False)
    assert send(c, no, order_id="o3")["refused"] == []
    assert at_table(c) == ["o1", "o2", "o3"]
    assert all("free" not in op.data for order_id in ("o2", "o3") for op in c.app.state.store.for_order(order_id))


def test_the_table_is_asked_and_the_check_stored_as_one_step():
    """Two screens are not both told the table is theirs: from asking whether the table has a check until
    the store has the new one, the hub holds one lock. A check nobody said `free` of does not wait for it."""
    c = client()
    state = c.app.state
    held: list[bool] = []
    append = state.store.append

    def watched(ops, **more):
        if any(op.kind == "create" for op in ops):  # the store takes a new check
            held.append(state.seating.locked())
        return append(ops, **more)

    state.store.append = watched
    tap(c, "o1")
    beside(c, "o2")
    assert held == [True, False]
    # and it is let go: after a check that was opened, and after one that was turned away
    assert not state.seating.locked()
    assert taken(tap(c, "o3")) == [("table_taken", "o1")]
    assert not state.seating.locked()


def test_two_screens_tapping_the_same_free_table_at_the_same_moment_open_one_check():
    for attempt in range(20):
        c = client()
        go = threading.Barrier(2)
        answers: dict[str, dict] = {}

        def ask(order_id: str, go=go, answers=answers, c=c) -> None:
            go.wait()
            answers[order_id] = tap(c, order_id)

        screens = [threading.Thread(target=ask, args=(order_id,)) for order_id in ("o1", "o2")]
        for screen in screens:
            screen.start()
        for screen in screens:
            screen.join()
        (opened,) = at_table(c)
        other = "o2" if opened == "o1" else "o1"
        assert answers[opened]["refused"] == [], attempt
        assert taken(answers[other]) == [("table_taken", opened)], attempt


@pytest.fixture(params=["memory", "postgres"])
def log(request):
    """The order log in both versions: in memory, and in PostgreSQL as a restaurant's hub keeps it."""
    if request.param == "memory":
        yield OpStore(physical=lambda: T0 + 100)
        return
    if not DSN:
        pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
    import psycopg

    from pos.sync.pgstore import PgOpStore

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    pg = PgOpStore(DSN, physical=lambda: T0 + 100)
    yield pg
    pg.close()


def test_the_rule_reads_the_same_from_the_log_a_hub_keeps_in_postgres(log):
    menu = MenuService(load_definitions("restaurant"))
    c = TestClient(create_app(log, menu=menu, taxes=massachusetts(), printing=PrintService([])))
    assert tap(c, "o1")["refused"] == []
    assert taken(tap(c, "o2", at=20)) == [("table_taken", "o1")]
    assert beside(c, "o3", at=30)["refused"] == []
    assert taken(tap(c, "o4", at=40)) == [("table_taken", "o1")]  # of the two it has, the first opened
    assert tap(c, "o5", table="14", at=45)["refused"] == []
    assert send(c, payload("shut-1", "close", 50, "o1"), order_id="o1")["refused"] == []
    assert taken(tap(c, "o6", at=60)) == [("table_taken", "o3")]
    assert send(c, payload("shut-3", "close", 70, "o3"), order_id="o3")["refused"] == []
    assert tap(c, "o7", at=80)["refused"] == []
    assert at_table(c) == ["o7"] and at_table(c, "14") == ["o5"]

