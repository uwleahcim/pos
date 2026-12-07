"""What the hub answers, written down (deep review of 2026-12-06, "The API contract: held by hand";
docs/answers.md).

A route says the shape of its answer with `responses=gives(Check)`: a `TypedDict` for the answer and one for
each thing inside it, with a key that is not always there marked `NotRequired`. That goes into the hub's own
description of itself (`/openapi.json`), so the route's line in `tests/contract/routes.txt` moves when its
answer's shape does, and the app's models can be read against it, or written from it.

Nothing is checked while the hub runs. An answer is built as a plain dict and written straight to JSON
(`pos.api.conditional.polled`: having FastAPI walk and validate forty open checks took ten times as long as
writing them), and a hub that answered 500 because a field was new would be worse than the field. The
description is held to the truth where that costs nothing: every answer the hub gives in any of its tests is
read against what its route declares, and may hold nothing more, nothing less and nothing of another kind
(`tests/answers.py`, on for every test from `tests/conftest.py`).

The types here describe; no code builds an answer from them. One module reads them: an order from a log
older than the door is answered by the kind `OrderFields` gives each field (`pos.api.old_logs`). A module
for each part of the restaurant (`check.py`, `appended.py`), and here what several of them say the same way.
"""

from __future__ import annotations

from typing import Annotated, Any, TypedDict

from fastapi import FastAPI
from pydantic import Field

Money = Annotated[str, Field(pattern=r"^-?\d+\.\d\d$")]
"""An amount of money as the hub says it everywhere: a string of dollars to the cent ("8.50", "0.00"), never
a number, so no screen reads one through a float (docs/offline-totals.md)."""


Number = Annotated[str, Field(pattern=r"^-?\d+(\.\d+)?$")]
"""A number the hub passes on as it was priced or typed, as a string: a dish's unit price ("13.95", and "0"
for a dish with no price), a rate in percent ("6.25"). What the hub works out itself is `Money`."""


class Approver(TypedDict):
    """The manager whose PIN stood behind something a server may not do alone."""

    staff_id: str
    name: str


def gives(answer: Any, status: int = 200) -> dict[int | str, dict[str, Any]]:
    """For a route's `responses=`: when all is well it answers `answer` (with `status`, where that is not 200)."""
    return {status: {"model": answer}}


def declared(route: Any) -> dict[int, Any]:
    """What `route` says it answers, by status: empty for one that says nothing yet."""
    said = getattr(route, "responses", None) or {}
    return {int(status): about["model"] for status, about in said.items() if "model" in about}


def describe(app: FastAPI) -> None:
    """Has the hub's description name each declared answer plainly. A route that hands FastAPI a dict to
    write (`-> dict[str, Any]`) is described as "any object" and, beside it, as the answer it declares; the
    first says nothing once the second is there, and a reader of the document (a generator of the app's
    models) should not have to work that out."""
    plain = app.openapi

    def openapi() -> dict[str, Any]:
        if app.openapi_schema is None:
            document = plain()
            for calls in document.get("paths", {}).values():
                for call in calls.values():
                    if not isinstance(call, dict):
                        continue
                    for answer in call.get("responses", {}).values():
                        for content in answer.get("content", {}).values():
                            schema = content.get("schema")
                            if isinstance(schema, dict) and "$ref" in schema and len(schema) > 1:
                                content["schema"] = {"$ref": schema["$ref"]}
        assert app.openapi_schema is not None
        return app.openapi_schema

    app.openapi = openapi  # type: ignore[method-assign]


__all__ = ["Approver", "Money", "Number", "declared", "describe", "gives"]
