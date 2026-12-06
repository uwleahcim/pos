"""`pos.printing.layouts` taken apart (review of 2026-12-06, "very large files": at 3,242 lines it was the
longest file of the hub).

It was one module that held the catalog of fields, the standard layouts, the checking of a saved layout,
the choice of a profile, the placeholders, the renderer and the sample papers. It is a package now with a
module for each of those, and every top-level statement moved whole: no function was reworded, so no paper
prints differently (tests/printing/test_print_layouts.py and its neighbours say so, unchanged). This holds
the shape it was given:

- what `pos.printing.layouts` offered while it was one file can still be had from it, and is the very
  thing its part has, so nobody who imports from it had to change;
- the parts depend on each other one way round: a part imports only from the parts before it, so the
  catalog stays plain data and the renderer never comes to be needed by the cleaning;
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

import pos.printing.layouts as layouts

HERE = Path(layouts.__file__).parent

PARTS = ("catalog", "defaults", "clean", "context", "matching", "render", "samples")
"""The parts, each of which may import from the ones before it and from none after it."""

OFFERED = """
    ALIGNS BOX_STYLES DEFAULT_GRID_GROUPS DOC_TYPES ELEMENT_KINDS FIELD_CATALOG GRAPHIC_SIZES GRID_BORDERS
    GRID_VALIGNS MAX_BOX_ELEMENTS MAX_CELLS_PER_ROW MAX_CELL_ELEMENTS MAX_ELEMENTS MAX_LOGOS MAX_LOGO_B64
    MAX_PROFILES MAX_TEXT_LEN ORDER_TYPES PAPER_WIDTHS PAYMENT_STATES PLACEHOLDERS RESTAURANT_DETAILS RULE_STYLES
    SPLIT_SINCE TEXT_SIZES TICKET_KINDS
    catalog_json clean_element clean_logo_entry clean_print_layouts clean_profile context_of
    default_print_layouts default_profiles interpolate is_standard_profile match_profile place_of
    render_bill_layout render_labels_layout render_pack_layout render_paper_with_profile render_ticket_layout
    sample_for_profile standard_elements standard_field_elements upgraded_layouts
""".split()
"""Every name `pos/printing/layouts.py` had for others on main before it was taken apart (commit 9a18597):
what it defined, and the three words of the script it passed on (`BOX_STYLES`, `GRID_BORDERS`,
`GRID_VALIGNS`). Written down here and not read from the package, so that a name which is dropped there is
missed here."""


def part(name: str) -> ast.Module:
    return ast.parse((HERE / f"{name}.py").read_text(encoding="utf-8"))


def siblings(module: ast.Module) -> set[str]:
    """The parts a part imports from: `from .catalog import ...` is `catalog`."""
    return {
        (node.module or "").split(".")[0]
        for node in ast.walk(module)
        if isinstance(node, ast.ImportFrom) and node.level == 1 and node.module
    }


def test_the_parts_are_these_and_no_others():
    found = sorted(path.stem for path in HERE.glob("*.py") if path.stem != "__init__")
    assert found == sorted(PARTS), "a new part gets its place in PARTS: after everything it imports from"


def test_what_the_one_file_offered_can_still_be_had_from_the_package():
    assert sorted(layouts.__all__) == sorted(OFFERED)
    homes = {name: importlib.import_module(f"pos.printing.layouts.{name}") for name in PARTS}
    script = importlib.import_module("pos.printing.script")
    for name in OFFERED:
        thing = getattr(layouts, name)
        held = [home for home in (*homes.values(), script) if getattr(home, name, None) is thing]
        assert held, f"pos.printing.layouts.{name} is no part's {name}"


@pytest.mark.parametrize("name", PARTS)
def test_a_part_imports_only_from_the_parts_before_it(name):
    before = set(PARTS[: PARTS.index(name)])
    reached = siblings(part(name))
    assert reached <= before, (
        f"pos/printing/layouts/{name}.py imports from {sorted(reached - before)}, which come after it or are no "
        f"part. What two parts both need lives in the earlier one."
    )


@pytest.mark.parametrize("name", PARTS)
def test_a_part_does_not_reach_back_through_the_package(name):
    """`from . import x` or `from pos.printing.layouts import x` inside a part would go through
    `__init__`, which loads every part: a circle waiting for the order of loading to change."""
    for node in ast.walk(part(name)):
        if isinstance(node, ast.ImportFrom):
            assert not (node.level == 1 and not node.module), f"{name}: from . import, line {node.lineno}"
            assert node.module != "pos.printing.layouts", f"{name}: imports the package, line {node.lineno}"


@pytest.mark.parametrize("name", PARTS)
def test_every_part_loads_when_it_is_asked_for_first(name):
    asked = subprocess.run(
        [sys.executable, "-c", f"import pos.printing.layouts.{name}"], capture_output=True, text=True
    )
    assert asked.returncode == 0, asked.stderr[-800:]
