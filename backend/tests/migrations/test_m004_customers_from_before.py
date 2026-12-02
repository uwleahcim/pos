"""Migration 4 (`m004_customers_from_before`): the table of the customers the restaurant had before this POS,
on the databases it meets: a hub's at the step before with a restaurant's rows in it, a hub's from before the
migrations (every step in one start), an empty one, and its own work a second time."""

from __future__ import annotations

from datetime import date

from pos import migrations
from pos.customers_before import Before, PgCustomersBefore
from pos.migrations import MIGRATIONS, m004_customers_from_before

from .conftest import Scratch, needs_database
from .test_baseline import TABLES, hub_before, same_shape  # noqa: F401 - `hub_before` is a fixture
from .test_m003_failover_stores import NEW as THIRD
from .test_m003_failover_stores import of

pytestmark = needs_database

THREE = MIGRATIONS[:3]
"""The steps before this one: the hub as the update before left it."""

FOUR = MIGRATIONS[:4]
"""The steps up to this one: what this file is about, whatever comes after it."""

NEW = {"customer_before"}

COLUMNS = {
    "phone": "text",
    "name": "text",
    "email": "text",
    "address": "text",
    "orders": "integer",
    "first_day": "date",
    "last_day": "date",
    "loaded_ms": "bigint",
}


def test_it_is_the_fourth_step():
    step = MIGRATIONS[3]
    assert (step.version, step.name, step.change) == (4, "customers from before", m004_customers_from_before.SQL)


def test_a_hub_at_the_step_before_gets_the_table_and_keeps_everything_it_has(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    assert migrations.migrate(hub_before.url, THREE).applied == (1, 2, 3)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, FOUR)
    assert (outcome.applied, outcome.version, outcome.made) == ((4,), 4, NEW)
    assert hub_before.written()[-1] == (4, "customers from before")
    after = hub_before.everything()
    assert {table: after[table] for table in rows} == rows  # every row of every table it had, as it was
    assert after["customer_before"] == [] and set(after) == set(rows) | NEW
    had = TABLES | THIRD
    same_shape(of(hub_before.shape(), had), of(shape, had))  # and no table it had was touched


def test_the_table_is_made_as_the_store_reads_it(scratch: Scratch):
    migrations.migrate(scratch.url, FOUR)
    shape = of(scratch.shape(), NEW)
    assert {column: said[0] for (_, column), said in shape["columns"].items()} == COLUMNS
    assert set(shape["indexes"]) == {"customer_before_pkey"}
    assert shape["constraints"] == {("customer_before", "customer_before_pkey"): "PRIMARY KEY (phone)"}


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, FOUR)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4), 4)
    assert hub_before.tables() == TABLES | THIRD | NEW | {"schema_migrations"}


def in_service(scratch: Scratch) -> None:
    """Two customers from before, written by the store itself."""
    before = PgCustomersBefore(scratch.url)
    try:
        before.replace(
            [
                Before("7815550101", "Linda Park", "linda@example.com", "12 Elm St", 118, date(2005, 10, 2)),
                Before("6175550102", "Omar", orders=2, last_day=date(2026, 10, 30)),
            ],
            at_ms=1_800_000_000_000,
        )
    finally:
        before.close()


def test_migration_4_run_again_over_its_own_work_changes_nothing_and_keeps_every_row(scratch: Scratch):
    """What the suite's own habit does (a test that makes room for its store drops `schema_migrations` with
    its tables, and the steps run again on a database that still has this one), and what a hub would meet
    whose record of the steps was lost: nothing is made twice, nothing fails, no row goes."""
    migrations.migrate(scratch.url, FOUR)
    in_service(scratch)
    rows, shape = scratch.everything(), scratch.shape()
    assert len(rows["customer_before"]) == 2
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, FOUR)
    assert (outcome.applied, outcome.made) == ((1, 2, 3, 4), set())
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)
    assert migrations.migrate(scratch.url, FOUR).applied == ()  # and a database that has it is asked and left


def test_the_build_before_runs_on_a_database_that_has_migration_4(scratch: Scratch):
    """`hubctl rollback`, and the update's own way back: the build that knows the steps up to 3 finds a
    database with a step it has never heard of, leaves it as it is and runs. Migration 4 only adds."""
    migrations.migrate(scratch.url, FOUR)
    in_service(scratch)
    rows, shape = scratch.everything(), scratch.shape()
    outcome = migrations.migrate(scratch.url, THREE)
    # (the store that put the rows in is today's, and brought the database to today's newest step)
    assert outcome.version >= 4 and (outcome.latest, outcome.applied, outcome.current) == (3, (), True)
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)
