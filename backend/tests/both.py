"""One test, both versions of a store.

Most of what the hub keeps is kept by a store that is written twice: once in memory, for a laptop and for
the tests, and once in PostgreSQL, for every hub that serves a restaurant. Nothing but a test holds the two
to the same behaviour, and a test that runs on the one in memory says nothing of the one the restaurant is
on. A test module that works through this file runs each of its tests on both.

The module says which tables its store keeps in PostgreSQL, under this name:

    kept_in = both.versions("waitlist_party")

and makes its store through `both.store`, the two versions side by side:

    Waitlist(both.store(WaitStore, PgWaitStore), now_ms=wall)

Each of its tests is then run twice, `[memory]` and `[postgres]`. On PostgreSQL the tables are empty when the
test begins, and the stores it made are closed when it ends. A test of what only one version has (what is
still there after a restart) says which with `@both.only("postgres")`, and is run once.

A module where only some tests are about the store says `both.versions(..., every=False)`: the tests that
ask for `kept_in` are run on both, and the others once, as they were.

A hub makes most of its stores itself, and many tests build their hub through helpers that hand it none.
A module of such tests names what the hub makes them with (`pos.api.app.default_…`) and the two versions:

    kept_in = both.versions("guest_tag", hubs={"default_guest_tags": (GuestTags, PgGuestTags)})

Every hub a test of the module builds then keeps its tags in the version the test is about, as if the test
had handed it `both.store(GuestTags, PgGuestTags)`. Nothing changes for a hub built outside such a test.

Two stores made in one test are two restaurants in memory and one in PostgreSQL. A test that goes on to
another restaurant says `both.another_hub()` first.

Without POS_TEST_DATABASE_URL the PostgreSQL half is skipped, as every test that needs the database is. CI
sets it (.github/workflows/ci.yml).

Which stores are held this way, and which are still to come, is the list in tests/test_both_versions.py."""

from __future__ import annotations

import os
from collections.abc import Callable, Iterator, Mapping
from typing import Any

import pytest

DSN = os.environ.get("POS_TEST_DATABASE_URL")

MEMORY, POSTGRES = "memory", "postgres"
KINDS = (MEMORY, POSTGRES)
FIXTURE = "kept_in"
"""The name a module gives what `versions` returns: pytest finds a fixture by the name it is kept under."""
ONLY = "kept_only_in"

_running: str | None = None  # which version the test that is running now is about
_tables: tuple[str, ...] = ()  # the tables its PostgreSQL store keeps
_made: list[Any] = []  # the PostgreSQL stores it made, to close when it ends


def store[S](memory: Callable[[], S], postgres: Callable[[str], S]) -> S:
    """The store of the test that is running: `memory()` or `postgres(DSN)`, as the test's turn says. Each
    call makes one. On PostgreSQL two of them are two holds on the same tables, as two programs have."""
    if _running is None:
        raise AssertionError(f"no test of both versions is running: the module needs `{FIXTURE} = both.versions(...)`")
    if _running == MEMORY:
        return memory()
    assert DSN is not None
    made = postgres(DSN)
    _made.append(made)
    return made


def another_hub() -> None:
    """From here on the test is at another restaurant, which has kept nothing yet. A store made in memory is
    new anyway; in PostgreSQL the tables are emptied, since every store of a test is a hold on the same ones.
    The stores made before are closed: they were the first restaurant's."""
    if _running is None:
        raise AssertionError("no test of both versions is running")
    if _running == POSTGRES:
        while _made:
            _made.pop().close()
        empty(_tables)


def only(kind: str) -> pytest.MarkDecorator:
    """Marks a test of what only one version has: it is run on that one alone."""
    assert kind in KINDS, kind
    return getattr(pytest.mark, ONLY)(kind)


def empty(tables: tuple[str, ...]) -> None:
    """Leaves the tables with nothing in them. One that is not there (a test before this one dropped it, or
    the database is new) is made by the first store the test makes: the list of migrations that are done is
    dropped, so every one is looked at again."""
    import psycopg
    from psycopg import errors

    assert DSN is not None
    named = ", ".join(tables)
    with psycopg.connect(DSN, autocommit=True) as conn:
        try:
            conn.execute(f"TRUNCATE {named}")
        except errors.UndefinedTable:
            conn.execute(f"DROP TABLE IF EXISTS {named}, schema_migrations")


Pair = tuple[Callable[[], Any], Callable[[str], Any]]
"""The two versions of a store: what makes the one in memory, and what makes the one at a database."""


def versions(*tables: str, every: bool = True, hubs: Mapping[str, Pair] | None = None) -> Any:
    """What a test module keeps as `kept_in`: every test in it is run on both versions of the store, or with
    `every=False` each test that asks for `kept_in`. What such a test is given is the version it is running
    on.

    `hubs`: the stores a hub of these tests makes itself, each by the name of what `pos.api.app` makes it
    with. While a test runs, that name makes the version the test is about."""
    assert tables, "say which tables the PostgreSQL store keeps"

    @pytest.fixture(autouse=every)
    def kept_in(request: pytest.FixtureRequest, monkeypatch: pytest.MonkeyPatch) -> Iterator[str]:
        global _running, _tables
        kind: str = request.param
        if kind == POSTGRES:
            if not DSN:
                pytest.skip("set POS_TEST_DATABASE_URL to run against PostgreSQL")
            empty(tables)
        for name, (memory, postgres) in (hubs or {}).items():
            from pos.api import app as hub

            assert name.startswith("default_") and callable(getattr(hub, name)), name
            monkeypatch.setattr(hub, name, lambda memory=memory, postgres=postgres: store(memory, postgres))
        _running, _tables = kind, tables
        try:
            yield kind
        finally:
            _running, _tables = None, ()
            while _made:
                _made.pop().close()

    return kept_in


def generate(metafunc: pytest.Metafunc) -> None:
    """Called for every test as it is collected (tests/conftest.py): one of a module of both versions is
    made into one test for each version, or for the one it says it is only about."""
    if FIXTURE not in metafunc.fixturenames:
        return
    one = metafunc.definition.get_closest_marker(ONLY)
    metafunc.parametrize(FIXTURE, one.args if one else KINDS, indirect=True)
