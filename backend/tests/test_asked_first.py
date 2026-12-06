"""Who is calling is asked before anything else of the call is looked at, and every list in every body has a most
(docs/security.md, "How much the hub takes").

A call whose body holds a list (the printers, a floor plan's tables, a menu's rows) was checked thing by thing
before the hub asked who was calling, and what was wrong was answered with a line for each thing: 300 KB sent to
`PUT /settings/printers` with nobody signed in was answered with 9.5 MB. Now every route that wants a manager, a
power's holder or a sign-in depends on it (`pos.api.auth`: `a_manager`, `holder`, `holder_of`, `somebody`), and
what a route depends on comes before its body is checked. And every list and every dict a body carries has a
most, so a signed-in call with too many things is answered with one line, not one for each."""

from __future__ import annotations

import importlib
import inspect
import pathlib
import pkgutil
import re
import types
import typing
from typing import Any

from fastapi.testclient import TestClient
from pydantic import BaseModel
from pydantic.fields import FieldInfo

import pos.api
from pos.api.app import create_app
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from .conftest import office

ASKS = ("manager_from(", "holder_from(", "holder_of_any(")
"""What a route used to call in its own body to ask who is calling: now what it depends on."""
DEPENDS = {"a_manager", "of_power", "of_powers", "somebody"}
"""The dependencies' names as `pos.api.auth` makes them (`holder` and `holder_of` make `of_power`, `of_powers`)."""


def hub() -> TestClient:
    return TestClient(create_app(OpStore(), settings=SettingStore()))


def test_no_route_asks_who_is_calling_in_its_own_body():
    """A route that asks for itself asks after its body was checked: it depends on the asking instead."""
    folder = pathlib.Path(pos.api.__file__).parent
    asking = sorted(
        f"{path.name}: {ask}"
        for path in folder.glob("*.py")
        if path.name != "auth.py"
        for ask in ASKS
        if ask in path.read_text()
    )
    assert asking == [], "depend on pos.api.auth.a_manager, holder(...) or holder_of(...) instead"


def test_every_route_that_wants_somebody_turns_a_stranger_away_before_reading_the_body():
    """A body of nonsense, sent with no token: 401, never 422, on every route that depends on who is calling."""
    c = hub()
    checked = 0
    for route in c.app.routes:
        dependant = getattr(route, "dependant", None)
        if dependant is None or not ({d.call.__name__ for d in dependant.dependencies} & DEPENDS):
            continue
        for method in sorted(route.methods & {"POST", "PUT", "DELETE"}):
            path = re.sub(r"\{[^}]+\}", "x", route.path)
            answer = c.request(method, path, json={"nonsense": [{"n": i} for i in range(50)]})
            assert answer.status_code == 401, (method, path, answer.status_code, answer.text[:200])
            checked += 1
    assert checked >= 70, checked


def test_a_call_with_no_session_is_turned_away_before_its_body_is_looked_at():
    c = hub()
    bad = [{"nonsense": i} for i in range(5000)]  # each lacks `address`: a line of error for each, if looked at
    answer = c.put("/settings/printers", json={"printers": bad})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (401, "sign_in")
    assert len(answer.content) < 300
    # signed in, the list is too long, and that is the whole answer: one line, not five thousand
    answer = c.put("/settings/printers", json={"printers": bad}, headers=office(c))
    assert answer.status_code == 422, answer.text[:200]
    assert [problem["type"] for problem in answer.json()["detail"]] == ["too_long"]
    assert len(answer.content) < 1000


def test_a_route_that_wants_somebody_signed_in_asks_first_too():
    c = hub()
    # the floor's turn is a host's word, taken from the sign-in: with none, 401 before the body is read
    answer = c.post("/floor/turn", json={"nonsense": list(range(1000))})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (401, "signed_out")


# --- every list in every body has a most ---------------------------------------------------------------------


def _most(metadata: list[Any]) -> bool:
    """Whether a `max_length` is among the metadata (pydantic's `MaxLen`, or a `Field(max_length=...)`)."""
    for item in metadata:
        if getattr(item, "max_length", None) is not None:
            return True
        if isinstance(item, FieldInfo) and _most(item.metadata):
            return True
    return False


def unbounded(annotation: Any, metadata: list[Any], where: str = "") -> list[str]:
    """Every list, set or dict in the annotation that has no most, named by where it is."""
    origin, args = typing.get_origin(annotation), typing.get_args(annotation)
    if origin is typing.Annotated:
        inner, *meta = args
        return unbounded(inner, [*meta, *metadata], where)
    if origin in (list, set, frozenset, dict) or annotation in (list, set, frozenset, dict):
        found = [] if _most(metadata) else [where or "."]
        for n, arg in enumerate(args):
            found += unbounded(arg, [], f"{where}[{n}]")
        return found
    if origin is types.UnionType or origin is typing.Union:
        return [name for arg in args for name in unbounded(arg, metadata, where)]
    return []  # a model of its own has fields of its own, checked as such


def test_every_list_and_dict_in_every_body_has_a_most():
    missing = []
    for info in pkgutil.iter_modules(pos.api.__path__):
        module = importlib.import_module(f"pos.api.{info.name}")
        for name, cls in inspect.getmembers(module, inspect.isclass):
            if not (issubclass(cls, BaseModel) and cls is not BaseModel and cls.__module__ == module.__name__):
                continue
            for field_name, field in cls.model_fields.items():
                missing += [
                    f"{info.name}.{name}.{field_name}{w}" for w in unbounded(field.annotation, list(field.metadata))
                ]
    assert missing == [], "every list and dict a body carries has a most (Field(max_length=...)): " + ", ".join(missing)
