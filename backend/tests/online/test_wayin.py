"""The way in for GloriaFood's pushes, set in the app (pos.online.wayin, pos.api.keys; docs/online-orders.md,
"Push"): the key for pushes and the Cloudflare Tunnel's token are a manager's to type, the push door and
the tunnel are told of them without a restart, and the hub can try its own way in without sending a key
anywhere."""

from __future__ import annotations

import asyncio
import base64
import datetime
import json
import logging
import ssl
import stat

import httpx
import pytest
from starlette.testclient import TestClient

from pos.api.keys import hear_door, knocked_at_door, knocked_outside
from pos.internet import on_the_internet
from pos.keys import ONLINE_PUSH, ONLINE_TUNNEL, HubKeys, tunnel_of, tunnel_token
from pos.online.door import KEY_FILE, KNOCK_FILE, PATH, Door
from pos.online.tunnel import STATUS_FILE, TOKEN_FILE, digest_of, mark_of
from pos.online.wayin import WayIn, clean_address, wayin_from_env

from .hub import MINUTE, NOW, PUSH_KEY, Hub
from .orders import order, row

TYPED_KEY = "typed-in-the-app-key-for-pushes-0001"
OTHER_KEY = "another-key-for-pushes-typed-later-2"
"""Nobody's keys."""
TUNNEL = "6ff42ae2-765d-4adf-8112-31c55c1551ef"
ADDRESS = "orders.example.com"
PUBLIC = "93.184.215.14"
"""An address on the internet, as a name in these tests leads to one. Nothing is sent to it."""


def token_of(tunnel: str = TUNNEL, secret: bytes = b"made up for a test, nobody's secret") -> str:
    """A tunnel's token as Cloudflare makes one: its account, the tunnel's id and its secret, as one word."""
    held = {"a": "0" * 32, "t": tunnel, "s": base64.b64encode(secret).decode()}
    return base64.b64encode(json.dumps(held).encode()).decode()


TOKEN = token_of()


def lunch(number: int = 301) -> dict:
    return order(number, [row("Sweet & Sour Chicken", 2)])


# --- the two keys --------------------------------------------------------------------------------------------------


def test_the_token_is_found_in_the_command_cloudflare_shows_and_put_together_when_a_paste_broke_it():
    assert tunnel_token(TOKEN) == TOKEN
    assert tunnel_token(f"  sudo cloudflared service install {TOKEN}\n") == TOKEN
    assert tunnel_token(f"docker run cloudflare/cloudflared:latest tunnel --no-autoupdate run --token {TOKEN}") == TOKEN
    assert tunnel_token(f"{TOKEN[:60]}\n{TOKEN[60:]}\n") == TOKEN, "a token alone that picked up a line end"
    for pasted in ("", "   ", "sudo cloudflared service install", "too-short", f"{TOKEN} {TOKEN}x", f"{TOKEN}!"):
        with pytest.raises(ValueError) as said:
            tunnel_token(pasted)
        assert TOKEN not in str(said.value), "what was pasted is never said back"
    with pytest.raises(ValueError, match="no token was typed"):
        tunnel_token(" \n ")


def test_the_tunnel_s_id_is_read_out_of_its_token_and_a_token_that_reads_otherwise_is_kept_all_the_same():
    assert tunnel_of(TOKEN) == "6ff42ae2"
    assert tunnel_of(TOKEN.rstrip("=")) == "6ff42ae2", "copied without its last characters of padding"
    odd = "A" * 60  # it is one long word, and nothing is in it
    assert tunnel_of(odd) == "" and tunnel_of("not base64 at all !!") == ""
    assert tunnel_of(base64.b64encode(b'{"t": "../../etc"}').decode()) == "", "only an id is shown"
    keys = HubKeys()
    view = keys.set(ONLINE_TUNNEL, {"key": odd}, by="Mike")
    assert view["set"] is True and view["shown"] == {"tunnel": ""} and keys.data(ONLINE_TUNNEL)["key"] == odd


def test_both_keys_are_kept_like_the_rest_sealed_never_told_back_and_the_app_s_word_over_the_hub_s_file():
    keys = HubKeys(environ={"POS_GLORIAFOOD_PUSH_KEY": PUSH_KEY, "POS_TUNNEL_TOKEN": TOKEN})
    push, tunnel = keys.view(ONLINE_PUSH), keys.view(ONLINE_TUNNEL)
    assert (push["set"], push["source"], push["ending"]) == (True, "hub", PUSH_KEY[-4:])
    assert (tunnel["set"], tunnel["source"], tunnel["ending"], tunnel["shown"]) == (
        True,
        "hub",
        "",
        {"tunnel": "6ff42ae2"},
    )
    other = token_of("0a1b2c3d-0000-4000-8000-000000000000", b"another made-up secret for a test!!")
    typed = keys.set(ONLINE_TUNNEL, {"key": f"cloudflared service install {other}"}, by="Mike")
    assert (typed["source"], typed["shown"], typed["by"]) == ("app", {"tunnel": "0a1b2c3d"}, "Mike")
    assert other not in str(typed) and other.encode() not in keys.store.all()[ONLINE_TUNNEL].sealed
    assert keys.data(ONLINE_TUNNEL)["key"] == other
    keys.set(ONLINE_PUSH, {"key": f" {TYPED_KEY}\n"}, by="Mike")
    env = keys.environ()
    assert (env["POS_GLORIAFOOD_PUSH_KEY"], env["POS_TUNNEL_TOKEN"]) == (TYPED_KEY, other)
    keys.remove(ONLINE_PUSH, by="Mike")
    assert keys.data(ONLINE_PUSH) is None and "POS_GLORIAFOOD_PUSH_KEY" not in keys.environ()
    assert keys.view(ONLINE_PUSH)["removed"] is True
    for short in ("", "fifteen-letters", "with-a-sign-that-no-key-has-in-it!"):
        with pytest.raises(ValueError):
            keys.set(ONLINE_PUSH, {"key": short}, by="Mike")


# --- handing over --------------------------------------------------------------------------------------------------


def folders(tmp_path):
    door, tunnel = tmp_path / "door", tmp_path / "tunnel"
    door.mkdir()
    tunnel.mkdir()
    return door, tunnel


def test_the_door_is_handed_the_key_s_sha_and_not_the_key_and_the_tunnel_its_token_for_the_hub_s_user_alone(tmp_path):
    door, tunnel = folders(tmp_path)
    wayin = WayIn(door, tunnel)
    assert wayin.about()["door"] is None, "nothing was handed yet"
    wayin.hand(TYPED_KEY, TOKEN)
    left = (door / KEY_FILE).read_text()
    assert json.loads(left) == {"sha256": digest_of(TYPED_KEY)} and TYPED_KEY not in left
    assert (tunnel / TOKEN_FILE).read_text() == TOKEN
    assert stat.S_IMODE((tunnel / TOKEN_FILE).stat().st_mode) == 0o600
    assert stat.S_IMODE((door / KEY_FILE).stat().st_mode) == 0o600
    assert sorted(p.name for p in door.iterdir()) == [KEY_FILE], "nothing is left lying beside it"
    assert (wayin.about()["door"], wayin.about()["tunnel_told"]) == (True, True)
    wayin.hand(None, None)
    assert json.loads((door / KEY_FILE).read_text()) == {"sha256": None}, "the door is told that there is none"
    assert not (tunnel / TOKEN_FILE).exists()
    wayin.hand(None, None)  # and again, with nothing to take away


def test_a_machine_without_the_folders_hands_nothing_and_one_that_cannot_write_says_so_without_the_key(
    tmp_path, caplog
):
    nowhere = wayin_from_env({"POS_DOOR_DIR": str(tmp_path / "none"), "POS_TUNNEL_DIR": str(tmp_path / "none2")})
    nowhere.hand(TYPED_KEY, TOKEN)
    assert nowhere.about() == {
        "door": None,
        "tunnel_told": None,
        "tunnel": {"there": False, "state": "off", "since_ms": None, "reason": None, "said": "", "version": ""},
    }
    assert not (tmp_path / "none").exists()
    door, tunnel = folders(tmp_path)
    (door / KEY_FILE).mkdir()  # something is in the way
    (tunnel / TOKEN_FILE).mkdir()
    (tunnel / TOKEN_FILE / "x").write_text("")
    wayin = WayIn(door, tunnel)
    with caplog.at_level(logging.DEBUG):
        wayin.hand(TYPED_KEY, TOKEN)
        wayin.hand(None, None)
    assert (wayin.about()["door"], wayin.about()["tunnel_told"]) == (False, False)
    assert "could not be told" in caplog.text
    assert TYPED_KEY not in caplog.text and TOKEN not in caplog.text


# --- the door ------------------------------------------------------------------------------------------------------


class Street:
    """The door as the tests reach it, with a hub behind it and the folder the API leaves its word in. With
    `wayin`, the hub's way in reaches this door when it asks what was turned away."""

    def __init__(self, hub: Hub, folder, *, key: str | None = None, wayin: WayIn | None = None) -> None:
        self.hub = hub
        inside = httpx.AsyncClient(transport=httpx.ASGITransport(app=hub.client.app))
        self.door = Door(
            to="http://api:8000", key=key, told=folder / KEY_FILE, knocks=folder / KNOCK_FILE, client=inside
        )
        self.client = TestClient(self.door)
        if wayin is not None:
            wayin._client = httpx.AsyncClient(transport=httpx.ASGITransport(app=self.door))

    def heard(self) -> None:
        """The hub's minute came round: it asks the door what it turned away."""
        asyncio.run(hear_door(self.hub.client.app))

    def push(self, *orders: dict, key: str | None) -> httpx.Response:
        body = json.dumps({"count": len(orders), "orders": list(orders)})
        headers = {"Content-Type": "application/json"} | ({} if key is None else {"Authorization": key})
        return self.client.post(PATH, content=body, headers=headers)


def test_a_key_typed_in_the_app_opens_the_door_at_once_and_one_removed_shuts_it_with_no_restart(tmp_path):
    door, tunnel = folders(tmp_path)
    clock = [NOW]
    wayin = WayIn(door, tunnel, now=lambda: clock[0])
    hub = Hub(keys=HubKeys(), wayin=wayin)
    street = Street(hub, door, wayin=wayin)
    street.door._now = lambda: hub.clock
    assert street.push(lunch(), key=TYPED_KEY).status_code == 404, "shut: the hub has no key for pushes"
    auth = hub.manager()
    typed = hub.client.put("/hub/keys/online_push", json={"key": TYPED_KEY}, headers=auth)
    assert typed.status_code == 200 and TYPED_KEY not in typed.text
    assert typed.json()["way_in"]["door"] is True
    assert hub.status()["push"]["configured"] is True
    answer = street.push(lunch(), key=TYPED_KEY)
    assert (answer.status_code, answer.json()) == (200, {"received": 1})
    assert hub.order(301)["fields"]["order_no"] == 1 and hub.inbox.get("gloriafood", "301").via == "push"
    assert (
        street.push(lunch(302), key=OTHER_KEY).status_code == 401
        and street.push(lunch(302), key=None).status_code == 401
    )
    # replaced: the old key opens nothing from that moment
    hub.clock += MINUTE
    assert hub.client.put("/hub/keys/online_push", json={"key": OTHER_KEY}, headers=auth).status_code == 200
    assert street.push(lunch(302), key=TYPED_KEY).status_code == 401
    assert street.push(lunch(302), key=OTHER_KEY).status_code == 200
    street.heard()  # the door turned the old key away by itself, and says so when the hub asks
    assert hub.status()["push"]["refused"] == {"at_ms": NOW + MINUTE, "reason": "it carried the wrong key", "count": 3}
    # removed: shut again, for the right key too
    assert hub.client.delete("/hub/keys/online_push", headers=auth).status_code == 200
    assert street.push(lunch(303), key=OTHER_KEY).status_code == 404
    assert hub.status()["push"]["configured"] is False and hub.client.get("/orders/gf-303").status_code == 404


def test_a_door_that_was_told_nothing_goes_by_the_hub_s_own_file_and_what_the_api_says_stands_over_it(tmp_path):
    door, _ = folders(tmp_path)
    street = Street(Hub(push=True), door, key=PUSH_KEY)  # set up with hubctl, before the API said a word
    assert street.push(lunch(), key=PUSH_KEY).status_code == 200
    (door / KEY_FILE).write_text(json.dumps({"sha256": None}))  # removed in the app
    assert street.push(lunch(302), key=PUSH_KEY).status_code == 404
    (door / KEY_FILE).unlink()
    assert street.push(lunch(302), key=PUSH_KEY).status_code == 200, "nothing said again: the hub's own file"


def test_a_door_that_cannot_read_what_it_was_told_stays_shut(tmp_path):
    door, _ = folders(tmp_path)
    street = Street(Hub(push=True), door, key=PUSH_KEY)
    for nonsense in ("", "not json", "[]", '{"sha256": "abc"}', '{"sha256": 7}', json.dumps({"sha256": "G" * 64})):
        (door / KEY_FILE).write_text(nonsense)
        assert street.push(lunch(), key=PUSH_KEY).status_code == 404, nonsense
    assert street.hub.inbox.since(0) == []


def test_the_door_reads_the_body_of_a_push_only_when_it_carries_the_key_it_was_told_of(tmp_path):
    door, _ = folders(tmp_path)
    hub = Hub(push=True)
    calls: list[httpx.Request] = []

    class Inside(httpx.AsyncBaseTransport):
        def __init__(self) -> None:
            self._api = httpx.ASGITransport(app=hub.client.app)

        async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
            calls.append(request)
            return await self._api.handle_async_request(request)

    (door / KEY_FILE).write_text(json.dumps({"sha256": digest_of(PUSH_KEY)}))
    client = TestClient(Door(told=door / KEY_FILE, client=httpx.AsyncClient(transport=Inside())))
    body = json.dumps({"count": 1, "orders": [lunch()]})
    assert client.post(PATH, content=body, headers={"Authorization": "a stranger"}).status_code == 401
    assert client.post(PATH, content=body, headers={"Authorization": f" {PUSH_KEY} "}).status_code == 200
    assert [len(call.content) for call in calls] == [len(body)], "the stranger's never went inside"


# --- how the tunnel stands -----------------------------------------------------------------------------------------


def says(tunnel, **told) -> None:
    told = {"state": "connected", "since_ms": NOW - 5_000, "mark": mark_of(TOKEN), "beat_ms": NOW, **told}
    (tunnel / STATUS_FILE).write_text(json.dumps(told))


def test_the_api_reads_how_the_tunnel_stands_and_takes_nothing_of_it_but_what_it_knows(tmp_path):
    door, tunnel = folders(tmp_path)
    clock = [NOW]
    wayin = WayIn(door, tunnel, now=lambda: clock[0])
    gone = {"there": False, "state": "off", "since_ms": None, "reason": None, "said": "", "version": ""}
    assert wayin.tunnel() == gone, "no tunnel program has said anything"
    wayin.hand(PUSH_KEY, TOKEN)
    says(tunnel, version="2026.3.0", reason="refused", said="left over from before", extra={"anything": "else"})
    assert wayin.tunnel() == {
        "there": True,
        "state": "connected",
        "since_ms": NOW - 5_000,
        "reason": None,
        "said": "",
        "version": "2026.3.0",
    }
    says(tunnel, state="failing", reason="refused", said="Unauthorized: Invalid tunnel secret\x07\n" + "x" * 500)
    failing = wayin.tunnel()
    assert (failing["state"], failing["reason"]) == ("failing", "refused")
    assert failing["said"].startswith("Unauthorized: Invalid tunnel secret") and len(failing["said"]) == 200
    assert "\x07" not in failing["said"] and "\n" not in failing["said"]
    says(tunnel, state="failing", reason="something new", said=7)
    assert (wayin.tunnel()["reason"], wayin.tunnel()["said"]) == (None, "")
    says(tunnel, state="dancing")
    assert wayin.tunnel()["state"] == "starting", "a word the API does not know is not passed on"
    # its word is about the token before this one: it has not looked at the new one yet
    says(tunnel, mark=mark_of(token_of("0a1b2c3d-0000-4000-8000-000000000000")))
    assert (wayin.tunnel()["state"], wayin.tunnel()["since_ms"]) == ("starting", None)
    wayin.hand(PUSH_KEY, None)
    assert wayin.tunnel()["state"] == "off"
    says(tunnel, state="off", mark="")
    assert wayin.tunnel() == {**gone, "there": True, "since_ms": NOW - 5_000}
    # silence: the tunnel's program is not running
    clock[0] += 46_000
    assert wayin.tunnel() == gone
    for nonsense in ("", "{", "[1, 2]", '"connected"', json.dumps({"state": "connected", "beat_ms": "now"})):
        (tunnel / STATUS_FILE).write_text(nonsense)
        assert wayin.tunnel() == gone, nonsense


# --- on the wire ---------------------------------------------------------------------------------------------------


class _Body(httpx.AsyncByteStream):
    def __init__(self, body: bytes) -> None:
        self._body = body

    async def __aiter__(self):
        yield self._body


def served(answer: httpx.Response) -> httpx.Response:
    """An answer written down in a test, as a server sends it: one of its own for each call, still to be
    read. (One made with `json=` or `text=` is read already, and can be read that way once.)"""
    if not answer.is_stream_consumed:
        return answer
    return httpx.Response(answer.status_code, headers=answer.headers, stream=_Body(answer.content))


class World(httpx.AsyncBaseTransport):
    """Everything the hub can reach when it knocks: its own door, and the internet. `leads` says what each
    name on the internet leads to: the hub's door (`door`), or an answer of somebody else's."""

    def __init__(self, door: Door | None, leads: dict[str, object] | None = None) -> None:
        self._door = httpx.ASGITransport(app=door) if door is not None else None
        self.leads = leads or {}
        self.dead: set[str] = set()  # addresses at which nothing listens
        self.calls: list[httpx.Request] = []

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        if request.url.host in self.dead:
            raise httpx.ConnectError("nothing listens there")
        self.calls.append(request)
        host, to = request.url.host, None
        if (request.url.scheme, host, request.url.port) == ("http", "door", 8090):
            to = "door"
        elif request.url.scheme == "https" and request.url.port is None:
            # the hub calls the address a name led to, and says the name (`WayIn._outside`)
            to = self.leads.get(request.headers.get("host", ""))
        if to == "door" and self._door is not None:
            return await self._door.handle_async_request(request)
        if callable(to):  # an answer made anew for each call
            to = to()
        if isinstance(to, httpx.Response):
            return served(to)
        if isinstance(to, Exception):
            raise to
        raise httpx.ConnectError("nothing answers there")


class Wired:
    """A hub with a door and a tunnel's folder, a manager signed in, and a world to knock in."""

    def __init__(self, tmp_path, *, door: bool = True, leads: dict[str, object] | None = None, **hub) -> None:
        self.door_dir, self.tunnel_dir = folders(tmp_path)
        self.world = World(None)
        self.dns: dict[str, list[str]] = {}  # where a name leads; any other leads to `PUBLIC`

        async def resolve(name: str) -> list[str]:
            return self.dns.get(name, [PUBLIC])

        self.wayin = WayIn(
            self.door_dir, self.tunnel_dir, client=httpx.AsyncClient(transport=self.world), resolve=resolve
        )
        self.hub = Hub(keys=HubKeys(), wayin=self.wayin, **hub)
        if door:
            inside = httpx.AsyncClient(transport=httpx.ASGITransport(app=self.hub.client.app))
            self.inside: list[httpx.Request] = []  # what the door handed on to the API

            async def seen(request: httpx.Request) -> None:
                self.inside.append(request)

            inside.event_hooks["request"].append(seen)
            self.door = Door(
                to="http://api:8000",
                told=self.door_dir / KEY_FILE,
                knocks=self.door_dir / KNOCK_FILE,
                client=inside,
            )
            self.world._door = httpx.ASGITransport(app=self.door)
        self.world.leads = leads if leads is not None else {ADDRESS: "door"}
        self.auth = self.hub.manager()

    def put(self, path: str, body: dict) -> httpx.Response:
        return self.hub.client.put(path, json=body, headers=self.auth)

    def tried(self) -> dict:
        answer = self.hub.client.post("/hub/online/push/try", headers=self.auth)
        assert answer.status_code == 200, answer.text
        return answer.json()["tried"]


def test_the_way_in_is_a_manager_s_and_nobody_else_s(tmp_path):
    wired = Wired(tmp_path)
    api = wired.hub.client
    session = api.post("/admin/session", json={"device": "t1", "pin": "1111", "power": "take_tables"})
    server = {"authorization": f"Bearer {session.json()['token']}"}
    for headers, refused in (({}, 401), (server, 403)):
        assert api.put("/hub/keys/online_push", json={"key": TYPED_KEY}, headers=headers).status_code == refused
        assert api.put("/hub/keys/online_tunnel", json={"key": TOKEN}, headers=headers).status_code == refused
        assert api.delete("/hub/keys/online_tunnel", headers=headers).status_code == refused
        assert api.put("/hub/online/push/address", json={"address": ADDRESS}, headers=headers).status_code == refused
        assert api.post("/hub/online/push/try", headers=headers).status_code == refused
    assert not (wired.door_dir / KEY_FILE).exists() and not (wired.tunnel_dir / TOKEN_FILE).exists()
    assert wired.world.calls == []


def test_a_manager_types_the_tunnel_s_token_and_the_tunnel_is_handed_it_and_no_answer_has_it(tmp_path):
    wired = Wired(tmp_path)
    typed = wired.put("/hub/keys/online_tunnel", {"key": f"sudo cloudflared service install {TOKEN}"})
    assert typed.status_code == 200 and TOKEN not in typed.text
    mine = next(key for key in typed.json()["keys"] if key["name"] == "online_tunnel")
    assert (mine["set"], mine["source"], mine["shown"], mine["ending"], mine["by"]) == (
        True,
        "app",
        {"tunnel": "6ff42ae2"},
        "",
        "Mike",
    )
    assert (wired.tunnel_dir / TOKEN_FILE).read_text() == TOKEN
    way = typed.json()["way_in"]
    assert way["tunnel_told"] is True and way["tunnel"]["state"] == "off", "no tunnel program has spoken"
    says(wired.tunnel_dir, beat_ms=wired.hub.clock)  # the tunnel's program found it and reached Cloudflare
    wired.wayin._now = lambda: wired.hub.clock
    seen = wired.hub.client.get("/hub/keys", headers=wired.auth).json()["way_in"]["tunnel"]
    assert (seen["there"], seen["state"], seen["since_ms"]) == (True, "connected", NOW - 5_000)
    assert wired.hub.status()["push"]["tunnel"] == {
        "there": True,
        "state": "connected",
        "since_ms": NOW - 5_000,
        "reason": None,
    }
    refused = wired.put("/hub/keys/online_tunnel", {"key": "sudo cloudflared service install"})
    assert refused.status_code == 422 and "tunnel's token" in refused.json()["detail"]["message"]
    assert (wired.tunnel_dir / TOKEN_FILE).read_text() == TOKEN, "a refusal changes nothing"
    removed = wired.hub.client.delete("/hub/keys/online_tunnel", headers=wired.auth)
    assert removed.status_code == 200 and not (wired.tunnel_dir / TOKEN_FILE).exists()
    assert removed.json()["way_in"]["tunnel"]["state"] == "off"


def test_the_address_gloriafood_sends_to_is_remembered_as_a_name_and_nothing_else(tmp_path):
    wired = Wired(tmp_path)
    assert wired.hub.client.get("/hub/keys", headers=wired.auth).json()["way_in"]["address"] == ""
    for typed in (ADDRESS, f"https://{ADDRESS}/online/push", "  HTTPS://Orders.Example.com/ ", f"http://{ADDRESS}"):
        saved = wired.put("/hub/online/push/address", {"address": typed})
        assert saved.status_code == 200 and saved.json()["way_in"]["address"] == ADDRESS, typed
    for typed in ("localhost", "10.27.1.5", "orders.example.com:8443", "door", "a b.example.com", "x" * 400, "-a.com"):
        refused = wired.put("/hub/online/push/address", {"address": typed})
        assert refused.status_code == 422 and refused.json()["detail"]["error"] == "bad_value", typed
        assert typed not in refused.text or typed == "door"
    assert wired.hub.client.get("/hub/keys", headers=wired.auth).json()["way_in"]["address"] == ADDRESS
    assert wired.put("/hub/online/push/address", {"address": " "}).json()["way_in"]["address"] == ""
    assert clean_address("pos.restaurant.co.uk/online/push") == "pos.restaurant.co.uk"


def test_the_hub_knocks_at_its_door_and_from_outside_and_no_key_goes_anywhere_and_nothing_is_counted(tmp_path, caplog):
    wired = Wired(tmp_path)
    assert wired.hub.client.post("/hub/online/push/try", headers=wired.auth).json()["detail"]["error"] == "no_key"
    wired.put("/hub/keys/online_push", {"key": TYPED_KEY})
    assert wired.tried() == {"door": {"ok": True, "reason": None, "code": 401}, "outside": None}
    wired.put("/hub/online/push/address", {"address": ADDRESS})
    with caplog.at_level(logging.DEBUG):
        tried = wired.tried()
    assert tried == {
        "door": {"ok": True, "reason": None, "code": 401},
        "outside": {
            "address": ADDRESS,
            "ok": True,
            "reason": None,
            "code": 401,
            "url": f"https://{ADDRESS}/online/push",
        },
    }
    sent = [(str(call.url), call.headers["authorization"]) for call in wired.world.calls]
    # from outside the hub calls the address the name led to when it looked, under the name
    assert [url for url, _ in sent] == ["http://door:8090/online/push"] * 2 + [f"https://{PUBLIC}/online/push"]
    outside = wired.world.calls[-1]
    assert (outside.headers["host"], outside.extensions["sni_hostname"]) == (ADDRESS, ADDRESS)
    words = [word for _, word in sent]
    assert len(set(words)) == 3 and all(word.startswith("try-") and TYPED_KEY not in word for word in words)
    assert all(TYPED_KEY.encode() not in call.content for call in wired.world.calls)
    assert all(word not in caplog.text for word in words), "a try is not written in the log"
    status = wired.hub.status()
    assert status["push"]["refused"] is None and status["push"]["pushed_ms"] is None, "a try counts as no push"
    assert status["trouble"] == [] and wired.hub.inbox.since(0) == []
    # each try went through the door once, with nothing in it
    assert [(call.headers["authorization"], call.content) for call in wired.inside] == [(word, b"") for word in words]
    left = (wired.door_dir / KNOCK_FILE).read_text()
    assert all(word not in left for word in words), "the door is left the SHA-256 of a try, not its word"
    # the word of a try is good once, and is no key: somebody who saw one gets nowhere with it, at the door
    # (which hands it on no second time) or behind it
    street = TestClient(wired.door)
    replayed = street.post(PATH, content="{}", headers={"Authorization": words[-1]})
    assert (replayed.status_code, replayed.json()) == (401, {"error": "refused"}) and len(wired.inside) == 3
    made_up = street.post(PATH, content="{}", headers={"Authorization": "try-" + "A" * 43})
    assert made_up.status_code == 401 and len(wired.inside) == 3, "a word that only looks like a try"
    again = wired.hub.push(lunch(), key=words[-1])
    assert again.status_code == 401 and wired.hub.status()["push"]["refused"]["count"] == 1
    assert wired.hub.push(lunch(), key=TYPED_KEY).status_code == 200


def test_a_try_is_handed_on_for_half_a_minute_and_no_longer(tmp_path):
    wired = Wired(tmp_path)
    wired.put("/hub/keys/online_push", {"key": TYPED_KEY})
    clock = [NOW]
    wired.wayin._now = wired.door._now = lambda: clock[0]
    word = wired.hub.online.expect()
    wired.wayin._tell_words(word)
    clock[0] += 30_001
    street = TestClient(wired.door)
    late = street.post(PATH, content="{}", headers={"Authorization": word})
    assert late.status_code == 401 and wired.inside == [], "too late: the door turned it away by itself"
    # and what the door is told of holds no more than the tries still good
    for _ in range(20):
        wired.wayin._tell_words(wired.hub.online.expect())
    told = json.loads((wired.door_dir / KNOCK_FILE).read_text())
    assert len(told["knocks"]) == 8 and all(one["until_ms"] == clock[0] + 30_000 for one in told["knocks"])
    clock[0] += 30_001
    wired.wayin._tell_words()
    assert json.loads((wired.door_dir / KNOCK_FILE).read_text())["knocks"] == []


def test_what_a_try_says_when_the_door_or_the_way_in_from_outside_does_not_lead_to_this_hub(tmp_path):
    elsewhere = httpx.Response(401, json={"error": "refused"})  # another hub's door, by the look of it
    wired = Wired(
        tmp_path,
        leads={
            ADDRESS: "door",
            "other.example.com": elsewhere,
            "login.example.com": httpx.Response(401, text="Sign in"),
            "down.example.com": httpx.Response(530, text="error code: 1033"),
            "bad.example.com": httpx.Response(502, text="Bad gateway"),
            "lost.example.com": httpx.Response(404),
            "wall.example.com": httpx.Response(403, text="Forbidden"),
            "moved.example.com": httpx.Response(301, headers={"location": "https://evil.example.org/online/push"}),
            "odd.example.com": httpx.Response(200, json={"received": 0}),
            "slow.example.com": httpx.ReadTimeout("too late"),
        },
    )
    wired.put("/hub/keys/online_push", {"key": TYPED_KEY})

    def outside(host: str) -> tuple:
        assert wired.put("/hub/online/push/address", {"address": host}).status_code == 200
        tried = wired.tried()
        assert tried["door"]["ok"] is True
        return tried["outside"]["ok"], tried["outside"]["reason"], tried["outside"]["code"]

    assert outside(ADDRESS) == (True, None, 401)
    assert outside("other.example.com") == (False, "elsewhere", 401)
    assert outside("login.example.com") == (False, "elsewhere", 401)
    assert outside("down.example.com") == (False, "tunnel_down", 530)
    assert outside("bad.example.com") == (False, "tunnel_down", 502)
    assert outside("lost.example.com") == (False, "not_routed", 404)
    assert outside("wall.example.com") == (False, "blocked", 403)
    assert outside("moved.example.com") == (False, "redirect", 301)
    assert outside("odd.example.com") == (False, "other", 200)
    assert outside("slow.example.com") == (False, "late", None)
    assert outside("nobody.example.com") == (False, "no_answer", None)
    assert not any(call.url.host == "evil.example.org" for call in wired.world.calls), "a redirect is not followed"
    assert not any(call.headers["host"] == "evil.example.org" for call in wired.world.calls)
    assert wired.hub.status()["push"]["refused"] is None
    # a name nobody knows, and one whose first address does not answer while its second does
    wired.dns["gone.example.com"] = []
    assert outside("gone.example.com") == (False, "no_answer", None)
    wired.world.leads["two.example.com"] = "door"
    wired.world.dead = {"198.41.0.4"}
    wired.dns["two.example.com"] = ["198.41.0.4", PUBLIC]
    assert outside("two.example.com") == (True, None, 401)


@pytest.mark.parametrize(
    "leads",
    [
        ["127.0.0.1"],
        ["127.8.8.8"],
        ["10.27.1.20"],
        ["172.19.1.179"],
        ["192.168.1.1"],
        ["169.254.169.254"],
        ["100.64.0.9"],
        ["0.0.0.0"],
        ["224.0.0.251"],
        ["::1"],
        ["fe80::1%eth0"],
        ["fd12:3456::1"],
        ["::ffff:192.168.1.1"],
        ["64:ff9b::a00:5"],
        ["2002:a00:5::1"],
        [PUBLIC, "172.17.0.1"],
        ["door"],
    ],
)
def test_the_hub_does_not_knock_at_a_name_that_leads_inside_a_building(tmp_path, leads):
    """`orders.example.com` is a name on the internet, and whoever keeps the name says where it leads: to
    the hub itself, a printer, the router, a cloud's pages about itself. The hub looks first and knocks at
    nothing that is not on the internet; the manager is told so."""
    wired = Wired(tmp_path)
    wired.put("/hub/keys/online_push", {"key": TYPED_KEY})
    wired.put("/hub/online/push/address", {"address": ADDRESS})
    wired.dns[ADDRESS] = leads
    tried = wired.tried()
    assert tried["door"]["ok"] is True
    assert tried["outside"] == {
        "address": ADDRESS,
        "ok": False,
        "reason": "inside",
        "code": None,
        "url": f"https://{ADDRESS}/online/push",
    }
    assert [call.url.host for call in wired.world.calls] == ["door"], "nothing was called but its own door"


def test_which_addresses_are_on_the_internet():
    for outside in ("93.184.215.14", "8.8.8.8", "1.1.1.1", "2606:4700:4700::1111", "2001:4860:4860::8888"):
        assert on_the_internet(outside), outside
    for inside in ("", "example.com", "10.0.0.1", "192.0.2.1", "198.18.0.1", "255.255.255.255", "ff02::1", "::"):
        assert not on_the_internet(inside), inside


def test_a_try_says_when_the_door_is_not_running_or_is_shut_and_then_knocks_nowhere_else(tmp_path):
    wired = Wired(tmp_path, door=False)
    wired.put("/hub/keys/online_push", {"key": TYPED_KEY})
    wired.put("/hub/online/push/address", {"address": ADDRESS})
    assert wired.tried() == {"door": {"ok": False, "reason": "no_answer", "code": None}, "outside": None}
    assert [call.url.host for call in wired.world.calls] == ["door"]
    # a door that was not told the key (its folder could not be written) is shut, and the try says so
    shut = Wired(tmp_path / "second") if (tmp_path / "second").mkdir() is None else None
    shut.put("/hub/keys/online_push", {"key": TYPED_KEY})
    (shut.door_dir / KEY_FILE).write_text(json.dumps({"sha256": None}))
    assert shut.tried()["door"] == {"ok": False, "reason": "shut", "code": 404}
    assert knocked_at_door({"code": 502, "refused": False}, False) == {"ok": False, "reason": "api", "code": 502}
    assert knocked_at_door({"code": 401, "refused": True}, False)["reason"] == "other", "refused, but not by this hub"
    assert knocked_outside({"code": 401, "refused": True, "late": False, "url": "u"}, False)["reason"] == "elsewhere"


def test_a_hub_set_up_in_its_terminal_goes_on_as_it_did_and_the_app_can_take_over(tmp_path):
    door, tunnel = folders(tmp_path)
    keys = HubKeys(environ={"POS_GLORIAFOOD_PUSH_KEY": PUSH_KEY, "POS_TUNNEL_TOKEN": TOKEN})
    wayin = WayIn(door, tunnel)
    hub = Hub(push=True, keys=keys, wayin=wayin)
    from pos.api.keys import hand_way_in

    hand_way_in(hub.client.app)  # as the hub starts
    assert json.loads((door / KEY_FILE).read_text()) == {"sha256": digest_of(PUSH_KEY)}
    assert (tunnel / TOKEN_FILE).read_text() == TOKEN
    street = Street(hub, door, key=PUSH_KEY)
    assert street.push(lunch(), key=PUSH_KEY).status_code == 200
    seen = hub.client.get("/hub/keys", headers=hub.manager()).json()
    by_name = {key["name"]: key for key in seen["keys"]}
    assert (by_name["online_push"]["source"], by_name["online_tunnel"]["source"]) == ("hub", "hub")
    assert by_name["online_tunnel"]["shown"] == {"tunnel": "6ff42ae2"}
    # removed in the app: none is in force, though the hub's file still names both
    hub.client.delete("/hub/keys/online_tunnel", headers=hub.manager())
    hub.client.delete("/hub/keys/online_push", headers=hub.manager())
    assert not (tunnel / TOKEN_FILE).exists() and street.push(lunch(302), key=PUSH_KEY).status_code == 404
    # and told again in the terminal: hubctl takes the app's word off, and the hub's file is in force again
    keys.store.drop(ONLINE_PUSH)
    keys.store.drop(ONLINE_TUNNEL)
    hand_way_in(hub.client.app)  # what the hub does within the minute (`watch_keys`)
    assert (tunnel / TOKEN_FILE).read_text() == TOKEN and street.push(lunch(302), key=PUSH_KEY).status_code == 200


# --- what the hub's own calls to a name on the internet are made of ------------------------------------------------


def certificate(folder, names: list[str]) -> tuple[str, str]:
    """A certificate for `names` that signs itself, and its key, as files: (certificate, key)."""
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.x509.oid import NameOID

    key = ec.generate_private_key(ec.SECP256R1())
    who = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, names[0])])
    today = datetime.datetime.now(datetime.UTC)
    made = (
        x509.CertificateBuilder()
        .subject_name(who)
        .issuer_name(who)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(today - datetime.timedelta(days=1))
        .not_valid_after(today + datetime.timedelta(days=1))
        .add_extension(x509.SubjectAlternativeName([x509.DNSName(name) for name in names]), critical=False)
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .sign(key, hashes.SHA256())
    )
    cert_at, key_at = folder / "cert.pem", folder / "key.pem"
    cert_at.write_bytes(made.public_bytes(serialization.Encoding.PEM))
    key_at.write_bytes(
        key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    )
    return str(cert_at), str(key_at)


class ToHere(httpx.AsyncBaseTransport):
    """What the hub calls on the internet goes to a server on this machine instead, through httpx's own
    connections and as it was sent: the name it says, and the name it wants the connection made for."""

    def __init__(self, port: int, trusted: ssl.SSLContext) -> None:
        self._real, self._port = httpx.AsyncHTTPTransport(verify=trusted), port

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        request.url = request.url.copy_with(host="127.0.0.1", port=self._port)
        return await self._real.handle_async_request(request)

    async def aclose(self) -> None:
        await self._real.aclose()


def test_two_names_at_one_address_are_each_called_on_a_connection_made_for_that_name(tmp_path):
    """Two names behind one address (every Cloudflare Tunnel's are): a connection made and checked for the
    one is not used for a call to the other, which would be answered by whoever holds the first name's
    certificate (and by Cloudflare with 421)."""
    names = ["one.example.com", "two.example.com"]
    cert_at, key_at = certificate(tmp_path, names)
    made_for: dict[int, str] = {}  # the name each connection was made for, as the server was told (SNI)
    calls: list[tuple[int, str, str]] = []  # (connection, the name it was made for, the name the call says)

    async def answer(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        name = made_for.get(id(writer.get_extra_info("ssl_object")), "")
        try:
            while True:
                head = (await reader.readuntil(b"\r\n\r\n")).decode("latin-1").split("\r\n")
                said = {
                    k.strip().lower(): v.strip() for k, v in (line.split(":", 1) for line in head[1:] if ":" in line)
                }
                await reader.readexactly(int(said.get("content-length", "0")))
                calls.append((id(writer), name, said.get("host", "")))
                body = b'{"error": "refused"}'
                writer.write(b"HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\n")
                writer.write(b"Content-Length: %d\r\n\r\n%s" % (len(body), body))
                await writer.drain()
                if said.get("connection", "").lower() == "close":
                    break
        except (asyncio.IncompleteReadError, ConnectionError):
            pass
        finally:
            writer.close()

    async def scenario() -> list[dict]:
        serving = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        serving.load_cert_chain(cert_at, key_at)
        serving.sni_callback = lambda made, name, _: made_for.__setitem__(id(made), name or "")
        server = await asyncio.start_server(answer, "127.0.0.1", 0, ssl=serving)
        port = server.sockets[0].getsockname()[1]

        async def resolve(name: str) -> list[str]:
            return [PUBLIC]  # both names lead to the one address

        client = httpx.AsyncClient(transport=ToHere(port, ssl.create_default_context(cafile=cert_at)), timeout=5)
        wayin = WayIn(client=client, resolve=resolve)
        try:
            return [await wayin.knock(f"try-{n}", name) for n, name in enumerate(names)]
        finally:
            await wayin.close()
            server.close()
            await server.wait_closed()

    tried = asyncio.run(scenario())
    assert [(one["code"], one["refused"]) for one in tried] == [(401, True), (401, True)]
    assert [(made, said) for _, made, said in calls] == [(name, name) for name in names]
    assert len({connection for connection, _, _ in calls}) == 2


class Unending(httpx.AsyncByteStream):
    """An answer that goes on and on, and how much of it was taken."""

    def __init__(self, most: int = 50_000_000) -> None:
        self.taken, self.most, self.closed = 0, most, False

    async def __aiter__(self):
        while self.taken < self.most:
            self.taken += 65_536
            yield b"x" * 65_536

    async def aclose(self) -> None:
        self.closed = True


def test_only_the_start_of_what_answers_at_a_name_is_read(tmp_path):
    """Whatever answers at a name a manager typed may answer with anything: the hub takes the number and a
    few thousand bytes, enough for its own door's answer, and hangs up."""
    endless = Unending()
    refused = httpx.Response(401, json={"error": "refused"})
    world = World(None, {"big.example.com": lambda: httpx.Response(200, stream=endless), ADDRESS: refused})

    async def resolve(name: str) -> list[str]:
        return [PUBLIC]

    async def scenario() -> tuple[dict, dict, dict]:
        wayin = WayIn(client=httpx.AsyncClient(transport=world), resolve=resolve)
        try:
            return (
                await wayin.knock("try-1", "big.example.com"),
                await wayin.knock_twilio_outside("try-2", "big.example.com"),
                await wayin.knock("try-3", ADDRESS),
            )
        finally:
            await wayin.close()

    big, text, mine = asyncio.run(scenario())
    assert (big["code"], big["refused"], big["late"]) == (200, False, False)
    assert endless.taken <= 2 * 65_536 and endless.closed, f"{endless.taken:,} bytes were taken"
    assert text["code"] == 200
    assert (mine["code"], mine["refused"]) == (401, True), "the door's own answer is read whole"
    # and the hub asks for nothing packed: what unpacks is not counted by what comes
    assert {call.headers["accept-encoding"] for call in world.calls} == {"identity"}
