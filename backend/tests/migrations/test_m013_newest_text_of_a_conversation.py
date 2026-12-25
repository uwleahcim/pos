"""Migration 13 (`text_thread.last_at_ms`, `last_seq` and `last_in_seq`: the newest text of each conversation
and the last of the customer's own, kept on the conversation; and two indexes) on the databases it meets: a
hub's at the step before, with conversations in it that the step itself must fill in; one from before the
migrations (every step in one start); and one that has the columns already and no record of the step, which
is what the suite's own tests leave when they make room (docs/migrations.md, "Tests"). And the texts' store
on a database the step has not reached (a standby whose primary has not been updated yet), on one that takes
no writes, and on one that was promoted before the step came. What the columns are for is in
tests/test_texts_list.py. The numbers are made up."""

from __future__ import annotations

from typing import Any

import pytest

from pos import migrations
from pos.migrations import MIGRATIONS, m013_newest_text_of_a_conversation
from pos.texts import RECEIVED, ReadOnlyError, Text
from pos.texts_pg import PgTextStore

from .conftest import Scratch, needs_database
from .test_baseline import T0 as BEFORE_T0
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

TWELVE = MIGRATIONS[:12]
"""The steps before this one: the hub as the update before left it."""

THIRTEEN = MIGRATIONS[:13]
"""The steps up to this one: what this file is about, whatever comes after it."""

TABLE = "text_thread"
COLUMNS = {(TABLE, "last_at_ms"), (TABLE, "last_seq"), (TABLE, "last_in_seq")}
INDEXES = {"text_thread_last", "text_message_inbound"}
T0 = 1_800_000_000_000

PAT, LEE, DANA, GONE = "+17815550142", "+17815550177", "7815550101", "+17815550199"
"""Dana's is the conversation the hub from before has already, kept by its digits (`BY_HAND`)."""

KEPT = f"""
INSERT INTO text_message (text_id, phone, inbound, body, at_ms, state) VALUES
    ('p1', '{PAT}', TRUE, 'Can I order for pickup?', {T0 + 1000}, 'received'),
    ('p2', '{PAT}', FALSE, 'Yes: what would you like?', {T0 + 5000}, 'delivered'),
    ('p3', '{PAT}', TRUE, 'One General Tso', {T0 + 5000}, 'received'),
    ('p0', '{PAT}', TRUE, 'Hello?', {T0}, 'received'),
    ('l1', '{LEE}', FALSE, 'Your order is ready', {T0 + 9000}, 'sent');
INSERT INTO text_thread (phone, name, read_seq) VALUES ('{PAT}', 'Pat', 0), ('{LEE}', '', 0), ('{GONE}', 'Gone', 0);
"""
"""What the build before wrote: a conversation whose two newest texts share a millisecond and whose last
row is an old text that came late; one with a single text of the POS's own; one whose texts were all taken
out. (The hub from before has a conversation of its own already, with one text: Dana's.)"""


def named(scratch: Scratch) -> dict[str, tuple[str | None, int | None, str | None]]:
    """Each conversation with the text its columns name as its newest, by the text's id, the moment they
    say, and the text they name as the customer's last."""
    found = scratch.run(
        "SELECT t.phone, m.text_id, t.last_at_ms, i.text_id FROM text_thread t "
        "LEFT JOIN text_message m ON m.seq = t.last_seq LEFT JOIN text_message i ON i.seq = t.last_in_seq"
    )
    return {row[0]: (row[1], row[2], row[3]) for row in found}


def without(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The rows as they were before the step: without its columns."""
    return [{key: value for key, value in row.items() if (TABLE, key) not in COLUMNS} for row in rows]


def test_it_is_the_thirteenth_step():
    step = MIGRATIONS[12]
    assert (step.version, step.name) == (13, "newest text of a conversation")
    assert step.change == m013_newest_text_of_a_conversation.SQL


def test_a_hub_at_the_step_before_gains_the_columns_filled_in_and_keeps_every_row(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives: every conversation
    there is names its newest text when the step is through, and nothing else is another."""
    migrations.migrate(hub_before.url, TWELVE)
    hub_before.run(KEPT)
    rows, shape = hub_before.everything(), hub_before.shape()
    threads = hub_before.records(TABLE)
    assert len(threads) == 4 and not COLUMNS & set(shape["columns"]) and not INDEXES & set(shape["indexes"])

    outcome = migrations.migrate(hub_before.url, THIRTEEN)

    assert outcome.applied == (13,) and outcome.version == 13 and outcome.made == frozenset()
    assert hub_before.written()[-1] == (13, "newest text of a conversation")
    # three columns that may be empty, and two indexes
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert {key: (value[0], value[2], value[3]) for key, value in added.items()} == dict.fromkeys(
        COLUMNS, ("bigint", "YES", None)
    )
    assert {name: text for name, text in after["indexes"].items() if name not in shape["indexes"]} == {
        "text_thread_last": "CREATE INDEX text_thread_last ON text_thread USING btree (last_at_ms DESC, last_seq DESC)",
        "text_message_inbound": "CREATE INDEX text_message_inbound ON text_message USING btree (phone, seq) "
        "WHERE inbound",
    }
    same_shape(
        {
            **after,
            "columns": {k: v for k, v in after["columns"].items() if k not in COLUMNS},
            "indexes": {k: v for k, v in after["indexes"].items() if k not in INDEXES},
        },
        shape,
    )
    # every conversation is the one it was, and names its newest text: of two at one millisecond the one
    # written down later, never the row that merely stands last, and none where there is no text
    now = hub_before.records(TABLE)
    assert sorted(without(now), key=repr) == sorted(threads, key=repr)
    assert named(hub_before) == {
        PAT: ("p3", T0 + 5000, "p0"),
        LEE: ("l1", T0 + 9000, None),
        DANA: ("x1", BEFORE_T0, "x1"),
        GONE: (None, None, None),
    }
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table != TABLE}
    assert others == {table: found for table, found in rows.items() if table != TABLE}


def test_run_again_it_is_not_applied_again(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, THIRTEEN)
    hub_before.run(KEPT)
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, THIRTEEN)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, THIRTEEN)
    assert (outcome.applied, outcome.version) == (tuple(range(1, 14)), 13)
    assert COLUMNS <= set(hub_before.shape()["columns"]) and INDEXES <= set(hub_before.shape()["indexes"])
    assert named(hub_before)[DANA][0] == "x1"


def test_a_database_that_has_the_columns_and_no_record_of_the_step_takes_it_again(scratch: Scratch):
    """The suite's tests make room by dropping a store's tables with `schema_migrations`: every step then
    runs again on a database whose other tables are as they were. The step must stand that: it leaves what
    is right alone, row for row, and puts right what is not."""
    migrations.migrate(scratch.url, THIRTEEN)
    scratch.run(KEPT)  # written with no word of the columns: every conversation is behind
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, THIRTEEN)
    assert outcome.applied == tuple(range(1, 14)) and outcome.made == frozenset()
    assert named(scratch) == {PAT: ("p3", T0 + 5000, "p0"), LEE: ("l1", T0 + 9000, None), GONE: (None, None, None)}
    # a third time, on rows that are right: not one of them is written again (`xmin` says who wrote a row)
    written = scratch.run("SELECT phone, xmin::text FROM text_thread ORDER BY phone")
    scratch.run("DROP TABLE schema_migrations")
    migrations.migrate(scratch.url, THIRTEEN)
    assert scratch.run("SELECT phone, xmin::text FROM text_thread ORDER BY phone") == written
    # and one that names a text that is gone is put right too
    scratch.run("DELETE FROM text_message WHERE text_id = 'l1'")
    scratch.run("DROP TABLE schema_migrations")
    migrations.migrate(scratch.url, THIRTEEN)
    assert named(scratch)[LEE] == (None, None, None)


def test_a_new_database_has_the_columns_from_the_start(scratch: Scratch):
    migrations.migrate(scratch.url)
    assert COLUMNS <= set(scratch.shape()["columns"]) and INDEXES <= set(scratch.shape()["indexes"])


def test_what_the_build_before_writes_is_read_right_by_the_hub_that_starts_next(scratch: Scratch):
    """After `hubctl rollback` the build before writes to the database of this one, and knows of no such
    columns. The store that starts next puts every conversation right before it reads one."""
    migrations.migrate(scratch.url, THIRTEEN)
    scratch.run(KEPT)  # INSERTs that name no such column, as the build before makes them
    assert named(scratch)[PAT] == (None, None, None)
    store = PgTextStore(scratch.url)
    try:
        assert named(scratch) == {
            PAT: ("p3", T0 + 5000, "p0"),
            LEE: ("l1", T0 + 9000, None),
            GONE: (None, None, None),
        }
        assert [(t.phone, t.last.text_id if t.last else None, t.unread) for t in store.threads()] == [
            (LEE, "l1", 0),
            (PAT, "p3", 3),
        ]
        assert store.unread() == 1
    finally:
        store.close()


def test_conversations_the_step_has_not_reached_are_read_as_they_were_before_it(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads `text_thread` without the
    columns for a while (here they are taken away under a running store to stand for that). The list, one
    conversation and the count are read by the question of before, and answer the same."""
    store = PgTextStore(scratch.url)
    try:
        store.add(Text("p1", PAT, True, "Can I order for pickup?", T0, RECEIVED), name="Pat")
        store.add(Text("l1", LEE, True, "Are you open?", T0 + 1000, RECEIVED))
        listed, pat, unread = store.threads(), store.thread(PAT), store.unread()
        assert [t.phone for t in listed] == [LEE, PAT] and unread == 2
        scratch.run("ALTER TABLE text_thread DROP COLUMN last_at_ms, DROP COLUMN last_seq, DROP COLUMN last_in_seq")
        assert store.threads() == listed and store.thread(PAT) == pat and store.unread() == unread
        assert store.threads(q="pickup") == [pat]
    finally:
        store.close()


def test_a_database_promoted_before_the_step_came_gets_it_with_the_first_text_written(scratch: Scratch):
    """A standby whose primary never had the step is promoted while its hub runs: the first text that is
    written finds no column to keep the newest in, brings the database up to date, and is written."""
    store = PgTextStore(scratch.url)
    try:
        store.add(Text("p1", PAT, True, "Can I order for pickup?", T0, RECEIVED), name="Pat")
        scratch.run("DROP INDEX text_message_inbound")
        scratch.run("ALTER TABLE text_thread DROP COLUMN last_at_ms, DROP COLUMN last_seq, DROP COLUMN last_in_seq")
        scratch.run("DELETE FROM schema_migrations WHERE version = 13")
        kept = store.add(Text("p2", PAT, True, "One General Tso", T0 + 1000, RECEIVED))
        assert kept is not None and kept.seq > 0
        assert named(scratch) == {PAT: ("p2", T0 + 1000, "p2")}
        # (the step is written again, among the later ones that were never taken away)
        assert (13, "newest text of a conversation") in scratch.written()
        store.drop("p2")
        assert named(scratch) == {PAT: ("p1", T0, "p1")}
    finally:
        store.close()


def test_a_database_that_takes_no_writes_reads_the_list_and_writes_nothing(scratch: Scratch):
    """A standby hub reads what its primary holds, and is refused what would be a write. Starting on it
    changes nothing, also where a conversation is behind (its primary puts that right, and the list is
    wrong on the standby until then, which no screen reads from)."""
    writer = PgTextStore(scratch.url)
    try:
        writer.add(Text("p1", PAT, True, "Can I order for pickup?", T0, RECEIVED), name="Pat")
    finally:
        writer.close()
    before = scratch.everything()
    standby = PgTextStore(scratch.read_only)
    try:
        assert [(t.phone, t.last.text_id if t.last else None) for t in standby.threads()] == [(PAT, "p1")]
        assert standby.unread() == 1
        with pytest.raises(ReadOnlyError):
            standby.add(Text("p2", PAT, True, "One General Tso", T0 + 1000, RECEIVED))
        with pytest.raises(ReadOnlyError):
            standby.drop("p1")
    finally:
        standby.close()
    assert scratch.everything() == before
