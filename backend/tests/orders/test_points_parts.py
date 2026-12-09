"""`pos.orders.points` taken apart (the audit of 2026-12-08, "Files that do several jobs": 1,916 lines that
changed for four reasons).

It was one module that held the limits and the reading of every rule, the setting as the location holds it,
the count of a guest's points and the words a bill says of them. It is a package with a module for each,
and every top-level statement moved whole: no function was reworded, so no check earns differently and no
bill reads differently (the tests of the points say so, unchanged). Seven readers that `held` takes from
`rules` lost their underscore (`read_rule`, `read_rate` and the rest), since a name two modules use is not
private (tests/test_module_map.py). This holds the shape it was given, as
tests/printing/test_layouts_parts.py does for the layouts:

- what `pos.orders.points` offered while it was one file can still be had from it, and is the very thing
  its part has, so nobody who imports from it had to change;
- the parts depend on each other one way round: a part imports only from the parts before it;
- every part loads when it is the first one asked for.

That no part grows back past the size a file may have is tests/test_code_health.py.
"""

from __future__ import annotations

import ast
import importlib
import subprocess
import sys
from pathlib import Path

import pytest

import pos.orders.points as points

HERE = Path(points.__file__).parent

PARTS = ("rules", "held", "tally", "words")
"""The parts, each of which may import from the ones before it and from none after it."""

OFFERED = """
    BACK_DAYS_LEAST BACK_DAYS_MOST BACK_DAYS_USUAL BACK_MOST BILL_DATES BILL_LINE CATERING DATES_AHEAD
    DATES_MOST DATE_NAME_MOST DAYS_LEAST DAYS_MOST FIRST_VISIT_MOST GONE HAND_MOST HAND_REASON_MAX KIND KINDS
    NOTHING OFF ONE OPEN OTHER PER_DOLLAR_MOST REWARDS_MOST REWARDS_SHOWN REWARD_POINTS_MOST SLOW_MOST
    SLOW_NAME_MOST TIMES_MOST WAITS WORTH_MOST YEARLY_BILL_DAYS YEARLY_MOST Points Reward Rule Seen Slow Spend
    Tally ask_words back_due back_reach back_visits_of back_waiting bill_words clock_words date_of date_words
    dates_of days_words first_due first_visit_of money_of names_held points_for rate_text reward_words
    slow_names_kept slow_of spent_on tally times_words yearly_date_of yearly_of
""".split()
"""Every name others took from `pos/orders/points.py` before it was taken apart: its `__all__`, and four
that were imported without being in it (`BILL_LINE`, `clock_words`, `days_words`, `first_due`). Written
down here and not read from the package, so that a name which is dropped there is missed here."""


def part(name: str) -> ast.Module:
    return ast.parse((HERE / f"{name}.py").read_text(encoding="utf-8"))


def siblings(module: ast.Module) -> set[str]:
    """The parts a part imports from: `from .rules import ...` is `rules`."""
    return {
        (node.module or "").split(".")[0]
        for node in ast.walk(module)
        if isinstance(node, ast.ImportFrom) and node.level == 1 and node.module
    }


def test_the_parts_are_these_and_no_others():
    found = sorted(path.stem for path in HERE.glob("*.py") if path.stem != "__init__")
    assert found == sorted(PARTS), "a new part gets its place in PARTS: after everything it imports from"


def test_what_the_one_file_offered_can_still_be_had_from_the_package():
    assert sorted(points.__all__) == sorted(OFFERED)
    homes = [importlib.import_module(f"pos.orders.points.{name}") for name in PARTS]
    for name in OFFERED:
        thing = getattr(points, name)
        assert [home for home in homes if getattr(home, name, None) is thing], f"{name} is no part's {name}"


def test_the_package_itself_defines_nothing():
    """It says what the points are and hands on what its parts have: a function written into `__init__`
    would be a fifth part with no place in the order."""
    made = [
        node
        for node in ast.parse((HERE / "__init__.py").read_text(encoding="utf-8")).body
        if isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef | ast.ClassDef)
    ]
    assert not made


@pytest.mark.parametrize("name", PARTS)
def test_a_part_imports_only_from_the_parts_before_it(name):
    before = set(PARTS[: PARTS.index(name)])
    reached = siblings(part(name))
    assert reached <= before, (
        f"pos/orders/points/{name}.py imports from {sorted(reached - before)}, which come after it or are no "
        f"part. What two parts both need lives in the earlier one."
    )


@pytest.mark.parametrize("name", PARTS)
def test_a_part_does_not_reach_back_through_the_package(name):
    """`from . import x` or `from pos.orders.points import x` inside a part would go through `__init__`,
    which loads every part: a circle waiting for the order of loading to change."""
    for node in ast.walk(part(name)):
        if isinstance(node, ast.ImportFrom):
            assert not (node.level == 1 and not node.module), f"{name}: from . import, line {node.lineno}"
            assert node.module != "pos.orders.points", f"{name}: imports the package, line {node.lineno}"


@pytest.mark.parametrize("name", PARTS)
def test_every_part_loads_when_it_is_asked_for_first(name):
    asked = subprocess.run([sys.executable, "-c", f"import pos.orders.points.{name}"], capture_output=True, text=True)
    assert asked.returncode == 0, asked.stderr[-800:]
