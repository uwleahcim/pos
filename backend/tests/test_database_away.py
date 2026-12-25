"""Audit of 2026-12-24, part 2, finding 1: a database that restarts, or is away for a while.

PostgreSQL restarts (an update, a crash it recovers from, the machine's own housekeeping) and every
connection the hub held at rest is dead. The hub handed them out all the same, one to a call, and each call
that got one was answered 500 in plain text: eleven calls in a row with eleven connections at rest. With the
database away, a call waited thirty seconds for a connection and was answered 500 then; back after forty
seconds, the hub answered again twenty seconds later, for the pool waits longer and longer between its tries.

What holds now (docs/hub-reliability.md, "The database"): a connection is asked whether it is still there as
it is handed out, and one that is not takes the others at rest with it; a call waits `db.WAIT` seconds for a
connection and is then answered 503 `no_database`, in JSON, by whatever part of the hub the failure came up
in; the pool gives a try up after `db.AGAIN` seconds, so the next call that comes asks at once; and the
hub's start still waits `db.FIRST` seconds for a database that is not there yet.

The tests that need PostgreSQL reach it through a port of their own that hands every connection on (`Way`),
which can be shut and opened: a database that is away, without anybody's PostgreSQL being stopped.
"""

from __future__ import annotations

import logging
import os
import socket
import threading
import time
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any

import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.conninfo import conninfo_to_dict, make_conninfo
from psycopg_pool import PoolTimeout

from pos import db
from pos import migrations as migrations_of
from pos.api.refusals import REFUSALS

DSN = os.environ.get("POS_TEST_DATABASE_URL")
on_postgresql = pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")

READS = ("/health", "/floor", "/orders?status=open")
"""Calls whose routes ask the database every time. (The menu's revision, for one, is answered from memory:
for such a call only the gate asks the database, once in two seconds at the most.)"""


# --- the stand-ins: a pool that remembers how it was made, and a database's migrations ----------------------


class Conn:
    """A connection that answers, or one PostgreSQL hung up on."""

    def __init__(self, *, gone: bool = False) -> None:
        self.autocommit = False
        self.gone = gone
        self.asked = 0

    def execute(self, query: str) -> None:
        self.asked += 1
        if self.gone:
            raise psycopg.OperationalError("server closed the connection unexpectedly")


class FakePool:
    made: list[FakePool] = []

    def __init__(self, dsn: str, **how: Any) -> None:
        self.dsn, self.how = dsn, how
        self.closed = False
        self.weeded = 0
        FakePool.made.append(self)

    @contextmanager
    def connection(self, timeout: float | None = None) -> Iterator[Conn]:
        yield Conn()

    def check(self) -> None:
        self.weeded += 1

    def close(self) -> None:
        self.closed = True


class Migrating:
    """Stands in for `pos.migrations.migrate`: the database is not there for the first `misses` askings."""

    def __init__(self, misses: int = 0, *, clock: Clock | None = None, takes: float = 0.0) -> None:
        self.misses, self.asked = misses, 0
        self.clock, self.takes = clock, takes

    def __call__(self, pool: object, migrations: object = None) -> migrations_of.Outcome:
        self.asked += 1
        if self.clock is not None:
            self.clock.now += self.takes  # each asking waited this long for a connection
        if self.asked <= self.misses:
            raise PoolTimeout("couldn't get a connection after 3.00 sec")
        return migrations_of.Outcome(1, 1, applied=(), made=frozenset())


class Clock:
    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


@pytest.fixture
def fake(monkeypatch):
    FakePool.made = []
    monkeypatch.setattr(db, "ConnectionPool", FakePool)
    monkeypatch.setattr(db, "_pools", {})
    monkeypatch.setattr(db, "_made", {})
    return FakePool.made


# --- how the pool is made ---------------------------------------------------------------------------------


def test_a_call_waits_seconds_for_a_connection_and_the_pool_gives_a_try_up_sooner_still(fake, monkeypatch):
    monkeypatch.setattr(migrations_of, "migrate", Migrating())
    db.pool("postgresql://hub/pos").close()
    how = fake[0].how
    assert how["timeout"] == db.WAIT and how["reconnect_timeout"] == db.AGAIN
    # a call that waits is told within seconds, well inside what the app waits for an answer (15 s), and
    # the pool's last try for a connection comes while that call still waits
    assert 1 <= db.AGAIN < db.WAIT <= 5
    assert db.FIRST >= 30  # the start's patience is what it was


def test_a_connection_is_asked_whether_it_is_there_as_it_is_handed_out(fake, monkeypatch):
    monkeypatch.setattr(migrations_of, "migrate", Migrating())
    held = db.pool("postgresql://hub/pos")
    asked_first = fake[0].how["check"]
    there = Conn()
    asked_first(there)
    assert there.asked == 1 and fake[0].weeded == 0  # it answered: nothing else is looked at
    assert there.autocommit is False  # and it is left as it was found
    held.close()


def test_a_connection_that_is_gone_takes_the_others_at_rest_with_it(fake, monkeypatch):
    """PostgreSQL restarted: every connection at rest is as dead as this one. The pool takes this one away
    and hands out the next, with a wait that doubles between them, so a call met three dead ones and gave
    up. Weeded all at once, the call's next try is a new connection."""
    monkeypatch.setattr(migrations_of, "migrate", Migrating())
    held = db.pool("postgresql://hub/pos")
    asked_first = fake[0].how["check"]
    with pytest.raises(psycopg.OperationalError):
        asked_first(Conn(gone=True))  # raised on: the pool is told that this one is no good
    assert fake[0].weeded == 1
    held.close()


# --- the start ---------------------------------------------------------------------------------------------


def test_the_first_hold_waits_for_a_database_that_is_not_there_yet(fake, monkeypatch, caplog):
    """A hub that starts before its database (both come up together after a power cut) waited thirty
    seconds for it, and still does: each asking gives up after `WAIT`, and the first hold asks again.
    It says once that it waits, so that a log that stands still is not a riddle."""
    clock = Clock()
    migrating = Migrating(misses=4, clock=clock, takes=db.WAIT)
    monkeypatch.setattr(migrations_of, "migrate", migrating)
    monkeypatch.setattr(db, "_ticks", clock)
    with caplog.at_level(logging.WARNING, logger="pos.db"):
        held = db.pool("postgresql://hub/pos")
    assert migrating.asked == 5 and db.holds() == 1 and not fake[0].closed
    said = [record.getMessage() for record in caplog.records if record.name == "pos.db"]
    assert len(said) == 1 and "waits up to 30 seconds" in said[0]
    held.close()


def test_the_first_hold_gives_up_when_the_database_stays_away(fake, monkeypatch):
    clock = Clock()
    migrating = Migrating(misses=10_000, clock=clock, takes=db.WAIT)
    monkeypatch.setattr(migrations_of, "migrate", migrating)
    monkeypatch.setattr(db, "_ticks", clock)
    with pytest.raises(PoolTimeout):
        db.pool("postgresql://hub/pos")
    assert db.FIRST <= clock.now - 1000.0 < db.FIRST + 2 * db.WAIT  # as long as it says, and no longer
    assert fake[0].closed and db.open_pools() == 0 and db.holds() == 0  # nothing stays open behind it


def test_the_first_hold_does_not_ask_again_after_a_failure_that_is_no_wait(fake, monkeypatch):
    """Only "no connection came" is waited out. A migration that fails (or anything else that is wrong
    with the database) would fail the same way thirty seconds later: it is said at once."""

    class Broken(Migrating):
        def __call__(self, pool: object, migrations: object = None) -> migrations_of.Outcome:
            self.asked += 1
            clock.now += db.WAIT
            raise psycopg.OperationalError("the disk is full")

    clock = Clock()
    broken = Broken()
    monkeypatch.setattr(migrations_of, "migrate", broken)
    monkeypatch.setattr(db, "_ticks", clock)
    with pytest.raises(psycopg.OperationalError, match="disk is full"):
        db.pool("postgresql://hub/pos")
    assert broken.asked == 1 and fake[0].closed and db.holds() == 0


def test_a_later_hold_does_not_wait_for_a_database_that_went_away(fake, monkeypatch):
    """Only the hold that opens the pool is patient. A store that comes later, to a database that was
    there a moment ago, is told at once, like any call."""
    clock = Clock()
    monkeypatch.setattr(db, "_ticks", clock)
    monkeypatch.setattr(migrations_of, "migrate", Migrating())
    first = db.pool("postgresql://hub/pos")
    gone = Migrating(misses=10_000, clock=clock, takes=db.WAIT)
    monkeypatch.setattr(migrations_of, "migrate", gone)
    with pytest.raises(PoolTimeout):
        db.pool("postgresql://hub/pos")
    assert gone.asked == 1 and db.holds() == 1
    first.close()


# --- what a call is answered when the database does not answer ----------------------------------------------


@pytest.fixture
def memory_hub(monkeypatch):
    """A hub with no database, for the answer itself: where the failure comes up is put in by hand."""
    monkeypatch.delenv("DATABASE_URL", raising=False)
    from pos.api.app import create_app

    app = create_app()
    with TestClient(app) as client:  # a failure nothing answers is raised here, as the server would log it
        yield app, client
    app.state.close_stores()


def _says_no_database(answer: Any) -> None:
    assert answer.status_code == 503, (answer.status_code, answer.text)
    assert answer.headers["content-type"].startswith("application/json")
    detail = answer.json()["detail"]
    assert detail["error"] == "no_database" and REFUSALS["no_database"] == (503,)
    assert detail["message"] == "The hub cannot reach its database just now. Try again in a moment."


def test_a_route_the_database_fails_under_answers_503_in_json(memory_hub, caplog):
    app, client = memory_hub

    @app.get("/zz/asks-the-database")
    def asks() -> dict[str, str]:
        raise PoolTimeout("couldn't get a connection after 3.00 sec\nand a second line nobody needs")

    with caplog.at_level(logging.WARNING, logger="pos.api.database"):
        _says_no_database(client.get("/zz/asks-the-database"))
    lines = [record.getMessage() for record in caplog.records if record.name == "pos.api.database"]
    assert len(lines) == 1  # one line for the call, not a page of where it happened
    assert "GET /zz/asks-the-database" in lines[0] and "couldn't get a connection after 3.00 sec" in lines[0]
    assert "second line" not in lines[0] and "\n" not in lines[0]
    assert all(record.exc_info is None for record in caplog.records if record.name == "pos.api.database")


def test_the_gate_every_call_passes_answers_the_same_when_it_is_the_one_that_asked(memory_hub, monkeypatch):
    """The gate reads the location's rule about screens before a route is reached, so a failure there
    never came by anything a route could answer with: it left as 500 whatever the routes did."""
    app, client = memory_hub

    def away(name: str) -> Any:
        raise psycopg.OperationalError("connection refused")

    monkeypatch.setattr(app.state.settings, "get", away)
    monkeypatch.setattr(app.state, "screens_rule", None, raising=False)
    _says_no_database(client.get("/floor"))


def test_a_failure_that_is_not_the_databases_is_still_a_fault_of_the_hub(memory_hub):
    app, client = memory_hub

    @app.get("/zz/has-a-bug")
    def bug() -> dict[str, str]:
        raise ValueError("nothing to do with the database")

    with pytest.raises(ValueError):  # nothing answers for it: the server says 500 and writes down where
        client.get("/zz/has-a-bug")


def test_an_answer_that_has_begun_is_not_answered_a_second_time(memory_hub):
    """A stream that fails on its way out cannot be taken back: the failure goes on as it came."""
    from starlette.responses import StreamingResponse

    app, client = memory_hub

    @app.get("/zz/stream")
    def stream() -> StreamingResponse:
        def parts() -> Iterator[bytes]:
            yield b"first"
            raise psycopg.OperationalError("the connection is lost")

        return StreamingResponse(parts(), media_type="text/plain")

    with pytest.raises(psycopg.OperationalError):  # and not a complaint about a second answer
        client.get("/zz/stream")


# --- on PostgreSQL -------------------------------------------------------------------------------------------


class Way:
    """A port that hands every connection on to PostgreSQL, and can be shut and opened again."""

    def __init__(self, to: tuple[str, int]) -> None:
        self.to = to
        self._lock = threading.Lock()
        self._pairs: list[tuple[socket.socket, socket.socket]] = []
        self._listening: socket.socket | None = None
        self.port = 0
        self.open()

    def open(self) -> None:
        listening = socket.socket()
        listening.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listening.bind(("127.0.0.1", self.port))
        listening.listen(64)
        self.port = listening.getsockname()[1]
        self._listening = listening
        threading.Thread(target=self._accept, args=(listening,), daemon=True).start()

    def _accept(self, listening: socket.socket) -> None:
        while True:
            try:
                near, _ = listening.accept()
            except OSError:
                return
            try:
                far = socket.create_connection(self.to)
            except OSError:
                near.close()
                continue
            with self._lock:
                self._pairs.append((near, far))
            for one, other in ((near, far), (far, near)):
                threading.Thread(target=self._pump, args=(one, other), daemon=True).start()

    @staticmethod
    def _hang_up(*ends: socket.socket) -> None:
        for end in ends:
            try:
                end.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                end.close()
            except OSError:
                pass

    def _pump(self, one: socket.socket, other: socket.socket) -> None:
        try:
            while data := one.recv(65536):
                other.sendall(data)
        except OSError:
            pass
        self._hang_up(one, other)

    def shut(self) -> None:
        """PostgreSQL is away: nothing listens, and every connection is hung up on."""
        listening, self._listening = self._listening, None
        if listening is not None:
            self._hang_up(listening)
        with self._lock:
            pairs, self._pairs = self._pairs, []
        for near, far in pairs:
            self._hang_up(near, far)


def _warm(dsn: str, connections: int) -> None:
    """So many connections are taken at once and given back: they are the pool's, at rest, afterwards.
    With a wait of its own: the pool opens one new connection at a time, and on a busy machine the last
    of the takers waits longer for its turn than a test's hub waits for a database."""
    held = db.pool(dsn, timeout=30.0)
    together = threading.Barrier(connections)

    def take() -> None:
        with held.connection() as conn:
            together.wait(timeout=30)
            conn.execute("select 1")

    taking = [threading.Thread(target=take) for _ in range(connections)]
    for thread in taking:
        thread.start()
    for thread in taking:
        thread.join(timeout=60)
    held.close()


class Hub:
    def __init__(self, app: Any, client: TestClient, way: Way, dsn: str, name: str) -> None:
        self.app, self.client, self.way, self.dsn, self.name = app, client, way, dsn, name

    def warm(self, connections: int) -> None:
        _warm(self.dsn, connections)
        assert self.sessions() >= connections

    def sessions(self) -> int:
        assert DSN
        with psycopg.connect(DSN) as conn:
            row = conn.execute("select count(*) from pg_stat_activity where application_name = %s", (self.name,))
            return int(row.fetchone()[0])

    def restart(self) -> None:
        """What a restart of PostgreSQL does to the hub's connections, and PostgreSQL is back at once."""
        assert DSN
        hang_up = "select pg_terminate_backend(pid) from pg_stat_activity where application_name = %s"
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute(hang_up, (self.name,))
        deadline = time.monotonic() + 30
        while self.sessions() and time.monotonic() < deadline:
            time.sleep(0.02)
        assert self.sessions() == 0

    def asked(self, path: str = "/health") -> tuple[Any, float]:
        began = time.monotonic()
        answer = self.client.get(path)
        return answer, time.monotonic() - began


@pytest.fixture
def waits(monkeypatch):
    """The hub's waits, short: no test sits out the seconds a restaurant's hub gives its database."""
    monkeypatch.setattr(db, "WAIT", 1.0)
    monkeypatch.setattr(db, "AGAIN", 0.4)


@pytest.fixture
def way():
    assert DSN
    at = conninfo_to_dict(DSN)
    made = Way((str(at.get("host") or "127.0.0.1"), int(at.get("port") or 5432)))
    yield made
    made.shut()


def _through(way: Way, name: str) -> str:
    assert DSN
    return make_conninfo(DSN, host="127.0.0.1", port=way.port, application_name=name)


@contextmanager
def _hub(monkeypatch, way: Way) -> Iterator[Hub]:
    from pos.api.app import create_app

    name = f"away-{uuid.uuid4().hex[:12]}"
    dsn = _through(way, name)
    monkeypatch.setenv("DATABASE_URL", dsn)
    monkeypatch.setattr(db, "_pools", {})  # whatever other tests still hold is not this hub's
    app = create_app()
    try:
        with TestClient(app, raise_server_exceptions=False) as client:
            yield Hub(app, client, way, dsn, name)
    finally:
        app.state.close_stores()


@pytest.fixture
def hub(monkeypatch, waits, way):
    with _hub(monkeypatch, way) as made:
        yield made


@pytest.fixture
def hub_as_installed(monkeypatch, way):
    """With the waits a restaurant's hub has, where the database is never away for long."""
    with _hub(monkeypatch, way) as made:
        yield made


@on_postgresql
def test_a_restart_of_postgresql_is_not_seen_by_a_single_call(hub_as_installed):
    """Eight connections at rest, every one hung up on: the next twenty calls are answered as ever. It
    was eight of them answered 500, one for each dead connection handed out. (Asking each connection as it
    is handed out is not enough by itself: the pool waits a second, then two, between one dead connection
    and the next it hands the same caller, so the first call met three and gave up.)"""
    hub = hub_as_installed
    hub.warm(8)
    hub.restart()
    answers = [hub.asked()[0].status_code for _ in range(20)]
    assert answers == [200] * 20


@on_postgresql
def test_a_database_that_is_away_is_said_so_soon_and_in_json(hub):
    hub.warm(4)
    hub.way.shut()
    for path in (*READS, "/health"):  # and once more, when the pool has given its tries up
        answer, took = hub.asked(path)
        _says_no_database(answer)
        assert took < 15, f"{path} waited {took:.1f} s"  # the wait here is one second; it was thirty


@on_postgresql
def test_no_call_is_answered_500_while_the_database_is_away(hub):
    hub.way.shut()
    for path in ("/health", "/floor", "/orders?status=open", "/menu/revision", "/menu", "/staff", "/tabs"):
        answer, _ = hub.asked(path)
        assert answer.status_code != 500, (path, answer.text[:200])
        if answer.status_code == 503:
            _says_no_database(answer)


@on_postgresql
def test_the_hub_answers_again_as_soon_as_the_database_is_back(hub):
    """Away for longer than the pool's first tries. Left to itself the pool looks again after one second,
    two more, four more and so on for five minutes, and nothing starts a new try while it sleeps: every
    call until its next look was turned away, with the database there. Here the database is back between
    the pool's own third look (about 3 seconds in) and its fourth (about 7)."""
    hub.way.shut()
    _says_no_database(hub.asked()[0])  # one second
    time.sleep(2.6)
    hub.way.open()
    answers = [hub.asked()[0].status_code for _ in range(2)]
    assert 200 in answers, answers
    assert hub.asked("/floor")[0].status_code == 200 and hub.asked()[0].status_code == 200


@on_postgresql
def test_whoever_asks_as_postgresql_restarts_waits_for_it_and_has_a_connection(monkeypatch, way):
    """A restart that takes a moment (PostgreSQL stops, and listens again a third of a second later), with
    the waits a restaurant's hub has, and one asker. The pool tries again about a second after its first
    try failed, while the asker still waits; were its tries given up at once, the asker would wait its
    three seconds for a connection nobody is opening. (In a hub another call or a loop may set a new try
    off meanwhile. This is the pool by itself, so that one call does not hang on another's coming.)"""
    dsn = _through(way, f"away-{uuid.uuid4().hex[:12]}")
    monkeypatch.setattr(db, "_pools", {})
    held = db.pool(dsn)
    try:
        _warm(dsn, 3)
        way.shut()
        threading.Timer(0.3, way.open).start()
        with held.connection() as conn:
            assert conn.execute("select 1").fetchone() == (1,)
    finally:
        held.close()


@on_postgresql
def test_a_hub_that_starts_before_its_database_waits_for_it(monkeypatch, waits, way):
    name = f"away-{uuid.uuid4().hex[:12]}"
    dsn = _through(way, name)
    monkeypatch.setattr(db, "_pools", {})
    way.shut()
    threading.Timer(1.6, way.open).start()  # longer than one wait for a connection (a second here)
    held = db.pool(dsn)
    try:
        with held.connection() as conn:
            assert conn.execute("select 1").fetchone() == (1,)
    finally:
        held.close()


@on_postgresql
def test_a_stores_own_wait_is_still_its_own(monkeypatch, waits, way):
    """The address list will not hold a typing server up for more than two seconds; a store that says how
    long it waits is told after that long, not after the pool's."""
    dsn = _through(way, f"away-{uuid.uuid4().hex[:12]}")
    monkeypatch.setattr(db, "_pools", {})
    monkeypatch.setattr(db, "WAIT", 3.0)  # far enough from the store's own for a busy machine to tell
    patient = db.pool(dsn)
    hurried = db.pool(dsn, timeout=0.05)
    try:
        way.shut()
        for held, least, most in ((hurried, 0.0, 1.5), (patient, 2.9, 30.0)):
            began = time.monotonic()
            with pytest.raises(psycopg.OperationalError), held.connection() as conn:
                conn.execute("select 1")
            took = time.monotonic() - began
            assert least <= took < most, (held is hurried, took)
    finally:
        hurried.close()
        patient.close()
