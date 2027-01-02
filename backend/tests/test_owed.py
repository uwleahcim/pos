"""What the hub owes for a step it stored is written down with the step, and done whatever comes between
(docs/after-a-step.md).

The log took a fire, and the call that sent it failed before the ticket was made, or the hub stopped there:
the dish counted as sent, no ticket was ever printed, and the screen that sent the fire again was told the
log had it. These hold that what follows a stored step is written down with it in both stores, that
`pos.api.owed.follow` is where it is done, that what was left is made up as the call would have done it
and nothing of it twice, and that nothing in the API stores a step without saying what follows it.
"""

from __future__ import annotations

import ast
import asyncio
import functools
import logging
import os
import time
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

import pos.api
from pos.api import owed
from pos.api.app import create_app
from pos.api.owed import GRACE_MS, MERGES, TEXT_FRESH_MS, TEXTS, TICKETS, TOO_OLD_MS, as_it_stood, catch_up, wait_ms
from pos.messaging import LogMessenger
from pos.printing.printers import Printer
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.hlc import HLC
from pos.sync.oplog import ClockDriftError, Op, OpStore
from pos.tax import massachusetts

from .conftest import T0, make_op, servers_void
from .orders.test_menu_orders import payload
from .printing.fake_printer import decode
from .printing.test_other_stations import BEER
from .printing.test_stations import menu_with_takeout

DSN = os.environ.get("POS_TEST_DATABASE_URL")
SRC = Path(pos.api.__file__).parent.parent
FOLLOWS = (MERGES, TICKETS, TEXTS)
START = T0 + 1_000


class Hands:
    """The stores' clock, moved by hand."""

    def __init__(self) -> None:
        self.now = START

    def __call__(self) -> int:
        return self.now

    def pass_(self, ms: int) -> None:
        self.now += ms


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


def hub(store, *, messenger: LogMessenger | None = None, settings: SettingStore | None = None) -> TestClient:
    """A hub on this log, with a kitchen printer whose tickets are kept and not sent."""
    return TestClient(
        create_app(
            store,
            menu=menu_with_takeout(),
            taxes=massachusetts(),
            printing=PrintService([Printer("kitchen", "10.0.0.9")], direct=False),
            messenger=messenger,
            settings=settings if settings is not None else SettingStore(),
            location="China Sky",
        ),
        raise_server_exceptions=False,
    )


def rung(c: TestClient, *dishes: tuple[str, int]) -> None:
    """A table's check with these dishes on it (a line's id and how many), none of them sent."""
    ops = [payload("open", "create", 1, table="12")]
    ops += [
        payload(f"add-{line_id}", "add_line", 2 + n, line_id=line_id, item="?", qty=qty, request=BEER)
        for n, (line_id, qty) in enumerate(dishes)
    ]
    assert c.post("/orders/o1/ops", json=ops).status_code == 202


def fire(at: int = 50, op_id: str = "fire") -> Op:
    """A fire as a call that failed left it: an operation for the log, stamped by the screen t1."""
    return Op(op_id=op_id, order_id="o1", hlc=HLC(T0 + at, 0, "t1"), device="t1", kind="fire", data={"course": "*"})


def papers(c: TestClient) -> list[str]:
    """Every ticket the hub made, oldest first, as its words."""
    return ["\n".join(decode(job.data).text) for job in c.app.state.printing.store.all()]


def sent(c: TestClient) -> list[str]:
    return sorted(line_id for line_id, line in c.get("/orders/o1").json()["lines"].items() if line["fired"])


# --- the log writes down what is owed -------------------------------------------------------------------


def test_what_a_batch_owes_is_written_down_with_it_and_struck_out_when_it_is_done(store, clock: Hands):
    first = [make_op("create", "o1", at=1, table=4), make_op("add_line", "o1", at=2, line_id="L1", item="Tea")]
    accepted = store.append(first, owes=(TICKETS, TEXTS))
    (found,) = store.owed()
    assert found.batch == accepted[0].op_id and found.op_ids == tuple(op.op_id for op in accepted)
    assert (found.orders, found.parts, found.at_ms, found.tries) == (("o1",), (TICKETS, TEXTS), START, 0)
    store.settled(found.batch)
    assert store.owed() == []
    store.settled(found.batch)  # struck out twice is struck out


def test_a_batch_is_what_was_new_of_it_and_one_the_log_had_owes_nothing(store):
    had = make_op("create", "o1", at=1, table=4)
    store.append([had])  # stored with nothing owed
    assert store.owed() == []
    new = [make_op("add_line", "o1", at=2, line_id="L1", item="Tea"), make_op("create", "o2", at=3, table=5)]
    accepted = store.append([had, *new], owes=(TICKETS,))
    (found,) = store.owed()
    assert accepted == new and found.batch == new[0].op_id
    assert (found.op_ids, found.orders) == (tuple(op.op_id for op in new), ("o1", "o2"))
    # sent again, all of it is there already: nothing new is owed, and what was owed still is
    assert store.append([had, *new], owes=(TICKETS,)) == []
    assert store.owed() == [found]


def test_a_batch_the_log_refuses_leaves_nothing_owed(store, clock: Hands):
    ahead = make_op("create", "o1", at=24 * 3_600_000, table=4)  # stamped a day ahead of the hub's clock
    with pytest.raises(ClockDriftError):
        store.append([make_op("create", "o2", at=1, table=5), ahead], owes=(TICKETS,))
    assert store.cursor == 0 and store.owed() == []


def test_the_batches_left_for_a_while_are_found_oldest_first(store, clock: Hands):
    old = store.append([make_op("create", "o1", at=1, table=4)], owes=(TICKETS,))
    clock.pass_(8_000)
    new = store.append([make_op("create", "o2", at=2, table=5)], owes=(TICKETS,))
    assert [found.batch for found in store.owed()] == [old[0].op_id, new[0].op_id]
    assert [found.batch for found in store.owed(5_000)] == [old[0].op_id]
    assert store.owed(10_000) == []
    clock.pass_(2_000)
    assert [found.batch for found in store.owed(10_000)] == [old[0].op_id]


def test_a_batch_that_was_taken_up_is_nobody_else_s_for_a_while(store, clock: Hands):
    (op,) = store.append([make_op("create", "o1", at=1, table=4)], owes=(TICKETS,))
    took = store.take_up(op.op_id, 5_000)
    assert took is not None and (took.batch, took.tries, took.parts) == (op.op_id, 1, (TICKETS,))
    assert store.take_up(op.op_id, 5_000) is None  # another look, a moment later
    assert [found.tries for found in store.owed()] == [1]  # still owed, and counted
    clock.pass_(5_000)
    again = store.take_up(op.op_id, 5_000)
    assert again is not None and again.tries == 2
    store.settled(op.op_id)
    clock.pass_(60_000)
    assert store.take_up(op.op_id, 0) is None and store.take_up("no such batch", 0) is None


# --- what follows a step is done, whatever comes between ---------------------------------------------------


def test_a_fire_whose_ticket_could_not_be_made_is_printed_once_the_hub_finds_it(store, clock: Hands):
    """As it happened: the log has the fire, the call fails, the screen sends it again and is told there is
    nothing new. No ticket, and the check says the dish went to the kitchen."""
    c = hub(store)
    rung(c, ("L1", 1))
    printing = c.app.state.printing
    making, calls = printing.on_ops, []

    def fails_once(ops_of, ops):
        calls.append(len(ops))
        if len(calls) == 1:
            raise RuntimeError("the printer's queue could not be written")
        return making(ops_of, ops)

    printing.on_ops = fails_once
    sending = [payload("fire", "fire", 50, course="*")]
    assert c.post("/orders/o1/ops", json=sending).status_code == 500
    again = c.post("/orders/o1/ops", json=sending)
    assert again.status_code == 202 and again.json()["accepted"] == [] and again.json()["print_jobs"] == []
    assert sent(c) == ["L1"] and papers(c) == []  # what was lost for good, before
    assert [found.parts for found in store.owed()] == [FOLLOWS]

    assert catch_up(c.app) == 0  # the call that stored it has its time first
    clock.pass_(GRACE_MS)
    assert catch_up(c.app) == 1
    (paper,) = papers(c)
    assert "1 x Tsingtao" in paper and "Table 12" in paper
    assert store.owed() == []
    clock.pass_(60_000)
    assert catch_up(c.app) == 0 and len(papers(c)) == 1  # and never a second one


def test_a_hub_that_stopped_after_storing_a_fire_prints_it_when_it_serves_again(store, clock: Hands):
    before = hub(store)
    rung(before, ("L1", 2))
    store.append([fire()], owes=FOLLOWS)  # the log has it, and the hub is gone
    clock.pass_(90_000)  # a minute and a half later it is back
    c = hub(store)
    assert sent(c) == ["L1"] and papers(c) == []
    assert catch_up(c.app) == 1
    (paper,) = papers(c)
    assert "2 x Tsingtao" in paper
    assert store.owed() == []


def test_what_was_done_and_could_not_be_struck_out_is_not_printed_twice(store, clock: Hands):
    c = hub(store)
    rung(c, ("L1", 1))
    striking = store.settled
    store.settled = lambda batch: None  # the ticket is made, and the hub stops before it can say so
    assert c.post("/orders/o1/ops", json=[payload("fire", "fire", 50, course="*")]).status_code == 202
    store.settled = striking
    assert len(papers(c)) == 1 and len(store.owed()) == 1
    clock.pass_(GRACE_MS)
    assert catch_up(c.app) == 1  # found, gone through again, and struck out
    assert len(papers(c)) == 1 and store.owed() == []


def test_a_dish_sent_since_is_not_taken_for_one_the_batch_sent(clock: Hands):
    """The first fire was left. A second dish was rung in and sent after it, and its ticket was made with
    the first dish counting as sent already. Made late, the first ticket is the first dish's: read as the
    log stands now, the second fire would seem to have sent both, and the first dish would print nowhere."""
    store = OpStore(physical=clock)
    c = hub(store)
    rung(c, ("L1", 1))
    store.append([fire()], owes=FOLLOWS)
    more = [
        payload("add-L2", "add_line", 60, line_id="L2", item="?", qty=3, request=BEER),
        payload("fire-2", "fire", 61, course="*"),
    ]
    assert c.post("/orders/o1/ops", json=more).status_code == 202
    (second,) = papers(c)
    assert "3 x Tsingtao" in second and "1 x Tsingtao" not in second
    clock.pass_(GRACE_MS)
    assert catch_up(c.app) == 1
    first = papers(c)[1]
    assert "1 x Tsingtao" in first and "3 x Tsingtao" not in first


def test_a_dish_voided_since_is_left_off_the_ticket_that_is_made_late(clock: Hands):
    store = OpStore(physical=clock)
    c = hub(store, settings=servers_void())
    rung(c, ("L1", 1), ("L2", 3))
    store.append([fire()], owes=FOLLOWS)
    void = payload("void-L2", "void_line", 60, line_id="L2", reason="rung-in-wrong", by="Amy", by_id="s1")
    answer = c.post("/orders/o1/ops", json=[void])
    assert answer.status_code == 202 and answer.json()["refused"] == []
    clock.pass_(GRACE_MS)
    assert catch_up(c.app) == 1
    late = papers(c)[-1]
    assert "1 x Tsingtao" in late and "3 x Tsingtao" not in late
    # and a check voided whole since asks the kitchen for nothing
    other = OpStore(physical=clock)
    c = hub(other, settings=servers_void())
    rung(c, ("L1", 1))
    other.append([fire()], owes=FOLLOWS)
    other.append([make_op("void_order", "o1", at=70, node="t1", reason="rung-in-wrong", by="Amy")])
    clock.pass_(GRACE_MS)
    assert catch_up(c.app) == 1
    assert papers(c) == [] and other.owed() == []


def test_as_it_stood_is_what_had_arrived_by_the_batch_and_what_took_a_dish_off_since():
    ops = [
        make_op("create", at=1),
        make_op("add_line", at=2, line_id="L1"),
        make_op("fire", at=3),
        make_op("add_line", at=4, line_id="L2"),
        make_op("void_line", at=5, line_id="L1"),
        make_op("fire", at=6),
        make_op("move_line", at=7, line_id="L2"),
        make_op("void_order", at=8),
    ]
    kinds = [op.kind for op in as_it_stood(ops, {ops[2].op_id})]
    assert kinds == ["create", "add_line", "fire", "void_line"]
    assert as_it_stood(ops, {ops[5].op_id, ops[1].op_id}) == ops[:6]
    assert [op.kind for op in as_it_stood(ops, {"not of this order"})] == ["void_line"]


def ready_left(store, c: TestClient) -> LogMessenger:
    """A phone order marked Ready whose call failed before its customer was told."""
    opened = payload(
        "open", "create", 1, order_type="takeout", channel="phone", phone="+16175551234", customer_name="Li"
    )
    assert c.post("/orders/o1/ops", json=[opened]).status_code == 202
    store.append([make_op("set_field", "o1", at=20, node="t1", stage="ready")], owes=FOLLOWS)
    return c.app.state.messenger


def test_a_ready_text_is_made_up_while_it_is_news(clock: Hands):
    store = OpStore(physical=clock)
    c = hub(store, messenger=LogMessenger())
    messenger = ready_left(store, c)
    assert messenger.sent == []
    clock.pass_(TEXT_FRESH_MS)
    assert catch_up(c.app) == 1
    assert [(text.kind, text.to) for text in messenger.sent] == [("ready", "+16175551234")]
    clock.pass_(60_000)
    assert catch_up(c.app) == 0 and len(messenger.sent) == 1


# --- two calls that stored their steps in the same instant ------------------------------------------------


def test_two_screens_that_mark_an_order_ready_at_once_tell_its_customer_once(clock: Hands):
    """Two screens pressed Ready in the same instant, and the log took both steps before either call went on
    to what follows its own. Read as the log stands by then, each call found the order made ready already
    by the other's step, and the customer was told by neither (the shift test of 2026-12-25: one order in
    ten). Each call reads the order as it stood when its own step was stored: the first tells, the second
    finds it told."""
    store = OpStore(physical=clock)
    c = hub(store, messenger=LogMessenger())
    opened = payload(
        "open", "create", 1, order_type="takeout", channel="phone", phone="+16175551234", customer_name="Li"
    )
    assert c.post("/orders/o1/ops", json=[opened]).status_code == 202
    one = store.append([make_op("set_field", "o1", at=20, node="t1", stage="ready")], owes=FOLLOWS)
    two = store.append([make_op("set_field", "o1", at=21, node="t2", stage="ready")], owes=FOLLOWS)
    told = [owed.follow(c.app, batch, FOLLOWS).texts for batch in (one, two)]
    assert [len(texts) for texts in told] == [1, 0]
    assert [(text.kind, text.to) for text in c.app.state.messenger.sent] == [("ready", "+16175551234")]
    assert store.owed() == []


def test_two_screens_that_send_an_order_at_once_print_its_ticket_once(clock: Hands):
    """The same for the kitchen: two screens pressed Send on one check in the same instant. Each fire, read
    as the log stands by then, seemed to send nothing the other had not sent, both screens showed the dishes
    as sent, and no ticket was made at all (one order in 170). The call whose fire the log took first prints
    them."""
    store = OpStore(physical=clock)
    c = hub(store)
    rung(c, ("L1", 1), ("L2", 3))
    one = store.append([fire(50, "fire-1")], owes=FOLLOWS)
    two = store.append([make_op("fire", "o1", at=51, node="t2", course="*")], owes=FOLLOWS)
    made = [owed.follow(c.app, batch, FOLLOWS).jobs for batch in (one, two)]
    assert [len(jobs) for jobs in made] == [1, 0]
    (ticket,) = papers(c)
    assert "1 x Tsingtao" in ticket and "3 x Tsingtao" in ticket
    assert sent(c) == ["L1", "L2"] and store.owed() == []


def test_nobody_is_told_an_order_is_ready_long_after_it_was(clock: Hands, caplog):
    store = OpStore(physical=clock)
    c = hub(store, messenger=LogMessenger())
    messenger = ready_left(store, c)
    clock.pass_(TEXT_FRESH_MS + 1)
    with caplog.at_level(logging.WARNING, logger="pos.api.owed"):
        assert catch_up(c.app) == 1  # the rest of what was owed is done, and it is settled
    assert messenger.sent == [] and store.owed() == []
    assert "['merges', 'tickets']" in caplog.text


def test_a_batch_left_longer_than_a_day_of_service_is_given_up_and_said(clock: Hands, caplog):
    store = OpStore(physical=clock)
    c = hub(store)
    rung(c, ("L1", 1))
    store.append([fire()], owes=FOLLOWS)
    clock.pass_(TOO_OLD_MS + 1)
    with caplog.at_level(logging.ERROR, logger="pos.api.owed"):
        assert catch_up(c.app) == 0
    assert papers(c) == [] and store.owed() == []
    assert "given up after 12 hours, order o1" in caplog.text


def test_a_batch_that_fails_waits_longer_each_time_and_keeps_no_other_waiting(clock: Hands, caplog):
    store = OpStore(physical=clock)
    c = hub(store)
    rung(c, ("L1", 1))
    assert c.post("/orders/o2/ops", json=[{**payload("open-2", "create", 5, table="14"), "order_id": "o2"}])
    bad = store.append([fire()], owes=FOLLOWS)[0].op_id
    good = store.append([make_op("set_field", "o2", at=51, node="t1", guests=2)], owes=FOLLOWS)[0].op_id
    printing = c.app.state.printing
    making = printing.on_ops

    def fails_for_the_first(ops_of, ops):
        if ops[0].op_id == bad:
            raise KeyError("a ticket that cannot be drawn")
        return making(ops_of, ops)

    printing.on_ops = fails_for_the_first
    clock.pass_(GRACE_MS)
    with caplog.at_level(logging.ERROR, logger="pos.api.owed"), pytest.raises(KeyError):
        catch_up(c.app)
    assert "try 1 failed, order o1" in caplog.text
    assert [found.batch for found in store.owed()] == [bad, good]
    assert catch_up(c.app) == 1  # the next look leaves the one that failed alone and does the other
    assert [(found.batch, found.tries) for found in store.owed()] == [(bad, 1)]
    for tries, wait in ((1, 5_000), (2, 10_000), (3, 20_000)):
        assert wait_ms(tries) == wait
        clock.pass_(wait - 1)
        assert catch_up(c.app) == 0  # not yet
        clock.pass_(1)
        with pytest.raises(KeyError):
            catch_up(c.app)
    assert wait_ms(0) == 0 and wait_ms(40) == 5 * 60_000
    printing.on_ops = making  # whatever it was, it is mended
    clock.pass_(wait_ms(4))
    assert catch_up(c.app) == 1 and len(papers(c)) == 1 and store.owed() == []


# --- the hub looks by itself --------------------------------------------------------------------------------


def test_the_look_comes_at_once_and_again_after_one_that_failed(monkeypatch, caplog):
    looks: list[float] = []

    def look(app) -> int:
        looks.append(time.monotonic())
        if len(looks) == 2:
            raise KeyError("a ticket that cannot be drawn")
        return 0

    monkeypatch.setattr(owed, "catch_up", look)

    async def watched() -> None:
        watching = asyncio.create_task(owed.watch_owed(object(), every=0.01))
        for _ in range(500):
            if len(looks) >= 4:
                break
            await asyncio.sleep(0.01)
        watching.cancel()
        with pytest.raises(asyncio.CancelledError):
            await watching

    with caplog.at_level(logging.WARNING, logger="pos.api.owed"):
        asyncio.run(watched())
    assert "the look for what was left undone works again" in caplog.text
    assert len(looks) >= 4
    assert caplog.text.count("the look for what was left undone failed (KeyError)") == 1


def test_a_hub_that_serves_makes_up_a_ticket_by_itself(monkeypatch):
    """The whole of it, on a hub that runs: the call fails after the log took the fire, and the ticket is
    there a moment later with nobody asking."""
    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.setattr(owed, "GRACE_MS", 0)
    monkeypatch.setattr("pos.api.app.watch_owed", functools.partial(owed.watch_owed, every=0.02))
    printing = PrintService([Printer("kitchen", "10.0.0.9")], direct=False)
    app = create_app(menu=menu_with_takeout(), taxes=massachusetts(), printing=printing)
    making, calls = printing.on_ops, []

    def fails_once(ops_of, ops):
        calls.extend(op.kind for op in ops if op.kind == "fire")
        if calls == ["fire"]:
            calls.append("failed")
            raise RuntimeError("the printer's queue could not be written")
        return making(ops_of, ops)

    printing.on_ops = fails_once
    now = int(time.time() * 1000) - T0  # this hub's log goes by the wall clock
    with TestClient(app, raise_server_exceptions=False) as c:
        ops = [
            payload("open", "create", now, table="12"),
            payload("add", "add_line", now + 1, line_id="L1", item="?", request=BEER),
        ]
        assert c.post("/orders/o1/ops", json=ops).status_code == 202
        assert c.post("/orders/o1/ops", json=[payload("fire", "fire", now + 2, course="*")]).status_code == 500
        # (the ticket is written first and what was owed struck off after it, `catch_up`: wait for both)
        for _ in range(250):
            if printing.store.all() and not app.state.store.owed():
                break
            time.sleep(0.02)
        assert len(printing.store.all()) == 1 and app.state.store.owed() == []


def test_only_a_hub_that_made_its_own_log_looks_for_what_was_left(monkeypatch):
    looked: list[object] = []

    async def looking(app) -> None:
        looked.append(app)
        await asyncio.Event().wait()  # for as long as the API runs

    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.setattr("pos.api.app.watch_owed", looking)
    with TestClient(create_app()) as c:
        assert c.get("/health").status_code == 200
    assert len(looked) == 1
    with TestClient(create_app(OpStore())) as c:  # a test's log, another program's: theirs to look after
        assert c.get("/health").status_code == 200
    assert len(looked) == 1


# --- and nothing goes round it ---------------------------------------------------------------------------------


def calls(tree: ast.AST, name: str) -> list[ast.Call]:
    return [
        node
        for node in ast.walk(tree)
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == name
    ]


def is_the_log(node: ast.expr) -> bool:
    """`store`, `hub.store`, `app.state.store`: the order log, as the API's modules call it."""
    return (isinstance(node, ast.Name) and node.id == "store") or (
        isinstance(node, ast.Attribute) and node.attr == "store"
    )


def test_nothing_in_the_api_stores_a_step_without_saying_what_follows_it():
    """Every `store.append(...)` in `pos.api` names what it owes (`owes=`, were it nothing), and its module
    hands what was stored to `follow`. A new place that stores a step and wires its own tickets, or none,
    fails here."""
    storing: dict[str, int] = {}
    for path in sorted((SRC / "api").glob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        appends = [call for call in calls(tree, "append") if is_the_log(call.func.value)]  # type: ignore[attr-defined]
        if not appends:
            continue
        storing[path.stem] = len(appends)
        silent = [call.lineno for call in appends if not any(word.arg == "owes" for word in call.keywords)]
        assert not silent, f"pos/api/{path.name}, line {silent}: a step is stored and nothing says what follows it"
        follows = [
            node
            for node in ast.walk(tree)
            if isinstance(node, ast.Call)
            and (
                (isinstance(node.func, ast.Name) and node.func.id == "follow")
                or (isinstance(node.func, ast.Attribute) and node.func.attr == "follow" and "owed" in ast.dump(node))
            )
        ]
        assert len(follows) >= len(appends), f"pos/api/{path.name} stores steps it does not hand to `follow`"
    # (kitchen: the Ready the hub writes for the kitchen's last mark on a to-go order, `ready_by_itself`; left_open:
    # the closing of the checks nobody touched for days, which owes nothing: no paper and no text)
    one_each = {"guest_display": 1, "kitchen": 1, "left_open": 1, "ops": 1}
    assert storing == {**one_each, "oldpos": 2, "online": 2, "shipday": 3}, storing


def test_the_tickets_and_texts_of_a_batch_are_made_in_one_place():
    making = {
        path.relative_to(SRC).as_posix()
        for path in SRC.rglob("*.py")
        if calls(ast.parse(path.read_text(encoding="utf-8")), "on_ops")
    }
    assert making == {"api/owed.py"}, "what follows a stored step is done by pos.api.owed.follow, and only there"
