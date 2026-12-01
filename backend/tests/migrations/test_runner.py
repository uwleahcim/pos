"""Audit of 2026-11-29, 7.2: the database's tables are made by numbered migrations, written down in
`schema_migrations` (docs/migrations.md), where each store used to make its own at every start.

The runner itself, with steps made up for the purpose: what a new database gets, that a second run changes
nothing and takes no lock, that two programs at once apply each step once, what a standby and a database set
to refuse writes are left as, and that a step that fails leaves nothing behind. The real first step is in
test_baseline.py; how the stores go through the runner, in test_stores.py."""

from __future__ import annotations

import logging
import threading
from contextlib import contextmanager
from typing import Any

import psycopg
import pytest
from psycopg import errors
from psycopg.rows import dict_row

from pos import migrations
from pos.migrations import Failed, Migration, Outcome, migrate

from .conftest import Aside, Scratch, holding_the_lock, needs_database, until, waiting_for_the_lock

pytestmark = needs_database


class Counted:
    """A step that counts how often it ran, and can be made to wait in the middle of its work."""

    def __init__(self, sql: str) -> None:
        self.sql = sql
        self.ran = 0
        self.inside = threading.Event()  # set once the step is at work, inside its transaction
        self.go = threading.Event()  # the step goes on when this is set
        self.go.set()

    def __call__(self, conn: Any) -> None:
        self.ran += 1
        conn.execute(self.sql)
        self.inside.set()
        assert self.go.wait(60), "nobody let the step go on"


def three() -> tuple[list[Counted], tuple[Migration, ...]]:
    made = [Counted(f"CREATE TABLE {name} (id INTEGER PRIMARY KEY)") for name in ("one", "two", "three")]
    return made, tuple(Migration(at, f"table {at}", step) for at, step in enumerate(made, start=1))


# --- a new database ------------------------------------------------------------------------------------------


def test_a_new_database_gets_every_step_in_order_and_each_is_written_down(scratch: Scratch):
    steps, registry = three()
    assert scratch.tables() == set() and migrations.version(scratch.url) == 0
    outcome = migrate(scratch.url, registry)
    assert outcome == Outcome(3, 3, applied=(1, 2, 3), made=frozenset({"one", "two", "three"}))
    assert outcome.current and str(outcome) == "version 3 (3 applied just now)"
    assert [step.ran for step in steps] == [1, 1, 1]
    assert scratch.tables() == {"one", "two", "three", "schema_migrations"}
    assert scratch.written() == [(1, "table 1"), (2, "table 2"), (3, "table 3")]
    assert migrations.version(scratch.url) == 3
    # the table is as the audit asked for it, and every line says when
    columns = scratch.run(
        "SELECT column_name, data_type, is_nullable, column_default FROM information_schema.columns "
        "WHERE table_schema = current_schema() AND table_name = 'schema_migrations' ORDER BY ordinal_position"
    )
    assert columns == [
        ("version", "integer", "NO", None),
        ("name", "text", "NO", None),
        ("applied_at", "timestamp with time zone", "NO", "now()"),
    ]
    assert scratch.run(
        "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'schema_migrations'::regclass"
    ) == [("PRIMARY KEY (version)",)]
    assert scratch.run("SELECT count(*) FROM schema_migrations WHERE applied_at <= now()") == [(3,)]


def test_a_step_is_sql_or_a_function_handed_the_connection(scratch: Scratch):
    def fill(conn: Any) -> None:
        conn.execute("INSERT INTO dish (name) VALUES (%s), (%s)", ("soup", "rice"))

    registry = (
        Migration(1, "dishes", "CREATE TABLE dish (name TEXT PRIMARY KEY); CREATE INDEX dish_name ON dish (name);"),
        Migration(2, "two dishes", fill),
    )
    assert registry[1].label == "002 two dishes"
    assert migrate(scratch.url, registry).applied == (1, 2)
    assert scratch.rows("dish") == ['{"name": "rice"}', '{"name": "soup"}']


def test_a_later_build_applies_only_what_the_database_lacks(scratch: Scratch):
    steps, registry = three()
    assert migrate(scratch.url, registry[:1]).applied == (1,)
    scratch.run("INSERT INTO one (id) VALUES (7)")
    outcome = migrate(scratch.url, registry)  # the build after: two steps more
    assert (outcome.version, outcome.applied, outcome.made) == (3, (2, 3), frozenset({"two", "three"}))
    assert [step.ran for step in steps] == [1, 1, 1] and scratch.rows("one") == ['{"id": 7}']


def test_steps_are_numbered_from_one_without_a_gap_and_each_has_a_name(scratch: Scratch):
    def step(at: int, name: str = "x") -> Migration:
        return Migration(at, name, "SELECT 1")

    for wrong in ([step(2)], [step(1), step(3)], [step(1), step(1)], [step(2), step(1)], [step(0)], [step(1, " ")]):
        with pytest.raises(ValueError):
            migrate(scratch.url, wrong)
    assert scratch.tables() == set()  # refused before the database was asked anything
    assert migrate(scratch.url, []) == Outcome(0, 0)  # a build with no steps has nothing to do


# --- a second run --------------------------------------------------------------------------------------------


def test_a_second_run_applies_nothing_again_and_changes_nothing(scratch: Scratch):
    steps, registry = three()
    migrate(scratch.url, registry)
    scratch.run("INSERT INTO two (id) VALUES (1), (2)")
    before = (scratch.run("SELECT version, name, applied_at FROM schema_migrations ORDER BY 1"), scratch.everything())
    for _ in range(3):
        again = migrate(scratch.url, registry)
        assert again == Outcome(3, 3) and again.current and str(again) == "version 3"
    assert [step.ran for step in steps] == [1, 1, 1]
    after = (scratch.run("SELECT version, name, applied_at FROM schema_migrations ORDER BY 1"), scratch.everything())
    assert after == before


class Listening:
    """A pool of one connection that remembers every statement sent through it."""

    def __init__(self, url: str) -> None:
        self.url = url
        self.said: list[str] = []

    @contextmanager
    def connection(self):
        said = self.said

        class Cursor(psycopg.Cursor):
            def execute(self, query: Any, params: Any = None, **how: Any):
                said.append(" ".join(str(query).split()))
                return super().execute(query, params, **how)

        with psycopg.connect(self.url, cursor_factory=Cursor) as conn:
            yield conn


def test_a_second_run_is_one_look_at_the_database_and_waits_for_nobody(scratch: Scratch):
    _, registry = three()
    migrate(scratch.url, registry)
    pool = Listening(scratch.url)
    assert migrate(pool, registry) == Outcome(3, 3)
    asked = [said for said in pool.said if said not in ("BEGIN", "COMMIT")]
    assert asked == [
        "SELECT pg_is_in_recovery(), to_regclass('schema_migrations') IS NOT NULL",
        "SELECT version, name FROM schema_migrations",
    ]
    # and while another program holds the migrations' lock, a database that is up to date is not kept waiting
    with psycopg.connect(scratch.url, autocommit=True) as other:
        other.execute("SELECT pg_advisory_lock(%s)", (migrations.LOCK,))
        try:
            assert Aside(lambda: migrate(scratch.url, registry)).done() == Outcome(3, 3)
            assert waiting_for_the_lock() == 0
        finally:
            other.execute("SELECT pg_advisory_unlock(%s)", (migrations.LOCK,))


def test_it_does_not_matter_how_the_stores_read_their_rows(scratch: Scratch):
    """The menu reads its rows by name (`dict_row`) through the same pool: the runner reads its own way."""
    from pos import db

    _, registry = three()
    held = db.pool(psycopg_pool_of(scratch.url), row_factory=dict_row)
    try:
        assert migrate(held, registry).applied == (1, 2, 3)
        assert migrate(held, registry) == Outcome(3, 3)
        assert migrations.version(held) == 3
        assert [line.version for line in migrations.status(held, registry)] == [1, 2, 3]
        with held.connection() as conn:
            assert conn.execute("SELECT 1 AS one").fetchone() == {"one": 1}  # and the store still reads its way
    finally:
        held._shared.close()


def psycopg_pool_of(url: str) -> Any:
    from psycopg_pool import ConnectionPool

    return ConnectionPool(url, min_size=1, max_size=2, open=True)


# --- two programs at once ------------------------------------------------------------------------------------


def test_two_programs_at_once_apply_each_step_once(scratch: Scratch):
    """A hub and a `hubctl` command starting on one database in the same moment: the first to come applies
    the steps, the others wait at the lock and find them written down."""
    steps, registry = three()
    steps[0].go.clear()  # the first step stays at work until the others are seen waiting
    callers = [Aside(lambda: migrate(scratch.url, registry)) for _ in range(4)]
    assert steps[0].inside.wait(60), "no caller got to the first step"
    assert until(lambda: waiting_for_the_lock() == 3), "the other three did not wait for the first"
    assert holding_the_lock() == 1 and scratch.written() == []  # nothing is written down before its step is over
    assert all(caller.running for caller in callers)
    steps[0].go.set()
    outcomes = [caller.done() for caller in callers]
    assert [step.ran for step in steps] == [1, 1, 1]
    assert sorted(outcome.applied for outcome in outcomes) == [(), (), (), (1, 2, 3)]
    assert all(outcome.version == 3 and outcome.current for outcome in outcomes)
    assert scratch.written() == [(1, "table 1"), (2, "table 2"), (3, "table 3")]
    assert until(lambda: holding_the_lock() == 0)  # and nobody is left holding the lock


def test_a_program_that_comes_while_another_holds_the_lock_waits_and_then_goes_on(scratch: Scratch, caplog):
    steps, registry = three()
    with psycopg.connect(scratch.url, autocommit=True) as other:  # another program, in the middle of its steps
        other.execute("SELECT pg_advisory_lock(%s)", (migrations.LOCK,))
        with caplog.at_level(logging.INFO, logger="pos.migrations"):
            late = Aside(lambda: migrate(scratch.url, registry))
            assert until(lambda: waiting_for_the_lock() == 1), "it did not wait for the lock"
            assert late.running and scratch.tables() == set() and [step.ran for step in steps] == [0, 0, 0]
            other.execute("SELECT pg_advisory_unlock(%s)", (migrations.LOCK,))
            assert late.done().applied == (1, 2, 3)
    assert "another program is bringing this database up to date" in caplog.text
    assert scratch.written() == [(1, "table 1"), (2, "table 2"), (3, "table 3")]


def test_many_stores_of_one_hub_starting_together_bring_the_tables_once(scratch: Scratch):
    """The hub's own threads: every store takes its hold on the pool, and each hold asks."""
    from pos import db

    made = []
    lock = threading.Lock()

    def hold() -> None:
        held = db.pool(scratch.url)
        with lock:
            made.append(held)

    try:
        callers = [Aside(hold) for _ in range(6)]
        for caller in callers:
            caller.done(120)
        assert scratch.written() == [(1, "baseline")] and db.open_pools() >= 1
        assert len(made) == 6 and len({id(held._shared) for held in made}) == 1
    finally:
        for held in made:
            held.close()


# --- a standby, and a database that takes no writes --------------------------------------------------------------


class Following:
    """A pool whose database says that it follows another, and takes no writes: what a standby is to the
    hub beside it. (A real one is in test_stores.py, where the suite is given one.)"""

    def __init__(self, url: str) -> None:
        self.url = url
        self.promoted = False
        self.said: list[str] = []

    @contextmanager
    def connection(self):
        pool = self

        class Cursor(psycopg.Cursor):
            def execute(self, query: Any, params: Any = None, **how: Any):
                text = str(query)
                pool.said.append(" ".join(text.split()))
                if not pool.promoted:
                    text = text.replace("pg_is_in_recovery()", "true")
                return super().execute(text, params, **how)

        with psycopg.connect(self.url, cursor_factory=Cursor) as conn:
            if not self.promoted:
                conn.execute("SET default_transaction_read_only = on")
                conn.commit()
            yield conn


def test_a_standby_is_left_as_it_is_and_its_start_is_not_held_up(scratch: Scratch):
    steps, registry = three()
    standby = Following(scratch.url)
    outcome = migrate(standby, registry)
    assert outcome == Outcome(0, 3, waiting=(1, 2, 3), skipped="standby") and not outcome.current
    assert "to come from its primary" in str(outcome) and "standby" in str(outcome)
    assert scratch.tables() == set() and [step.ran for step in steps] == [0, 0, 0]
    assert not [said for said in standby.said if "advisory" in said or said.startswith(("CREATE", "INSERT"))]
    # its primary gets the first two steps, and they reach the standby as everything does
    migrate(scratch.url, registry[:2])
    assert migrate(standby, registry) == Outcome(2, 3, waiting=(3,), skipped="standby")
    assert migrate(standby, registry[:2]) == Outcome(2, 2)  # a standby of the same build: nothing is missing
    assert [step.ran for step in steps] == [1, 1, 0]
    # promoted while the hub runs: whoever asks next brings the rest
    standby.promoted = True
    assert migrate(standby, registry) == Outcome(3, 3, applied=(3,), made=frozenset({"three"}))


def test_a_database_that_refuses_writes_is_left_as_it_is_too(scratch: Scratch):
    """No standby by its own word, and set to take no writes: PostgreSQL answers the first change with the
    error a standby gives (`ReadOnlySqlTransaction`), and that is no reason not to start."""
    steps, registry = three()
    with pytest.raises(errors.ReadOnlySqlTransaction):  # the door does refuse writes
        with psycopg.connect(scratch.read_only) as conn:
            conn.execute("CREATE TABLE nothing (id INTEGER)")
    outcome = migrate(scratch.read_only, registry)
    assert outcome == Outcome(0, 3, waiting=(1, 2, 3), skipped="read_only") and not outcome.current
    assert scratch.tables() == set() and [step.ran for step in steps] == [0, 0, 0]
    assert holding_the_lock() == 0
    # half way there: the first step is in, the others have to wait
    migrate(scratch.url, registry[:1])
    assert migrate(scratch.read_only, registry) == Outcome(1, 3, waiting=(2, 3), skipped="read_only")
    assert scratch.written() == [(1, "table 1")] and holding_the_lock() == 0
    assert migrate(scratch.read_only, registry[:1]) == Outcome(1, 1)  # and nothing is asked of one that has it all
    assert migrate(scratch.url, registry).applied == (2, 3)


def test_a_step_that_meets_a_database_gone_read_only_is_undone_and_waits(scratch: Scratch):
    """The database began to follow another between the look at it and the step's own work."""

    def refused(conn: Any) -> None:
        conn.execute("CREATE TABLE half (id INTEGER)")
        raise errors.ReadOnlySqlTransaction("cannot execute CREATE TABLE in a read-only transaction")

    registry = (Migration(1, "first", "CREATE TABLE first (id INTEGER)"), Migration(2, "refused", refused))
    outcome = migrate(scratch.url, registry)
    assert outcome == Outcome(1, 2, applied=(1,), waiting=(2,), skipped="read_only", made=frozenset({"first"}))
    assert scratch.tables() == {"first", "schema_migrations"} and scratch.written() == [(1, "first")]
    assert holding_the_lock() == 0


# --- a step that fails ---------------------------------------------------------------------------------------


def test_a_step_that_fails_leaves_nothing_behind_and_is_not_written_down(scratch: Scratch, caplog):
    def broken(conn: Any) -> None:
        conn.execute("CREATE TABLE two (id INTEGER PRIMARY KEY)")
        conn.execute("INSERT INTO two (id) VALUES (1)")
        conn.execute("ALTER TABLE one ADD COLUMN note TEXT")
        raise RuntimeError("the disk is full")

    steps, good = three()
    registry = (good[0], Migration(2, "table 2", broken), good[2])
    scratch_before = scratch.tables()
    with caplog.at_level(logging.INFO, logger="pos.migrations"):
        with pytest.raises(Failed) as failed:
            migrate(scratch.url, registry)
    assert (failed.value.version, failed.value.name) == (2, "table 2")
    assert "migration 002 table 2 failed" in str(failed.value) and "the disk is full" in str(failed.value)
    assert isinstance(failed.value.__cause__, RuntimeError)
    assert "migration 002 table 2 failed and was undone" in caplog.text
    # the step before it stays, the step itself is gone whole, the step after it was not tried
    assert scratch_before == set() and scratch.tables() == {"one", "schema_migrations"}
    assert scratch.written() == [(1, "table 1")] and migrations.version(scratch.url) == 1
    assert scratch.run(
        "SELECT column_name FROM information_schema.columns "
        "WHERE table_schema = current_schema() AND table_name = 'one'"
    ) == [("id",)]
    assert [step.ran for step in steps] == [1, 0, 0]
    assert holding_the_lock() == 0  # and the next program is not kept out
    # the same failure every time it is tried, and nothing piles up
    with pytest.raises(Failed):
        migrate(scratch.url, registry)
    assert scratch.written() == [(1, "table 1")] and [step.ran for step in steps] == [1, 0, 0]
    # the build that mends the step goes on from where the database stands
    outcome = migrate(scratch.url, good)
    assert (outcome.version, outcome.applied) == (3, (2, 3)) and [step.ran for step in steps] == [1, 1, 1]


def test_sql_the_database_refuses_fails_the_same_way(scratch: Scratch):
    registry = (
        Migration(1, "one", "CREATE TABLE one (id INTEGER PRIMARY KEY)"),
        Migration(2, "bad", "CREATE TABLE two (id INTEGER); ALTER TABLE nowhere ADD COLUMN x TEXT;"),
    )
    with pytest.raises(Failed) as failed:
        migrate(scratch.url, registry)
    assert failed.value.version == 2 and isinstance(failed.value.__cause__, errors.UndefinedTable)
    assert scratch.tables() == {"one", "schema_migrations"} and scratch.written() == [(1, "one")]
    assert holding_the_lock() == 0


def test_a_first_step_that_fails_leaves_a_database_with_no_step(scratch: Scratch):
    with pytest.raises(Failed):
        migrate(scratch.url, [Migration(1, "bad", "CREATE TABLE one (id INTEGER); SELECT 1 / 0;")])
    assert scratch.tables() == {"schema_migrations"} and scratch.written() == []
    assert migrations.version(scratch.url) == 0


def test_a_failure_in_one_program_lets_the_one_waiting_behind_it_try(scratch: Scratch):
    def broken(conn: Any) -> None:
        conn.execute("CREATE TABLE one (id INTEGER PRIMARY KEY)")
        entered.set()
        assert go.wait(60)
        raise RuntimeError("the first program died")

    entered, go = threading.Event(), threading.Event()
    first = Aside(lambda: migrate(scratch.url, [Migration(1, "one", broken)]))
    assert entered.wait(60)
    second = Aside(lambda: migrate(scratch.url, [Migration(1, "one", "CREATE TABLE one (id INTEGER PRIMARY KEY)")]))
    assert until(lambda: waiting_for_the_lock() == 1)
    go.set()
    with pytest.raises(Failed):
        first.done()
    assert second.done().applied == (1,)  # the table the first one made went with its transaction
    assert scratch.written() == [(1, "one")] and until(lambda: holding_the_lock() == 0)


# --- a database from another build ---------------------------------------------------------------------------


def test_a_database_from_a_newer_build_is_left_as_it_is(scratch: Scratch):
    """After `hubctl rollback`: the build before runs on the database of the build after."""
    steps, registry = three()
    migrate(scratch.url, registry)
    older = registry[:2]
    outcome = migrate(scratch.url, older)
    assert outcome == Outcome(3, 2) and outcome.current
    assert str(outcome) == "version 3, newer than this build's 2: left as it is"
    assert scratch.written() == [(1, "table 1"), (2, "table 2"), (3, "table 3")]
    assert [step.ran for step in steps] == [1, 1, 1]
    lines = migrations.status(scratch.url, older)  # what it does not know is listed all the same
    assert [(line.version, line.name, line.at is not None) for line in lines] == [
        (1, "table 1", True),
        (2, "table 2", True),
        (3, "table 3", True),
    ]


def test_the_status_lists_what_is_applied_and_what_is_not(scratch: Scratch):
    _, registry = three()
    assert [(line.version, line.at) for line in migrations.status(scratch.url, registry)] == [
        (1, None),
        (2, None),
        (3, None),
    ]
    migrate(scratch.url, registry[:2])
    lines = migrations.status(scratch.url, registry)
    assert [(line.version, line.name, line.at is not None) for line in lines] == [
        (1, "table 1", True),
        (2, "table 2", True),
        (3, "table 3", False),
    ]
    assert lines[0].at.tzinfo is not None  # a moment, with its zone


# --- the command ---------------------------------------------------------------------------------------------


def test_the_command_says_where_the_database_stands_and_brings_it_up_to_date(scratch: Scratch, monkeypatch, capsys):
    monkeypatch.setenv("DATABASE_URL", scratch.url)
    assert migrations.main([]) == 0
    said = capsys.readouterr().out
    assert "001 baseline: NOT applied" in said
    assert f"schema version 0; this build knows up to {migrations.MIGRATIONS[-1].version}" in said
    assert scratch.tables() == set()  # asking changes nothing
    assert migrations.main(["up"]) == 0
    said = capsys.readouterr().out
    newest = migrations.MIGRATIONS[-1].version
    assert f"database schema: version {newest}" in said and "001 baseline: applied 20" in said
    assert f"schema version {newest}; this build knows up to {newest}" in said
    assert migrations.main(["status"]) == 0 and "001 baseline: applied 20" in capsys.readouterr().out
    assert migrations.main(["down"]) == 2 and "usage:" in capsys.readouterr().err
    monkeypatch.delenv("DATABASE_URL")
    assert migrations.main([]) == 2 and "usage:" in capsys.readouterr().err
