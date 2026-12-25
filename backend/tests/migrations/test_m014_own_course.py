"""Migration 14 (`category.course` and `item.course`: the course a category's dishes, or one dish, are served
in) on the databases it meets: a hub's at the step before, with its menu in it; one from before the migrations
(every step in one start); and one that has the columns already and no record of the step, which is what the
suite's own tests leave when they make room (docs/migrations.md, "Tests"). And the menu's store on a database
the step has not reached (a standby whose primary has not been updated yet), and under the build before.
What a course is for is in tests/menu/test_own_course.py."""

from __future__ import annotations

from dataclasses import replace

from pos import migrations
from pos.menu.service import load_definitions
from pos.menu.store import MenuStore
from pos.migrations import MIGRATIONS, m014_own_course

from .conftest import Scratch, needs_database
from .test_baseline import hub_before, same_shape  # noqa: F401  (hub_before is a fixture)

pytestmark = needs_database

THIRTEEN = MIGRATIONS[:13]
"""The steps before this one: the hub as the update before left it."""

FOURTEEN = MIGRATIONS[:14]
"""The steps up to this one: what this file is about, whatever comes after it."""

COLUMNS = {("category", "course"), ("item", "course")}
TABLES = ("category", "item")


def without(rows: list[dict]) -> list[dict]:
    """The rows as they were before the step: without its column."""
    return [{key: value for key, value in row.items() if key != "course"} for row in rows]


def with_courses(store: MenuStore) -> MenuStore:
    """The restaurant's example menu in the store, its appetizers served first and the wings with the
    entrees: a category that names a course, and a dish that names its own."""
    defs = load_definitions("restaurant")
    defs.categories["sides"] = replace(defs.categories["sides"], course="1")
    defs.items["WINGS"] = replace(defs.items["WINGS"], course="2")
    store.save(defs, actor="import")
    return store


def courses(scratch: Scratch) -> dict[str, list[tuple[str, str]]]:
    """Every category and every dish that names a course, by table."""
    return {
        table: [(row[0], row[1]) for row in scratch.run(f"SELECT code, course FROM {table} WHERE course IS NOT NULL")]
        for table in TABLES
    }


def test_it_is_the_fourteenth_step():
    step = MIGRATIONS[13]
    assert (step.version, step.name, step.change) == (14, "own course", m014_own_course.SQL)


def test_a_hub_at_the_step_before_gains_the_two_columns_and_keeps_every_row(hub_before: Scratch):  # noqa: F811
    """What `hubctl update` does to a restaurant's database on the day this arrives."""
    migrations.migrate(hub_before.url, THIRTEEN)
    rows, shape = hub_before.everything(), hub_before.shape()
    held = {table: hub_before.records(table) for table in TABLES}
    assert len(held["category"]) >= 5 and len(held["item"]) >= 5  # the test has something to lose
    assert not COLUMNS & set(shape["columns"])

    outcome = migrations.migrate(hub_before.url, FOURTEEN)

    assert outcome.applied == (14,) and outcome.version == 14 and outcome.made == frozenset()
    assert hub_before.written()[-1] == (14, "own course")
    # two columns of text, which may be empty and have no value of their own to start from
    after = hub_before.shape()
    added = {key: value for key, value in after["columns"].items() if key not in shape["columns"]}
    assert {key: (value[0], value[2], value[3]) for key, value in added.items()} == {
        column: ("text", "YES", None) for column in COLUMNS
    }
    same_shape({**after, "columns": {k: v for k, v in after["columns"].items() if k not in COLUMNS}}, shape)
    # every category and every dish is the one it was, and names no course: no row was rewritten
    for table in TABLES:
        now = hub_before.records(table)
        assert without(now) == held[table] and {row["course"] for row in now} == {None}
    # and no row of any other table moved
    others = {table: found for table, found in hub_before.everything().items() if table not in TABLES}
    assert others == {table: found for table, found in rows.items() if table not in TABLES}


def test_run_again_it_is_not_applied_again_and_a_course_stays(hub_before: Scratch):  # noqa: F811
    migrations.migrate(hub_before.url, FOURTEEN)
    hub_before.run("UPDATE category SET course = '1' WHERE code = (SELECT min(code) FROM category)")
    hub_before.run("UPDATE item SET course = 'drinks' WHERE code = (SELECT min(code) FROM item)")
    rows, shape = hub_before.everything(), hub_before.shape()
    outcome = migrations.migrate(hub_before.url, FOURTEEN)
    assert outcome.applied == () and outcome.current
    assert (hub_before.everything(), hub_before.shape()) == (rows, shape)


def test_a_hub_from_before_the_migrations_goes_through_every_step_in_one_start(hub_before: Scratch):  # noqa: F811
    outcome = migrations.migrate(hub_before.url, FOURTEEN)
    assert (outcome.applied, outcome.version) == (tuple(range(1, 15)), 14)
    assert COLUMNS <= set(hub_before.shape()["columns"])
    assert courses(hub_before) == {"category": [], "item": []}


def test_a_database_that_has_the_columns_and_no_record_of_the_step_takes_it_and_keeps_the_courses(scratch: Scratch):
    """The suite's tests make room by dropping a store's tables with `schema_migrations`: every step then
    runs again on a database whose other tables are as they were. The step must stand that, and must leave
    every course alone."""
    store = with_courses(MenuStore(scratch.url))
    store.close()
    kept = courses(scratch)
    assert kept == {"category": [("sides", "1")], "item": [("WINGS", "2")]}
    held = {table: scratch.records(table) for table in TABLES}
    scratch.run("DROP TABLE schema_migrations")
    outcome = migrations.migrate(scratch.url, FOURTEEN)
    assert outcome.applied == tuple(range(1, 15)) and outcome.made == frozenset()
    assert {table: scratch.records(table) for table in TABLES} == held and courses(scratch) == kept


def test_a_new_database_has_the_columns_from_the_start(scratch: Scratch):
    migrations.migrate(scratch.url)
    assert COLUMNS <= set(scratch.shape()["columns"])


def test_the_store_keeps_a_course_and_reads_it_back(scratch: Scratch):
    store = with_courses(MenuStore(scratch.url))
    try:
        read = store.load()
        assert (read.categories["sides"].course, read.items["WINGS"].course) == ("1", "2")
        assert [c.code for c in read.categories.values() if c.course] == ["sides"]
        assert [i.code for i in read.items.values() if i.course] == ["WINGS"]
        # a save of the menu as it was read changes no row: a course is no change by itself
        again = store.save(read, actor="Mike (s3)")
        assert (again.inserted, again.updated, again.deleted) == (0, 0, 0)
        # and one taken back is written as none
        read.items["WINGS"] = replace(read.items["WINGS"], course=None)
        taken = store.save(read, actor="Mike (s3)")
        assert (taken.inserted, taken.updated, taken.deleted) == (0, 1, 0)
        assert store.load().items["WINGS"].course is None
    finally:
        store.close()
    assert courses(scratch) == {"category": [("sides", "1")], "item": []}


def test_a_menu_the_step_has_not_reached_is_read_with_no_course_anywhere(scratch: Scratch):
    """A standby follows its primary's tables: updated first, its hub reads the menu without the two columns
    for a moment (here they are taken away under a running store to stand for that moment). The menu is
    read as it is, and no category and no dish names a course."""
    store = with_courses(MenuStore(scratch.url))
    try:
        scratch.run("ALTER TABLE category DROP COLUMN course")
        scratch.run("ALTER TABLE item DROP COLUMN course")
        read = store.load()
        assert len(read.items) > 10
        assert {c.course for c in read.categories.values()} == {None}
        assert {i.course for i in read.items.values()} == {None}
        # the step arrives: what is set from then on is kept
        scratch.run(m014_own_course.SQL)
        read.categories["sides"] = replace(read.categories["sides"], course="1")
        store.save(read, actor="Mike (s3)")
        assert store.load().categories["sides"].course == "1"
    finally:
        store.close()


def test_what_the_build_before_saves_names_no_course_and_takes_none_away(scratch: Scratch):
    """After `hubctl rollback` the build before writes to the database of this one, and knows of no such
    column: a row it writes names every column but this one. The courses that are there stay."""
    store = with_courses(MenuStore(scratch.url))
    store.close()
    # a dish renamed and a category moved in the list, each written as the build before writes a row
    scratch.run("""UPDATE item SET names = '{"en": "Hot wings"}', sort = 7 WHERE code = 'WINGS'""")
    scratch.run("UPDATE category SET sort = 9 WHERE code = 'sides'")
    assert courses(scratch) == {"category": [("sides", "1")], "item": [("WINGS", "2")]}
    store = MenuStore(scratch.url)
    try:
        read = store.load()
        assert (read.items["WINGS"].names["en"], read.items["WINGS"].course) == ("Hot wings", "2")
        assert (read.categories["sides"].sort, read.categories["sides"].course) == (9, "1")
    finally:
        store.close()
