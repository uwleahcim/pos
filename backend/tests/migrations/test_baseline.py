"""Migration 1 on the two kinds of database it meets: an empty one, and a hub's from before the migrations.

`before/hub_2026_12_01.sql` is the database as the last build before the migrations made it, written out by
PostgreSQL itself: the measure for both. A new database must come out of migration 1 with exactly those
tables, columns, constraints and indexes; a hub that has them already must keep them, and every row in them,
as they are. A hub that last ran under an older build has fewer columns and tables than that (each store
added its later ones with `ALTER TABLE` as it started): it must come out the same, with every row it had.

The rows are written the way the hub wrote them: by the hub itself, started on those tables as the build
before the migrations (`the_build_before`), plus a row by hand in the tables a quiet hub leaves empty."""

from __future__ import annotations

import re
from typing import Any

import pytest

from pos import migrations
from pos.migrations import MIGRATIONS, Failed, Migration, m001_baseline

from ..conftest import T0, make_op
from .conftest import BEFORE, Scratch, a_hub_on, needs_database, the_build_before

pytestmark = needs_database

ONE = MIGRATIONS[:1]
"""Migration 1 alone: what this file is about, whatever comes after it."""

TABLES = set(re.findall(r"^CREATE TABLE (\w+) \(", BEFORE, re.MULTILINE))
"""Every table the last build before the migrations kept."""

LATER_COLUMNS = {
    "orders": ("phone", "promised_ms"),
    "item_variant": ("cost",),
    "modifier_group": ("source_category_id", "hidden_station_ids", "word_factors"),
    "modifier_option": ("routes_to_id",),
    "availability_state": ("remaining", "total"),
    "guest_tag": ("name",),
    "check_guest": ("pays", "pays_by"),
    "print_log": ("types", "words"),
    "online_order": ("via", "account"),
}
"""The columns the stores added to tables that hubs already had (their `ALTER TABLE ... ADD COLUMN`): a hub
that last ran before one of them has its table without it."""

LATER_TABLES = ("option_word", "held_ticket", "map_asked", "text_picture", "point_change", "call_recording_cursor")
"""Some of the tables that came with later builds: a hub that last ran before one of them has no such table."""

STARTS_AS: dict[str, dict[str, Any]] = {
    "orders": {"phone": "", "promised_ms": None},
    "item_variant": {"cost": None},
    "modifier_group": {"source_category_id": None, "hidden_station_ids": None, "word_factors": None},
    "modifier_option": {"routes_to_id": None},
    "availability_state": {"remaining": None, "total": None},
    "guest_tag": {"name": ""},
    "check_guest": {"pays": False, "pays_by": ""},
    "print_log": {"types": None, "words": None},
    "online_order": {"via": "poll", "account": ""},
}
"""What each of those columns holds in a row that was there before the column."""

SINCE_COLUMNS = {
    "modifier_option": ("cost",),
    "ops": ("v",),
    "text_thread": ("last_at_ms", "last_seq", "last_in_seq"),
    "category": ("course",),
    "item": ("course",),
}
"""The columns that the steps after the first added. The last build before the migrations had none of them,
and today's stores write them: so they are there while today's hub fills a database "from before" (see
`hub_before`), and are taken away again before a test sees that database."""

SINCE_INDEXES: tuple[str, ...] = ("text_message_inbound",)
"""The indexes that the steps after the first added to a table of the first, for the same reason (migration
13: the customer's texts of a conversation, for the count of unread ones). An index on a column of
`SINCE_COLUMNS` goes with its column."""

SINCE_TABLES: tuple[str, ...] = (
    "print_job",
    "event_photo",
    "order_number",
    "customer_before",
    "guest_detail",
    "enrolled_screen",
    "ops_owed",
    "prices_ahead",
)
"""The tables that the steps after the first added, for the same reason (migration 3: today's hub keeps its
print jobs, its event photos' rows and the day's order numbers in them; migration 4: the customers from
before this POS; migration 5: what a manager typed about a guest; migration 6: the screens a manager
enrolled; migration 9: the new prices a manager saved for a day that has not come)."""

HOUR = 3_600_000

BY_HAND = f"""
INSERT INTO guest_tag (phone, tags, updated_by, updated_ms, name)
    VALUES ('7815550101', '["VIP"]', 'Mike', {T0}, 'Dana');
INSERT INTO check_guest (source, source_id, order_id, phone, name, at_ms, pays, pays_by)
    VALUES ('seat', 't1:1', 't1', '7815550101', 'Dana', {T0}, TRUE, 'Amy');
INSERT INTO print_log (job_id, at_ms, printer, trouble, entry, script, types, words)
    VALUES ('j1', {T0}, 'kitchen', FALSE, '{{"title": "Kitchen"}}', '[]', ' kitchen ', 'kitchen tea');
INSERT INTO online_order (source, ext_id, fetched_ms, raw, kind, state, via, account)
    VALUES ('gloriafood', '301', {T0}, '{{"id": 301}}', 'order', 'taken', 'push', 'second');
INSERT INTO availability_state (target_id, status, reason, remaining, total)
    VALUES ('00000000-0000-0000-0000-000000000001', 'available', 'tonight', 3, 5);
INSERT INTO option_word (code, factor) VALUES ('extra', 1.5);
INSERT INTO held_ticket (order_id, start_ms, parts) VALUES ('t1', {T0}, '[]');
INSERT INTO map_asked (service, month, asked) VALUES ('google', '2026-11', 12);
INSERT INTO customer_note (phone, note, updated_by, updated_ms) VALUES ('7815550101', 'No peanuts', 'Mike', {T0});
INSERT INTO point_change (change_id, phone, points, reason, at_ms) VALUES ('c1', '7815550101', 50, 'Birthday', {T0});
INSERT INTO reservation (booking_id, name, size, at_ms, made_ms) VALUES ('b1', 'Dana', 4, {T0 + HOUR}, {T0});
INSERT INTO waitlist_party (party_id, name, size, at_ms) VALUES ('p1', 'Lee', 2, {T0});
INSERT INTO waste_entry (entry_id, at_ms, name, qty, reason) VALUES ('w1', {T0}, 'Egg Roll', 2, 'Dropped');
INSERT INTO text_message (text_id, phone, inbound, body, at_ms, state)
    VALUES ('x1', '7815550101', TRUE, 'Is my order ready?', {T0}, 'received');
INSERT INTO text_thread (phone, name) VALUES ('7815550101', 'Dana');
INSERT INTO text_picture (sid, n, data, at_ms) VALUES ('MM1', 0, '\\x89504e47', {T0});
INSERT INTO clock_shift (shift_id, staff_id, in_ms) VALUES ('sh1', 's1', {T0});
INSERT INTO clock_log (entry_id, shift_id, staff_id, action, at_ms) VALUES ('e1', 'sh1', 's1', 'in', {T0});
INSERT INTO shift_note (note_id, text, at_ms) VALUES ('n1', '86 the duck', {T0});
INSERT INTO shift_note_seen (note_id, staff_id, at_ms) VALUES ('n1', 's1', {T0});
INSERT INTO manager_log (entry_id, subject, text, at_ms) VALUES ('m1', 'Comp', 'Dessert for table 4', {T0});
INSERT INTO push_device (token, device, platform, kind) VALUES ('tok', 'iphone1', 'ios', 'voip');
INSERT INTO call_recording (call_id, started_ms, number) VALUES ('call1', {T0}, '7815550101');
INSERT INTO call_recording_cursor (since) VALUES ({T0});
INSERT INTO hub_key (name, ending) VALUES ('before.key', 'abcd');
INSERT INTO staff_face (sample_id, staff_id, model, vector) VALUES ('f1', 's1', 'v1', '\\x0102');
INSERT INTO staff_tag (staff_id, uid) VALUES ('s1', '04AABBCC');
INSERT INTO staff_preference (staff_id, data) VALUES ('s1', '{{"hand": "left"}}');
INSERT INTO staff_member (staff_id, seq, name, role) VALUES ('before1', 9001, 'Old Hand', 'server');
INSERT INTO setting (key, data) VALUES ('before.setting', '{{"on": true}}');
"""
"""One row in each table a hub that just started has none in, with the later columns filled where a table
has them: what a migration must not touch."""


def digits(text: str) -> str:
    return re.sub(r"\D", "", text)


@pytest.fixture
def hub_before(scratch: Scratch, monkeypatch) -> Scratch:
    """A hub's database from before the migrations, after some service: the tables as that build made them,
    its menu, two orders (one phoned in, promised for later), and a row in most other tables."""
    import psycopg

    from pos.sync.pgstore import PgOpStore

    scratch.run(BEFORE)
    with psycopg.connect(scratch.url) as conn:  # what today's stores write to (`SINCE_COLUMNS`)
        for step in MIGRATIONS[1:]:
            step.apply(conn)
    with the_build_before(monkeypatch):
        with a_hub_on(scratch, monkeypatch):  # the hub's own start: it loads its menu into an empty database
            pass
        orders = PgOpStore(scratch.url, physical=lambda: T0 + 10 * HOUR)
        try:
            orders.append(
                [
                    make_op(
                        "create", "t1", at=1_000, order_type="takeout", phone="781 555 0101", promised_at=T0 + 50 * HOUR
                    ),
                    make_op("add_line", "t1", at=2_000, line_id="L1", item="Tea"),
                    make_op("create", "d1", at=3_000, table=4),
                    make_op("close", "d1", at=4_000),
                ]
            )
        finally:
            orders.close()
    scratch.run(BY_HAND)
    for table, columns in SINCE_COLUMNS.items():
        for column in columns:
            scratch.run(f"ALTER TABLE {table} DROP COLUMN {column}")
    for index in SINCE_INDEXES:
        scratch.run(f"DROP INDEX {index}")
    for table in SINCE_TABLES:
        scratch.run(f"DROP TABLE {table}")
    assert scratch.tables() == TABLES  # no `schema_migrations`: nothing here has heard of the migrations
    return scratch


def as_an_older_build_left_it(database: Scratch) -> None:
    """Takes away what later builds added, the way a hub has it that last ran before them."""
    for table, columns in LATER_COLUMNS.items():
        for column in columns:
            database.run(f"ALTER TABLE {table} DROP COLUMN {column}")
    for table in LATER_TABLES:
        database.run(f"DROP TABLE {table}")


def same_shape(found: dict[str, Any], wanted: dict[str, Any]) -> None:
    """Two databases are made of the same things; said part by part, so that a difference names itself."""
    for part in ("types", "columns", "constraints", "indexes"):
        missing = {key: value for key, value in wanted[part].items() if key not in found[part]}
        extra = {key: value for key, value in found[part].items() if key not in wanted[part]}
        differing = {
            key: (found[part][key], value)
            for key, value in wanted[part].items()
            if key in found[part] and found[part][key] != value
        }
        assert (missing, extra, differing) == ({}, {}, {}), part


# A new database


def test_a_new_database_is_brought_from_nothing_to_the_newest_step(scratch: Scratch):
    assert scratch.tables() == set() and migrations.version(scratch.url) == 0
    outcome = migrations.migrate(scratch.url)
    newest = MIGRATIONS[-1].version
    assert outcome.applied == tuple(range(1, newest + 1))
    assert outcome.version == outcome.latest == newest and outcome.current and not outcome.skipped
    assert scratch.written() == [(step.version, step.name) for step in MIGRATIONS]
    assert scratch.written()[0] == (1, "baseline")
    assert migrations.version(scratch.url) == newest
    assert scratch.run("SELECT count(*) FROM schema_migrations WHERE applied_at IS NULL OR applied_at > now()") == [
        (0,)
    ]
    assert TABLES <= scratch.tables() and TABLES <= outcome.made
    assert len(TABLES) == 50


def test_migration_1_makes_every_table_and_puts_no_row_in_any(scratch: Scratch):
    outcome = migrations.migrate(scratch.url, ONE)
    assert outcome.made == TABLES and scratch.tables() == TABLES | {"schema_migrations"}
    assert all(rows == [] for rows in scratch.everything().values())


def test_a_new_database_is_made_exactly_as_the_build_before_made_one(scratch: Scratch, another: Scratch):
    """Table by table, column by column, constraint by constraint, index by index: a hub that is installed
    today and one that was installed last month and updated have the same database."""
    migrations.migrate(scratch.url, ONE)
    another.run(BEFORE)
    same_shape(scratch.shape(), another.shape())
    assert len(scratch.shape()["columns"]) > 400 and len(scratch.shape()["indexes"]) > 80  # it did look


# A hub from before the migrations


def test_a_hub_from_before_the_migrations_keeps_every_table_and_row_as_it_is(hub_before: Scratch):
    rows, shape = hub_before.everything(), hub_before.shape()
    filled = {table for table, found in rows.items() if found}
    assert len(filled) >= 45, sorted(TABLES - filled)  # the test has something to lose
    outcome = migrations.migrate(hub_before.url, ONE)
    assert outcome.applied == (1,) and outcome.version == 1 and outcome.made == frozenset()
    assert hub_before.written() == [(1, "baseline")]
    assert hub_before.everything() == rows
    same_shape(hub_before.shape(), shape)


def test_a_hub_from_an_older_build_gets_what_it_lacks_and_keeps_every_row(hub_before: Scratch, another: Scratch):
    as_an_older_build_left_it(hub_before)
    had = {table: hub_before.records(table) for table in sorted(hub_before.tables())}
    assert sum(len(rows) for rows in had.values()) > 300

    outcome = migrations.migrate(hub_before.url, ONE)

    assert outcome.applied == (1,) and outcome.made == frozenset(LATER_TABLES)
    assert hub_before.written() == [(1, "baseline")]
    another.run(BEFORE)
    same_shape(hub_before.shape(), another.shape())  # the same database as any other hub's now
    for table, before in had.items():
        after = hub_before.records(table)
        added = STARTS_AS.get(table, {})
        assert len(after) == len(before), table
        for row in after:
            assert {column: row[column] for column in added} == added, table
        # the index of the orders is marked to be worked out again (below); every other row is as it was
        changed = {*added, "version"} if table == "orders" else set(added)
        kept = [{column: value for column, value in row.items() if column not in changed} for row in after]
        was = [{column: value for column, value in row.items() if column not in changed} for row in before]
        key = repr
        assert sorted(kept, key=key) == sorted(was, key=key), table
    assert all(hub_before.rows(table) == [] for table in LATER_TABLES)


def test_the_hub_that_starts_on_an_older_database_works_its_orders_out_again(hub_before: Scratch, monkeypatch):
    """The customer's number and the promised time of an order are in the log, and in the index of the orders
    only since the builds that added those columns. An index from before them is filled in from the log by the
    hub that starts next: nothing a screen looks an order up by is lost with the update."""
    with the_build_before(monkeypatch), a_hub_on(hub_before, monkeypatch) as old:
        orders_before = {order: old.get(f"/orders/{order}").json() for order in ("t1", "d1")}
    index_before = hub_before.rows("orders")
    assert orders_before["t1"]["fields"]["phone"] == "781 555 0101"
    as_an_older_build_left_it(hub_before)

    with a_hub_on(hub_before, monkeypatch) as hub:  # the update: the hub's own start brings the database along
        health = hub.get("/health").json()
        assert health["schema"] == MIGRATIONS[-1].version and health["role"] == "primary"
        assert {order: hub.get(f"/orders/{order}").json() for order in ("t1", "d1")} == orders_before
        store = hub.app.state.store
        assert store._indexed
        assert [entry.order_id for entry in store.index(phone=digits("781 555 0101"))] == ["t1"]
        assert store.entry("t1").promised_ms == T0 + 50 * HOUR and store.entry("d1").status == "closed"
    assert hub_before.rows("orders") == index_before  # row for row what the newest build before had written
    assert hub_before.written() == [(step.version, step.name) for step in MIGRATIONS]  # the hub's own start


@pytest.mark.parametrize(
    ("lacking", "marked"),
    [(("phone", "promised_ms"), True), (("promised_ms",), True), ((), False)],
    ids=["neither column", "no promised time", "both columns"],
)
def test_only_an_index_from_before_its_columns_is_marked_to_be_worked_out_again(
    hub_before: Scratch, lacking: tuple[str, ...], marked: bool
):
    versions = [row["version"] for row in hub_before.records("orders")]
    assert len(versions) == 2 and all(version > 0 for version in versions)
    for column in lacking:
        hub_before.run(f"ALTER TABLE orders DROP COLUMN {column}")
    migrations.migrate(hub_before.url, ONE)
    after = sorted(row["version"] for row in hub_before.records("orders"))
    assert after == ([0, 0] if marked else sorted(versions))


def test_migration_1_run_again_over_its_own_work_changes_nothing(hub_before: Scratch):
    """It never is (the step is written down), and it would do no harm: every statement of it looks first."""
    as_an_older_build_left_it(hub_before)
    migrations.migrate(hub_before.url, ONE)
    rows, shape = hub_before.everything(), hub_before.shape()
    hub_before.run(m001_baseline.SQL)
    hub_before.run(m001_baseline.SQL)
    assert hub_before.everything() == rows
    same_shape(hub_before.shape(), shape)


def test_an_update_that_fails_half_way_leaves_the_hub_s_database_as_it_was(hub_before: Scratch):
    """Everything migration 1 does is one transaction. Were its last statement to fail on some hub, that hub
    would have its database exactly as before the update, to go back to the build before on."""
    as_an_older_build_left_it(hub_before)
    rows, shape = hub_before.everything(), hub_before.shape()
    broken = (Migration(1, "baseline", m001_baseline.SQL + "\nSELECT 1 / 0;"),)
    with pytest.raises(Failed, match="001 baseline"):
        migrations.migrate(hub_before.url, broken)
    assert hub_before.written() == [] and migrations.version(hub_before.url) == 0
    assert hub_before.everything() == rows
    same_shape(hub_before.shape(), shape)
    assert migrations.migrate(hub_before.url, ONE).applied == (1,)  # and the next try finds nothing in its way


# The text of it


def statements() -> str:
    """Migration 1 without its comments."""
    return re.sub(r"--[^\n]*", "", m001_baseline.SQL)


def test_every_statement_of_migration_1_looks_before_it_makes():
    sql = statements()
    assert re.findall(r"CREATE TABLE (?!IF NOT EXISTS )\w+", sql) == []
    assert re.findall(r"CREATE (?:UNIQUE )?INDEX (?!IF NOT EXISTS )\w+", sql) == []
    altered = re.findall(r"ALTER TABLE[^;]*;", sql)
    assert len(altered) == sum(len(columns) for columns in LATER_COLUMNS.values())
    for statement in altered:
        assert re.fullmatch(r"ALTER TABLE \w+\s+ADD COLUMN IF NOT EXISTS [^;]*;", statement), statement
    found = {
        (table, column) for table, column in re.findall(r"ALTER TABLE (\w+)\s+ADD COLUMN IF NOT EXISTS (\w+)", sql)
    }
    assert found == {(table, column) for table, columns in LATER_COLUMNS.items() for column in columns}
    types = re.findall(r"CREATE TYPE \w+", sql)
    guarded = re.findall(r"DO \$\$ BEGIN CREATE TYPE \w+ AS ENUM \([^)]*\);\s*EXCEPTION WHEN duplicate_object", sql)
    assert len(types) == len(guarded) == 4
    assert set(re.findall(r"CREATE TABLE IF NOT EXISTS (\w+)", sql)) == TABLES


def test_migration_1_takes_nothing_away_and_rewrites_one_thing():
    sql = statements()
    for word in ("DROP", "TRUNCATE", "RENAME", "DELETE FROM", "INSERT INTO", "ALTER COLUMN", "SET DATA TYPE"):
        assert not re.search(rf"\b{word}\b", sql, re.IGNORECASE), word
    assert re.findall(r"\bUPDATE\b[^;]*;", sql) == ["UPDATE orders SET version = 0;"]
