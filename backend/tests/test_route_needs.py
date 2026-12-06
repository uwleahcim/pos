"""What each module of routes reads of the hub is written at its top (deep review of 2026-12-06, "a service
locator where a module map should be").

`create_app` hangs everything the hub has on `app.state` (the stores, the menu, the printers: about eighty
things), and a module of routes reached into it wherever it liked: `app.state.store` here, `app.state.feed`
there. That is why a test can hand a fake in, and it is also why nothing said what a module depends on; a
new route could quietly come to need anything.

A module that has been done declares a `Needs`: a `typing.Protocol` with a line for each thing it reads,
and one line in its `add_...(app)`, `hub: Needs = app.state`. Its routes read `hub.store`, never
`app.state`. `hub` is `app.state` itself, seen through the list, so a test that swaps `app.state.tokens`
for its own is still heard, and nothing about how the hub is built or tested changes. What several modules
ask of the hub together is a `Protocol` of its own that their `Needs` builds on (`pos.api.auth.Signing`:
the tokens and the staff, for whoever asks who is at the screen).

This holds a done module to its list (it reads nothing it does not declare, declares nothing it does not
read, and a hub has all of it), and holds the modules still to do in a list that only gets shorter.
"""

from __future__ import annotations

import ast
import importlib
from pathlib import Path
from typing import Any

import pytest

import pos.api
from pos.api.app import create_app
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

API = Path(pos.api.__file__).parent

TO_DO = """
    addresses bills contests customers day delivery faces floor guest_display guests history identity keys
    kitchen menu menu_admin online ops orders phones prep print_layouts printing prints reservations restaurant
    runs sales screens settings shipday staff system texts timeclock today waitlist waste
""".split()
"""The modules of `pos.api` that still read `app.state` as they like. A module leaves this list when it gets
its `Needs`; none joins it: a new module declares what it reads from its first day."""

ASSEMBLY = "app"
"""`pos/api/app.py` puts the hub together: it is what writes `app.state`."""


def tree(name: str) -> ast.Module:
    return ast.parse((API / f"{name}.py").read_text(encoding="utf-8"))


def state_reads(module: ast.Module) -> list[ast.Attribute]:
    """Every `app.state` in a module."""
    return [
        node
        for node in ast.walk(module)
        if isinstance(node, ast.Attribute)
        and node.attr == "state"
        and isinstance(node.value, ast.Name)
        and node.value.id == "app"
    ]


def bindings(module: ast.Module) -> list[ast.AnnAssign]:
    """Every `hub: Needs = app.state`."""
    return [
        node
        for node in ast.walk(module)
        if isinstance(node, ast.AnnAssign)
        and isinstance(node.target, ast.Name)
        and node.target.id == "hub"
        and isinstance(node.annotation, ast.Name)
        and node.annotation.id == "Needs"
        and node.value in state_reads(module)
    ]


def read_of_hub(module: ast.Module) -> set[str]:
    """The names a module reads off `hub`: `hub.store` is `store`."""
    return {
        node.attr
        for node in ast.walk(module)
        if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name) and node.value.id == "hub"
    }


def declared(needs: type) -> dict[str, Any]:
    """Every line of a `Needs`, with those of the lists it builds on."""
    lines: dict[str, Any] = {}
    for klass in reversed(needs.__mro__):
        lines.update(getattr(klass, "__annotations__", {}))
    return lines


def modules() -> list[str]:
    return sorted(path.stem for path in API.glob("*.py") if path.stem not in ("__init__", ASSEMBLY))


DONE = [name for name in modules() if hasattr(importlib.import_module(f"pos.api.{name}"), "Needs")]


def test_the_modules_still_to_do_are_these_and_no_others():
    reaching = [name for name in modules() if state_reads(tree(name)) and name not in DONE]
    assert reaching == sorted(TO_DO), (
        "A module of pos.api reads app.state with no list of what it needs, or one that got its list is still "
        f"named in TO_DO: {sorted(set(reaching) ^ set(TO_DO))}. A new module declares a Needs (pos/api/notes.py "
        "shows how); a module that was done is taken out of TO_DO."
    )
    assert DONE, "no module declares what it needs?"


@pytest.mark.parametrize("name", DONE)
def test_a_done_module_reads_the_hub_only_through_its_list(name):
    module = tree(name)
    (binding,) = bindings(module)
    assert state_reads(module) == [binding.value], f"pos/api/{name}.py reads app.state past its `hub`"


@pytest.mark.parametrize("name", DONE)
def test_a_done_module_reads_what_it_declares_and_declares_what_it_reads(name):
    needs = importlib.import_module(f"pos.api.{name}").Needs
    assert getattr(needs, "_is_protocol", False), f"pos.api.{name}.Needs is a typing.Protocol"
    read, lines = read_of_hub(tree(name)), declared(needs)
    assert read <= set(lines), f"pos/api/{name}.py reads {sorted(read - set(lines))} of the hub and does not say so"
    own = set(needs.__annotations__)
    assert own <= read, f"pos.api.{name}.Needs lists {sorted(own - read)}, which its routes never read"


@pytest.mark.parametrize("name", DONE)
def test_a_hub_has_everything_a_done_module_needs(name):
    """A line in a `Needs` that `create_app` hangs nothing under would fail at the first call, on a tablet."""
    app = create_app(OpStore(), settings=SettingStore())
    needs = importlib.import_module(f"pos.api.{name}").Needs
    missing = [line for line in declared(needs) if not hasattr(app.state, line)]
    assert not missing, f"pos.api.{name}.Needs: the hub has no {missing}"
