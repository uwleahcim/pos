"""Which part of the hub may know of which (deep review of 2026-12-06, "a service locator where a module
map should be"; docs/module-map.md).

The rules are the contracts under `[tool.importlinter]` in pyproject.toml, and import-linter reads every
import in `pos` against them. They were true of the code the day they were written, by habit; here a new
import that breaks one fails, and names the chain of modules it goes through.
"""

from __future__ import annotations

import subprocess
import sys
import tomllib
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]


def contracts() -> dict[str, dict]:
    held = tomllib.loads((BACKEND / "pyproject.toml").read_text())["tool"]["importlinter"]["contracts"]
    return {contract["name"]: contract for contract in held}


def test_no_import_breaks_the_module_map():
    ran = subprocess.run(
        [sys.executable, "-c", "import sys; from importlinter.cli import lint_imports_command as go; sys.exit(go())"],
        cwd=BACKEND,
        capture_output=True,
        text=True,
    )
    assert ran.returncode == 0, (
        "An import breaks the module map (backend/pyproject.toml, [tool.importlinter]):\n"
        + ran.stdout[ran.stdout.find("Broken contracts") :]
        + ran.stderr
        + "\nMove what is needed to the part both may know of, or hand it in where the hub is put together "
        "(pos/api/app.py). A contract is changed only when the map is meant to change (docs/module-map.md)."
    )


def test_a_new_part_of_the_hub_is_kept_out_of_the_routes_too():
    """The contract that keeps `pos.api` to itself names every other part: a new one is added to it."""
    parts = {
        f"pos.{path.stem}"
        for path in (BACKEND / "src" / "pos").iterdir()
        if path.name not in ("__init__.py", "__pycache__") and (path.is_dir() or path.suffix == ".py")
    }
    (kept_out,) = [c for c in contracts().values() if c["forbidden_modules"] == ["pos.api"]]
    assert set(kept_out["source_modules"]) == parts - {"pos.api", "pos.serve"}
