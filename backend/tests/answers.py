"""Every answer the hub gives in a test is read against what its route declares (`pos/api/answers/`).

The hub checks nothing of its own answers while it runs (`pos.api.conditional.polled` says why), so this is
where a declaration is kept true: `watch()` (called once, from `conftest.py`) has the tests' client look at
each answer it is handed, find the route that gave it, and, where that route declares an answer for the
status it answered with, read the JSON against the declaration. Nothing is let through that a screen could
trip on:

- a key the declaration does not name (a new field: say it, so the app's side can follow);
- a key it names that is not there (one that is not always there is `NotRequired`);
- a value of another kind: a number where a string is declared, `null` where it is not allowed, an amount
  that is not dollars to the cent.

The test that got the answer fails, at the line that asked. So a declaration is held by every test that
reads its route, whatever the test is about: the check alone is read more than a thousand times a run.
"""

from __future__ import annotations

from typing import Any

from pydantic import TypeAdapter, ValidationError
from starlette.routing import Match
from starlette.testclient import TestClient

from pos.api.answers import declared

READ: dict[str, int] = {}
"""How many answers of each route were read against its declaration in this process, by `METHOD /path`."""

_adapters: dict[int, TypeAdapter[Any]] = {}


def wrong(answer: Any, body: Any) -> list[str]:
    """What `body` has that the declared `answer` does not allow, a line for each thing; none when it fits."""
    adapter = _adapters.get(id(answer))
    if adapter is None:
        adapter = _adapters[id(answer)] = TypeAdapter(answer)
    try:
        # strict: no "1" for 1 and no 1 for "1"; forbid: no key the declaration does not name, at any depth
        adapter.validate_python(body, strict=True, extra="forbid")
    except ValidationError as err:
        return [
            f"{'.'.join(str(part) for part in e['loc']) or '(the answer)'}: {e['msg']} (it is {str(e['input'])[:60]!r})"
            for e in err.errors()
        ]
    return []


def answered_by(app: Any, method: str, path: str) -> Any:
    """The route of `app` that answers `method path`: the first that fits, as the hub itself picks one. None
    for an app that is no hub (a test's own wrapper), or a path nothing answers."""
    scope = {"type": "http", "path": path, "root_path": "", "method": method.upper()}
    for route in getattr(app, "routes", ()):
        if route.matches(scope)[0] is Match.FULL:
            return route
    return None


def judged(app: Any, method: str, response: Any) -> str | None:
    """What is wrong with `response` as an answer of the route that gave it, in words; None when nothing is,
    and when its route declares nothing for this status."""
    routes = getattr(app, "routes", None)
    if not routes:
        return None
    declaring = getattr(app, "_declaring", None)
    if declaring is None:  # looked up once for each hub a test builds
        declaring = [route for route in routes if declared(route)]
        try:
            app._declaring = declaring
        except AttributeError:
            pass
    path = response.request.url.path
    scope = {"type": "http", "path": path, "root_path": "", "method": method.upper()}
    if not any(route.matches(scope)[0] is Match.FULL for route in declaring):
        return None
    route = answered_by(app, method, path)  # `/orders/ahead` is not `/orders/{order_id}`, though it fits it
    answer = declared(route).get(response.status_code)
    if answer is None or not response.headers.get("content-type", "").startswith("application/json"):
        return None
    name = f"{method.upper()} {route.path}"
    READ[name] = READ.get(name, 0) + 1
    problems = wrong(answer, response.json())
    if not problems:
        return None
    return (
        f"{method.upper()} {path} answered what {name} does not declare ({getattr(answer, '__name__', answer)}):\n  "
        + "\n  ".join(problems[:20])
        + "\nIf the answer is right, say so in pos/api/answers/ (a key that is not always there is NotRequired); "
        "a changed answer of a call the app makes is a change the app has to follow."
    )


def watch() -> None:
    """Has every `TestClient` read what it is answered against the route's declaration. Once for a process."""
    if getattr(TestClient.request, "_reads_answers", False):
        return
    plain = TestClient.request

    def request(self: TestClient, method: str, url: Any, *args: Any, **kwargs: Any) -> Any:
        response = plain(self, method, url, *args, **kwargs)
        problem = judged(self.app, method, response)
        if problem is not None:
            raise AssertionError(problem)
        return response

    request._reads_answers = True  # type: ignore[attr-defined]
    TestClient.request = request  # type: ignore[method-assign]
