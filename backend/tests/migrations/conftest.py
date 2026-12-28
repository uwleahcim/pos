"""What the migrations' tests share: a database of their own to work in, and ways to look at one.

The tests need a database that is empty, or as an older hub left it, and must not disturb the tables the rest
of the suite works on. Each gets a schema nobody else uses and a URL that lands in it (`search_path`): to the
migrations it is a database like any other, since they name no schema."""

from __future__ import annotations

import os
import threading
import time
import uuid
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any
from urllib.parse import quote, urlsplit, urlunsplit

import pytest

from pos import db, migrations

DSN = os.environ.get("POS_TEST_DATABASE_URL")
STANDBY = os.environ.get("POS_TEST_STANDBY_URL")  # a streaming standby of DSN, where there is one

needs_database = pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")

BEFORE = (Path(__file__).parent / "before" / "hub_2026_12_01.sql").read_text()
"""The hub's database as the last build before the migrations made it, written out by PostgreSQL itself."""


def with_options(url: str, *settings: str) -> str:
    """The URL with these settings said to every connection made through it (`-c name=value` each)."""
    parts = urlsplit(url)
    said = quote(" ".join(f"-c {setting}" for setting in settings))
    query = f"{parts.query}&options={said}" if parts.query else f"options={said}"
    return urlunsplit(parts._replace(query=query))


class Scratch:
    """An empty database of the test's own: a schema, and what is needed to look into it."""

    def __init__(self, name: str, server: str | None = None) -> None:
        server = server or DSN
        assert server is not None
        self.name = name
        self.url = with_options(server, f"search_path={name}")
        """Where it is: on the test database's server, or (`server`) the same schema as its standby has it."""
        self.read_only = with_options(server, f"search_path={name}", "default_transaction_read_only=on")
        """The same database through a door that takes no writes, as a standby takes none."""

    def run(self, sql: str, args: tuple[Any, ...] | None = None) -> list[tuple[Any, ...]]:
        """One statement (or several, without arguments), committed; its rows when it has any."""
        import psycopg

        with psycopg.connect(self.url) as conn:
            done = conn.execute(sql, args)
            return done.fetchall() if done.description is not None else []

    def tables(self) -> set[str]:
        return {row[0] for row in self.run("SELECT tablename FROM pg_tables WHERE schemaname = current_schema()")}

    def written(self) -> list[tuple[int, str]]:
        """What `schema_migrations` holds, oldest first; empty where there is no such table."""
        if "schema_migrations" not in self.tables():
            return []
        return [(row[0], row[1]) for row in self.run("SELECT version, name FROM schema_migrations ORDER BY version")]

    def rows(self, table: str) -> list[str]:
        """Every row of a table as text, in an order that does not depend on how they lie on the disk."""
        return sorted(row[0] for row in self.run(f"SELECT to_jsonb(t)::text FROM {table} t"))

    def records(self, table: str) -> list[dict[str, Any]]:
        """Every row of a table by its columns, in the order of `rows`."""
        found = self.run(f"SELECT to_jsonb(t)::text, to_jsonb(t) FROM {table} t")
        return [row[1] for row in sorted(found, key=lambda row: row[0])]

    def everything(self) -> dict[str, list[str]]:
        """Every row of every table but the migrations' own."""
        return {table: self.rows(table) for table in sorted(self.tables() - {"schema_migrations"})}

    def shape(self) -> dict[str, Any]:
        """What the database is made of, in a form two databases can be compared by: every column with its
        type, whether it may be empty and what it starts as; every constraint and index as PostgreSQL writes
        them out; every type of the menu's with its values. Not the order of the columns in a table: a column
        added later stands last, on any database. Nothing of `schema_migrations` itself."""
        mine = self.name
        columns = self.run(
            """
            SELECT table_name, column_name, data_type, udt_name, is_nullable, column_default,
                   character_maximum_length, numeric_precision, numeric_scale
            FROM information_schema.columns
            WHERE table_schema = current_schema() AND table_name <> 'schema_migrations'
            """
        )
        constraints = self.run(
            """
            SELECT c.conrelid::regclass::text, c.conname, pg_get_constraintdef(c.oid)
            FROM pg_constraint c JOIN pg_namespace n ON n.oid = c.connamespace
            WHERE n.nspname = current_schema() AND c.conrelid::regclass::text <> 'schema_migrations'
            """
        )
        indexes = self.run(
            "SELECT indexname, indexdef FROM pg_indexes "
            "WHERE schemaname = current_schema() AND tablename <> 'schema_migrations'"
        )
        types = self.run(
            """
            SELECT t.typname, array_agg(e.enumlabel::text ORDER BY e.enumsortorder)
            FROM pg_type t JOIN pg_enum e ON e.enumtypid = t.oid JOIN pg_namespace n ON n.oid = t.typnamespace
            WHERE n.nspname = current_schema() GROUP BY t.typname
            """
        )

        def plain(text: Any) -> Any:
            return text.replace(f"{mine}.", "") if isinstance(text, str) else text

        return {
            "columns": {(row[0], row[1]): tuple(plain(part) for part in row[2:]) for row in columns},
            "constraints": {(row[0], row[1]): plain(row[2]) for row in constraints},
            "indexes": {row[0]: plain(row[1]) for row in indexes},
            "types": {row[0]: tuple(row[1]) for row in types},
        }


@contextmanager
def _a_database() -> Iterator[Scratch]:
    import psycopg

    assert DSN is not None
    name = f"mig_{uuid.uuid4().hex[:12]}"
    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute(f'CREATE SCHEMA "{name}"')
    held_before = set(db._pools)
    try:
        yield Scratch(name)
    finally:
        for url in set(db._pools) - held_before:  # a hold a failed test left on the scratch database
            if name in url:
                shared, _ = db._pools.pop(url)
                shared.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute(f'DROP SCHEMA "{name}" CASCADE')


@pytest.fixture
def scratch() -> Iterator[Scratch]:
    with _a_database() as made:
        yield made


@pytest.fixture
def another() -> Iterator[Scratch]:
    """A second empty database, for a test that sets two side by side."""
    with _a_database() as made:
        yield made


@contextmanager
def the_build_before(monkeypatch: pytest.MonkeyPatch) -> Iterator[pytest.MonkeyPatch]:
    """While this lasts the stores work as the last build before the migrations did: none of them asks for a
    migration. (That build made its tables itself; a test that uses this has them from `BEFORE`.)"""
    with monkeypatch.context() as patch:
        patch.setattr(migrations, "migrate", lambda source, steps=None: migrations.Outcome(0, 0))
        yield patch


@contextmanager
def a_hub_on(database: Scratch, monkeypatch: pytest.MonkeyPatch) -> Iterator[Any]:
    """The hub itself started on a database, as `hubctl update` starts it: every store it has, on PostgreSQL.
    Gives a client to ask it with."""
    from fastapi.testclient import TestClient

    from pos.api.app import create_app

    with monkeypatch.context() as patch:
        patch.setenv("DATABASE_URL", database.url)
        patch.setenv("POS_MENU", "example")
        app = create_app()
        try:
            yield TestClient(app)
        finally:
            # the one loop a hub runs from the moment it is built (the printers' second chance), ended as the
            # hub's own stop ends it: left running it would ask a closed store for its tickets every 3 seconds
            app.state.printing.stop()
            app.state.close_stores()


def until(what: Callable[[], Any], seconds: float = 30.0) -> Any:
    """Waits for `what` to come true, looking again every few hundredths of a second, and hands back what it
    gave. With room to spare: a runner that is busy takes its time, and no test here is about how long."""
    deadline = time.monotonic() + seconds
    while True:
        found = what()
        if found or time.monotonic() >= deadline:
            return found
        time.sleep(0.02)


def has_followed(standby: Scratch) -> bool:
    """Waits until the standby has everything its primary had written when this was asked."""
    import psycopg

    assert DSN is not None
    with psycopg.connect(DSN, autocommit=True) as conn:
        written = conn.execute("SELECT pg_current_wal_lsn()::text").fetchone()[0]

    def there() -> bool:
        with psycopg.connect(standby.url, autocommit=True) as conn:
            return bool(conn.execute("SELECT pg_last_wal_replay_lsn() >= %s::pg_lsn", (written,)).fetchone()[0])

    return bool(until(there))


THE_LOCK = """locktype = 'advisory' AND classid = 0 AND objid = %s
    AND database = (SELECT oid FROM pg_database WHERE datname = current_database())"""
"""The migrations' lock among every lock on the server. It is one of its database, and so are its waiters:
the tests that run beside these have databases of their own (tests/workers.py)."""


def waiting_for_the_lock() -> int:
    """How many sessions wait for the migrations' lock right now, as PostgreSQL itself sees it."""
    import psycopg

    assert DSN is not None
    with psycopg.connect(DSN, autocommit=True) as conn:
        return conn.execute(
            f"SELECT count(*) FROM pg_locks WHERE {THE_LOCK} AND NOT granted", (migrations.LOCK,)
        ).fetchone()[0]


def holding_the_lock() -> int:
    """How many sessions hold the migrations' lock right now."""
    import psycopg

    assert DSN is not None
    with psycopg.connect(DSN, autocommit=True) as conn:
        return conn.execute(
            f"SELECT count(*) FROM pg_locks WHERE {THE_LOCK} AND granted", (migrations.LOCK,)
        ).fetchone()[0]


class Aside:
    """A call made on a thread of its own, and what became of it."""

    def __init__(self, call: Callable[[], Any]) -> None:
        self.result: Any = None
        self.error: BaseException | None = None

        def run() -> None:
            try:
                self.result = call()
            except BaseException as err:  # noqa: BLE001 - the test looks at whatever it was
                self.error = err

        self.thread = threading.Thread(target=run, daemon=True)
        self.thread.start()

    @property
    def running(self) -> bool:
        return self.thread.is_alive()

    def done(self, seconds: float = 60.0) -> Any:
        """Waits for the call and gives what it gave; raises what it raised."""
        self.thread.join(seconds)
        assert not self.thread.is_alive(), "the call did not come back"
        if self.error is not None:
            raise self.error
        return self.result
