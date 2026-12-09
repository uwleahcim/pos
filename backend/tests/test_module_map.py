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


def parts(*, modules_only: bool = False) -> set[str]:
    """Every part of the hub: each package and each module that stands at the root of `pos`."""
    return {
        f"pos.{path.stem}"
        for path in (BACKEND / "src" / "pos").iterdir()
        if path.name not in ("__init__.py", "__pycache__")
        and (path.suffix == ".py" or (path.is_dir() and not modules_only))
    }


def test_a_new_part_of_the_hub_is_kept_out_of_the_routes_too():
    """The contract that keeps `pos.api` to itself names every other part: a new one is added to it."""
    (kept_out,) = [c for c in contracts().values() if c.get("forbidden_modules") == ["pos.api"]]
    assert set(kept_out["source_modules"]) == parts() - {"pos.api", "pos.serve"}


GROUPS = {
    "what everything stands on": ("What everything stands on knows of nothing built on it", None),
    "places": (
        "Places know of no guest, text, book of the house, printer, person or call",
        "Places: the roads over the list of addresses over a map service",
    ),
    "guests": (
        "Guests know of no order, text, book of the house, printer, person or call",
        "Guests: the list from before and the list of numbers over the customers over what is typed of one",
    ),
    "texting": (
        "Texting knows of no order, guest, place, book of the house, printer, person or call",
        "Texting: Twilio over the texts and their wording over what a text carries",
    ),
    "the books of the house": (
        "The books of the house know of no order, guest, place, text, printer, person or call",
        "Each book of the house stands by itself",
    ),
    "the guest display": (
        "The guest display knows the bill and the order log, and no guest, place, text, person or call",
        None,
    ),
}
"""The groups the modules at the root are of (docs/module-map.md, "The modules at the root"), each with the
contract that says what it may not know of and, where it has one, the contract that says how its own modules
stand to each other. A module is of a group by being named in the first; the second must then place it."""
TOGETHER = {"pos.keys", "pos.serve", "pos.settings", "pos.tls"}
"""What puts the hub together. The keys know every service a key is for, the settings every part that has
one, and the server starts the routes: a rule of what such a module may not know would be a list of
exceptions. `pos.settings` has its own (below)."""


def of_group(name: str) -> set[str]:
    return set(contracts()[GROUPS[name][0]]["source_modules"])


def test_every_module_at_the_root_is_of_one_group():
    """Thirty modules stood beside the packages with no rule about each other (the audit of 2026-12-08, "What
    the module map does not cover"). Each is of a group now, and the group has its rules. A new module at the
    root is put in one: it is named in that group's contract, and so held to what the group may know of."""
    grouped: dict[str, str] = {}
    for group in GROUPS:
        for module in of_group(group):
            assert module not in grouped, f"{module} is of two groups: {grouped[module]} and {group}"
            grouped[module] = group
    assert not TOGETHER & set(grouped)
    at_the_root = parts(modules_only=True)
    assert at_the_root - set(grouped) - TOGETHER == set(), "a module at the root is of no group"
    # and nothing is named that is not there; the migrations are the one package among them
    assert (set(grouped) | TOGETHER) - at_the_root == {"pos.migrations"}


def test_a_module_of_a_group_is_placed_within_it():
    """A group whose modules know of each other says in which order (`layers`), and the books of the house
    say that none knows another (`independence`). A module added to a group is given its place there too."""
    for group, (_, within) in GROUPS.items():
        if within is None:
            continue
        contract = contracts()[within]
        if contract["type"] == "layers":
            placed = {module.strip() for layer in contract["layers"] for module in layer.split("|")}
        else:
            placed = set(contract["modules"])
        assert placed == of_group(group), f"{group}: its modules, and the ones placed in {within!r}"


def test_a_new_part_of_the_hub_is_kept_from_what_everything_stands_on_too():
    """The database, the clock, the words and the rest of what everything stands on may know of none of the
    parts built on them, and the contract names every one: a new part is added to it, or stands under it."""
    below = contracts()[GROUPS["what everything stands on"][0]]
    assert set(below["forbidden_modules"]) == parts() - set(below["source_modules"])


BUILT_ON = {
    "pos.floor": {"pos.sync", "pos.timeclock"},
    "pos.identity": {"pos.sync", "pos.keys"},
    "pos.online": {"pos.sync", "pos.menu", "pos.tax", "pos.maps", "pos.reservations", "pos.waitlist"},
    "pos.phones": {"pos.sync"},
    "pos.push": {"pos.sync", "pos.phones"},
    "pos.shipday": {"pos.sync", "pos.maps"},
}
"""The six packages that were named in other parts' rules and had none of their own (docs/module-map.md, "A
rule for each package"), each with the parts it is built on, beside what everything stands on. Whatever is
not here it may not import."""


def kept_from(package: str) -> set[str]:
    """Every part the contracts of this package's own keep it from: one that names it alone as the source."""
    own = [c for c in contracts().values() if c["type"] == "forbidden" and c["source_modules"] == [package]]
    return {part for contract in own for part in contract["forbidden_modules"]}


def test_a_package_is_kept_from_every_part_it_is_not_built_on():
    """Each of the six says what it may not import by naming every part of the hub but the ones it is built
    on, so a new part is put in each one's contract, or here among what that package is built on."""
    below = of_group("what everything stands on")
    for package, built_on in BUILT_ON.items():
        assert kept_from(package) == parts() - below - built_on - {package}, package


def test_every_package_has_a_rule_of_what_it_may_not_know():
    """Six packages had no rule of their own until 2026-12-09. None is without one now, and a new package
    gets one: a contract that names it as a source and says what it may not import. Being kept out of the
    routes and from the list of settings does not count, since every part is. The routes are the one package
    with none: they are where the hub is put together. The migrations stand under everything."""
    everyones = (["pos.api"], ["pos.settings"])
    ruled = {
        source
        for contract in contracts().values()
        if contract["type"] == "forbidden" and contract["forbidden_modules"] not in everyones
        for source in contract["source_modules"]
    }
    packages = parts() - parts(modules_only=True)
    assert packages - ruled == {"pos.api"}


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
    (above,) = [c for c in contracts().values() if c.get("forbidden_modules") == ["pos.settings"]]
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
