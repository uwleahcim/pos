"""Audit of 2026-11-29, 4.2: the hub goes into PostgreSQL through one pool of connections. Every store used
to open a pool of its own: two dozen pools, each holding a connection open and three threads to mind it,
fifty connections when they were all busy, and none of them closed when the hub stopped."""

from __future__ import annotations

import json
import os
import signal
import socket
import subprocess
import sys
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from psycopg.rows import dict_row, tuple_row

from pos import db
from pos import migrations as migrations_of

DSN = os.environ.get("POS_TEST_DATABASE_URL")


class Conn:
    def __init__(self) -> None:
        self.row_factory = tuple_row


class FakePool:
    """Stands in for psycopg's pool: remembers how it was made and how it was asked for a connection."""

    made: list[FakePool] = []

    def __init__(self, dsn: str, **how: object) -> None:
        self.dsn, self.how = dsn, how
        self.closed = False
        self.asked: list[float | None] = []
        self.conn = Conn()
        FakePool.made.append(self)

    @contextmanager
    def connection(self, timeout: float | None = None):
        assert not self.closed
        self.asked.append(timeout)
        yield self.conn

    def close(self) -> None:
        self.closed = True


class Migrating:
    """Stands in for `pos.migrations.migrate`: remembers the pools it was asked to bring up to date."""

    def __init__(self) -> None:
        self.asked: list[object] = []
        self.fails = False
        self.makes: frozenset[str] = frozenset()

    def __call__(self, pool: object, migrations: object = None) -> migrations_of.Outcome:
        self.asked.append(pool)
        if self.fails:
            raise migrations_of.Failed(migrations_of.MIGRATIONS[0], OSError("no room on the disk"))
        made, self.makes = self.makes, frozenset()
        return migrations_of.Outcome(1, 1, applied=(1,) if made else (), made=made)


@pytest.fixture
def migrating(monkeypatch):
    stand_in = Migrating()
    monkeypatch.setattr(migrations_of, "migrate", stand_in)
    return stand_in


@pytest.fixture
def fake(monkeypatch, migrating):
    FakePool.made = []
    monkeypatch.setattr(db, "ConnectionPool", FakePool)
    monkeypatch.setattr(db, "_pools", {})
    monkeypatch.setattr(db, "_made", {})
    return FakePool.made


def test_every_store_of_one_database_works_through_the_same_pool(fake):
    one, two, three = db.pool("postgresql://hub/pos"), db.pool("postgresql://hub/pos"), db.pool("postgresql://hub/pos")
    assert len(fake) == 1 and fake[0].how["min_size"] == 2 and fake[0].how["max_size"] == db.MOST
    with one.connection() as a, two.connection() as b, three.connection() as c:
        assert a is b is c
    other = db.pool("postgresql://elsewhere/pos")  # another database is another pool
    assert len(fake) == 2
    for held in (one, two, three, other):
        held.close()


def test_the_pool_closes_with_the_last_store_and_not_before(fake):
    one, two = db.pool("postgresql://hub/pos"), db.pool("postgresql://hub/pos")
    one.close()
    one.close()  # a store closed twice gives up its hold once
    assert not fake[0].closed and db.open_pools() == 1
    with two.connection():
        pass
    with pytest.raises(db.Closed):
        with one.connection():
            pass
    two.close()
    assert fake[0].closed and db.open_pools() == 0
    again = db.pool("postgresql://hub/pos")  # opened again after it closed: a new pool, not the dead one
    assert len(fake) == 2 and not fake[1].closed
    again.close()


def test_a_store_that_reads_rows_by_name_gets_them_and_leaves_the_connection_as_it_found_it(fake):
    menu, orders = db.pool("postgresql://hub/pos", row_factory=dict_row), db.pool("postgresql://hub/pos")
    with menu.connection() as conn:
        assert conn.row_factory is dict_row
    with orders.connection() as conn:
        assert conn.row_factory is tuple_row
    with pytest.raises(RuntimeError):
        with menu.connection() as conn:
            raise RuntimeError("the query failed")
    assert fake[0].conn.row_factory is tuple_row  # also after a failure


def test_a_store_that_must_not_wait_says_how_long_it_will(fake):
    addresses, orders = db.pool("postgresql://hub/pos", timeout=2.0), db.pool("postgresql://hub/pos")
    with addresses.connection():
        pass
    with orders.connection():
        pass
    with addresses.connection(timeout=0.5):
        pass
    assert fake[0].asked == [2.0, None, 0.5]


def test_a_pool_handed_in_is_used_as_it_is_and_left_open(fake):
    theirs = FakePool("postgresql://hub/pos")
    held = db.pool(theirs)
    with held.connection() as conn:
        assert conn is theirs.conn
    held.close()
    assert not theirs.closed and len(fake) == 1


# --- audit of 2026-11-29, 7.2: the hold on the database is where the database gets its tables --------------


def test_taking_a_hold_brings_the_database_up_to_date_and_a_pool_handed_in_is_left_alone(fake, migrating):
    one, two = db.pool("postgresql://hub/pos"), db.pool("postgresql://hub/pos")
    assert migrating.asked == [fake[0], fake[0]]  # each store that comes asks: the database answers, no memory
    other = db.pool("postgresql://elsewhere/pos")
    assert migrating.asked[-1] is fake[1]
    theirs = FakePool("postgresql://hub/pos")
    handed = db.pool(theirs)  # its owner prepared it
    assert len(migrating.asked) == 3
    for held in (one, two, other, handed):
        held.close()


def test_a_hold_is_not_taken_on_a_database_whose_migration_failed(fake, migrating):
    migrating.fails = True
    with pytest.raises(migrations_of.Failed):
        db.pool("postgresql://hub/pos")
    assert fake[0].closed and db.open_pools() == 0 and db.holds() == 0  # nothing stays open behind it
    migrating.fails = False
    kept = db.pool("postgresql://hub/pos")
    migrating.fails = True
    with pytest.raises(migrations_of.Failed):
        db.pool("postgresql://hub/pos")
    assert not fake[1].closed and db.holds() == 1  # the store that holds the pool keeps it
    kept.close()


def test_the_first_store_to_ask_is_told_that_its_table_was_only_just_made(fake, migrating):
    migrating.makes = frozenset({"held_ticket", "ops"})
    orders = db.pool("postgresql://hub/pos")  # the hold that brought the tables
    held, again = db.pool("postgresql://hub/pos"), db.pool("postgresql://hub/pos")
    assert not held.began("waste_entry")  # that one was there
    assert held.began("held_ticket") and not again.began("held_ticket") and not held.began("held_ticket")
    assert not db.pool(FakePool("postgresql://hub/pos")).began("ops")  # nobody's migrations ran through it
    for hold in (orders, held, again):
        hold.close()
    later = db.pool("postgresql://hub/pos")  # the hub after a restart: nothing was made this time
    assert not later.began("ops")
    later.close()


def test_the_size_of_the_pool_can_be_set_for_a_bigger_house(fake, monkeypatch):
    monkeypatch.setenv("POS_DB_POOL", "40")
    db.pool("postgresql://hub/pos").close()
    monkeypatch.setenv("POS_DB_POOL", "a lot")
    db.pool("postgresql://hub/pos").close()
    monkeypatch.setenv("POS_DB_POOL", "1")
    db.pool("postgresql://hub/pos").close()
    assert [made.how["max_size"] for made in fake] == [40, db.MOST, 2]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_hub_on_postgresql_has_one_pool_and_closes_it_when_it_stops(monkeypatch):
    from pos.api.app import create_app

    monkeypatch.setenv("DATABASE_URL", DSN)
    monkeypatch.setattr(db, "_pools", {})  # whatever other tests still hold is not this hub's
    app = create_app()
    try:
        assert db.open_pools() == 1 and db.holds() >= 20  # every store, one pool
        with TestClient(app) as c:
            assert c.get("/health").json()["role"] in ("primary", "replica")
            assert c.get("/menu/revision").status_code in (200, 401)
            assert db.open_pools() == 1
        assert db.open_pools() == 0 and db.holds() == 0  # stopped: nothing of its hold on the database is left
    finally:
        app.state.close_stores()
    assert db.open_pools() == 0


def test_a_hub_closes_only_the_stores_it_opened_itself(fake, monkeypatch):
    """A store handed to the hub (a test's, or another program's) is its owner's to close."""
    from pos.api.app import create_app
    from pos.sync.oplog import OpStore

    theirs = db.pool("postgresql://hub/pos")
    app = create_app(OpStore())
    app.state.close_stores()
    assert not fake[0].closed and db.holds() == 1
    theirs.close()


def _connections(name: str) -> int:
    import psycopg

    with psycopg.connect(DSN) as conn:
        return conn.execute("SELECT count(*) FROM pg_stat_activity WHERE application_name = %s", (name,)).fetchone()[0]


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_real_server_holds_a_few_connections_and_lets_go_of_them_as_it_stops():
    """The image's own command (backend/Dockerfile) against a real database: how many connections the hub
    holds once it is up, and that it is gone, with them, well inside the time docker gives it."""
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    name = f"pos-test-{uuid.uuid4().hex[:12]}"
    env = {**os.environ, "DATABASE_URL": DSN, "PGAPPNAME": name}
    command = [sys.executable, "-m", "uvicorn", "--factory", "pos.api.app:create_app", "--port", str(port)]
    command += ["--workers", "1", "--timeout-graceful-shutdown", "3", "--log-level", "warning"]
    hub = subprocess.Popen(command, env=env, stderr=subprocess.PIPE, text=True)
    try:
        with httpx.Client(base_url=f"http://127.0.0.1:{port}", timeout=10) as client:
            deadline = time.monotonic() + 60
            while True:
                try:
                    if client.get("/health").status_code == 200:
                        break
                except httpx.TransportError:
                    pass
                assert time.monotonic() < deadline and hub.poll() is None, "the hub did not start"
                time.sleep(0.2)
            assert client.get("/floor").status_code in (200, 401)
            assert client.get("/menu/revision").status_code in (200, 401)
            held = _connections(name)
            assert 1 <= held <= db.MOST, f"the hub holds {held} connections"
        hub.send_signal(signal.SIGTERM)
        hub.wait(10)
        deadline = time.monotonic() + 10
        while _connections(name) and time.monotonic() < deadline:
            time.sleep(0.1)
        assert _connections(name) == 0
    finally:
        if hub.poll() is None:
            hub.kill()
        errors = hub.stderr.read() if hub.stderr else ""
        hub.wait()
    assert "Traceback" not in errors and "couldn't stop thread" not in errors, errors


def test_the_image_starts_the_hub_from_its_factory_in_one_process():
    """backend/Dockerfile: `pos.serve` builds the hub once (`create_app`), where it serves, and serves it in
    one process on both ports, since the print jobs, the feed and the lockouts live in the one process."""
    lines = (Path(__file__).resolve().parents[1] / "Dockerfile").read_text().splitlines()
    command = json.loads(next(line for line in reversed(lines) if line.startswith("CMD ")).removeprefix("CMD "))
    assert command[:3] == ["python", "-m", "pos.serve"]
    assert "--workers" not in command
    import pos.serve

    assert "create_app" in Path(pos.serve.__file__).read_text()


def test_loading_the_api_builds_no_hub_and_its_old_name_still_finds_one(monkeypatch):
    """`pos.api.app:app` was a hub built as the module was loaded: every test and every `hubctl` command that
    wanted something from the module opened the database for a hub that served nobody."""
    import pos.api.app as module

    monkeypatch.delenv("DATABASE_URL", raising=False)
    assert "app" not in vars(module)
    try:
        made = module.app  # asked for by the old name (`uvicorn pos.api.app:app`): built now, and once
        assert isinstance(made, FastAPI) and module.app is made
    finally:
        vars(module).pop("app", None)
