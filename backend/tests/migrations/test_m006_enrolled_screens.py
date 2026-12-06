"""Migration 6 (`m006_enrolled_screens`): the table of the screens a manager enrolled, on the databases it
meets: a hub's at the step before with a restaurant's rows in it, a hub's from before the migrations (every
step in one start), an empty one, and its own work a second time. And the store that reads it
(`PgEnrolledScreens`): what both hubs of a location see, a revoke on one hub holding on the other within
seconds, and a standby that takes no writes."""

from __future__ import annotations

import pytest

from pos import migrations
from pos.identity.screens import HEARD_EVERY, PgEnrolledScreens
from pos.migrations import MIGRATIONS, m006_enrolled_screens
from pos.sync.pgstore import ReadOnlyError

from .conftest import Scratch, needs_database
from .test_baseline import TABLES, hub_before, same_shape  # noqa: F401 - `hub_before` is a fixture
from .test_m003_failover_stores import NEW as THIRD
from .test_m003_failover_stores import of
from .test_m004_customers_from_before import NEW as FOURTH
from .test_m005_guest_details_by_hand import NEW as FIFTH

pytestmark = needs_database

FIVE = MIGRATIONS[:5]
"""The steps before this one: the hub as the update before left it."""

SIX = MIGRATIONS[:6]
"""The steps up to this one: what this file is about, whatever comes after it."""

NEW = {"enrolled_screen"}

COLUMNS = {
    "screen_id": "text",
    "name": "text",
    "enrolled_by": "text",
    "enrolled_ms": "bigint",
    "revoked_ms": "bigint",
    "revoked_by": "text",
    "seen_ms": "bigint",
}

T = 1_800_000_000.0


def test_it_is_the_sixth_step():
    step = MIGRATIONS[5]
    assert (step.version, step.name, step.change) == (6, "enrolled screens", m006_enrolled_screens.SQL)


def test_a_hub_at_the_step_before_gets_the_table_and_keeps_everything_it_has(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    assert migrations.migrate(hub_before.url, FIVE).applied == (1, 2, 3, 4, 5)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, SIX)
    assert (outcome.applied, outcome.version, outcome.made) == ((6,), 6, NEW)
    assert hub_before.written()[-1] == (6, "enrolled screens")
    after = hub_before.everything()
    assert {table: after[table] for table in rows} == rows  # every row of every table it had, as it was
    assert after["enrolled_screen"] == [] and set(after) == set(rows) | NEW
    had = TABLES | THIRD | FOURTH | FIFTH
    same_shape(of(hub_before.shape(), had), of(shape, had))  # and no table it had was touched


def test_the_table_is_made_as_the_store_reads_it(scratch: Scratch):
    migrations.migrate(scratch.url, SIX)
    shape = of(scratch.shape(), NEW)
    assert {column: said[0] for (_, column), said in shape["columns"].items()} == COLUMNS
    assert set(shape["indexes"]) == {"enrolled_screen_pkey"}
    assert shape["constraints"] == {("enrolled_screen", "enrolled_screen_pkey"): "PRIMARY KEY (screen_id)"}


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, SIX)
    assert (outcome.applied, outcome.version) == ((1, 2, 3, 4, 5, 6), 6)
    assert hub_before.tables() == TABLES | THIRD | FOURTH | FIFTH | NEW | {"schema_migrations"}


class Hub:
    """A hub's list on `scratch`, with the two clocks in the test's hands: the wall clock the lines are
    stamped by, and the ticking one that says when the revoked ids were read last."""

    def __init__(self, scratch: Scratch, *, url: str | None = None) -> None:
        self.now = T
        self.tick = 1000.0
        self.store = PgEnrolledScreens(url or scratch.url, clock=lambda: self.now, ticking=lambda: self.tick)

    def close(self) -> None:
        self.store.close()


def in_service(scratch: Scratch) -> None:
    """Three screens a manager enrolled, written by the store itself: one heard from, one revoked, and one
    enrolled again under the same name."""
    hub = Hub(scratch)
    try:
        hub.store.enroll("s1", "ipad1", "Mike")
        hub.now += 60
        hub.store.heard("s1")
        hub.store.enroll("s2", "mac1", "Mike")
        hub.now += 60
        hub.store.revoke("s2", "Mike")
        hub.store.enroll("s3", "IPAD1", "Holly")  # ipad1 again: its first key is taken back by the same hand
        rows = {row.screen_id: row for row in hub.store.all()}
        assert rows["s1"].seen_ms == int((T + 60) * 1000)
        assert (rows["s1"].revoked_ms, rows["s1"].revoked_by) == (int((T + 120) * 1000), "Holly")
        assert (rows["s2"].revoked_ms, rows["s2"].revoked_by) == (int((T + 120) * 1000), "Mike")
        assert rows["s3"].live and rows["s3"].enrolled_by == "Holly"
        assert [row.screen_id for row in hub.store.all()] == ["s3", "s1", "s2"]  # the live ones first, then by name
    finally:
        hub.close()


def test_migration_6_run_again_over_its_own_work_changes_nothing_and_keeps_every_row(scratch: Scratch):
    """What the suite's own habit does (a test that makes room for its store drops `schema_migrations` with
    its tables, and the steps run again on a database that still has this one), and what a hub would meet
    whose record of the steps was lost: nothing is made twice, nothing fails, no row goes."""
    migrations.migrate(scratch.url, SIX)
    in_service(scratch)
    rows, shape = scratch.everything(), scratch.shape()
    assert len(rows["enrolled_screen"]) == 3
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, SIX)
    assert (outcome.applied, outcome.made) == ((1, 2, 3, 4, 5, 6), set())
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)
    assert migrations.migrate(scratch.url, SIX).applied == ()  # and a database that has it is asked and left


def test_the_build_before_runs_on_a_database_that_has_migration_6(scratch: Scratch):
    """`hubctl rollback`, and the update's own way back: the build that knows the steps up to 5 finds a
    database with a step it has never heard of, leaves it as it is and runs. Migration 6 only adds."""
    migrations.migrate(scratch.url, SIX)
    in_service(scratch)
    rows, shape = scratch.everything(), scratch.shape()
    outcome = migrations.migrate(scratch.url, FIVE)
    # (the store that put the rows in is today's, and brought the database to today's newest step)
    assert outcome.version >= 6 and (outcome.latest, outcome.applied, outcome.current) == (5, (), True)
    assert scratch.everything() == rows
    same_shape(scratch.shape(), shape)


# --- the store, as both hubs of a location use it ---------------------------------------------------------------


def test_a_revoke_on_one_hub_holds_on_the_other_within_the_refresh(scratch: Scratch):
    one, other = Hub(scratch), Hub(scratch)
    try:
        one.store.enroll("s1", "ipad1", "Mike")
        assert other.store.revoked("s1") is False  # read, and remembered for a few seconds
        one.store.revoke("s1", "Mike")
        assert one.store.revoked("s1") is True  # the hub that revoked knows at once
        assert other.store.revoked("s1") is False  # the other goes on what it read a moment ago
        other.tick += 5.0
        assert other.store.revoked("s1") is True  # and reads again once that is stale
        assert other.store.revoked("s_never") is False  # a screen on no line: nothing against it
        # what the gate goes by: a live screen's key is made again here, a revoked one's never, and one on
        # no line is taken for its days (pos.identity.screens, "where the list is")
        one.store.enroll("s2", "ipad2", "Mike")
        other.tick += 5.0
        assert (other.store.standing("s1"), other.store.standing("s2"), other.store.standing("s_never")) == (
            "revoked",
            "live",
            None,
        )
    finally:
        one.close()
        other.close()


def test_a_screen_is_written_down_as_heard_at_most_once_a_minute(scratch: Scratch):
    hub = Hub(scratch)
    try:
        hub.store.enroll("s1", "ipad1", "Mike")
        hub.now += 1
        hub.store.heard("s1")
        assert hub.store.get("s1").seen_ms == int((T + 1) * 1000)
        hub.now += 30
        hub.tick += 30
        hub.store.heard("s1")
        assert hub.store.get("s1").seen_ms == int((T + 1) * 1000)  # not written: it was, half a minute ago
        hub.now += 31
        hub.tick += HEARD_EVERY - 30
        hub.store.heard("s1")
        assert hub.store.get("s1").seen_ms == int((T + 62) * 1000)
        hub.store.heard("s_never")  # a screen on no line: nothing to write, nothing raised
    finally:
        hub.close()


def test_a_standby_takes_no_enrollment_and_no_revoke_and_says_so_but_hears_a_screen_quietly(scratch: Scratch):
    migrations.migrate(scratch.url, SIX)
    primary = Hub(scratch)
    standby = Hub(scratch, url=scratch.read_only)
    try:
        primary.store.enroll("s1", "ipad1", "Mike")
        with pytest.raises(ReadOnlyError):
            standby.store.enroll("s2", "mac1", "Mike")
        with pytest.raises(ReadOnlyError):
            standby.store.revoke("s1", "Mike")
        standby.store.heard("s1")  # quietly: the primary writes it, and the standby reads it from there
        assert [row.screen_id for row in standby.store.all()] == ["s1"]
        assert standby.store.revoked("s1") is False
        primary.store.revoke("s1", "Mike")
        standby.tick += 5.0
        assert standby.store.revoked("s1") is True
    finally:
        primary.close()
        standby.close()
