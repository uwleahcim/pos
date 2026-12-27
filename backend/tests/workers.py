"""A database for each process the tests run in.

`pytest -n auto` runs the tests in as many processes as the machine has processors (pytest-xdist, whose workers
are called `gw0`, `gw1`, and so on). The tests of what the hub writes down name their tables' schema after
themselves, and two of them at once in one database would each find the other's. So every worker makes a database
beside the one `POS_TEST_DATABASE_URL` names, with its own name at the end (`pos_gw0`), and its tests are told of
that one. One process alone, as `pytest` runs them, has the database it was given.

It is done as the tests' package is read, which is before any test is: a test module looks at the environment as
it is read, too.
"""

from __future__ import annotations

import os
import re
from urllib.parse import urlsplit, urlunsplit

URL = "POS_TEST_DATABASE_URL"
STANDBY = "POS_TEST_STANDBY_URL"
"""A streaming standby has every database of its primary, by the same name."""


def its_own(url: str, worker: str) -> str:
    """The same server, and the database this worker's tests have to themselves."""
    parts = urlsplit(url)
    return urlunsplit(parts._replace(path=f"{parts.path}_{worker}"))


def set_apart() -> None:
    """Makes the database of this worker, empty, and says so in its environment. Nothing without a database, and
    nothing in a process that is no worker."""
    worker, url = os.environ.get("PYTEST_XDIST_WORKER", ""), os.environ.get(URL)
    if not url or not re.fullmatch(r"gw\d+", worker):
        return
    import psycopg

    name = urlsplit(its_own(url, worker)).path.lstrip("/")
    with psycopg.connect(url, autocommit=True) as conn:
        conn.execute(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)')
        conn.execute(f'CREATE DATABASE "{name}"')
    os.environ[URL] = its_own(url, worker)
    if standby := os.environ.get(STANDBY):
        os.environ[STANDBY] = its_own(standby, worker)
