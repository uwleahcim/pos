"""Migration 2 (`modifier_option.cost`, what one portion of an option costs to make) on the databases it
meets: a hub's that is at the step before, with its menu in it; and one that has the column already and no
record of the step, which is what the suite's own tests leave when they make room (docs/migrations.md,
"Tests")."""

from __future__ import annotations

from pos import migrations
from pos.migrations import MIGRATIONS, m002_what_an_option_costs

from .conftest import Scratch, needs_database
from .test_baseline import ONE, hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

TWO = MIGRATIONS[:2]
"""The steps up to this one: what this file is about, whatever comes after it."""

COLUMN = ("modifier_option", "cost")


def test_it_is_the_second_step_and_adds_one_column_that_may_be_empty():
    step = MIGRATIONS[1]
    assert (step.version, step.name, step.change) == (2, "what an option costs", m002_what_an_option_costs.SQL)


def test_a_hub_at_the_step_before_gains_the_column_and_keeps_every_row(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, ONE)  # the hub as the update before this one left it
    rows, shape = hub_before.everything(), hub_before.shape()
    options = hub_before.records("modifier_option")
    assert len(options) > 10 and COLUMN not in shape["columns"]  # the test has something to lose

    outcome = migrations.migrate(hub_before.url, TWO)

    assert outcome.applied == (2,) and outcome.version == 2 and outcome.made == frozenset()
    assert hub_before.written() == [(1, "baseline"), (2, "what an option costs")]
    # the one column, money to the cent that may be empty, with no default
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert list(added) == [COLUMN]
    data_type, _udt, nullable, default, _length, precision, scale = added[COLUMN]
    assert (data_type, nullable, default, precision, scale) == ("numeric", "YES", None, 10, 2)
    same_shape({**after, "columns": {k: v for k, v in after["columns"].items() if k != COLUMN}}, shape)
    # every option is the option it was, and says no cost: nobody typed one
    now = hub_before.records("modifier_option")
    assert [{k: v for k, v in row.items() if k != "cost"} for row in now] == options
    assert all(row["cost"] is None for row in now)
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table != "modifier_option"}
    assert others == {table: found for table, found in rows.items() if table != "modifier_option"}


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, TWO)
    hub_before.run("UPDATE modifier_option SET cost = 1.20 WHERE code = (SELECT min(code) FROM modifier_option)")
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, TWO)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_database_that_has_the_column_and_no_record_of_the_step_takes_it_and_keeps_the_costs(scratch: Scratch):
    """The suite's tests make room by dropping a store's tables with `schema_migrations`: every step then
    runs again on a database whose other tables are as they were. The step must stand that, and must leave a
    cost that is there alone."""
    migrations.migrate(scratch.url, TWO)
    scratch.run(
        """
        INSERT INTO modifier_group (id, code, names) VALUES ('00000000-0000-0000-0000-00000000000a', 'addons', '{}');
        INSERT INTO modifier_option (id, group_id, code, names, cost) VALUES
            ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000a', 'shrimp', '{}', 1.20);
        """
    )
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, TWO)
    assert outcome.applied == (1, 2) and outcome.made == frozenset()
    assert [str(row["cost"]) for row in scratch.records("modifier_option")] == ["1.2"]


def test_a_new_database_has_the_column_from_the_start(scratch: Scratch):
    migrations.migrate(scratch.url)
    assert COLUMN in scratch.shape()["columns"]
