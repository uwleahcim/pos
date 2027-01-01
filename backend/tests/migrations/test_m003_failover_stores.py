"""Migration 3 (`m003_failover_stores`): the tables of the print jobs, the event photos and the day's order
numbers, on the databases it meets: a hub's at the step before with a restaurant's rows in it, a hub's from
before the migrations (every step in one start), an empty one, and its own work a second time."""

from __future__ import annotations

import re
from datetime import date

from pos import migrations
from pos.identity.photos import EventPhoto, PgPhotoStore
from pos.migrations import MIGRATIONS, m003_failover_stores
from pos.orders.numbers import PgOrderNumbers
from pos.printing.jobs import PgJobStore
from pos.sync.oplog import OpStore

from .conftest import Scratch, needs_database
from .test_baseline import TABLES, hub_before, same_shape  # noqa: F401 - `hub_before` is a fixture

pytestmark = needs_database

TWO = MIGRATIONS[:2]
"""The steps before this one: the hub as the update before left it."""

THREE = MIGRATIONS[:3]
"""The steps up to this one: what this file is about, whatever comes after it."""

NEW = {"print_job", "event_photo", "order_number"}

COLUMNS = {
    "print_job": {
        "job_id": "text",
        "seq": "bigint",
        "printer": "text",
        "data": "bytea",
        "created": "double precision",
        "status": "text",
        "attempts": "integer",
        "leased_to": "text",
        "lease_until": "double precision",
        "lease_id": "text",
        "done_by": "text",
        "done_at": "double precision",
        "last_error": "text",
        "not_before": "double precision",
        "fallback_printers": "ARRAY",
        "fallback_data": "ARRAY",
        "failures": "integer",
        "moved": "integer",
        "size": "integer",
    },
    "event_photo": {
        "photo_id": "text",
        "seq": "bigint",
        "device": "text",
        "op_id": "text",
        "event": "text",
        "staff_id": "text",
        "taken_at": "double precision",
        "kept_at": "double precision",
        "size": "integer",
        "file": "text",
    },
    "order_number": {"service_day": "date", "last_no": "integer"},
}

INDEXES = {
    "print_job_pkey",
    "print_job_waiting",
    "print_job_done",
    "event_photo_pkey",
    "event_photo_seq",
    "event_photo_file",
    "event_photo_op",
    "event_photo_kept",
    "order_number_pkey",
}


def of(shape: dict, tables: set[str]) -> dict:  # type: ignore[type-arg]
    """The part of a database's shape that is about these tables."""
    return {
        "types": shape["types"],
        "columns": {key: value for key, value in shape["columns"].items() if key[0] in tables},
        "constraints": {key: value for key, value in shape["constraints"].items() if key[0] in tables},
        "indexes": {
            name: said for name, said in shape["indexes"].items() if re.search(r" ON (\w+) ", said).group(1) in tables
        },
    }


def test_it_is_the_third_step():
    step = MIGRATIONS[2]
    assert (step.version, step.name, step.change) == (3, "failover stores", m003_failover_stores.SQL)


def test_a_hub_at_the_step_before_gets_the_three_tables_and_keeps_everything_it_has(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    assert migrations.migrate(hub_before.url, TWO).applied == (1, 2)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, THREE)
    assert (outcome.applied, outcome.version, outcome.made) == ((3,), 3, NEW)
    assert hub_before.written() == [(1, "baseline"), (2, "what an option costs"), (3, "failover stores")]
    after = hub_before.everything()
    assert {table: after[table] for table in rows} == rows  # every row of every table it had, as it was
    assert all(after[table] == [] for table in NEW) and set(after) == set(rows) | NEW
    same_shape(of(hub_before.shape(), TABLES), of(shape, TABLES))  # and no table it had was touched


def test_the_three_tables_are_made_as_the_stores_read_them(scratch: Scratch):
    migrations.migrate(scratch.url, THREE)
    shape = of(scratch.shape(), NEW)
    found: dict[str, dict[str, str]] = {}
    for (table, column), said in shape["columns"].items():
        found.setdefault(table, {})[column] = said[0]
    assert found == COLUMNS
    assert set(shape["indexes"]) == INDEXES
    assert shape["constraints"] == {
        ("print_job", "print_job_pkey"): "PRIMARY KEY (job_id)",
        ("event_photo", "event_photo_pkey"): "PRIMARY KEY (photo_id)",
        ("order_number", "order_number_pkey"): "PRIMARY KEY (service_day)",
    }


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    """A hub that was not updated since November: migration 1 takes its tables as they are, migration 2 adds
    its column and migration 3 the three tables, in the one start."""
    rows = hub_before.everything()
    outcome = migrations.migrate(hub_before.url, THREE)
    assert (outcome.applied, outcome.version) == ((1, 2, 3), 3)
    after = hub_before.everything()
    widened = "modifier_option"  # (migration 2 gave each of its rows a column: the rows are there, and wider)
    assert {table: after[table] for table in rows if table != widened} == {
        table: found for table, found in rows.items() if table != widened
    }
    assert len(after[widened]) == len(rows[widened]) > 10
    assert hub_before.tables() == TABLES | NEW | {"schema_migrations"}


def in_service(scratch: Scratch, folder) -> None:  # type: ignore[no-untyped-def]
    """A row in each of the three tables, written by the stores themselves."""
    jobs = PgJobStore(scratch.url, clock=lambda: 1_800_000_000.0)
    photos = PgPhotoStore(scratch.url, folder, clock=lambda: 1_800_000_000.0)
    numbers = PgOrderNumbers(scratch.url, OpStore(), now_ms=lambda: 1_800_000_000_000)
    try:
        jobs.create("10.0.0.1", b"\x1b@ a ticket", job_id="j1", fallbacks=[("10.0.0.2", b"\x1b@ elsewhere")])
        jobs.done(jobs.create("10.0.0.1", b"\x1b@ printed", job_id="j2").job_id, "hub")
        photos.put(EventPhoto("ph1", "mac1", "op1", "fire", "s1", 1_800_000_000.0, b"\xff\xd8 a picture"))
        assert [numbers.next(), numbers.next()] == [1, 2]
    finally:
        jobs.close()
        photos.close()
        numbers.close()


def test_migration_3_run_again_over_its_own_work_changes_nothing_and_keeps_every_row(scratch: Scratch, tmp_path):
    """What the suite's own habit does (a test that makes room for its store drops `schema_migrations` with
    its tables, and the steps run again on a database that still has these), and what a hub would meet whose
    record of the steps was lost: nothing is made twice, nothing fails, no row goes."""
    migrations.migrate(scratch.url, THREE)
    in_service(scratch, tmp_path / "photos")
    rows, shape = scratch.everything(), scratch.shape()
    assert [len(rows[table]) for table in sorted(NEW)] == [1, 1, 2]
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, THREE)
    assert (outcome.applied, outcome.made) == ((1, 2, 3), set())
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)
    assert migrations.migrate(scratch.url, THREE).applied == ()  # and a database that has it is asked and left


def test_the_jobs_and_photos_count_on_after_a_backup_was_put_back(scratch: Scratch, another: Scratch, tmp_path):
    """`seq` is the order rows came in, counted by the database. A backup carries the count with the rows
    (as `pg_dump` writes it): said here the way a restore says it, on a second database."""
    migrations.migrate(scratch.url, THREE)
    in_service(scratch, tmp_path / "photos")
    migrations.migrate(another.url, THREE)
    for table in ("print_job", "event_photo"):
        columns = ", ".join(COLUMNS[table])
        for row in scratch.run(f"SELECT {columns} FROM {table} ORDER BY seq"):
            marks = ", ".join(["%s"] * len(row))
            another.run(f"INSERT INTO {table} ({columns}) OVERRIDING SYSTEM VALUE VALUES ({marks})", row)
        another.run(f"SELECT setval(pg_get_serial_sequence('{table}', 'seq'), (SELECT max(seq) FROM {table}))")
    jobs = PgJobStore(another.url, clock=lambda: 1_800_000_000.0)  # (a printed job goes after six hours)
    try:
        jobs.create("10.0.0.1", b"x", job_id="j3")
        assert [job.job_id for job in jobs.all()] == ["j1", "j2", "j3"]
    finally:
        jobs.close()
    assert another.run("SELECT seq FROM print_job ORDER BY seq") == [(1,), (2,), (3,)]


def test_the_build_before_runs_on_a_database_that_has_migration_3(scratch: Scratch, tmp_path):
    """`hubctl rollback`, and the update's own way back: the build that knows the steps up to 2 finds a
    database with a step it has never heard of, leaves it as it is and runs. Migration 3 only adds."""
    migrations.migrate(scratch.url, THREE)
    in_service(scratch, tmp_path / "photos")
    rows, shape = scratch.everything(), scratch.shape()
    outcome = migrations.migrate(scratch.url, TWO)
    # (the stores that put the rows in are today's, and brought the database to today's newest step)
    assert outcome.version >= 3 and (outcome.latest, outcome.applied, outcome.current) == (2, (), True)
    assert scratch.everything() == rows and scratch.shape() == shape
    assert scratch.written()[:3] == [(1, "baseline"), (2, "what an option costs"), (3, "failover stores")]


def test_every_statement_of_migration_3_looks_before_it_makes_and_only_adds():
    statements = [part.strip() for part in m003_failover_stores.SQL.split(";") if part.strip()]
    assert len(statements) == 3 + 6
    for statement in statements:
        assert re.match(
            r"CREATE (TABLE|INDEX|UNIQUE INDEX) IF NOT EXISTS (print_job|event_photo|order_number)", statement
        )
    assert not re.search(
        r"\b(DROP|ALTER|UPDATE|DELETE|INSERT|TRUNCATE|COMMIT|CONCURRENTLY)\b", m003_failover_stores.SQL
    )


def test_the_day_in_the_table_is_the_restaurants_day_of_service(scratch: Scratch, tmp_path):
    migrations.migrate(scratch.url, THREE)
    in_service(scratch, tmp_path / "photos")
    from pos import localtime

    assert scratch.run("SELECT service_day, last_no FROM order_number") == [
        (localtime.service_day_of(1_800_000_000_000), 2)
    ]
    assert isinstance(scratch.run("SELECT service_day FROM order_number")[0][0], date)
