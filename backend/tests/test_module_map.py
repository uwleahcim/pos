"""Which part of the hub may know of which (deep review of 2026-12-06, "a service locator where a module
map should be"; docs/module-map.md).

The rules are the contracts under `[tool.importlinter]` in pyproject.toml, and import-linter reads every
import in `pos` against them. They were true of the code the day they were written, by habit; here a new
import that breaks one fails, and names the chain of modules it goes through.
"""

from __future__ import annotations

import ast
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


def test_the_settings_module_is_the_list_and_the_stores():
    """`pos.settings` checked 29 settings of parts that have nothing to do with each other (the audit of
    2026-12-08, item 9). Each check is with its part now, beside what the setting is to start with, and the
    module is what is left: the table of every setting, and the two stores. A check written back into it,
    or a default spelled out in its table for a part that keeps its own, fails here."""
    tree = ast.parse((BACKEND / "src" / "pos" / "settings.py").read_text(encoding="utf-8"))
    made = {node.name for node in tree.body if isinstance(node, ast.FunctionDef | ast.ClassDef)}
    assert made == {"_merged", "SettingStore", "PgSettingStore", "default_settings"}
    brought = {
        name.name: node.module
        for node in tree.body
        if isinstance(node, ast.ImportFrom)
        for name in node.names
        if name.name.startswith("DEFAULT_")
    }
    (table,) = [
        node.value
        for node in tree.body
        if isinstance(node, ast.AnnAssign) and isinstance(node.target, ast.Name) and node.target.id == "DEFAULTS"
    ]
    assert isinstance(table, ast.Dict)
    kept_by_a_part = {}
    for key, value in zip(table.keys, table.values, strict=True):
        assert isinstance(key, ast.Constant)
        if isinstance(value, ast.Name):
            kept_by_a_part[key.value] = value.id
    # each is the part's own, by the one name: the `bag` setting starts as some part's DEFAULT_BAG
    assert kept_by_a_part == {key: f"DEFAULT_{key.upper()}" for key in kept_by_a_part}
    assert set(kept_by_a_part.values()) == set(brought), "a default is imported and not in the table, or the reverse"
    assert len(kept_by_a_part) >= 28


def test_a_part_that_gets_a_setting_is_kept_from_the_list_of_settings():
    """`pos.settings` imports every part it lists a setting of, so none of them may import it back
    (docs/module-map.md, "Settings sit above what they describe"). The contract names those parts: one that
    gets its first setting is added to it. The database and the order log hold no setting; the stores are
    built on them."""
    tree = ast.parse((BACKEND / "src" / "pos" / "settings.py").read_text(encoding="utf-8"))
    listed = {
        f"pos.{node.module.split('.')[0]}"
        for node in tree.body
        if isinstance(node, ast.ImportFrom) and node.level == 1 and node.module
    }
    (above,) = [c for c in contracts().values() if c["forbidden_modules"] == ["pos.settings"]]
    assert listed - {"pos.sync"} <= set(above["source_modules"])


def test_a_name_two_modules_use_is_not_private():
    """A leading underscore says "this module's own, change it freely". Thirty-three names said so and were
    imported by another module all the same (the audit of 2026-12-08, "Private names imported across
    modules"), so nobody changing one could tell who else it would break. A name another module needs is
    given a name without the underscore, or moved to where both may know of it. The tests are free to reach
    in: a test of a module is about its insides."""
    source = BACKEND / "src" / "pos"
    reached_into = []
    for path in sorted(source.rglob("*.py")):
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            if isinstance(node, ast.ImportFrom):
                private = [name.name for name in node.names if name.name.startswith("_")]
                if private and node.module != "__future__":
                    here = f"{path.relative_to(source)}:{node.lineno}"
                    reached_into.append(f"{here} takes {', '.join(private)} from {'.' * node.level}{node.module or ''}")
    assert not reached_into, "A module imports another's private name:\n" + "\n".join(reached_into)
