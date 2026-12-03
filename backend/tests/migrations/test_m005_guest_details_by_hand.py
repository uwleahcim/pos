"""Migration 5 (`m005_guest_details_by_hand`): the table of what a manager typed about a guest in the guest
list, on the databases it meets: a hub's at the step before with a restaurant's rows in it, a hub's from
before the migrations (every step in one start), an empty one, and its own work a second time."""

from __future__ import annotations

from pos import migrations
from pos.guest_details import ADDRESS, EMAIL, NAME, PgGuestDetails, Typed
from pos.migrations import MIGRATIONS, m005_guest_details_by_hand

from .conftest import Scratch, needs_database
from .test_baseline import TABLES, hub_before, same_shape  # noqa: F401 - `hub_before` is a fixture
from .test_m003_failover_stores import NEW as THIRD
from .test_m003_failover_stores import of
from .test_m004_customers_from_before import NEW as FOURTH

pytestmark = needs_database

FOUR = MIGRATIONS[:4]
"""The steps before this one: the hub as the update before left it."""

FIVE = MIGRATIONS[:5]
"""The steps up to this one: what this file is about, whatever comes after it."""

NEW = {"guest_detail"}

COLUMNS = {
    "phone": "text",
    "what": "text",
    "said": "text",
    "updated_by": "text",
    "updated_ms": "bigint",
}

AT = 1_800_000_000_000


def test_it_is_the_fifth_step():
    step = MIGRATIONS[4]
    assert (step.version, step.name, step.change) == (5, "guest details by hand", m005_guest_details_by_hand.SQL)


def test_a_hub_at_the_step_before_gets_the_table_and_keeps_everything_it_has(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    assert migrations.migrate(hub_before.url, FOUR).applied == (1, 2, 3, 4)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, FIVE)
    assert (outcome.applied, outcome.version, outcome.made) == ((5,), 5, NEW)
    assert hub_before.written()[-1] == (5, "guest details by hand")
    after = hub_before.everything()
    assert {table: after[table] for table in rows} == rows  # every row of every table it had, as it was
    assert after["guest_detail"] == [] and set(after) == set(rows) | NEW
    had = TABLES | THIRD | FOURTH
    same_shape(of(hub_before.shape(), had), of(shape, had))  # and no table it had was touched


def test_the_table_is_made_as_the_store_reads_it(scratch: Scratch):
    migrations.migrate(scratch.url, FIVE)
    shape = of(scratch.shape(), NEW)
    assert {column: said[0] for (_, column), said in shape["columns"].items()} == COLUMNS
    assert set(shape["indexes"]) == {"guest_detail_pkey"}
    assert shape["constraints"] == {("guest_detail", "guest_detail_pkey"): "PRIMARY KEY (phone, what)"}


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, FIVE)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4, 5), 5)
    assert hub_before.tables() == TABLES | THIRD | FOURTH | NEW | {"schema_migrations"}


def in_service(scratch: Scratch) -> None:
    """Two guests somebody typed something about, written by the store itself: a name and an e-mail address
    put right, and an address that was taken off."""
    details = PgGuestDetails(scratch.url)
    try:
        details.put("7815550101", {NAME: "Linda Park", EMAIL: "linda@example.com"}, by="Mike", at_ms=AT)
        details.put("6175550102", {ADDRESS: ""}, by="Mike", at_ms=AT + 1)
        assert details.of("7815550101") == {
            NAME: Typed("Linda Park", "Mike", AT),
            EMAIL: Typed("linda@example.com", "Mike", AT),
        }
        assert details.everybody()["6175550102"] == {ADDRESS: Typed("", "Mike", AT + 1)}
    finally:
        details.close()


def test_migration_5_run_again_over_its_own_work_changes_nothing_and_keeps_every_row(scratch: Scratch):
    """What the suite's own habit does (a test that makes room for its store drops `schema_migrations` with
    its tables, and the steps run again on a database that still has this one), and what a hub would meet
    whose record of the steps was lost: nothing is made twice, nothing fails, no row goes."""
    migrations.migrate(scratch.url, FIVE)
    in_service(scratch)
    rows, shape = scratch.everything(), scratch.shape()
    assert len(rows["guest_detail"]) == 3
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, FIVE)
    assert (outcome.applied, outcome.made) == ((1, 2, 3, 4, 5), set())
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)
    assert migrations.migrate(scratch.url, FIVE).applied == ()  # and a database that has it is asked and left


def test_the_build_before_runs_on_a_database_that_has_migration_5(scratch: Scratch):
    """`hubctl rollback`, and the update's own way back: the build that knows the steps up to 4 finds a
    database with a step it has never heard of, leaves it as it is and runs. Migration 5 only adds."""
    migrations.migrate(scratch.url, FIVE)
    in_service(scratch)
    rows, shape = scratch.everything(), scratch.shape()
    outcome = migrations.migrate(scratch.url, FOUR)
    # (the store that put the rows in is today's, and brought the database to today's newest step)
    assert outcome.version >= 5 and (outcome.latest, outcome.applied, outcome.current) == (4, (), True)
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)
