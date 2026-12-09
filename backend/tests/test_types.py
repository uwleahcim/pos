"""The backend's types are checked (docs/types.md; the audit of 2026-12-08, item 8).

Nothing read the annotations until December 2026: 266 places where what the code says of a value and what
it does with it differ, and nothing to stop the 267th. mypy reads the whole of `src/pos` here, as
`.venv/bin/mypy` does from `backend/` (`[tool.mypy]` in pyproject.toml).

The parts of the hub were mended one at a time, each held meanwhile to the number of errors it had when it
was last counted (`KNOWN`), which could only fall. The last part reached none on 2026-12-09, so the list is
empty and the first test says the whole of it: no part has a type error, and a new one anywhere fails here.
The list stays, empty. A part put back into it would be let off what every part is held to.

Since the same day the rules are mypy's strict ones (`strict = true`): every function says its types, a
call is to a function that does, nothing that could be anything is given back as something, and no
container is left bare. 165 places did not, in 33 files, and were mended in one change. The last tests hold
that the strict rules stay on for every part.

A part is a folder of `src/pos`, or a module at its root.
"""

from __future__ import annotations

import re
import subprocess
import sys
import tomllib
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]

KNOWN: dict[str, int] = {}
"""How many errors a part of `src/pos` may still have: none of them any, since 2026-12-09 (258 in eighteen
parts when the check began, the day before). Nothing is to be put in here again."""

NO_TYPES = {"openpyxl.*", "onnxruntime.*"}
"""The libraries that ship no types. What they give is read as anything, and that is all they are let off."""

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
        "backend/ shows the same). Mend it; do not put the part into KNOWN in tests/test_types.py.\n" + "\n".join(said)
    )


def test_a_part_that_was_mended_is_held_to_what_it_has_now(found: dict[str, list[str]]):
    better = {part: (len(found.get(part, ())), had) for part, had in KNOWN.items() if len(found.get(part, ())) < had}
    assert not better, "Lower these in KNOWN (tests/test_types.py), and take out a part that has none: " + ", ".join(
        f"{part} has {has}, not {had}" for part, (has, had) in sorted(better.items())
    )


def test_no_part_of_the_hub_is_let_off_a_type_error():
    """Every part was mended by 2026-12-09, so the list of what a part may still have is empty. This fails
    where somebody puts a part back into it in place of mending what mypy found."""
    assert KNOWN == {}, "A part is let off type errors again: " + ", ".join(sorted(KNOWN))


def test_the_order_log_and_its_amounts_have_no_error(found: dict[str, list[str]]):
    """The first parts made clean (`pos.sync`, `pos.money`): what everything else is built on. They are in
    no list, so the first test holds them already; this one says it by name, and fails if somebody puts
    them into `KNOWN`."""
    assert not {"sync", "money.py"} & set(KNOWN)
    assert found.get("sync", []) == [] and found.get("money.py", []) == []
    assert (BACKEND / "src/pos/sync").is_dir() and (BACKEND / "src/pos/money.py").is_file()


def _settings() -> dict:
    """mypy's settings as pyproject.toml has them."""
    return tomllib.loads((BACKEND / "pyproject.toml").read_text())["tool"]["mypy"]


def test_the_hub_is_read_by_the_strict_rules():
    """`strict = true` for the whole of `src/pos`, and none of what it asks is turned off again: a rule set
    to false beside it would let every part off that rule."""
    settings = _settings()
    assert settings.get("strict") is True
    assert settings["files"] == ["src/pos"]
    eased = sorted(name for name, value in settings.items() if value is False)
    assert eased == [], f"Rules turned off for the whole hub: {eased}"


def test_no_part_is_let_off_a_strict_rule():
    """The only thing set for some modules alone is that two libraries without types are read as anything.
    A part of the hub named there would be read by fewer rules than the rest."""
    for override in _settings().get("overrides", []):
        modules = override["module"] if isinstance(override["module"], list) else [override["module"]]
        assert set(modules) <= NO_TYPES, f"Set for some modules alone: {modules}"
        assert {name for name in override if name != "module"} == {"ignore_missing_imports"}, override


def test_a_function_that_says_no_types_is_found(tmp_path: Path):
    """What the strict rules add, seen once on a file made for it: a function with no annotations, and a
    call to it, are both errors. The ordinary rules pass the same file."""
    (tmp_path / "said.py").write_text("def twice(n):\n    return n * 2\n\n\ndef four() -> int:\n    return twice(2)\n")

    def run(*more: str) -> str:
        ran = subprocess.run(
            [sys.executable, "-m", "mypy", "--no-error-summary", "--no-color-output", *more, "said.py"],
            cwd=tmp_path,
            capture_output=True,
            text=True,
            timeout=300,
        )
        return ran.stdout

    strict = run("--config-file", str(BACKEND / "pyproject.toml"))
    assert "[no-untyped-def]" in strict and "[no-untyped-call]" in strict and "[no-any-return]" in strict
    assert run("--config-file", "") == ""
