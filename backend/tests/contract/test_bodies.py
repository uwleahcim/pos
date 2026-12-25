"""Text no store of the hub can keep is taken out of what a call carries, before anything reads it
(`pos.api.bodies`, `pos.words.kept`; docs/operations.md, "At the door").

Two things: a NUL, and half of a surrogate pair, which is what the cut of a note through an emoji leaves.
PostgreSQL keeps neither, and no answer can be written with half a pair in it. The app cut an allergy's
note that way (`apps/pos_app/lib/allergies.dart`), the hub that keeps its log in PostgreSQL answered that
step 500 every time it came, and a screen sends a step that is answered 500 again for as long as it takes,
with everything rung in on it since waiting behind (the audit of 2026-12-09, findings 1 and 5).

- The step of an order is taken by both logs, and both keep the same words: the note without the half.
- Every route of the hub reads its body this way, whatever asks for it (what the route declares, a rule
  the route depends on).
- On a hub that keeps everything in PostgreSQL, every call that changes something is sent such text
  wherever its body declares a text, and none fails inside the hub.
- An order from the website is cleaned as it is parsed, pushed or asked for.
- A number JSON does not have (`NaN`, `Infinity`, a number too big for a float) is refused with its call,
  under whatever key and however deep. PostgreSQL kept none of them: the step was answered 500. The log in
  memory took it, and with one for the ticket's number could answer neither the order nor the open orders
  (the audit of 2026-12-10, third pass, 2).

A body with such text in it is written here as a screen writes it, the half as `\\ud83d`: no UTF-8 carries
half a pair, so `json=` cannot send one.
"""

from __future__ import annotations

import json
from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from pos import db
from pos.api.app import create_app
from pos.api.bodies import Kept
from pos.api.limits import OPS_MOST
from pos.sync.oplog import OpStore

from ..conftest import office
from ..migrations.conftest import Scratch, needs_database, scratch  # noqa: F401 - `scratch` is a fixture
from ..online.hub import Hub
from ..online.test_look import lunch
from ..orders.test_adjustments import payload
from .test_door import hub, waiting  # noqa: F401 - `hub` is a fixture: a hub over each order log

HALF, OTHER_HALF, NUL = "\ud83d", "\ude00", "\x00"
ODD = {"the first half of an emoji": HALF, "the second half": OTHER_HALF, "a NUL": NUL}
JSON = {"content-type": "application/json"}


def sent(c: TestClient, method: str, path: str, body: Any, **headers: str) -> Any:
    """The call as a screen makes it: what no UTF-8 can carry is written `\\ud83d`, as Dart writes it."""
    return c.request(method, path, content=json.dumps(body).encode(), headers={**JSON, **headers})


# The step that stopped a screen -------------------------------------------------------------------------


@pytest.mark.parametrize("odd", ODD.values(), ids=ODD.keys())
def test_a_note_cut_through_an_emoji_is_kept_by_both_logs_without_the_half(hub: TestClient, odd: str):  # noqa: F811
    """79 letters and what is left of an emoji: what the app's cut made of 80 characters. The step is taken,
    the kitchen's words are the 79 letters, and the order and the open orders still read."""
    told = {**waiting(hub, "allergy", "o1"), "note": "a" * 79 + odd}
    step = payload("o1-x", "allergy", 50, "o1", **told)
    for _ in range(2):  # and sent again, as a screen sends what it was not answered for: the same answer
        went = sent(hub, "POST", "/orders/o1/ops", [step])
        assert went.status_code == 202 and went.json()["refused"] == [], went.text
    (held,) = [op.data for op in hub.app.state.store.for_order("o1") if op.op_id == "o1-x"]
    assert held["note"] == "a" * 79
    order = hub.get("/orders/o1")
    assert order.status_code == 200 and [told["note"] for told in order.json()["allergies"]] == ["a" * 79]
    assert hub.get("/orders", params={"hours": 24}).status_code == 200


def test_what_is_taken_out_is_out_before_a_rule_reads_the_step(hub: TestClient):  # noqa: F811
    """A step is known by its id, and an id with a NUL in it is the id without: the same step sent both
    ways is one step. Nothing is judged as one text and kept as another."""
    waiting(hub, "allergy", "o1")
    plain = payload("o1-x", "set_field", 50, "o1", note="by the window")
    odd = {**plain, "op_id": "o1\x00-x", "device": "t1\x00"}
    assert sent(hub, "POST", "/orders/o1/ops", [odd]).json()["accepted"] == ["o1-x"]
    assert sent(hub, "POST", "/orders/o1/ops", [plain]).json()["accepted"] == []
    assert [op.device for op in hub.app.state.store.for_order("o1") if op.op_id == "o1-x"] == ["t1"]


@pytest.mark.any_operation  # a key no kind declares, on purpose
def test_text_under_a_key_the_kind_does_not_declare_is_cleaned_too(hub: TestClient):  # noqa: F811
    """A newer screen may say more than this hub knows, and the door leaves that as it came. It is kept all
    the same, so it comes without what cannot be kept: the key, and what is under it however deep."""
    waiting(hub, "allergy", "o1")
    more = {"note": "cold", "new" + HALF: [{"deep": ["x" + NUL, 7, None, True, 2.5]}]}
    went = sent(hub, "POST", "/orders/o1/ops", [payload("o1-x", "set_field", 50, "o1", **more)])
    assert went.status_code == 202 and went.json()["accepted"] == ["o1-x"], went.text
    (held,) = [op.data for op in hub.app.state.store.for_order("o1") if op.op_id == "o1-x"]
    assert held["new"] == [{"deep": ["x", 7, None, True, 2.5]}]
    assert hub.get("/orders/o1").status_code == 200


# Every route -------------------------------------------------------------------------------------------


def test_every_route_of_the_hub_reads_its_body_this_way():
    """A route put on the hub some other way (a router that is included, a class of its own) would read
    its body as it came."""
    routes = [route for route in create_app(OpStore()).routes if isinstance(route, APIRoute)]
    assert len(routes) > 250
    assert [route.path for route in routes if not isinstance(route, Kept)] == []


def test_a_rule_that_asks_for_the_body_reads_the_same_cleaned_body(hub: TestClient):  # noqa: F811
    """`few_enough` asks for the body before the route's own reading of it (`pos.api.limits`): the batch
    is parsed once, cleaned once, and counted as before."""
    waiting(hub, "allergy", "o1")
    steps = [payload(f"o1-n{n}", "set_field", 50 + n, "o1", note=f"n{n}" + HALF) for n in range(OPS_MOST + 1)]
    assert sent(hub, "POST", "/orders/o1/ops", steps).json()["detail"]["error"] == "too_many"
    went = sent(hub, "POST", "/orders/o1/ops", steps[:3])
    assert went.status_code == 202 and len(went.json()["accepted"]) == 3
    assert hub.get("/orders/o1").json()["fields"]["note"] == "n2"


def test_a_body_nested_five_thousand_deep_is_refused_as_it_was(hub: TestClient):  # noqa: F811
    """The walk over a body does not call itself: this is an odd body, and the answer says so."""
    deep = b"[" * 5000 + b'"' + HALF.encode("utf-8", "surrogatepass") + b'"' + b"]" * 5000
    assert hub.post("/orders/o1/ops", content=deep, headers=JSON).status_code == 422
    assert hub.post("/notes/seen", content=b'{"staff_id":' + deep + b"}", headers=JSON).status_code == 422


def test_a_body_that_is_no_json_is_answered_as_it_was(hub: TestClient):  # noqa: F811
    assert hub.post("/orders/o1/ops", content=b"[{", headers=JSON).status_code == 422
    assert hub.post("/orders/o1/ops", content=b"\xff\xfe", headers=JSON).status_code in (400, 422)


# A number JSON does not have -------------------------------------------------------------------------

NO_NUMBERS = ("NaN", "Infinity", "-Infinity", "1e400", "-1e400", "1" + "0" * 400 + ".0")
"""The three words Python's reader takes for numbers, and numbers a float reads as infinity."""
UNDER = {
    "a dish's place on the check": ("add_line", "rank"),
    "a changed dish's place": ("set_line", "rank"),
    "a new order's ticket number": ("create", "ticket_no"),
    "an order's ticket number": ("set_field", "ticket_no"),
    "a key no kind declares": ("set_field", "newer"),
}


def with_number(step: dict[str, Any], key: str, number: str, *, deep: bool = False) -> bytes:
    """The step as a call's body, with `number` written under `key` of its data as it stands (no screen
    and no `json=` writes these), or `deep` inside a list under it."""
    mark = "@number@"
    body = json.dumps([{**step, "data": {**step["data"], key: [{"deep": [7, mark]}] if deep else mark}}])
    assert body.count(f'"{mark}"') == 1
    return body.replace(f'"{mark}"', number).encode()


@pytest.mark.any_operation  # a key no kind declares, on purpose
@pytest.mark.parametrize("number", NO_NUMBERS, ids=[number[:9] for number in NO_NUMBERS])
@pytest.mark.parametrize("under", UNDER.values(), ids=UNDER.keys())
def test_a_number_json_does_not_have_is_refused_with_its_call(hub: TestClient, under, number: str):  # noqa: F811
    kind, key = under
    step = payload("o1-x", kind, 50, "o1", **waiting(hub, kind, "o1"))
    before = [op.op_id for op in hub.app.state.store.for_order("o1")]
    for deep in (False, True):
        went = hub.post("/orders/o1/ops", content=with_number(step, key, number, deep=deep), headers=JSON)
        assert went.status_code == 422, went.text
        (problem,) = went.json()["detail"]
        assert problem["type"] == "json_invalid" and len(went.content) < 300, went.text
    assert [op.op_id for op in hub.app.state.store.for_order("o1")] == before, "nothing of the call was stored"
    assert hub.get("/orders", params={"hours": 24}).status_code == 200
    # the step's id is not used up: sent as a screen writes it, the step is taken
    plain = hub.post("/orders/o1/ops", content=with_number(step, key, "7.5"), headers=JSON)
    assert plain.status_code == 202 and plain.json()["accepted"] == ["o1-x"], plain.text
    assert hub.get("/orders/o1").status_code == 200 and hub.get("/orders", params={"hours": 24}).status_code == 200


@pytest.mark.any_operation
@pytest.mark.parametrize("number", ["1e-400", "-0.0", "1e308", "12345678901234567890", '"NaN"', '"Infinity"', "null"])
def test_a_number_json_has_and_a_text_that_spells_none_are_read_as_they_were(hub: TestClient, number: str):  # noqa: F811
    step = payload("o1-x", "set_field", 50, "o1", **waiting(hub, "set_field", "o1"))
    went = hub.post("/orders/o1/ops", content=with_number(step, "newer", number), headers=JSON)
    assert went.status_code == 202 and went.json()["accepted"] == ["o1-x"], went.text
    (held,) = [op.data for op in hub.app.state.store.for_order("o1") if op.op_id == "o1-x"]
    sent_as, kept_as = json.loads(number), held["newer"]
    if isinstance(sent_as, int | float):  # PostgreSQL hands a number back whole where it is one: the same number
        assert isinstance(kept_as, int | float) and float(kept_as) == float(sent_as)
    else:
        assert kept_as == sent_as
    assert hub.get("/orders/o1").status_code == 200 and hub.get("/orders", params={"hours": 24}).status_code == 200


def test_the_refusal_says_which_word_and_never_the_digits(hub: TestClient):  # noqa: F811
    """What a call sent is not sent back (docs/security.md, "How much the hub takes"): a number can be as
    long as the call."""
    said = hub.post("/notes/seen", content=b'{"staff_id": NaN}', headers=JSON)
    assert said.status_code == 422 and said.json()["detail"][0]["ctx"] == {"error": "NaN is no number in JSON"}
    long = b'{"staff_id": ' + b"9" * 100_000 + b".5}"
    said = hub.post("/notes/seen", content=long, headers=JSON)
    assert said.status_code == 422 and said.json()["detail"][0]["ctx"] == {"error": "a number too big to keep"}
    assert len(said.content) < 300


# A picture's letters -----------------------------------------------------------------------------------


@pytest.mark.parametrize("path", ["/signin/face", "/events/photos"])
def test_a_picture_whose_letters_are_not_ascii_is_refused_in_words(hub: TestClient, path: str):  # noqa: F811
    """`base64.b64decode` says of a letter outside ASCII that it is no base64 with a plain `ValueError`,
    and the two calls anybody may make with a picture caught only the other kind."""
    body = {"device": "t1", "jpeg_b64": "é" * 8, "photo_id": "p1", "event": "fire"}
    answer = sent(hub, "POST", path, body)
    assert answer.status_code == 422 and answer.json()["detail"]["error"] == "bad_base64", answer.text


# An order from the website -------------------------------------------------------------------------------


@pytest.mark.parametrize("odd", ODD.values(), ids=ODD.keys())
def test_an_order_from_the_website_is_cleaned_as_it_is_parsed(odd: str):
    """A customer's words cut by a form through an emoji: the order was taken, and after it the open
    orders could be answered to no screen."""
    there = Hub(push=True)
    order = {**lunch(301), "instructions": "ring the bell " + odd, "client_first_name": "Pat" + odd}
    assert there.push(body=json.dumps({"count": 1, "orders": [order]})).json() == {"received": 1}
    opened = there.client.get("/orders", params={"hours": 24})
    assert opened.status_code == 200 and odd not in opened.text
    assert "ring the bell" in json.dumps(there.client.get("/orders/gf-301").json())


# Every call that changes something, on PostgreSQL -------------------------------------------------------

OUTSIDE = ("/hub/", "/online/push", "/print/discover", "/print/identify", "/push/test", "/shipday", "/twilio")
"""Left out: the calls that speak to something outside the hub or set up how it does (a printer on the
network, Shipday, Apple, Twilio and its forms), and GloriaFood's push, whose body is read as bytes and is
tried above."""


@pytest.fixture
def whole_hub(scratch: Scratch, monkeypatch: pytest.MonkeyPatch) -> Iterator[TestClient]:  # noqa: F811
    """A hub as a restaurant runs one: everything it keeps is in PostgreSQL, in a database of this test's."""
    monkeypatch.setenv("DATABASE_URL", scratch.url)
    monkeypatch.setattr(db, "_pools", {})  # whatever other tests still hold is not this hub's
    app = create_app()
    try:
        with TestClient(app) as started:  # started and stopped as a hub is: nothing of it runs on after the test
            yield started
    finally:
        app.state.close_stores()


def _made(schema: dict[str, Any], schemas: dict[str, Any], odd: str, depth: int = 0) -> Any:
    """Something of the shape `schema` declares, with `odd` wherever it declares a text of any words."""
    while "$ref" in schema:
        schema = schemas[schema["$ref"].rsplit("/", 1)[-1]]
    for some in ("anyOf", "allOf"):
        if some in schema:
            first = [one for one in schema[some] if one.get("type") != "null"]
            return _made(first[0], schemas, odd, depth) if first else None
    if "enum" in schema or "const" in schema:
        return schema["enum"][0] if "enum" in schema else schema["const"]
    kind = schema.get("type")
    if kind == "string":
        return "x" if "pattern" in schema or "format" in schema else odd
    if kind in ("integer", "number"):
        return max(1, schema.get("minimum", 1))
    if kind == "boolean":
        return True
    if kind == "array":
        return [_made(schema["items"], schemas, odd, depth + 1)] if depth < 3 and "items" in schema else []
    if kind == "object" or "properties" in schema:
        return {key: _made(under, schemas, odd, depth + 1) for key, under in schema.get("properties", {}).items()}
    return odd


@needs_database
@pytest.mark.parametrize("odd", ["A" + HALF + "B", "A" + NUL + "B"], ids=["half an emoji", "a NUL"])
def test_no_call_that_changes_something_fails_inside_a_hub_on_postgresql(whole_hub: TestClient, odd: str):
    """Each call's body is made from what the hub says the call takes (`/openapi.json`), with the odd text
    under every key that declares a text, and sent in a server's name and in a manager's. The hub may
    refuse it in any words it has. It may not fall over: eleven calls did, each at its store's write."""
    described = whole_hub.app.openapi()
    schemas = described["components"]["schemas"]
    token = whole_hub.post("/signin", json={"device": "t1", "pin": "1111"}).json()["token"]
    who = {"a server": {"authorization": f"Bearer {token}"}, "a manager": office(whole_hub)}
    fell: list[str] = []
    tried = 0
    for path, calls in sorted(described["paths"].items()):
        if path.startswith(OUTSIDE):
            continue
        for method, call in calls.items():
            takes = call.get("requestBody", {}).get("content", {}).get("application/json")
            if method not in ("post", "put", "patch", "delete") or takes is None:
                continue
            at = path
            for part in call.get("parameters", []):
                if part["in"] == "path":
                    at = at.replace("{" + part["name"] + "}", "1" if part["schema"].get("type") == "integer" else "x1")
            for name, header in who.items():
                tried += 1
                body = _made(takes["schema"], schemas, odd)
                try:
                    status = sent(whole_hub, method.upper(), at, body, **header).status_code
                except Exception as err:  # noqa: BLE001 - whatever a route raised is what this test is about
                    fell.append(f"{method.upper()} {path} as {name}: {type(err).__name__}: {err}")
                else:
                    if status >= 500 and status != 503:
                        fell.append(f"{method.upper()} {path} as {name}: {status}")
    assert tried > 150
    assert fell == []
