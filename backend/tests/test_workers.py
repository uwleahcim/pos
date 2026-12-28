"""The tests run side by side, each process with a database of its own (tests/workers.py)."""

from __future__ import annotations

import os

import pytest

from . import workers

BASE = os.environ.get(workers.URL)


def test_a_worker_s_database_is_beside_the_one_that_was_named():
    assert workers.its_own("postgresql://pos:pos@localhost:5432/pos", "gw3") == (
        "postgresql://pos:pos@localhost:5432/pos_gw3"
    )
    with_more = "postgresql://pos@/pos?host=/run/postgresql&sslmode=disable"
    assert workers.its_own(with_more, "gw0") == "postgresql://pos@/pos_gw0?host=/run/postgresql&sslmode=disable"


@pytest.mark.parametrize("worker", ["", "master", 'gw1"; DROP DATABASE pos; --'])
def test_a_process_that_is_no_worker_keeps_the_database_it_was_given(monkeypatch, worker):
    monkeypatch.setenv("PYTEST_XDIST_WORKER", worker)
    monkeypatch.setenv(workers.URL, "postgresql://nobody@127.0.0.1:1/pos")  # (nothing answers there)
    workers.set_apart()
    assert os.environ[workers.URL] == "postgresql://nobody@127.0.0.1:1/pos"


def test_without_a_database_a_worker_has_nothing_to_make(monkeypatch):
    monkeypatch.setenv("PYTEST_XDIST_WORKER", "gw1")
    monkeypatch.delenv(workers.URL, raising=False)
    workers.set_apart()
    assert workers.URL not in os.environ


@pytest.mark.skipif(not BASE, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_worker_starts_with_an_empty_database_and_its_tests_are_told_of_it(monkeypatch):
    import psycopg

    assert BASE is not None
    worker = "gw977"  # nobody else's: this test makes it twice, and takes it away
    its_own = workers.its_own(BASE, worker)
    monkeypatch.setenv("PYTEST_XDIST_WORKER", worker)
    monkeypatch.setenv(workers.URL, BASE)
    monkeypatch.setenv(workers.STANDBY, "postgresql://pos@standby/pos")
    try:
        workers.set_apart()
        assert os.environ[workers.URL] == its_own
        assert os.environ[workers.STANDBY] == "postgresql://pos@standby/pos_gw977"
        with psycopg.connect(its_own) as conn:
            conn.execute("CREATE TABLE left_behind (id int)")
        monkeypatch.setenv(workers.URL, BASE)
        monkeypatch.setenv(workers.STANDBY, "postgresql://pos@standby/pos")
        workers.set_apart()  # the next run: what the last one left is gone
        with psycopg.connect(its_own) as conn:
            assert conn.execute("SELECT to_regclass('left_behind')").fetchone() == (None,)
    finally:
        with psycopg.connect(BASE, autocommit=True) as conn:
            conn.execute(f'DROP DATABASE IF EXISTS "{its_own.rpartition("/")[2]}" WITH (FORCE)')
