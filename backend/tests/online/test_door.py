"""The push door (pos.online.door): the one thing a way in from outside the building may reach. It hands a
push that carries the key on to the API and answers everything else with nothing."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest
from starlette.testclient import TestClient

from pos.api.keys import hear_door
from pos.online.door import KNOCK_FILE, PATH, Door, door_from_env
from pos.online.gloriafood import PUSH_MOST
from pos.online.service import NO_KEY_SENT, WRONG_KEY
from pos.online.tunnel import digest_of
from pos.online.wayin import WayIn

from .hub import MINUTE, NOW, PUSH_KEY, Hub
from .orders import order, row


def lunch(number: int = 301) -> dict:
    return order(number, [row("Sweet & Sour Chicken", 2)])


class Inside(httpx.AsyncBaseTransport):
    """What reaches the API from the door: every call, as it was handed on."""

    def __init__(self, hub: Hub) -> None:
        self.calls: list[httpx.Request] = []
        self._api = httpx.ASGITransport(app=hub.client.app)

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        self.calls.append(request)
        return await self._api.handle_async_request(request)


class Outside:
    """The door with a hub behind it, as GloriaFood and everybody else on the internet see it. With `folder`
    the hub has a way in beside it (`pos.online.wayin`): the folder it leaves the door its words in, and the
    door on the hub's inside network."""

    def __init__(self, hub: Hub | None = None, *, key: str | None = PUSH_KEY, folder=None) -> None:
        self.wayin: WayIn | None = None
        self._folder, self._key = folder, key
        if hub is None:
            if folder is not None:
                self.wayin = WayIn(folder, None, client=httpx.AsyncClient(transport=_ToDoor(self)))
            hub = Hub(push=True, wayin=self.wayin)
        self.hub = hub
        self.inside = Inside(self.hub)
        self.restart()

    def restart(self) -> None:
        """The door's program starts again: what it counted is gone with it."""
        knocks = self._folder / KNOCK_FILE if self._folder is not None else None
        inside = httpx.AsyncClient(transport=self.inside)
        self.door = Door(to="http://api:8000", key=self._key, knocks=knocks, client=inside, now=lambda: self.hub.clock)
        self.client = TestClient(self.door)

    def push(self, *orders: dict, key: str | None = PUSH_KEY, body: str | bytes | None = None) -> httpx.Response:
        if body is None:
            body = json.dumps({"count": len(orders), "orders": list(orders)})
        headers = {"Content-Type": "application/json"} | ({} if key is None else {"Authorization": key})
        return self.client.post(PATH, content=body, headers=headers)

    def heard(self) -> dict | None:
        """What the door says it turned away, to the hub that asks it."""
        assert self.wayin is not None
        return asyncio.run(self.wayin.door_said())


class _ToDoor(httpx.AsyncBaseTransport):
    """The hub's inside network, from the API: the door is all there is on it."""

    def __init__(self, outside: Outside) -> None:
        self._outside = outside

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        assert (request.url.scheme, request.url.host, request.url.port) == ("http", "door", 8090)
        return await httpx.ASGITransport(app=self._outside.door).handle_async_request(request)


def test_a_push_with_the_key_goes_through_the_door_onto_the_pos():
    outside = Outside()
    answer = outside.push(lunch())
    assert (answer.status_code, answer.json()) == (200, {"received": 1})
    assert outside.hub.order(301)["fields"]["order_no"] == 1
    assert outside.hub.inbox.get("gloriafood", "301").via == "push"
    (call,) = outside.inside.calls
    assert (call.method, str(call.url)) == ("POST", "http://api:8000/online/push")


def test_a_push_without_the_key_is_turned_away_at_the_door_and_never_reaches_the_api():
    """The door is on the internet and the API is the whole POS: whoever knocks without the key is answered by
    the door itself, however often and with whatever, and the API is not called for it once."""
    outside = Outside()
    heavy = b'{"orders": [' + b" " * (PUSH_MOST // 2) + b"]}"
    for _ in range(40):
        for key in (None, "", "   ", "somebody-else's-key", PUSH_KEY + "x", PUSH_KEY[:-1], "try-" + "a" * 43):
            answer = outside.push(lunch(), key=key)
            assert (answer.status_code, answer.json()) == (401, {"error": "refused"}), key
    assert outside.push(body=heavy, key="a-stranger").status_code == 401
    assert outside.push(body=b"\xff" * (PUSH_MOST + 1), key=None).status_code == 401, "it is not even weighed"
    assert outside.inside.calls == [], "nothing of it went inside: no body, no header, no word that it came"
    assert outside.hub.inbox.since(0) == []
    assert outside.hub.status()["push"]["refused"] is None
    # and the key still opens it
    assert outside.push(lunch()).json() == {"received": 1}
    assert len(outside.inside.calls) == 1


def test_the_hub_hears_of_what_the_door_turned_away_by_asking_the_door_itself(tmp_path):
    """The door counts what it turns away and tells nobody. The API asks it now and then, with a word of its
    own that it left the door's SHA-256 of, and says in its status what the door said."""
    outside = Outside(folder=tmp_path)
    assert outside.heard() == {"refused": 0, "at_ms": None, "keyless": False, "since_ms": NOW}
    assert (tmp_path / KNOCK_FILE).exists() and outside.inside.calls == []
    outside.hub.clock += 5_000
    assert outside.push(lunch(), key=None).status_code == 401
    assert outside.heard() == {"refused": 1, "at_ms": NOW + 5_000, "keyless": True, "since_ms": NOW}
    outside.hub.clock += 5_000
    assert outside.push(lunch(), key="somebody-else's-key").status_code == 401
    assert outside.push(lunch(), key="somebody-else's-key").status_code == 401
    assert outside.heard() == {"refused": 3, "at_ms": NOW + 10_000, "keyless": False, "since_ms": NOW}
    assert outside.inside.calls == [], "the door answered all of it by itself"
    assert outside.hub.status()["push"]["refused"] is None, "and the hub has not asked yet"
    # the API's own asking, as it does every minute (`pos.api.keys.hear_door`)
    asyncio.run(hear_door(outside.hub.client.app))
    assert outside.hub.status()["push"]["refused"] == {"at_ms": NOW + 10_000, "reason": WRONG_KEY, "count": 3}
    asyncio.run(hear_door(outside.hub.client.app))
    assert outside.hub.status()["push"]["refused"]["count"] == 3, "heard twice, counted once"
    outside.hub.clock += 5_000
    outside.push(lunch(), key=None)
    asyncio.run(hear_door(outside.hub.client.app))
    assert outside.hub.status()["push"]["refused"] == {"at_ms": NOW + 15_000, "reason": NO_KEY_SENT, "count": 4}
    assert NO_KEY_SENT != WRONG_KEY
    assert outside.inside.calls == []


def test_the_door_tells_its_count_to_the_hub_s_own_word_and_to_nobody_else(tmp_path):
    outside = Outside(folder=tmp_path)
    outside.push(lunch(), key=None)
    assert outside.heard()["refused"] == 1
    left = (tmp_path / KNOCK_FILE).read_text()
    word = outside.wayin._inside_word
    assert word not in left and json.loads(left)["inside"] == digest_of(word), "the door holds its SHA-256 only"
    for stranger in ("", "inside", word[:-1], word + "x", digest_of(word)):
        answer = outside.push(key=stranger, body=b"")
        assert (answer.status_code, answer.json()) == (401, {"error": "refused"}), "like any push without the key"
    assert outside.heard()["refused"] == 1 + 5, "and each of those was counted"
    # a door that was told nothing of the kind, or nonsense, tells nobody
    for nonsense in ("", "not json", "[]", '{"inside": 7}', json.dumps({"inside": "G" * 64})):
        (tmp_path / KNOCK_FILE).write_text(nonsense)
        assert outside.push(key=word, body=b"").status_code == 401, nonsense
    (tmp_path / KNOCK_FILE).unlink()
    assert outside.push(key=word, body=b"").status_code == 401
    assert outside.inside.calls == []
    # a hub with no door beside it (a laptop, the cloud) asks nobody and hears nothing
    alone = WayIn(None, None, client=httpx.AsyncClient(transport=httpx.MockTransport(lambda request: 1 / 0)))
    assert asyncio.run(alone.door_said()) is None


def test_a_door_that_started_again_counts_from_nothing_and_the_hub_goes_on_counting(tmp_path):
    outside = Outside(folder=tmp_path)
    for _ in range(3):
        outside.push(lunch(), key=None)
    asyncio.run(hear_door(outside.hub.client.app))
    outside.hub.clock += MINUTE
    outside.restart()
    for _ in range(5):  # more than it had counted before: it is still a new count
        outside.push(lunch(), key="wrong")
    asyncio.run(hear_door(outside.hub.client.app))
    assert outside.hub.status()["push"]["refused"] == {"at_ms": NOW + MINUTE, "reason": WRONG_KEY, "count": 8}
    # a door that does not answer, or answers something else, changes nothing
    for answer in (httpx.Response(404), httpx.Response(200, text="<html>"), httpx.Response(200, json={"refused": -1})):
        deaf = WayIn(tmp_path, None, client=httpx.AsyncClient(transport=httpx.MockTransport(lambda r, a=answer: a)))
        assert asyncio.run(deaf.door_said()) is None


@pytest.mark.parametrize(
    ("method", "path"),
    [
        ("GET", PATH),
        ("PUT", PATH),
        ("DELETE", PATH),
        ("POST", "/online/push/"),
        ("POST", "/online/fetch"),
        ("GET", "/online/status"),
        ("GET", "/online/orders/301"),
        ("GET", "/orders?status=open"),
        ("POST", "/admin/session"),
        ("GET", "/health"),
        ("GET", "/docs"),
        ("GET", "/openapi.json"),
        ("GET", "/"),
    ],
)
def test_nothing_else_of_the_hub_is_behind_the_door(method: str, path: str):
    outside = Outside()
    outside.hub.accept(lunch())
    answer = outside.client.request(
        method, path, headers={"Authorization": PUSH_KEY}, json={"device": "x", "pin": "9999"}
    )
    assert (answer.status_code, answer.content) == (404, b"")
    assert outside.inside.calls == []  # it never reached the API


def test_a_door_without_a_key_is_shut():
    outside = Outside(key=None)
    for key in (None, PUSH_KEY, ""):
        answer = outside.push(lunch(), key=key)
        assert (answer.status_code, answer.content) == (404, b"")
    assert outside.inside.calls == []


def test_a_push_that_is_too_big_is_not_handed_on():
    outside = Outside()
    answer = outside.push(body=b'{"orders": [' + b" " * PUSH_MOST + b"]}")
    assert (answer.status_code, answer.json()) == (413, {"error": "too_big"})
    assert outside.inside.calls == []


def test_what_the_hub_answers_is_handed_back_and_nothing_more():
    outside = Outside()
    unreadable = outside.push(body="not JSON")
    assert (unreadable.status_code, unreadable.json()) == (422, {"error": "unreadable"})
    assert outside.push(lunch()).json() == {"received": 1}
    assert outside.push(lunch()).json() == {"received": 1}  # the same order again: taken, and one order
    assert len(outside.hub.client.get("/orders", params={"hours": 24}).json()["orders"]) == 1


def test_an_api_that_is_down_or_slow_is_an_error_gloriafood_can_see():
    def down(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("no route", request=request)

    def slow(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("too slow", request=request)

    def odd(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, text="<html>the POS, by mistake</html>")

    for handler, status, error in ((down, 502, "down"), (slow, 504, "late"), (odd, 502, "trouble")):
        client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
        door = TestClient(Door(to="http://api:8000", key=PUSH_KEY, client=client))
        answer = door.post(PATH, content="{}", headers={"Authorization": PUSH_KEY})
        assert (answer.status_code, answer.json()) == (status, {"error": error})


def test_the_hub_s_door_reads_its_key_and_where_the_api_is():
    shut = door_from_env({})
    assert TestClient(shut).post(PATH, content="{}", headers={"Authorization": PUSH_KEY}).status_code == 404
    seen: list[str] = []

    def api(request: httpx.Request) -> httpx.Response:
        seen.append(str(request.url))
        return httpx.Response(200, json={"received": 0})

    door = door_from_env({"POS_GLORIAFOOD_PUSH_KEY": f" {PUSH_KEY} ", "POS_DOOR_TO": "http://elsewhere:9000/"})
    door._client = httpx.AsyncClient(transport=httpx.MockTransport(api))
    assert TestClient(door).post(PATH, content="{}", headers={"Authorization": PUSH_KEY}).json() == {"received": 0}
    assert seen == ["http://elsewhere:9000/online/push"]
