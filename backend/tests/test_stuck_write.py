"""Shift test of 2026-12-25, faults, finding 1: one write to the order log that is held up froze every screen.

Something holds up one write for a while: a second program at the database, a session somebody left open, a
disk that stalls. The write waited for as long as it took, with a connection of the pool in its hand. The
screens sent theirs again and each of those waited too, until the sixteen connections were all waiting and
nothing was left for a read: the list of checks, the 86 board and `/health` went unanswered, though the
database answered reads the whole time.

What holds now (docs/hub-reliability.md, "A write that is held up"):

- the log is written by one write of this hub at a time, and the one that waits for its turn waits in the
  hub, with no connection in its hand (`pos.sync.pgstore.Turn`);
- a write waits `db.WAIT` seconds, for its turn and in PostgreSQL for a lock somebody else holds, and is
  told then: `StuckError`, answered 503 `not_written`, with nothing of it in the log;
- while the log is stuck one write at a time tries, and every other is told at once, before it holds
  anything or takes a number;
- the first write that goes through ends it, and a step that was refused is taken once when sent again.

No test here waits out a clock: a wait is made to run out by hand (`Watched.gives_up`, `Ticks`), or it is a
few hundredths of a second inside PostgreSQL with the lock held until the test lets go, so what comes of it
does not turn on how busy the machine is. `soon` is only there so that a write which waits where it should
be told fails its test and does not hang it.
"""

from __future__ import annotations

import logging
import os
import threading
import uuid
from collections.abc import Callable, Iterator
from contextlib import ExitStack, contextmanager
from typing import Any

import psycopg
import psycopg_pool
import pytest
from fastapi.testclient import TestClient
from psycopg import errors
from psycopg.conninfo import make_conninfo

from pos import db
from pos.api.app import create_app
from pos.api.owed import TICKETS
from pos.api.refusals import REFUSALS
from pos.sync import pgstore
from pos.sync.oplog import OpStore
from pos.sync.pgstore import PgOpStore, StuckError, Turn

from .conftest import T0, make_op
from .orders.test_menu_orders import payload
from .test_owed import hub, papers, rung, sent

DSN = os.environ.get("POS_TEST_DATABASE_URL")
on_postgresql = pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")

LONGEST = 20.0
"""Seconds a test gives a thread to do what it should do at once. Never waited out where the hub is right."""

PATIENT = 3600.0
"""A wait nobody could sit out: a write that is told under it was told without waiting."""

WORDS = "The hub cannot write this down just now. Try again in a moment."


def soon(do: Callable[[], Any]) -> Any:
    """What `do` gives or raises, done on a thread of its own: one that still waits after `LONGEST` fails the
    test where it would have hung it."""
    box: dict[str, Any] = {}

    def run() -> None:
        try:
            box["gave"] = do()
        except BaseException as err:  # noqa: BLE001  (handed to the test, whatever it is)
            box["raised"] = err

    thread = threading.Thread(target=run, daemon=True)
    thread.start()
    thread.join(LONGEST)
    assert not thread.is_alive(), "it still waits, where it should have been told"
    if "raised" in box:
        raise box["raised"]
    return box["gave"]


class Ticks:
    """A clock that only counts, moved by hand."""

    def __init__(self) -> None:
        self.now = 500.0

    def __call__(self) -> float:
        return self.now


class Watched:
    """The turn's own lock, which says when somebody starts to wait for it and for how long at the most, and
    can let a wait run out without anybody sitting it out."""

    def __init__(self, lock: Any) -> None:
        self._lock = lock
        self.waiting = threading.Semaphore(0)  # one for each wait that began
        self.waited = 0
        self.at_most: list[float] = []  # how long each wait was willing to be
        self.gives_up = False
        self.got: Callable[[], None] | None = None  # called the instant a write has the lock without a wait

    def acquire(self, blocking: bool = True, timeout: float = -1) -> bool:
        if not blocking:
            got = bool(self._lock.acquire(False))
            if got and self.got is not None:
                self.got()
            return got
        self.waited += 1
        self.at_most.append(timeout)
        self.waiting.release()
        if self.gives_up:
            return False  # the wait ran out
        return bool(self._lock.acquire(True, timeout))

    def release(self) -> None:
        self._lock.release()

    def locked(self) -> bool:
        return bool(self._lock.locked())


class Writing:
    """A write that has its turn and stays at it until the test says how it ends."""

    def __init__(self, turn: Turn) -> None:
        self.turn = turn
        self.inside, self.end = threading.Event(), threading.Event()
        self.ends: BaseException | None = None
        self.raised: BaseException | None = None
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()
        assert self.inside.wait(LONGEST), "the write did not get its turn"

    def _run(self) -> None:
        try:
            with self.turn.taken():
                self.inside.set()
                self.end.wait(LONGEST)
                if self.ends is not None:
                    raise self.ends
        except BaseException as err:  # noqa: BLE001  (looked at by the test)
            self.raised = err

    def over(self, ends: BaseException | None = None) -> BaseException | None:
        """The write ends: it went through, or PostgreSQL gave it up (`ends`). What it raised, if anything."""
        self.ends = ends
        self.end.set()
        self.thread.join(LONGEST)
        assert not self.thread.is_alive()
        return self.raised


def given_up() -> errors.LockNotAvailable:
    """What PostgreSQL raises for a statement that waited its `lock_timeout` for a lock."""
    return errors.LockNotAvailable("canceling statement due to lock timeout")


def stuck(turn: Turn) -> None:
    """The log is found stuck: a write got its turn and was given up in the database."""
    with pytest.raises(StuckError), turn.taken():
        raise given_up()
    assert turn.stuck


def lines(caplog: Any) -> list[str]:
    return [record.getMessage() for record in caplog.records if record.name == "pos.sync.pgstore"]


@pytest.fixture
def patient(monkeypatch):
    monkeypatch.setattr(db, "WAIT", PATIENT)


# --- whose turn it is -------------------------------------------------------------------------------------


def test_the_log_is_written_by_one_write_at_a_time_and_the_next_waits_in_the_hub(patient):
    """Sixteen writes stood at the database together, fifteen of them waiting for the one, each with a
    connection. The second now waits here for the first to be done, and asks for a connection after."""
    turn = Turn()
    watched = turn._lock = Watched(turn._lock)
    first, order = Writing(turn), []

    def second() -> None:
        with turn.taken():
            order.append("the second is at it" if first.end.is_set() else "two at once")

    waiter = threading.Thread(target=second, daemon=True)
    waiter.start()
    assert watched.waiting.acquire(timeout=LONGEST)  # it waits for its turn
    assert order == []
    assert first.over() is None
    waiter.join(LONGEST)
    assert order == ["the second is at it"] and not turn.stuck
    assert watched.at_most == [PATIENT]  # as long as a write waits (`db.WAIT`), and not for ever
    turn.admit()  # and nobody is told anything: writes queue for a moment on any busy evening


def test_a_write_given_up_in_the_database_is_told_as_stuck_and_gives_its_turn_back(patient, caplog):
    turn = Turn()
    with caplog.at_level(logging.INFO, logger="pos.sync.pgstore"):
        with pytest.raises(StuckError) as told, turn.taken():
            raise given_up()
    # a failure of the database like any other to whoever catches those (the loops, the layer that answers
    # 503), with what PostgreSQL said behind it
    assert isinstance(told.value, psycopg.OperationalError)
    assert isinstance(told.value.__cause__, errors.LockNotAvailable)
    assert turn.stuck and not turn._lock.locked()
    said = lines(caplog)
    assert len(said) == 1 and "order log" in said[0] and "holds up no read" in said[0]


def test_while_the_log_is_stuck_one_write_tries_and_every_other_is_told_at_once(patient, caplog):
    turn = Turn()
    watched = turn._lock = Watched(turn._lock)
    with caplog.at_level(logging.INFO, logger="pos.sync.pgstore"):
        stuck(turn)
        turn.admit()  # nobody is at it: whoever comes now is the one that tries
        trying = Writing(turn)
        for _ in range(3):
            with pytest.raises(StuckError):
                soon(turn.admit)  # asked before anything is held: told
            with pytest.raises(StuckError), turn.taken():
                raise AssertionError("it got a turn behind a write that is stuck")
        assert watched.waited == 0  # told, all of them, without one wait
        # the one that tried is given up too: the log is still stuck, and the next that comes tries
        assert isinstance(trying.over(given_up()), StuckError) and turn.stuck
        again = Writing(turn)
        with pytest.raises(StuckError):
            soon(turn.admit)
        assert again.over() is None
    assert not turn.stuck  # it went through: that ends it
    turn.admit()
    with turn.taken():
        pass
    said = lines(caplog)
    # said once when it began and once when it was over, however many writes were turned away between
    assert len(said) == 2 and "go through again" in said[1]


def test_a_write_whose_turn_does_not_come_in_time_is_told_and_so_is_whoever_comes_after(patient, caplog):
    """The write that has the turn is held up where no `lock_timeout` reaches (a disk that stalls under its
    commit): it never comes back to say so. The ones behind it find out by waiting, once."""
    turn = Turn()
    watched = turn._lock = Watched(turn._lock)
    held_up = Writing(turn)
    watched.gives_up = True  # the wait for the turn runs out
    with caplog.at_level(logging.INFO, logger="pos.sync.pgstore"):
        with pytest.raises(StuckError), turn.taken():
            raise AssertionError("two at once")
        assert turn.stuck and watched.waited == 1 and watched.at_most == [PATIENT]
        watched.gives_up = False
        for _ in range(3):
            with pytest.raises(StuckError):
                soon(turn.admit)
            with pytest.raises(StuckError), turn.taken():
                raise AssertionError("two at once")
        assert watched.waited == 1  # nobody waited after the first
        assert held_up.over() is None  # the disk lets go, and the write is in the log
    assert not turn.stuck
    assert len(lines(caplog)) == 2


def test_whoever_waited_behind_a_write_that_was_given_up_is_given_up_with_it(patient):
    """Not the next to wait its three seconds in the database with the others still behind it: the one that
    tries next is one that comes fresh."""
    turn = Turn()
    watched = turn._lock = Watched(turn._lock)
    first, got = Writing(turn), []

    def behind() -> None:
        try:
            with turn.taken():
                got.append("a turn")
        except StuckError:
            got.append("told")

    waiters = [threading.Thread(target=behind, daemon=True) for _ in range(3)]
    for waiter in waiters:
        waiter.start()
    for _ in waiters:
        assert watched.waiting.acquire(timeout=LONGEST)  # all three wait behind the first
    assert isinstance(first.over(given_up()), StuckError)
    for waiter in waiters:
        waiter.join(LONGEST)
    assert got == ["told"] * 3 and turn.stuck and not turn._lock.locked()


def test_a_write_that_has_been_at_it_too_long_holds_up_nobody_who_asks_first(monkeypatch, caplog):
    """A call of a screen asks before it holds anything (`admit`). Without that, the calls behind a write
    that never comes back would each wait at whatever the call holds for its step (the hold on a counted
    dish, on a fire), where no wait ever runs out, until the hub has no thread left for a read."""
    monkeypatch.setattr(db, "WAIT", 3.0)
    ticks = Ticks()
    turn = Turn(ticks=ticks)
    held_up = Writing(turn)
    ticks.now += 2.9
    turn.admit()  # at work, and not for long: the next waits for it as ever
    assert not turn.stuck
    ticks.now += 0.2
    with caplog.at_level(logging.INFO, logger="pos.sync.pgstore"):
        for _ in range(3):
            with pytest.raises(StuckError):
                turn.admit()
        assert turn.stuck and len(lines(caplog)) == 1
        ticks.now += 40.0
        assert held_up.over() is None
    assert not turn.stuck
    said = lines(caplog)
    assert len(said) == 2 and "43 seconds" in said[1]  # how long the log took nothing, for whoever reads it


def test_a_write_that_has_just_got_its_turn_is_not_taken_for_the_one_before_it(monkeypatch):
    """After a quiet minute a write gets its turn, and another call asks at that very instant, before the
    first has noted when it began. It must not read the time of the write before, a minute old, and take
    the log for stuck: that would be a refusal after every lull."""
    monkeypatch.setattr(db, "WAIT", 3.0)
    ticks = Ticks()
    turn = Turn(ticks=ticks)
    watched = turn._lock = Watched(turn._lock)
    with turn.taken():
        pass  # a write, long over
    ticks.now += 60.0
    asked: list[str] = []

    def at_that_instant() -> None:
        try:
            turn.admit()
        except StuckError:
            asked.append("told that the log is stuck")
        else:
            asked.append("waits as ever")

    watched.got = at_that_instant
    with turn.taken():
        pass
    assert asked == ["waits as ever"] and not turn.stuck


@pytest.mark.parametrize("ends", [errors.ReadOnlySqlTransaction("a standby"), ValueError("unknown op kind")])
def test_a_write_the_database_refused_for_a_reason_of_its_own_is_not_a_wait(patient, ends):
    """A standby refuses, a batch is wrong: each goes on to its caller as it came, and neither says the log
    is stuck. Each also ends a wait that was: the database answered."""
    turn = Turn()
    for was_stuck in (False, True):
        if was_stuck:
            stuck(turn)
        with pytest.raises(type(ends)) as raised, turn.taken():
            raise ends
        assert raised.value is ends and not turn.stuck and not turn._lock.locked()
        turn.admit()


@pytest.mark.parametrize(
    "ends",
    [
        psycopg_pool.PoolTimeout("couldn't get a connection after 3.00 sec"),
        psycopg.OperationalError("the connection is lost"),
        errors.DiskFull("could not extend file"),
    ],
)
def test_a_write_the_database_did_not_answer_says_nothing_about_the_log(patient, caplog, ends):
    """No connection in time, a connection that broke, a disk that is full: the write goes on to its caller
    as it came (503 `no_database`), and it changes nothing here. A log that took writes is not called
    stuck for it. A log that was stuck is not called well for it either: until 2026-12-25 it was, so that a
    database that was away had "writes go through again" in the log every three seconds, with none going
    through. The next write that the database does take ends it, and that is said once."""
    turn = Turn()
    caplog.set_level(logging.WARNING, logger="pos.sync.pgstore")
    with pytest.raises(type(ends)) as raised, turn.taken():
        raise ends
    assert raised.value is ends and not turn.stuck and not turn._lock.locked()
    assert lines(caplog) == []

    stuck(turn)
    assert len(lines(caplog)) == 1
    for _ in range(3):  # the next that finds nobody at the log tries, and is not answered either
        turn.admit()
        with pytest.raises(type(ends)) as raised, turn.taken():
            raise ends
        assert raised.value is ends and turn.stuck and not turn._lock.locked()
    assert len(lines(caplog)) == 1, lines(caplog)

    with turn.taken():
        pass  # this one the database took
    assert not turn.stuck
    assert len(lines(caplog)) == 2 and "go through again" in lines(caplog)[1]


# --- what a screen is answered ----------------------------------------------------------------------------


def says_not_written(answer: Any) -> None:
    assert answer.status_code == 503, (answer.status_code, answer.text)
    assert answer.headers["content-type"].startswith("application/json")
    detail = answer.json()["detail"]
    assert detail == {"error": "not_written", "message": WORDS} and REFUSALS["not_written"] == (503,)


def to_go(op_id: str = "open", order_id: str = "o1") -> dict[str, Any]:
    return {**payload(op_id, "create", 1, order_type="takeout", customer_name="Ann"), "order_id": order_id}


@pytest.fixture
def memory_hub():
    """A hub with no database, for the answer itself: the store is told by hand what to do."""
    app = create_app(OpStore(physical=lambda: T0 + 100))
    with TestClient(app, raise_server_exceptions=False) as client:
        yield app, client


def test_a_write_the_log_did_not_take_is_answered_503_not_written_in_json(memory_hub, monkeypatch, caplog):
    app, client = memory_hub

    def held_up(ops: Any, owes: Any = (), number: Any = None) -> list[Any]:
        raise StuckError("the order log takes no write just now")

    monkeypatch.setattr(app.state.store, "append", held_up)
    with caplog.at_level(logging.INFO, logger="pos.api.database"):
        says_not_written(client.post("/orders/o1/ops", json=[to_go()]))
    # the log says it once when it begins and once when it is over (`Turn`), not a line for every call
    # that is turned away meanwhile: with twenty screens that is four hundred lines a minute
    assert [record for record in caplog.records if record.name == "pos.api.database"] == []
    # and it is not the word for a database that is away, nor the one that sends a screen to the other hub
    assert REFUSALS["no_database"] == REFUSALS["read_only"] == (503,)
    assert client.get("/health").status_code == 200


def test_a_call_is_told_before_it_holds_anything_or_takes_a_number(memory_hub, monkeypatch):
    """The call asks the log first (`admit`). A to-go order turned away there has taken no number of the
    day: asked every three seconds by every screen for a minute, the numbers would go 41, 42, 63."""
    app, client = memory_hub
    store, stored = app.state.store, []

    def refuses() -> None:
        raise StuckError("the order log takes no write just now")

    real = store.append
    monkeypatch.setattr(store, "admit", refuses, raising=False)
    monkeypatch.setattr(store, "append", lambda ops, **more: stored.append(ops) or real(ops, **more))
    for _ in range(5):
        says_not_written(client.post("/orders/o1/ops", json=[to_go()]))
    assert stored == []
    # a batch nobody can read is still told so, which is what lets a screen set it aside
    unknown = {**payload("x", "no_such_kind", 2), "order_id": "o1"}
    assert client.post("/orders/o1/ops", json=[unknown]).status_code == 422
    monkeypatch.setattr(store, "admit", lambda: None, raising=False)
    assert client.post("/orders/o1/ops", json=[to_go()]).status_code == 202
    assert client.get("/orders/o1").json()["fields"]["order_no"] == 1  # the day's first number, not its sixth


# --- on PostgreSQL ----------------------------------------------------------------------------------------


@pytest.fixture
def waits(monkeypatch):
    """The hub's wait, short: a write that cannot have its lock is given up after a few hundredths of a
    second, with the lock held until the test lets go."""
    monkeypatch.setattr(db, "WAIT", 0.05)


@pytest.fixture
def name() -> str:
    return f"stuck-{uuid.uuid4().hex[:12]}"


@pytest.fixture
def pg(monkeypatch, name):
    assert DSN
    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, ops_owed, schema_migrations")
    monkeypatch.setattr(db, "_pools", {})  # whatever other tests still hold is not this store's
    store = PgOpStore(make_conninfo(DSN, application_name=name), physical=lambda: T0 + 1_000)
    yield store
    store.close()


@pytest.fixture
def other(pg):
    """Another session at the same database: the second program, or the session somebody left open."""
    assert DSN
    conn = psycopg.connect(DSN, autocommit=False)
    yield conn
    conn.rollback()  # whatever it held is let go of, so that no write of a failed test waits on
    conn.close()


HELD = {
    "the table": "LOCK TABLE ops IN SHARE ROW EXCLUSIVE MODE",  # writers wait, readers read: the shift test's
    "the writers' own lock": f"SELECT pg_advisory_xact_lock({pgstore._APPEND_LOCK})",  # a second program, hung
}
HOLDS = pytest.mark.parametrize("held", list(HELD), ids=list(HELD))


def sessions(name: str) -> list[tuple[str, str | None]]:
    """What each of the store's connections is at: its state, and what it waits for."""
    assert DSN
    with psycopg.connect(DSN, autocommit=True) as conn:
        rows = conn.execute(
            "SELECT state, wait_event_type FROM pg_stat_activity WHERE application_name = %s", (name,)
        ).fetchall()
    return [(str(state), kind) for state, kind in rows]


@on_postgresql
@HOLDS
def test_a_write_that_cannot_have_its_lock_is_given_up_and_leaves_nothing_behind(pg, other, waits, name, held):
    first = pg.append([make_op("create", "o1", at=1, table=4)])
    other.execute(HELD[held])
    step = [make_op("add_line", "o1", at=2, line_id="L1", item="Tea"), make_op("create", "o2", at=3, table=5)]
    for _ in range(3):  # it waited for as long as the lock was held
        with pytest.raises(StuckError):
            soon(lambda: pg.append(step, owes=(TICKETS,)))
    # nothing of it is in the log, nothing is owed for it, and no connection is still at it
    assert pg.cursor == 1 and pg.owed() == [] and [e.order_id for e in pg.index()] == ["o1"]
    assert not [at for at in sessions(name) if at[0].startswith("idle in transaction") or at[1] == "Lock"]
    # the reads were never held up: the log, the index, an order as it stands
    assert pg.since(0) == first and pg.view("o1").fields == {"table": 4} and step[0].op_id not in pg
    other.rollback()
    # sent again, it is taken, once, as if it had never been refused
    assert pg.append(step, owes=(TICKETS,)) == step and pg.append(step) == []
    assert pg.cursor == 3 and [found.op_ids for found in pg.owed()] == [tuple(op.op_id for op in step)]
    assert not pg._turn.stuck


@on_postgresql
def test_a_database_that_takes_no_writes_still_says_so_in_its_own_word(pg, monkeypatch):
    """A standby, or a database set to refuse writes: the write is refused as it always was (`ReadOnlyError`,
    answered 503 `read_only`, on which a screen moves to the hub in charge). Asking for the wait first
    changes nothing of it, and it is no log that is stuck."""
    assert DSN
    pg.append([make_op("create", "o1", at=1, table=4)])
    reads_only = PgOpStore(make_conninfo(DSN, options="-c default_transaction_read_only=on"), physical=pg.now_ms)
    try:
        for _ in range(2):
            with pytest.raises(pgstore.ReadOnlyError):
                reads_only.append([make_op("add_line", "o1", at=2, line_id="L1", item="Tea")])
            reads_only.admit()
        assert not reads_only._turn.stuck and reads_only.cursor == 1
        c = TestClient(create_app(reads_only), raise_server_exceptions=False)
        refused = c.post("/orders/o1/ops", json=[payload("close", "close", 9)])
        assert refused.status_code == 503 and refused.json()["detail"] == {"error": "read_only"}
    finally:
        reads_only.close()


@on_postgresql
def test_the_wait_is_this_write_s_alone_and_is_asked_for_before_the_first_lock(pg, monkeypatch):
    """`lock_timeout` is set for the write's own transaction, ahead of the writers' lock, from `db.WAIT`.
    The connection goes back to the pool without it: the next to have it (a read, the menu's save, a
    migration that waits for another program on purpose) waits as it always did."""
    monkeypatch.setattr(db, "WAIT", 7.0)
    told: list[str] = []
    wrote: list[int] = []  # the connection the write had, by its number in PostgreSQL
    shared = pg._pool

    class Listening:
        def __init__(self, conn: Any) -> None:
            self._conn = conn

        def execute(self, sql: Any, *more: Any, **how: Any) -> Any:
            told.append(" ".join(str(sql).split()))
            if "pg_advisory_xact_lock" in told[-1]:
                wrote.append(self._conn.info.backend_pid)
                told.append(f"lock_timeout is {self._conn.execute('SHOW lock_timeout').fetchone()[0]}")
            return self._conn.execute(sql, *more, **how)

        def __getattr__(self, attribute: str) -> Any:
            return getattr(self._conn, attribute)

    class Told:
        @contextmanager
        def connection(self, *args: Any, **kwargs: Any) -> Iterator[Any]:
            told.append("a connection" if pg._turn._lock.locked() else "a connection, with no turn")
            with shared.connection(*args, **kwargs) as conn:
                yield Listening(conn)

    pg._pool = Told()  # type: ignore[assignment]
    try:
        assert len(pg.append([make_op("create", "o1", at=1, table=4)])) == 1
    finally:
        pg._pool = shared
    # the write had its turn before it asked for a connection: one that waits its turn holds none
    assert told[0] == "a connection"
    wait = next(at for at, said in enumerate(told) if "lock_timeout" in said and "set_config" in said)
    lock = next(at for at, said in enumerate(told) if "pg_advisory_xact_lock" in said)
    assert wait < lock and told[lock + 1] == "lock_timeout is 7s"
    with ExitStack() as taken:  # the pool's connections, one after another, until the write's own comes up
        for _ in range(db.most()):
            conn = taken.enter_context(shared.connection())
            if conn.info.backend_pid == wrote[0]:
                assert conn.execute("SHOW lock_timeout").fetchone() == ("0",)
                break
        else:
            raise AssertionError("the connection the write had is no longer the pool's")


@on_postgresql
def test_one_write_waits_in_the_database_and_the_rest_hold_nothing(pg, other, monkeypatch, name):
    """As the shift test had it, small: the table is locked, a write is waiting in PostgreSQL with the wait a
    restaurant's hub has, and more come. Each is told at once; one connection is at the lock and no other."""
    first = pg.append([make_op("create", "o1", at=1, table=4)])
    other.execute(HELD["the table"])
    monkeypatch.setattr(db, "WAIT", 0.05)
    with pytest.raises(StuckError):
        soon(lambda: pg.append([make_op("create", "o2", at=2, table=5)]))  # the log is found stuck
    monkeypatch.setattr(db, "WAIT", PATIENT)
    reached = threading.Event()
    shared = pg._pool

    class Told:
        @contextmanager
        def connection(self, *args: Any, **kwargs: Any) -> Iterator[Any]:
            with shared.connection(*args, **kwargs) as conn:
                reached.set()
                yield conn

    step = [make_op("create", "o3", at=3, table=6)]
    took: list[Any] = []
    pg._pool = Told()  # type: ignore[assignment]
    trying = threading.Thread(target=lambda: took.append(pg.append(step)), daemon=True)
    trying.start()
    assert reached.wait(LONGEST)  # the one that tries has its connection, and waits at the lock with it
    pg._pool = shared
    for at in range(20):
        with pytest.raises(StuckError):
            soon(pg.admit)
        with pytest.raises(StuckError):
            soon(lambda at=at: pg.append([make_op("create", f"late{at}", at=10 + at, table=7)]))
    assert trying.is_alive()
    # twenty writes were turned away and one waits: of the hub's connections, one at the most is not at rest
    assert sum(1 for state, _ in sessions(name) if state != "idle") <= 1
    assert pg.cursor == 1 and pg.since(0) == first and [e.order_id for e in pg.index(status="open")] == ["o1"]
    other.rollback()  # whoever held the lock lets go
    trying.join(LONGEST)
    assert took == [step] and not pg._turn.stuck
    pg.admit()
    assert pg.append([make_op("create", "o4", at=4, table=8)]) and pg.cursor == 3


@on_postgresql
@HOLDS
def test_a_screen_is_told_503_while_reads_and_health_go_on_and_its_step_is_taken_once(pg, other, waits, held):
    c = hub(pg)
    rung(c, ("L1", 2))
    fire = [payload("fire", "fire", 50, course="*")]
    other.execute(HELD[held])
    for _ in range(2):  # the screen sends it again every three seconds until a hub takes it
        says_not_written(soon(lambda: c.post("/orders/o1/ops", json=fire)))
    # nothing of it happened: no ticket, the dish not sent, nothing owed for it
    assert papers(c) == [] and sent(c) == [] and pg.owed() == []
    for path in ("/health", "/orders?status=open", "/orders/o1", "/orders/o1/check", "/menu/86", "/floor"):
        assert soon(lambda path=path: c.get(path)).status_code == 200, path
    assert c.get("/health").json()["cursor"] == 2
    other.rollback()
    taken = c.post("/orders/o1/ops", json=fire)
    assert taken.status_code == 202 and taken.json()["accepted"] == ["fire"] and taken.json()["refused"] == []
    assert len(papers(c)) == 1 and sent(c) == ["L1"] and pg.owed() == []
    # and once more, as a screen does whose answer was lost: there already, and no second ticket
    assert c.post("/orders/o1/ops", json=fire).json()["accepted"] == []
    assert len(papers(c)) == 1 and c.get("/health").json()["cursor"] == 3


@on_postgresql
def test_a_to_go_order_turned_away_while_another_write_tries_takes_no_number(pg, other, monkeypatch):
    c = hub(pg)
    other.execute(HELD["the table"])
    monkeypatch.setattr(db, "WAIT", 0.05)
    says_not_written(soon(lambda: c.post("/orders/o1/ops", json=[to_go()])))  # found stuck; it tried, with a number
    monkeypatch.setattr(db, "WAIT", PATIENT)
    reached = threading.Event()
    shared = pg._pool

    class Told:
        @contextmanager
        def connection(self, *args: Any, **kwargs: Any) -> Iterator[Any]:
            with shared.connection(*args, **kwargs) as conn:
                reached.set()
                yield conn

    pg._pool = Told()  # type: ignore[assignment]
    trying = threading.Thread(target=lambda: pg.append([make_op("create", "o9", at=9, table=6)]), daemon=True)
    trying.start()
    assert reached.wait(LONGEST)
    pg._pool = shared
    for _ in range(5):
        says_not_written(soon(lambda: c.post("/orders/o1/ops", json=[to_go()])))
    other.rollback()
    trying.join(LONGEST)
    assert c.post("/orders/o1/ops", json=[to_go()]).status_code == 202
    # one number went with the write that found the log stuck (it is taken before the log is asked: the
    # shift test's finding 3); the five turned away at the door took none
    assert c.get("/orders/o1").json()["fields"]["order_no"] == 2
