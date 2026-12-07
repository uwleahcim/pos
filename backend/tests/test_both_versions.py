"""Every store the hub has a PostgreSQL version of is held to the same behaviour in memory and in PostgreSQL.

A store that is written twice is two programs, and only a test that runs on both says they do the same
(tests/both.py, docs/both-stores.md). There was a list here of the stores whose tests still ran on the one
in memory alone. It began at 18 names and got shorter with each batch moved; it has none now, and is gone.
A new store is tested on both from its first day."""

from __future__ import annotations

import ast
from pathlib import Path

from . import both

TESTS = Path(__file__).parent
SRC = TESTS.parent / "src" / "pos"

OWN_WAY = {
    "PgInbox": "online/test_inbox.py",
    "PgOpStore": "test_orders_index.py",
}
"""Held to both by a fixture of their own, from before there was tests/both.py: the file, which runs its
tests on `params=["memory", "postgres"]`."""


def postgres_stores() -> set[str]:
    """Every store the hub has a PostgreSQL version of: the classes named `Pg…`."""
    found: set[str] = set()
    for path in SRC.rglob("*.py"):
        for node in ast.walk(ast.parse(path.read_text())):
            if isinstance(node, ast.ClassDef) and node.name.startswith("Pg"):
                found.add(node.name)
    return found


class Module:
    """One test module that works through tests/both.py, as it is written."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.name = str(path.relative_to(TESTS))
        self.tree = ast.parse(path.read_text())
        self.both = self._imported()
        self.through = [node for node in ast.walk(self.tree) if self._is(node, "store")]

    def _imported(self) -> str | None:
        """What the module calls tests/both.py: `both`, or the name it imports it as where `both` is taken
        (`from .. import both as on_both`). None for a module that does not import it."""
        for node in self.tree.body:
            if isinstance(node, ast.ImportFrom) and node.module is None and node.level >= 1:
                for alias in node.names:
                    if alias.name == "both":
                        return alias.asname or alias.name
        return None

    def _is(self, node: ast.AST, name: str) -> bool:
        """Whether the call is `both.<name>(...)`."""
        func = node.func if isinstance(node, ast.Call) else None
        return (
            self.both is not None
            and isinstance(func, ast.Attribute)
            and func.attr == name
            and isinstance(func.value, ast.Name)
            and func.value.id == self.both
        )

    def versions(self) -> ast.Call | None:
        """`kept_in = both.versions(...)` at the top of the module: the call."""
        for node in self.tree.body:
            if isinstance(node, ast.Assign) and self._is(node.value, "versions"):
                if [getattr(target, "id", None) for target in node.targets] == [both.FIXTURE]:
                    assert isinstance(node.value, ast.Call)
                    return node.value
        return None

    def hubs(self) -> set[str]:
        """The classes of `hubs={...}`: the stores a hub of these tests makes itself, both versions of each."""
        call = self.versions()
        said = [] if call is None else [word.value for word in call.keywords if word.arg == "hubs"]
        names = {node.id for value in said for node in ast.walk(value) if isinstance(node, ast.Name)}
        return {name for name in names if name[:1].isupper()}

    def stores(self) -> set[str]:
        """The classes the module's tests run on both versions of: what its `both.store(...)` calls make,
        and what its hubs make themselves."""
        called = {
            made.func.id
            for call in self.through
            for made in ast.walk(call)
            if isinstance(made, ast.Call) and isinstance(made.func, ast.Name) and made.func.id[:1].isupper()
        }
        named = {arg.id for call in self.through for arg in call.args if isinstance(arg, ast.Name)}
        return called | {name for name in named if name[:1].isupper()} | self.hubs()

    def made_around(self) -> list[str]:
        """Where a store of the module is made without `both.store`, outside a test that is about one version
        only: `test name: Class`."""
        mine = self.stores()
        inside = {id(node) for call in self.through for node in ast.walk(call)}
        found = []
        for func in ast.walk(self.tree):
            if not isinstance(func, ast.FunctionDef | ast.AsyncFunctionDef):
                continue
            if any(self._is(mark, "only") for mark in func.decorator_list):
                continue
            for node in ast.walk(func):
                if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id in mine:
                    if id(node) not in inside:
                        found.append(f"{func.name}: {node.func.id}")
        return found


def modules() -> list[Module]:
    found = [Module(path) for path in sorted(TESTS.rglob("test_*.py")) if path != Path(__file__)]
    return [module for module in found if module.through or module.versions() is not None]


def on_both() -> set[str]:
    """The PostgreSQL stores some module's tests run on, beside the one in memory."""
    return {name for module in modules() for name in module.stores() if name.startswith("Pg")}


def test_every_store_is_tested_on_both_versions():
    everything, held = postgres_stores(), on_both()
    assert len(everything) >= 29, "the hub's stores are no longer found: classes named `Pg…` under src/pos"
    assert held <= everything, f"not stores of the hub: {sorted(held - everything)}"

    gone = sorted(set(OWN_WAY) - everything)
    assert not gone, f"no longer stores of the hub, so take them off OWN_WAY: {gone}"
    new = sorted(everything - held - set(OWN_WAY))
    assert not new, (
        f"{new}: a store with a PostgreSQL version has its tests run on both versions (tests/both.py, "
        "docs/both-stores.md). There is no list of stores still to do to put it on."
    )


def test_the_stores_with_a_way_of_their_own_still_run_on_both():
    for name, where in OWN_WAY.items():
        text = (TESTS / where).read_text()
        assert name in text and '@pytest.fixture(params=["memory", "postgres"])' in text, (name, where)


def test_a_module_of_both_versions_makes_its_store_through_both():
    """A store made by its class in such a module is one version whatever the test's turn says: the test
    would run twice on memory and say it ran on PostgreSQL. A test that is about one version says so
    (`@both.only`) and makes what it likes. The stores a hub makes itself need no making: the module names
    them (`hubs=`)."""
    found = modules()
    assert len(found) >= 35
    for module in found:
        assert module.versions() is not None, f"{module.name} makes a store through both.store but has no kept_in"
        assert module.stores(), f"{module.name} says kept_in = both.versions(...) and names no store"
        assert not module.made_around(), f"{module.name}: made without both.store in {module.made_around()}"


def test_the_helper_refuses_outside_a_test_of_both_versions():
    """This module's tests are about neither version. A helper that says other modules borrow it makes the
    store in memory for them (`lent=True`), and such a helper's own module is held to `kept_in` above."""
    import pytest

    with pytest.raises(AssertionError, match="kept_in = both.versions"):
        both.store(dict, dict)
    assert both.store(dict, lambda dsn: [dsn], lent=True) == {}
