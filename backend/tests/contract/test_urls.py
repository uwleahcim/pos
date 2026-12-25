"""A call whose path or query holds a NUL is turned away at the hub's edge (`pos.api.urls`;
docs/operations.md, "At the door").

PostgreSQL takes no NUL in a `text` column, not even to look one up. A screen never writes one into an
address, but anybody on the restaurant's network can write `%00`, and a hub that keeps everything in
PostgreSQL then answered 500 from inside its store: 29 of the 58 calls that take an id in their path, and
`GET /print/log/paper` by its query (the audit of 2026-12-09, the follow-up to findings 1 and 5).

- The call is refused with 422 `bad_url`, whichever log the hub keeps, and nothing of it is read or done.
- What only looks like a NUL is let through to its route.
- Half of a surrogate pair, the other text no store keeps, does not come in an address at all.
- On a hub that keeps everything in PostgreSQL, every call is sent a NUL in each part of its path and in
  each part of its query, and each is refused in those words.

And a day at either end of the calendar, in a query, is no day of the restaurant's (`pos.localtime.a_day`):
the last day there is has no morning after it, and the first has no week before it. Twelve calls that read
a day or a span of days were answered 500 for one, and the print of the day's report with it (the audit of
2026-12-24, odd input at every hub call).

- Every call that reads is sent such a day under each thing its query declares, and none fails inside the hub.
- The calls that read a day refuse one in the words they have for what is no day.
"""

from __future__ import annotations

import asyncio
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos import localtime
from pos.api.app import create_app
from pos.api.urls import WORDS, NoNul

from ..conftest import office
from ..migrations.conftest import needs_database, scratch  # noqa: F401 - `scratch` is a fixture
from ..orders.test_adjustments import payload
from .test_bodies import OUTSIDE, whole_hub  # noqa: F401 - `whole_hub` is a fixture
from .test_door import hub  # noqa: F401 - `hub` is a fixture: a hub over each order log

REFUSED = {"detail": {"error": "bad_url", "message": WORDS}}


def refused(answer: Any) -> bool:
    return (answer.status_code, answer.json()) == (422, REFUSED)


# At the edge ----------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    "path",
    ["/orders/x%00y", "/orders/%00", "/orders/x%00y/history", "/staff/x%00y/preferences", "/health/%00"],
)
def test_a_nul_in_a_path_is_refused_whichever_log_the_hub_keeps(hub: TestClient, path: str):  # noqa: F811
    assert refused(hub.get(path))


@pytest.mark.parametrize("query", ["device=t1%00", "device=t1&since=%00", "%00=1", "device=t1&%00", "%00"])
def test_a_nul_in_a_query_is_refused(hub: TestClient, query: str):  # noqa: F811
    assert refused(hub.get(f"/orders?{query}"))


def test_a_place_the_hub_has_nothing_at_is_refused_the_same(hub: TestClient):  # noqa: F811
    """Before the hub looks for the route: the answer does not say which addresses there are."""
    assert refused(hub.get("/nothing%00here"))
    assert hub.get("/nothinghere").status_code == 404


def test_nothing_of_such_a_call_is_read_or_done(hub: TestClient):  # noqa: F811
    """An order's first step, sent to an address with a NUL in it: no order is made under any name."""
    step = payload("u1-a", "create", 0, "u1", table="12", guests=2)
    assert refused(hub.post("/orders/u1%00/ops", json=[step]))
    assert refused(hub.post("/orders/u1/ops?x=%00", json=[step]))
    assert hub.get("/orders/u1").status_code == 404
    assert hub.get("/orders", params={"hours": 24}).json()["orders"] == []
    # and the same step to the address it is for is taken
    assert hub.post("/orders/u1/ops", json=[step]).status_code == 202
    assert hub.get("/orders/u1").status_code == 200


@pytest.mark.parametrize("path", ["/orders/x0y", "/orders/x%30%30y", "/orders/x%20y", "/orders/x00y"])
def test_what_only_looks_like_a_nul_is_let_through_to_its_route(hub: TestClient, path: str):  # noqa: F811
    """A zero is a zero, written out or not: the route answers, in its own words."""
    answer = hub.get(path)
    assert (answer.status_code, answer.json()) == (404, {"detail": "no such order"})


def test_a_query_that_only_looks_like_one_is_let_through(hub: TestClient):  # noqa: F811
    """`%2500` is the three letters `%00`, and they are let through as letters."""
    assert hub.get("/orders?status=open&x=%2500&y=0&z=%30%30").status_code == 200


@pytest.mark.parametrize("half", ["%ED%A0%BD", "%ED%B8%80"], ids=["the first half", "the second half"])
def test_half_of_a_surrogate_pair_does_not_come_in_an_address(hub: TestClient, half: str):  # noqa: F811
    """The bytes that would spell half a pair are no UTF-8, and the server reads them as U+FFFD before the
    hub sees the address. So the store is asked for an id it can look up, and answers that there is none."""
    answer = hub.get(f"/orders/x{half}y")
    assert (answer.status_code, answer.json()) == (404, {"detail": "no such order"})
    assert hub.get(f"/orders?status=open&x={half}").status_code == 200


def passed_on(scope: dict[str, Any]) -> bool:
    """Whether `NoNul` hands what a server gave it on to the hub; when it does not, it answered 422."""
    passed: list[str] = []
    said: list[Any] = []

    async def inside(scope: Any, receive: Any, send: Any) -> None:
        passed.append(scope["type"])

    async def answer(message: Any) -> None:
        said.append(message)

    async def nobody() -> Any:
        raise AssertionError("nothing of the call is read")

    asyncio.run(NoNul(inside)(scope, nobody, answer))
    assert bool(passed) != bool(said)
    assert not said or (said[0]["status"], said[0]["type"]) == (422, "http.response.start")
    return bool(passed)


def test_what_is_no_call_is_passed_on_as_it_came():
    """The hub's start and stop come the same way a call does, with no path: they are not looked at."""
    assert passed_on({"type": "lifespan"})
    assert passed_on({"type": "http", "path": "/orders", "query_string": b"device=t1"})
    assert passed_on({"type": "http", "path": "/orders"})  # no query at all


def test_a_path_is_looked_at_as_the_server_read_it_and_a_query_as_it_was_written():
    """A server reads `%00` in a path as a NUL and `%2500` as the three letters `%00`, and hands the query
    on as it came. (The test client reads a path twice, so `%2500` cannot be tried through it.)"""
    assert not passed_on({"type": "http", "path": "/orders/x\x00y", "query_string": b""})
    assert passed_on({"type": "http", "path": "/orders/x%00y", "query_string": b""})
    assert not passed_on({"type": "http", "path": "/orders", "query_string": b"x=%00"})
    assert not passed_on({"type": "http", "path": "/orders", "query_string": b"x=\x00"})
    assert passed_on({"type": "http", "path": "/orders", "query_string": b"x=%2500"})


# A whole hub on PostgreSQL --------------------------------------------------------------------------------

STREAMS = ("/live",)
"""Left out with the calls that speak to something outside the hub (`OUTSIDE`): the change feed, which is
answered for as long as the screen holds it. It is refused like any other call, before its route."""


@needs_database
def test_no_call_falls_over_a_nul_in_its_address_on_postgresql(whole_hub: TestClient):  # noqa: F811
    """Every call the hub says it takes (`/openapi.json`) is sent a NUL in each part of its path in turn,
    and in each part of its query in turn, in a manager's name. Each is refused in the one way. Before, 30
    of them were answered 500 by a store's question."""
    described = whole_hub.app.openapi()
    who = office(whole_hub)
    other: list[str] = []
    tried = 0
    for path, calls in sorted(described["paths"].items()):
        if path.startswith(OUTSIDE) or path in STREAMS:
            continue
        for method, call in calls.items():
            parts = call.get("parameters", [])
            in_path = [part["name"] for part in parts if part["in"] == "path"]
            plain = path
            for part in parts:
                if part["in"] == "path":
                    usual = "1" if part["schema"].get("type") == "integer" else "x1"
                    plain = plain.replace("{" + part["name"] + "}", usual)
            odd = [path_with(path, parts, name) for name in in_path]
            odd += [f"{plain}?{part['name']}=x%00y" for part in parts if part["in"] == "query"]
            for at in odd:
                tried += 1
                try:
                    answer = whole_hub.request(method.upper(), at, headers=who)
                except Exception as err:  # noqa: BLE001 - whatever a route raised is what this test is about
                    other.append(f"{method.upper()} {at}: {type(err).__name__}: {err}")
                else:
                    if not refused(answer):
                        other.append(f"{method.upper()} {at}: {answer.status_code}")
    assert tried > 150
    assert other == []


def path_with(path: str, parts: list[dict[str, Any]], odd: str) -> str:
    """`path` with a NUL in the part named `odd`, and every other part as a screen would write it."""
    for part in parts:
        if part["in"] == "path":
            usual = "1" if part["schema"].get("type") == "integer" else "x1"
            path = path.replace("{" + part["name"] + "}", "x%00y" if part["name"] == odd else usual)
    return path


# A day at either end of the calendar ----------------------------------------------------------------------

ENDS = ("9999-12-31", "9999-12-30", "0001-01-01", "0001-03-01", "1899-12-31", "3000-01-01")
"""Days the calendar has and no restaurant does: its last (nothing comes after it), its first (nothing comes
before it), and the days just outside the ones the hub reckons with (`localtime.FIRST_DAY`, `LAST_DAY`)."""

READ_A_DAY = {
    "/deliveries/runs": ("day",),
    "/orders": ("day",),
    "/orders/ahead/prep": ("day",),
    "/reports/day": ("day",),
    "/reports/dishes": ("from", "to"),
    "/reports/kitchen": ("from", "to"),
    "/reports/sales": ("from", "to"),
    "/reports/sales/sheet": ("from", "to"),
    "/reports/suggestions": ("from", "to"),
    "/reports/waste": ("from", "to"),
    "/reservations": ("day",),
    "/waste": ("day",),
}
"""The calls that read a day or a span of days from their query, and under which names."""


def test_a_day_a_call_names_is_one_the_hub_can_reckon_with():
    assert localtime.a_day("2026-11-21").isoformat() == "2026-11-21"
    assert localtime.a_day(localtime.FIRST_DAY.isoformat()) == localtime.FIRST_DAY
    assert localtime.a_day(localtime.LAST_DAY.isoformat()) == localtime.LAST_DAY
    for no_day in (*ENDS, "yesterday", "2026-02-30", ""):
        with pytest.raises(ValueError):
            localtime.a_day(no_day)
    # the days it lets through have a service, and a week before and after them
    for day in (localtime.FIRST_DAY, localtime.LAST_DAY):
        since, until = localtime.service_day(day)
        assert until - since in (23 * 3_600_000, 24 * 3_600_000, 25 * 3_600_000)


def test_no_call_that_reads_falls_over_a_day_at_the_end_of_the_calendar():
    """Every call that only reads (`/openapi.json`) is sent each such day under each thing its query
    declares, in a manager's name. The hub may answer in any words it has. It may not fall over."""
    c = TestClient(create_app())
    described = c.app.openapi()
    who = office(c)
    fell: list[str] = []
    not_refused: list[str] = []
    tried = 0
    for path, calls in sorted(described["paths"].items()):
        call = calls.get("get")
        if call is None or path.startswith(OUTSIDE) or path in STREAMS:
            continue
        parts = call.get("parameters", [])
        plain = path
        for part in parts:
            if part["in"] == "path":
                usual = "1" if part["schema"].get("type") == "integer" else "x1"
                plain = plain.replace("{" + part["name"] + "}", usual)
        for name in [part["name"] for part in parts if part["in"] == "query"]:
            # all of them where a day is read; elsewhere the calendar's two ends (the whole menu is ten
            # megabytes each time it is answered)
            for day in ENDS if name in READ_A_DAY.get(path, ()) else (ENDS[0], ENDS[2]):
                tried += 1
                try:
                    status = c.get(plain, params={name: day}, headers=who).status_code
                except Exception as err:  # noqa: BLE001 - whatever a route raised is what this test is about
                    fell.append(f"GET {path}?{name}={day}: {type(err).__name__}: {err}")
                    continue
                if status >= 500:
                    fell.append(f"GET {path}?{name}={day}: {status}")
                elif name in READ_A_DAY.get(path, ()) and status != 422:
                    not_refused.append(f"GET {path}?{name}={day}: {status}")
    assert fell == []
    assert not_refused == []
    assert tried > 200
    assert set(READ_A_DAY) <= set(described["paths"])
