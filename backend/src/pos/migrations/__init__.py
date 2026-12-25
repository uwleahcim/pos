"""The shape of the hub's database, by number.

Every table, column and index the hub keeps in PostgreSQL is made by a migration: a numbered step that is
applied to a database once, in its own transaction, and written down in `schema_migrations` in that same
transaction. A database is at the version of the newest step it has; a hub that starts brings its database
up to the newest step this build knows (`migrate`), and a database that is already there is asked one
question and left alone.

Each store used to make its own tables as the hub started (`CREATE TABLE IF NOT EXISTS`, and an `ALTER TABLE`
for every column it gained since): two dozen places, run at every start, and no way to say which shape a
database has. All of that is migration 1 now (`m001_baseline`), written so that a database from before the
migrations takes it without losing a row. What comes after it is a new file and a new line in `MIGRATIONS`.

`migrate` is called where the hub takes its hold on the database (`pos.db.pool`), so a program that makes a
single store (a test, a `hubctl` command) gets its tables the same way as the hub does.

**Two programs at once.** A hub and a `hubctl` command can start on one database in the same moment. The
steps are applied under an advisory lock of the session (`pg_advisory_lock`, key `LOCK`): the second program
waits for the first, then finds the steps written down and applies none of them.

**A standby.** A database that follows another takes no writes: the steps reach it from its primary, as
everything does. `migrate` applies nothing there and says so (`Outcome.skipped`); the stores read what is
there. The same for a database that refuses writes while it says it is no standby. When a standby is promoted
while the hub runs, the stores that write first ask `migrate` again.

**A step that fails** takes its transaction with it: nothing of it stays and it is not written down. The steps
before it stay applied, `Failed` is raised and the hub does not start (`hubctl update` then goes back to the
version before by itself).

**A database from a newer build** (after `hubctl rollback`) has steps this build does not know. They are left
as they are: a step only ever adds, so the build before runs on the database of the build after.

Rules for a new migration are in docs/migrations.md.
"""

from __future__ import annotations

import logging
import os
import time
from collections.abc import Callable, Iterable, Iterator, Sequence
from contextlib import contextmanager
from dataclasses import dataclass, field
from typing import Any

from psycopg import errors
from psycopg.rows import tuple_row

from . import (
    m001_baseline,
    m002_what_an_option_costs,
    m003_failover_stores,
    m004_customers_from_before,
    m005_guest_details_by_hand,
    m006_enrolled_screens,
    m007_op_versions,
    m008_what_is_owed,
    m009_prices_ahead,
    m010_prices_ahead_changes,
    m011_prices_ahead_last_day,
    m012_prices_ahead_name,
    m013_newest_text_of_a_conversation,
    m014_own_course,
)

log = logging.getLogger(__name__)

LOCK = 7_030
"""The advisory lock held while steps are applied. (7031 is the order log's appender, 7032 the menu's writer.)"""

TABLE = """
CREATE TABLE IF NOT EXISTS schema_migrations (
    version    INTEGER PRIMARY KEY,
    name       TEXT NOT NULL,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
)
"""


@dataclass(frozen=True)
class Migration:
    """One step: its number, a few words for what it does, and the change itself, as SQL or as a function
    that is handed the connection. Either runs inside the step's transaction and must not end it."""

    version: int
    name: str
    change: str | Callable[[Any], None]

    @property
    def label(self) -> str:
        return f"{self.version:03d} {self.name}"

    def apply(self, conn: Any) -> None:
        if callable(self.change):
            self.change(conn)
        else:
            conn.execute(self.change)


MIGRATIONS: tuple[Migration, ...] = (
    Migration(1, "baseline", m001_baseline.SQL),
    Migration(2, "what an option costs", m002_what_an_option_costs.SQL),
    Migration(3, "failover stores", m003_failover_stores.SQL),
    Migration(4, "customers from before", m004_customers_from_before.SQL),
    Migration(5, "guest details by hand", m005_guest_details_by_hand.SQL),
    Migration(6, "enrolled screens", m006_enrolled_screens.SQL),
    Migration(7, "op versions", m007_op_versions.SQL),
    Migration(8, "what is owed", m008_what_is_owed.SQL),
    Migration(9, "prices ahead", m009_prices_ahead.SQL),
    Migration(10, "prices ahead changes", m010_prices_ahead_changes.SQL),
    Migration(11, "prices ahead last day", m011_prices_ahead_last_day.SQL),
    Migration(12, "prices ahead name", m012_prices_ahead_name.SQL),
    Migration(13, "newest text of a conversation", m013_newest_text_of_a_conversation.SQL),
    Migration(14, "own course", m014_own_course.SQL),
)
"""Every step, oldest first, numbered from 1 without a gap. A step that a hub may have applied is never
changed or taken out (tests/migrations/test_registry.py holds each to what it was): what has to change is the
next step."""


class Failed(RuntimeError):
    """A step could not be applied. Nothing of it is in the database, and it is not written down."""

    def __init__(self, step: Migration, why: BaseException) -> None:
        super().__init__(f"migration {step.label} failed: {type(why).__name__}: {why}".strip())
        self.version = step.version
        self.name = step.name


@dataclass(frozen=True)
class Outcome:
    """What one call of `migrate` found and did."""

    version: int
    """The newest step the database has, after the call; 0 for a database with none."""
    latest: int
    """The newest step this build knows."""
    applied: tuple[int, ...] = ()
    """The steps this call applied, in order."""
    waiting: tuple[int, ...] = ()
    """The steps the database still lacks: it takes no writes, so they were not applied."""
    skipped: str = ""
    """Why they were not: `standby` (the database follows another) or `read_only` (it refuses writes)."""
    made: frozenset[str] = field(default_factory=frozenset)
    """The tables that were not there before this call and are now."""

    @property
    def current(self) -> bool:
        """Whether the database has every step this build knows."""
        return not self.waiting

    def __str__(self) -> str:
        if self.waiting:
            return (
                f"version {self.version}, and {len(self.waiting)} to come from its primary "
                f"(this database takes no writes: {self.skipped})"
            )
        if self.version > self.latest:
            return f"version {self.version}, newer than this build's {self.latest}: left as it is"
        if self.applied:
            return f"version {self.version} ({len(self.applied)} applied just now)"
        return f"version {self.version}"


@dataclass(frozen=True)
class Applied:
    """One line of `schema_migrations`, or a step that is not in it yet (`at` is None)."""

    version: int
    name: str
    at: Any = None  # a datetime with its zone, as the database wrote it


def checked(steps: Iterable[Migration]) -> tuple[Migration, ...]:
    """The steps, once it is sure that they are numbered 1, 2, 3 and so on, each with a name."""
    steps = tuple(steps)  # gone through once: what can only be read once would be at its end after the look
    for at, step in enumerate(steps, start=1):
        if step.version != at:
            raise ValueError(f"migrations are numbered from 1 without a gap: number {at} is {step.label!r}")
        if not step.name.strip():
            raise ValueError(f"migration {step.version} has no name")
    return steps


@contextmanager
def _connection(source: Any) -> Iterator[Any]:
    """A connection to work on: from a pool (psycopg's, or a store's hold on it), or one of its own to the
    database at a URL."""
    if isinstance(source, str):
        import psycopg

        with psycopg.connect(source) as conn:
            yield conn
    else:
        with source.connection() as conn:
            yield conn


def _rows(conn: Any, sql: str, args: Sequence[Any] = ()) -> list[tuple[Any, ...]]:
    """Rows as tuples, whatever way the connection's owner reads its own."""
    with conn.cursor(row_factory=tuple_row) as cur:
        cur.execute(sql, args)
        return list(cur.fetchall())


def _stands(conn: Any) -> tuple[bool, dict[int, str]]:
    """Whether the database is a standby, and the steps written down in it. Whether there is a
    `schema_migrations` at all is asked first, here and wherever it is read: a question about a table that is
    not there is an error in the database's own log, and `/health` asks every few seconds, of a standby whose
    primary has not been updated too."""
    with conn.transaction():
        standby, there = _rows(conn, "SELECT pg_is_in_recovery(), to_regclass('schema_migrations') IS NOT NULL")[0]
        applied = _rows(conn, "SELECT version, name FROM schema_migrations") if there else []
    return bool(standby), {int(version): str(name) for version, name in applied}


def _lacking(steps: Sequence[Migration], written: dict[int, str]) -> tuple[int, ...]:
    return tuple(step.version for step in steps if step.version not in written)


def _tables(conn: Any) -> set[str]:
    return {str(row[0]) for row in _rows(conn, "SELECT tablename FROM pg_tables WHERE schemaname = current_schema()")}


@contextmanager
def _locked(conn: Any) -> Iterator[None]:
    """Holds the lock of the session for as long as the block runs: one program at a time applies steps to a
    database, and another that comes meanwhile waits here until the first is through.

    The lock is the session's, not a transaction's: it stays when the statement that took it is undone, and
    it stays on a connection that goes back to its pool. So the connection never leaves here with it. Where
    the lock cannot be given back, or it is not known whether it was given at all (the program was stopped
    between the database's answer and its own next line), the connection is closed: the lock goes with its
    session, and a pool makes itself another connection."""
    held = False
    try:
        with conn.transaction():
            got = _rows(conn, "SELECT pg_try_advisory_lock(%s)", (LOCK,))[0][0]
        if not got:
            # (a warning, as the step applied is below: the hub's log shows nothing quieter, and both are rare)
            log.warning("database schema: another program is bringing this database up to date; waiting for it")
            with conn.transaction():
                conn.execute("SELECT pg_advisory_lock(%s)", (LOCK,))
        held = True
        yield
    finally:
        if not held:
            conn.close()  # asked for, and the answer never came: it may be this session's all the same
        else:
            try:
                with conn.transaction():
                    conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK,))
            except BaseException as err:  # noqa: BLE001 - whatever became of it, the lock must not outlast this
                conn.close()
                if not isinstance(err, Exception):
                    raise  # the program is being stopped (Ctrl-C, the hub told to end): that is not swallowed


def _apply(conn: Any, step: Migration) -> set[str]:
    """Applies one step in a transaction of its own, writes it down in the same one, and says which tables
    are new with it. Raises `Failed` when it cannot be applied: nothing of it stays then."""
    try:
        # the `with` is inside the `try`: a rule the database checks only as the transaction ends (DEFERRABLE
        # INITIALLY DEFERRED, as the menu's tables have them) fails the step at its COMMIT, not before
        with conn.transaction():
            before = _tables(conn)
            step.apply(conn)
            conn.execute("INSERT INTO schema_migrations (version, name) VALUES (%s, %s)", (step.version, step.name))
            return _tables(conn) - before - {"schema_migrations"}
    except errors.ReadOnlySqlTransaction:
        raise  # not the step's fault: the database takes no writes (`migrate` says what that means)
    except Exception as err:
        log.error("database schema: migration %s failed and was undone (%s)", step.label, err)
        raise Failed(step, err) from err


def migrate(source: Any, migrations: Iterable[Migration] | None = None) -> Outcome:
    """Brings the database up to the newest step, and says what it found and did. `source` is a pool (or a
    store's hold on one) or the database's URL. Asked again on a database that has every step it is one
    question and no change. Raises `Failed` when a step cannot be applied."""
    steps = checked(MIGRATIONS if migrations is None else migrations)
    latest = steps[-1].version if steps else 0
    with _connection(source) as conn:
        standby, written = _stands(conn)
        if not _lacking(steps, written):
            return Outcome(max(written, default=0), latest)
        applied: list[int] = []
        made: set[str] = set()
        refused = False
        try:
            if not standby:
                with _locked(conn):
                    # Looked at again under the lock: another program may have applied the steps while this
                    # one waited, and then there is nothing to try (and nothing to be refused, on a database
                    # this program may only read). From here on `written` is what the database has, kept as
                    # each step goes in: the database is not asked again once the lock is given back, since
                    # the connection may be gone with it, and the steps that are through count all the same.
                    standby, written = _stands(conn)
                    waiting = () if standby else _lacking(steps, written)
                    if waiting:
                        with conn.transaction():
                            conn.execute(TABLE)
                    for step in steps:
                        if step.version not in waiting:
                            continue
                        began = time.monotonic()
                        made |= _apply(conn, step)
                        applied.append(step.version)
                        written[step.version] = step.name
                        # said where the hub's log shows it: a database changes rarely, and whoever looks at
                        # the log afterwards wants to know that it did, and when
                        log.warning(
                            "database schema: applied migration %s in %.2f s", step.label, time.monotonic() - began
                        )
        except errors.ReadOnlySqlTransaction:
            # no standby by its own word, and it takes no writes all the same (it is set to refuse them, or
            # it began to follow another database this moment): its steps come from elsewhere, or later
            refused = True
    left = _lacking(steps, written)
    skipped = "" if not left else "read_only" if refused else "standby"
    return Outcome(max(written, default=0), latest, tuple(applied), left, skipped, frozenset(made))


def version(source: Any) -> int:
    """The newest step the database has; 0 for one that has none (or no `schema_migrations` at all)."""
    with _connection(source) as conn:
        return max(_stands(conn)[1], default=0)


def status(source: Any, migrations: Iterable[Migration] | None = None) -> list[Applied]:
    """Every step this build knows and every step the database has, oldest first, each with when it was
    applied there (None: not yet)."""
    steps = checked(MIGRATIONS if migrations is None else migrations)
    with _connection(source) as conn, conn.transaction():
        there = _rows(conn, "SELECT to_regclass('schema_migrations') IS NOT NULL")[0][0]
        rows = _rows(conn, "SELECT version, name, applied_at FROM schema_migrations ORDER BY version") if there else []
    there = {int(number): Applied(int(number), str(name), at) for number, name, at in rows}
    known = {step.version: Applied(step.version, step.name) for step in steps}
    return [there.get(number) or known[number] for number in sorted(there.keys() | known.keys())]


def main(argv: Sequence[str] | None = None) -> int:
    """`python -m pos.migrations` says where the database at DATABASE_URL stands; with `up` it applies what
    is missing first, as a hub does when it starts."""
    import sys

    args = list(sys.argv[1:] if argv is None else argv)
    dsn = os.environ.get("DATABASE_URL")
    if args not in ([], ["status"], ["up"]) or not dsn:
        print("usage: DATABASE_URL=postgresql://... python -m pos.migrations [status|up]", file=sys.stderr)
        return 2
    if args == ["up"]:
        try:
            print(f"database schema: {migrate(dsn)}")
        except Failed as err:
            print(str(err), file=sys.stderr)
            return 1
    from .. import localtime

    lines = status(dsn)
    for line in lines:
        # on the restaurant's own clock, as every time the hub shows a person
        at = line.at.astimezone(localtime.zone()) if line.at is not None else None
        when = f"applied {at:%Y-%m-%d %H:%M %Z}" if at is not None else "NOT applied"
        print(f"{line.version:03d} {line.name}: {when}")
    newest = max((line.version for line in lines if line.at is not None), default=0)
    print(f"schema version {newest}; this build knows up to {MIGRATIONS[-1].version}")
    return 0
