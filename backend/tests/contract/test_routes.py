"""Every call the hub answers, held in one list (audit of 2026-11-29, workstream 7, item 3).

`routes.txt` has a line for each call: its method and path, the status it answers with when all is well, the
function that answers it, and a mark of what the call takes and gives as the hub's own description of itself
says it (`/openapi.json`: the parameters with their limits, the body with its models written out, the
answers). The screens, `hubctl` and the push door are built against exactly these calls, and they are
installed apart from the hub, so a call that goes missing, answers under another path, or quietly takes
another body is found here and not on a tablet during service.

The list was written from the hub as it stood before `pos/api/app.py` was taken apart into one module of
routes for each part of the restaurant, and the hub that was put together again had to give the same list,
line for line. It holds every later change to that too: moving a handler to another module changes nothing
here, and a call that is new, gone, renamed or shaped differently changes a line. When that is meant:

    POS_ROUTES_WRITE=1 pytest tests/contract/test_routes.py

writes the list again; read the difference before it is committed (a changed line of a call the app makes is
a change the app has to follow). The words of a call (its docstring, a field's description) are no part of
the mark: they can be reworded freely.
"""

from __future__ import annotations

import difflib
import hashlib
import json
import os
import re
from pathlib import Path
from typing import Any

from fastapi import FastAPI
from fastapi.routing import APIRoute
from starlette.routing import Match, Route

from pos.api.app import create_app
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

ROUTES = Path(__file__).with_name("routes.txt")

HEAD = """\
# Every call the hub answers: method, path, the status when all is well, the function that answers, and a
# mark of what the call takes and gives (from /openapi.json, without its words). Written by
#   POS_ROUTES_WRITE=1 pytest tests/contract/test_routes.py
# and held by that test: a line changes only when a call is new, gone, renamed or shaped differently.
"""

WORDS = frozenset({"description", "summary"})
"""What OpenAPI says of a call in words, for a person: left out of the mark."""

NAMED = frozenset({"properties", "patternProperties", "$defs"})
"""Where a schema lists other schemas under names of the model's own choosing."""


def hub() -> FastAPI:
    """A hub as the tests build one: in memory, with nothing of the machine's own in it."""
    return create_app(OpStore(), settings=SettingStore())


def written_out(node: Any, schemas: dict[str, Any], inside: tuple[str, ...] = ()) -> Any:
    """`node` of the OpenAPI document with every model it names written out in its place and its words left
    out, so that the mark of a call changes when a model it takes or gives does. A model that holds itself
    is named, not written out again."""
    if isinstance(node, dict):
        ref = node.get("$ref")
        if isinstance(ref, str) and ref.startswith("#/components/schemas/"):
            name = ref.rsplit("/", 1)[1]
            if name in inside:
                return {"$again": name}
            return {"$model": name, **written_out(schemas[name], schemas, (*inside, name))}
        out: dict[str, Any] = {}
        for key, value in node.items():
            if key in NAMED and isinstance(value, dict):
                # the fields of a model by name: a field may well be called "description"
                out[key] = {name: written_out(field, schemas, inside) for name, field in value.items()}
            elif key not in WORDS:
                out[key] = written_out(value, schemas, inside)
        return out
    if isinstance(node, list):
        return [written_out(value, schemas, inside) for value in node]
    return node


def mark(operation: Any, schemas: dict[str, Any]) -> str:
    whole = json.dumps(written_out(operation, schemas), sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(whole.encode("ascii")).hexdigest()[:12]


def lines(app: FastAPI) -> list[str]:
    """The list as `app` stands: a line for each method of each route, by path and then by method."""
    document = app.openapi()
    schemas = document.get("components", {}).get("schemas", {})
    rows: list[tuple[str, str, str]] = []
    for route in app.routes:
        assert isinstance(route, Route), f"{route!r}: the list holds plain routes; say here how to write this one"
        for method in sorted(route.methods or ()):
            if not isinstance(route, APIRoute):  # the framework's own pages (/docs, /openapi.json)
                rest = f"-  {route.name}  -"
            elif not route.include_in_schema:  # a call the hub answers and does not describe (Twilio's way in)
                assert method.lower() not in document["paths"].get(route.path, {}), f"{method} {route.path}"
                rest = f"{route.status_code or 200}  {route.name}  undescribed"
            else:
                described = document["paths"].get(route.path, {}).get(method.lower())
                assert described is not None, f"{method} {route.path} is not in /openapi.json"
                rest = f"{route.status_code or 200}  {route.name}  {mark(described, schemas)}"
            rows.append((route.path, method, f"{method:<6} {route.path}  {rest}"))
    return [row for _, _, row in sorted(rows)]


def test_the_hub_answers_the_calls_the_list_names():
    now = lines(hub())
    if os.environ.get("POS_ROUTES_WRITE"):
        ROUTES.write_text(HEAD + "\n".join(now) + "\n", encoding="utf-8")
    assert ROUTES.exists(), "no routes.txt: POS_ROUTES_WRITE=1 pytest tests/contract/test_routes.py writes it"
    held = [row for row in ROUTES.read_text(encoding="utf-8").splitlines() if row and not row.startswith("#")]
    changed = [row for row in difflib.unified_diff(held, now, "routes.txt", "the hub", lineterm="", n=0)]
    assert held == now, (
        "The hub does not answer the calls routes.txt names (- is in the list, + is what the hub does now):\n"
        + "\n".join(changed)
        + "\nIf that is meant: POS_ROUTES_WRITE=1 pytest tests/contract/test_routes.py, and read the difference. "
        "A changed line of a call the app makes is a change the app has to follow."
    )


def test_no_call_is_named_twice():
    """Two routes for one method and path: the second would never answer."""
    app = hub()
    seen: dict[tuple[str, str], str] = {}
    for route in app.routes:
        if not isinstance(route, Route):
            continue
        for method in route.methods or ():
            assert (method, route.path) not in seen, (
                f"{method} {route.path}: {seen[(method, route.path)]}, {route.name}"
            )
            seen[(method, route.path)] = route.name


def test_every_call_is_answered_by_its_own_route():
    """The hub asks its routes in the order they were added and takes the first that fits, so `/orders/ahead`
    has to stand before `/orders/{order_id}`, which would take "ahead" for an id. Routes that are put
    together from several modules stand in the order the modules are put in: each call is tried here, with
    a plain word for every `{part}` of its path, and has to come out at its own route."""
    app = hub()
    for route in app.routes:
        if not isinstance(route, Route):
            continue
        path = re.sub(r"\{[^}]*\}", "x", route.path)
        for method in sorted(route.methods or ()):
            scope = {"type": "http", "path": path, "root_path": "", "method": method}
            first = next(other for other in app.routes if other.matches(scope)[0] is Match.FULL)
            assert first is route, (
                f"{method} {path} is answered by {getattr(first, 'name', first)} ({getattr(first, 'path', '')}), "
                f"which stands before {route.name} ({route.path})"
            )


def test_the_list_says_what_it_is_for():
    """The mark of a call moves with what the call takes, and not with its words."""
    schemas = {"In": {"type": "object", "properties": {"a": {"type": "string", "description": "words"}}}}
    call = {
        "summary": "S",
        "requestBody": {"content": {"application/json": {"schema": {"$ref": "#/components/schemas/In"}}}},
    }
    reworded = {"In": {"type": "object", "properties": {"a": {"type": "string", "description": "other words"}}}}
    assert mark(call, schemas) == mark({**call, "summary": "T", "description": "new"}, reworded)
    widened = {"In": {"type": "object", "properties": {"a": {"type": "integer"}}}}
    assert mark(call, schemas) != mark(call, widened), "a model that changed changes the mark of the call that takes it"
    looped = {"Node": {"type": "object", "properties": {"next": {"$ref": "#/components/schemas/Node"}}}}
    assert mark({"schema": {"$ref": "#/components/schemas/Node"}}, looped)  # a model that holds itself ends
    named = {"In": {"type": "object", "properties": {"description": {"type": "string"}}}}
    other = {"In": {"type": "object", "properties": {"summary": {"type": "string"}}}}
    assert mark(call, named) != mark(call, other), "a field that is called description is a field"
