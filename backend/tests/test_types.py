"""The backend's types are checked, a part at a time (docs/types.md; the audit of 2026-12-08, item 8).

Nothing read the annotations until now: 266 places where what the code says of a value and what it does
with it differ, and nothing to stop the 267th. mypy reads the whole of `src/pos` here, as `.venv/bin/mypy`
does from `backend/` (`[tool.mypy]` in pyproject.toml), and each part of the hub is held to what it had when
it was last counted:

- a part that is not named in `KNOWN` has no error, and stays so: the order log and its amounts (`pos.sync`,
  `pos.money`) were made clean first, and most of the modules at the root never had one;
- a part that is named may have as many as its number and no more, so a new error anywhere fails here;
- and its number may only fall: where a part has fewer than is written down, the test fails until the
  number is lowered, so that what was mended cannot come back unseen.

A part is a folder of `src/pos`, or a module at its root.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]

KNOWN = {
    "menu": 81,
    "orders": 67,
    "printing": 57,
    "api": 15,
    "shipday": 13,
    "identity": 5,
    "check_guests.py": 3,
    "phones": 3,
    "customers_before.py": 2,
    "db.py": 2,
    "floor": 2,
    "push": 2,
    "addresses.py": 1,
    "guest_display.py": 1,
    "keys.py": 1,
    "maps.py": 1,
    "notes.py": 1,
    "online": 1,
}
"""How many errors each part of `src/pos` had when it was last counted (2026-12-09: 258 in all). A number
here only ever goes down, and a part that reaches none is taken out: it is then held to none."""

AN_ERROR = re.compile(r"^src/pos/(?P<part>[^/:]+)[^:]*:\d+(?::\d+)?: error: ")


@pytest.fixture(scope="module")
def found() -> dict[str, list[str]]:
    """Every error mypy finds in `src/pos`, by the part it is in."""
    ran = subprocess.run(
        [sys.executable, "-m", "mypy", "--no-error-summary", "--no-color-output"],
        cwd=BACKEND,
        capture_output=True,
        text=True,
        timeout=900,
    )
    assert ran.returncode in (0, 1), (
        "mypy did not run (it comes with the tests' packages: install from requirements-dev.lock again)\n"
        f"{ran.stdout[-2000:]}\n{ran.stderr[-2000:]}"
    )
    by_part: dict[str, list[str]] = {}
    for line in ran.stdout.splitlines():
        error = AN_ERROR.match(line)
        if error is not None:
            by_part.setdefault(error["part"], []).append(line)
    return by_part


def test_no_part_has_more_type_errors_than_it_had(found: dict[str, list[str]]):
    worse = {part: lines for part, lines in found.items() if len(lines) > KNOWN.get(part, 0)}
    said = []
    for part, lines in sorted(worse.items()):
        had = KNOWN.get(part, 0)
        said.append(f"pos/{part}: {len(lines)} where it had {had}")
        # a part that had none: every line is new; one that had some: mypy cannot say which are, so all of them
        said.extend(f"  {line}" for line in lines)
    assert not worse, (
        "What a value is said to be and what is done with it differ in a new place (`.venv/bin/mypy` from "
        "backend/ shows the same). Mend it; do not raise the number in tests/test_types.py.\n" + "\n".join(said)
    )


def test_a_part_that_was_mended_is_held_to_what_it_has_now(found: dict[str, list[str]]):
    better = {part: (len(found.get(part, ())), had) for part, had in KNOWN.items() if len(found.get(part, ())) < had}
    assert not better, "Lower these in KNOWN (tests/test_types.py), and take out a part that has none: " + ", ".join(
        f"{part} has {has}, not {had}" for part, (has, had) in sorted(better.items())
    )


def test_the_order_log_and_its_amounts_have_no_error(found: dict[str, list[str]]):
    """The first parts made clean (`pos.sync`, `pos.money`): what everything else is built on. They are in
    no list, so the first test holds them already; this one says it by name, and fails if somebody puts
    them into `KNOWN`."""
    assert not {"sync", "money.py"} & set(KNOWN)
    assert found.get("sync", []) == [] and found.get("money.py", []) == []
    assert (BACKEND / "src/pos/sync").is_dir() and (BACKEND / "src/pos/money.py").is_file()
