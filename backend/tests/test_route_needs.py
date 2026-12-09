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

A helper that is handed the hub whole (`powers_of(hub)`, `plan_of(hub)`) reads it where nobody looking at the
module sees it. So a helper says what it reads the same way, in a `Protocol` of its own beside it
(`pos.api.auth.Allowing`, `pos.floor.plan.Drawing`), and a module that hands its hub over builds its `Needs`
on that list; the type checker then holds the module to it (tests/test_types.py: a hub handed over without
what the helper reads is one error more in `pos.api`). Fourteen helpers took the hub as `Any` until the
audit of 2026-12-08 (item 16); twelve modules handed it to them, and the lists of seven did not have what
was read there.

This holds a done module to its list (it reads nothing it does not declare, declares nothing it does not
read, reads by name only what a hub can be without, hands its hub to nothing that does not say what it
reads, and a hub has all of it), and holds the modules still to do in a list that only gets shorter.
"""

from __future__ import annotations

import ast
import importlib
import inspect
from pathlib import Path
from typing import Any

import pytest

import pos.api
import pos.api.screens
import pos.floor.plan
from pos.api.app import create_app
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

API = Path(pos.api.__file__).parent

TO_DO: list[str] = []
"""The modules of `pos.api` that still read `app.state` as they like: none since 2026-12-06, and none joins
it. A new module declares what it reads from its first day."""

ASSEMBLY = "app"
"""`pos/api/app.py` puts the hub together: it is what writes `app.state`."""

PLAN = Path(pos.floor.plan.__file__)
"""`plan_of` is handed the hub too, from outside `pos.api`: the floor plan as it stands."""

BY_NAME = {"screens": {"tls"}, "menu_admin": {"tokens"}}
"""What a module reads of its hub by name (`getattr(hub, "tls", None)`), which is how to read what a hub can
be without. `tls` is the one such thing: only `pos.serve` hangs it on a hub, where the hub answers https.
`pos.api.menu_admin` asks for the tokens that way once, to hang its own where a hub has none.

Five more names were read so until the audit's last leftovers (2026-12-09): the tags and the faces
(`staff`), the hub's name for the restaurant and whether it has one (`print_layouts`, `restaurant`,
`shipday`), and the settings (`today`, `sales`). Every hub has those, so reading them by name only kept
them out of their module's list, which looks for `hub.name`. They are lines of the lists now."""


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


def read_by_name(module: ast.Module) -> set[str]:
    """The names a module reads off `hub` by name: `getattr(hub, "tls", None)` is `tls`."""
    return {
        str(node.args[1].value)
        for node in ast.walk(module)
        if isinstance(node, ast.Call)
        and isinstance(node.func, ast.Name)
        and node.func.id == "getattr"
        and len(node.args) > 1
        and isinstance(node.args[0], ast.Name)
        and node.args[0].id == "hub"
        and isinstance(node.args[1], ast.Constant)
    }


def handed_on(module: ast.Module) -> list[tuple[ast.Call, int | str]]:
    """Every call a module hands its `hub` to whole, with where in the call it stands: which place, or under
    which name. `getattr(hub, "tls", None)` is not one: it reads one thing, by name (`BY_NAME`)."""
    found: list[tuple[ast.Call, int | str]] = []
    for node in ast.walk(module):
        if not isinstance(node, ast.Call) or (isinstance(node.func, ast.Name) and node.func.id == "getattr"):
            continue
        places: list[tuple[int | str, ast.expr]] = [*enumerate(node.args)]
        places += [(keyword.arg or "**", keyword.value) for keyword in node.keywords]
        found += [(node, at) for at, value in places if isinstance(value, ast.Name) and value.id == "hub"]
    return found


def asked_of(helper: Any, at: int | str) -> Any:
    """What a helper says it takes in the place the hub was handed to it: the class it names, or None for
    one that names none, `Any`, or something that is not there to look up."""
    lines = inspect.signature(helper).parameters
    line = lines.get(at) if isinstance(at, str) else next(iter(list(lines.values())[at : at + 1]), None)
    said = line.annotation if line is not None else None
    return vars(inspect.getmodule(helper)).get(said) if isinstance(said, str) else said


def lists_beside_helpers(module: ast.Module) -> list[ast.ClassDef]:
    """Every `Protocol` of a module that has lines of its own, its `Needs` apart: what its helpers ask of the
    hub (`Signing`, `Allowing`)."""
    return [
        kind
        for kind in module.body
        if isinstance(kind, ast.ClassDef)
        and kind.name != "Needs"
        and any(isinstance(base, ast.Name) and base.id == "Protocol" for base in kind.bases)
        and any(isinstance(line, ast.AnnAssign) for line in kind.body)
    ]


def read_through(module: ast.Module, kind: str) -> set[str]:
    """What the functions of a module that ask for `kind` read of it: `state.tokens`, and what is read by
    name (`getattr(state, "settings", None)`). A function asks for it in a parameter, or in a name it gives
    the hub where it has no parameter to take it in (`state: Gating = scope["app"].state`)."""
    read: set[str] = set()
    for helper in ast.walk(module):
        if not isinstance(helper, ast.FunctionDef | ast.AsyncFunctionDef):
            continue
        asked = (*helper.args.posonlyargs, *helper.args.args, *helper.args.kwonlyargs)
        took = {line.arg for line in asked if isinstance(line.annotation, ast.Name) and line.annotation.id == kind}
        took |= {
            node.target.id
            for node in ast.walk(helper)
            if isinstance(node, ast.AnnAssign)
            and isinstance(node.target, ast.Name)
            and isinstance(node.annotation, ast.Name)
            and node.annotation.id == kind
        }
        for node in ast.walk(helper):
            if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name) and node.value.id in took:
                read.add(node.attr)
            elif (
                isinstance(node, ast.Call)
                and isinstance(node.func, ast.Name)
                and node.func.id == "getattr"
                and len(node.args) > 1
                and isinstance(node.args[0], ast.Name)
                and node.args[0].id in took
                and isinstance(node.args[1], ast.Constant)
            ):
                read.add(str(node.args[1].value))
    return read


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
    bound = [binding.value for binding in bindings(module)]
    assert bound, f"pos/api/{name}.py has a Needs and no `hub: Needs = app.state`"
    assert state_reads(module) == bound, f"pos/api/{name}.py reads app.state past its `hub`"


@pytest.mark.parametrize("name", DONE)
def test_a_done_module_reads_what_it_declares_and_declares_what_it_reads(name):
    needs = importlib.import_module(f"pos.api.{name}").Needs
    assert getattr(needs, "_is_protocol", False), f"pos.api.{name}.Needs is a typing.Protocol"
    read, lines = read_of_hub(tree(name)), declared(needs)
    assert read <= set(lines), f"pos/api/{name}.py reads {sorted(read - set(lines))} of the hub and does not say so"
    own = set(needs.__annotations__)
    assert own <= read, f"pos.api.{name}.Needs lists {sorted(own - read)}, which its routes never read"


@pytest.mark.parametrize("name", DONE)
def test_a_done_module_reads_by_name_only_what_a_hub_can_be_without(name):
    """`getattr(hub, "settings", None)` reads the settings where the test above does not see it, so the
    module's list need not say so. What every hub has is read plainly, `hub.settings`, and is a line of the
    list; only what is in `BY_NAME` is asked for by name."""
    by_name = read_by_name(tree(name))
    assert by_name == BY_NAME.get(name, set()), (
        f"pos/api/{name}.py reads {sorted(by_name - BY_NAME.get(name, set()))} of its hub by name. Read it as "
        "`hub.name` and give it a line in the module's Needs, unless a hub can be without it (BY_NAME)."
    )


@pytest.mark.parametrize("name", DONE)
def test_a_done_module_hands_its_hub_only_to_what_says_what_it_reads(name):
    home = importlib.import_module(f"pos.api.{name}")
    unsaid = []
    for call, at in handed_on(tree(name)):
        helper = getattr(home, call.func.id, None) if isinstance(call.func, ast.Name) else None
        if helper is None or not getattr(asked_of(helper, at), "_is_protocol", False):
            unsaid.append(f"{ast.unparse(call.func)} (line {call.lineno})")
    assert not unsaid, (
        f"pos/api/{name}.py hands its hub to {unsaid}, which does not say what it reads of it. Whatever takes "
        "the hub names a typing.Protocol with a line for each thing it reads (pos.api.auth.Allowing shows how), "
        "and the module's Needs builds on it."
    )


def test_a_list_beside_a_helper_has_no_line_the_helper_does_not_read():
    """Held as a module's own list is: a line no helper reads would have every module that builds on the
    list say it needs what it does not."""
    idle = []
    for path in (*sorted(API.glob("*.py")), PLAN):
        module = ast.parse(path.read_text(encoding="utf-8"))
        for kind in lists_beside_helpers(module):
            own = {line.target.id for line in kind.body if isinstance(line, ast.AnnAssign)}
            idle += [f"{path.name}: {kind.name}.{line}" for line in sorted(own - read_through(module, kind.name))]
    assert not idle, f"a list beside a helper has a line that nothing asking for the list reads: {idle}"


def test_the_gate_before_every_route_says_what_it_reads_of_the_hub():
    """`ScreenGate` meets every call before any route does, with no `app` in sight: it finds the hub in the
    call (`scope["app"].state`) and read three things of it as they came. It gives the hub a name that says
    what it reads (`pos.api.screens.Gating`), so the type checker holds the gate to it as it holds a route,
    and the test above holds the list to what the gate reads."""
    module = tree("screens")
    found = [
        node
        for node in ast.walk(module)
        if isinstance(node, ast.Attribute) and node.attr == "state" and isinstance(node.value, ast.Subscript)
    ]
    named = [
        node.value
        for node in ast.walk(module)
        if isinstance(node, ast.AnnAssign) and isinstance(node.annotation, ast.Name) and node.annotation.id == "Gating"
    ]
    assert found and found == named, "pos/api/screens.py reads the hub out of a call without saying what it reads"
    gating = pos.api.screens.Gating
    assert getattr(gating, "_is_protocol", False)
    assert set(gating.__annotations__) == read_through(module, "Gating") - BY_NAME["screens"]


@pytest.mark.parametrize("name", DONE)
def test_a_hub_has_everything_a_done_module_needs(name):
    """A line in a `Needs` that `create_app` hangs nothing under would fail at the first call, on a tablet."""
    app = create_app(OpStore(), settings=SettingStore())
    needs = importlib.import_module(f"pos.api.{name}").Needs
    missing = [line for line in declared(needs) if not hasattr(app.state, line)]
    assert not missing, f"pos.api.{name}.Needs: the hub has no {missing}"
