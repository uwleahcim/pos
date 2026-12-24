"""Which screens the hub takes calls from: each screen's own key (`pos.identity.screens`, docs/screens.md).

`ScreenGate` meets every call. A call that carries a good key (`x-pos-screen`) is a known screen's, and the
list is told it was heard from. A call whose key was taken back is turned away (401 `screen_revoked`),
whatever else it carries. A call without a key, or with one the hub did not sign, is turned away too (401
`not_enrolled`) once the location's rule says so (`screens.enrolled_only`), and is let through as before
until then, so a location enrolls its screens one by one with the hub running as it always has.

A key runs two weeks (`pos.identity.screens.SCREEN_TTL`), and **where the list is, the list says; where it is
not, the key's days say**: a screen the list has live is let through on a key that is in its last week or
has run out, and the answer carries a new key (`x-pos-screen-renewed`), which the app keeps and sends from
then on; a screen the list does not know (the cloud; a hub restored from an older backup) is turned away
once its key has run out (401 `screen_expired`), under the rule, as a screen without a key is. A revoked
screen's key is never made again, so it is good for two weeks at most where the list is not.

The answer that turns a screen away carries `x-pos-enroll`: `revoked`, `none`, `unknown` or `expired`. The
app reads the header, not the body: it forgets a key that is `revoked`, keeps one that is `unknown` or
`expired` (the other hub of the location may still take it, or make it again), and says on its sign-in
screen that it is not enrolled.

**Plain http** (docs/tls.md). The hub answers https too, with its own certificate under the location's
authority (`pos.tls`, `pos.serve`), and a screen reaches it that way once it has taken the authority
(`GET /screens/tls`). A second rule, `screens.encrypted_only`, turns a screen's call in plain http away
(403 `use_https`, with `x-pos-tls: required`), but for what a screen asks before it can speak https at all:
`/health`, `GET /screens/tls` and `GET /screens/me`. The door's calls (`/online/push`, `/twilio/...`) come
in plain http from the hub's own network and are let through, and so is `hubctl` with the terminal's key.
A hub that serves no https (no secret, a laptop) has no such rule: plain http is all it has.

What the gate never turns away, rule or no rule: `/health` (the hub's own checks and `hubctl` ask it),
`POST /admin/session` and `POST /screens/enroll` (how a screen without a key gets one: a manager's PIN, typed
on that screen), `GET /screens/me` (what the hub makes of this screen's key), GloriaFood's pushes
(`/online/push`) and Twilio's calls (`/twilio/...`), which come from the door with keys of their own, the
web dashboard's page and its files (`/dashboard`, `/dashboard/...`: they hold nothing of the restaurant, and
every call the page makes meets the gate like any other; `pos.api.dashboard`), and `OPTIONS`, which a
browser sends before it sends anything. A manager's session alone opens none of the rest
on a screen that is not enrolled: the gate stands before every route.

The routes, all a manager's but the last:

- `POST /screens/enroll {device}`: this screen's key. Its name is the device name the app sends everywhere
  else. Another live screen of the same name is this screen enrolled again, and its old key is taken back.
- `GET /screens`: the list, with `this` on the line of the screen asking, the `unenrolled` names the hub hears
  from without a key (`pos.devices`), the rule, and whether the hub keeps the keys past a restart (`kept`).
- `POST /screens/{screen_id}/revoke`: a key taken back. Not this screen's own (409 `this_screen`): a manager
  enrolls it again instead, which takes the old key back the same way.
- `PUT /screens/rule {enrolled_only}`: the rule. Turned on only from a screen that is enrolled (409
  `this_screen_first`), or from the terminal, so the hand that turns it on is not turned away by it.
- `GET /screens/me`: what the hub makes of this screen's key, whether this hub has the screen on its list
  (`listed`: where it does not, the key is not made again here), the rules, and the hub's `tls`. Anybody's.
- `GET /screens/tls`: the location's authority, its fingerprint and the https port (`pos.tls.HubTls.answer`),
  or 404 `no_tls` from a hub that serves plain http alone. Anybody's: it is what a screen trusts from then on.
"""

from __future__ import annotations

import logging
import re
import time
from contextvars import ContextVar
from typing import Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Request
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool
from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Receive, Scope, Send

from ..devices import DevicesSeen
from ..identity.screens import NAME, Enrolled, EnrolledScreens, ScreenGrant, ScreenKeys, clean_screens, new_screen_id
from ..identity.tokens import Grant
from ..settings import SettingStore
from ..sync.pgstore import ReadOnlyError
from .answers import gives
from .answers.screens import ScreenEnrolled, ScreenRow, ScreensNow, ScreensRuleKept, ScreenStanding, TlsNow
from .auth import a_manager
from .settings import write_setting

log = logging.getLogger(__name__)

SCREEN = "x-pos-screen"
"""The header a screen's key is sent in."""
ENROLL = "x-pos-enroll"
"""The header on the answer that turns a screen away for want of a key: `revoked`, `none`, `unknown` or
`expired`."""
RENEWED = "x-pos-screen-renewed"
"""The header on an answer to a screen whose key is in its last week, or ran out, where the list has the
screen live: the key made again, which the screen sends from then on."""

TLS = "x-pos-tls"
"""The header on the answer that turns a call in plain http away: `required`."""

OPEN = frozenset(
    {"/health", "/admin/session", "/screens/enroll", "/screens/me", "/screens/tls", "/online/push", "/dashboard"}
)
OPEN_UNDER = ("/twilio/", "/dashboard/")
PLAIN_OPEN = frozenset({"/health", "/screens/me", "/screens/tls", "/online/push", "/dashboard"})
"""What plain http still reaches with `encrypted_only` on: what a screen asks before it can speak https, the
door's calls, which come from the hub's own network, and the web dashboard's page and files, which hold
nothing of the restaurant (`pos.api.dashboard`) and say in a browser what the rule asks."""

_state: ContextVar[tuple[str, ScreenGrant | None]] = ContextVar("pos_screen", default=("none", None))
"""What the call being answered carried: `ok` and the grant, else `none`, `unknown`, `revoked` or `expired`
and None."""

_warned: dict[str, float] = {}
_renewed: dict[str, float] = {}
WARN_EVERY = 3600.0
RULE_FRESH = 2.0
"""How long the gate goes on the rule it read last. The setting is read off the server's loop, on a thread,
as every read of the database is (tests/test_off_the_loop.py), and not for every call: a rule turned on at
the other hub holds here within this; one turned on at this hub holds at once (`write_rule`)."""


def screen_of() -> ScreenGrant | None:
    """The screen the call being answered came from, by its key: None for a call without a good one."""
    return _state.get()[1]


def _open(scope: Scope) -> bool:
    path = scope.get("path") or ""
    return scope.get("method") == "OPTIONS" or path in OPEN or path.startswith(OPEN_UNDER)


def _plain_open(scope: Scope) -> bool:
    path = scope.get("path") or ""
    return scope.get("method") == "OPTIONS" or path in PLAIN_OPEN or path.startswith(OPEN_UNDER)


def encrypted(scope: Scope) -> bool:
    """Whether the call came over https (`pos.serve`: the hub's https port)."""
    return scope.get("scheme") in ("https", "wss")


class ScreenGate:
    """Reads the call's key before anything else does (see the module). Plain ASGI, so the endpoint, in its
    own thread or not, runs inside the context this sets."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        state: Gating = scope["app"].state
        keys, screens = state.screen_keys, state.screens
        sent = next((raw.decode("latin-1") for name, raw in scope.get("headers") or () if name == SCREEN.encode()), "")
        token = sent.strip()
        standing, renewed = await _read_key(keys, screens, token)
        terminal = standing[1] is not None and standing[1].terminal
        if (
            not encrypted(scope)
            and getattr(state, "tls", None)
            and not terminal
            and not _plain_open(scope)
            and (await _rule(state))["encrypted_only"]
        ):
            await _use_https()(scope, receive, send)
            return
        if standing[0] != "ok" and not _open(scope):
            if standing[0] == "revoked" or await _enrolled_only(state):
                await _turned_away(standing[0])(scope, receive, send)
                return
            if standing[0] == "unknown":
                _warn(scope)
        mark = _state.set(standing)
        try:
            await self.app(scope, receive, _with_key(send, renewed) if renewed else send)
        finally:
            _state.reset(mark)


async def _read_key(
    keys: ScreenKeys, screens: EnrolledScreens, token: str
) -> tuple[tuple[str, ScreenGrant | None], str | None]:
    """`_standing`, on the server's loop while the list of screens has it at hand, and on a thread when it
    would ask the database (the list read again every few seconds, a screen's `seen_ms` written once a
    minute): a call to the database on the loop holds up every call and every screen's stream for as long
    as the database takes, and with every connection of the pool taken, for half a minute (audit of
    2026-12-09, second pass; tests/test_off_the_loop.py)."""
    grant = keys.read(token, run_out=True) if token else None
    if grant is not None and not grant.terminal and not screens.at_hand(grant.screen_id):
        return await run_in_threadpool(_standing, keys, screens, token)
    return _standing(keys, screens, token)


def _standing(
    keys: ScreenKeys, screens: EnrolledScreens, token: str
) -> tuple[tuple[str, ScreenGrant | None], str | None]:
    """What the call's key says, and the key made again where that is due (see the module). The terminal's
    key is nobody's on the list and is never made again: `hubctl` makes one for each command."""
    grant = keys.read(token, run_out=True) if token else None
    if grant is None or (grant.terminal and keys.ran_out(grant)):
        return ("unknown" if token else "none", None), None
    if grant.terminal:
        return ("ok", grant), None
    listed = screens.standing(grant.screen_id)
    if listed == "revoked":
        return ("revoked", None), None
    if listed is None:  # where the list is not, the key's days say
        return (("expired", None) if keys.ran_out(grant) else ("ok", grant)), None
    screens.heard(grant.screen_id)
    if not keys.due(grant):
        return ("ok", grant), None
    renewed, _ = keys.issue(grant.screen_id, grant.name)
    _say_renewed(grant, keys.left(grant))
    return ("ok", grant), renewed


def _with_key(send: Send, renewed: str) -> Send:
    """`send`, with the key made again on the answer's headers."""

    async def send_with_key(message: Any) -> None:
        if message["type"] == "http.response.start":
            message = {**message, "headers": [*(message.get("headers") or ()), (RENEWED.encode(), renewed.encode())]}
        await send(message)

    return send_with_key


def _say_renewed(grant: ScreenGrant, left: float) -> None:
    """One line an hour at most for each screen: a screen whose app is older than the renewed key sends the
    old one with every call, and is answered with a new one every time."""
    now = time.monotonic()
    if now - _renewed.get(grant.screen_id, -WARN_EVERY) < WARN_EVERY:
        return
    if len(_renewed) > 500:
        _renewed.clear()
    _renewed[grant.screen_id] = now
    log.info(
        "screen %s (%s): key made again; the old one had %.1f days left", grant.screen_id, grant.name, left / 86400
    )


class Ruling(Protocol):
    """What it takes of the hub (`app.state`) to say the screens' rules as they stand (`_rule`): its
    settings, and where the rules as last read are remembered."""

    screens_rule: tuple[dict[str, bool], float] | None
    settings: SettingStore


class Gating(Ruling, Protocol):
    """What the gate reads of the hub at every call (`ScreenGate`), with what the rules take: the keys a
    screen's key is read by, and the list of screens. Whether the hub answers https it asks by name (`tls`),
    since a hub can be without that."""

    screen_keys: ScreenKeys
    screens: EnrolledScreens


async def _rule(state: Ruling) -> dict[str, bool]:
    """The rules as they stand, read off the loop and remembered for `RULE_FRESH` seconds (`state.screens_rule`)."""
    now = time.monotonic()
    kept: tuple[dict[str, bool], float] | None = getattr(state, "screens_rule", None)
    if kept is not None and 0 <= now - kept[1] < RULE_FRESH:
        return kept[0]
    settings: SettingStore | None = getattr(state, "settings", None)
    if settings is None:
        return {"enrolled_only": False, "encrypted_only": False}
    rule = await run_in_threadpool(settings.get, "screens")
    value = {"enrolled_only": bool(rule.get("enrolled_only")), "encrypted_only": bool(rule.get("encrypted_only"))}
    state.screens_rule = (value, time.monotonic())
    return value


async def _enrolled_only(state: Ruling) -> bool:
    return (await _rule(state))["enrolled_only"]


def _use_https() -> JSONResponse:
    detail = {
        "error": "use_https",
        "message": (
            "This hub takes calls over https only. Update this screen's app; it then reaches the hub encrypted"
            " on its own."
        ),
    }
    return JSONResponse({"detail": detail}, status_code=403, headers={TLS: "required"})


def _turned_away(why: str) -> JSONResponse:
    if why == "revoked":
        detail = {
            "error": "screen_revoked",
            "message": "This screen's key was taken back. A manager enrolls it again (Settings, This screen).",
        }
    elif why == "expired":
        detail = {
            "error": "screen_expired",
            "message": (
                "This screen's key ran out, and this hub has no list to make it again from."
                " A manager enrolls it again (Settings, This screen)."
            ),
        }
    else:
        detail = {
            "error": "not_enrolled",
            "message": (
                "This hub takes calls from enrolled screens only. A manager enrolls this one (Settings, This screen)."
            ),
        }
    return JSONResponse({"detail": detail}, status_code=401, headers={ENROLL: why})


def _warn(scope: Scope) -> None:
    client = scope.get("client")
    where = str(client[0]) if client else "somewhere"
    now = time.monotonic()
    if now - _warned.get(where, -WARN_EVERY) < WARN_EVERY:
        return
    if len(_warned) > 500:
        _warned.clear()
    _warned[where] = now
    log.warning("a call from %s carried a screen key this hub did not sign; let through, the rule being off", where)


# --- the routes -----------------------------------------------------------------------------------------------


class EnrollIn(BaseModel):
    device: str = Field(..., max_length=120, description="this screen's name, as the app sends it everywhere else")


class RuleIn(BaseModel):
    enrolled_only: bool | None = None
    encrypted_only: bool | None = None


def _name_of(said: str) -> str:
    name = said.strip()
    if not NAME.fullmatch(name):
        raise HTTPException(
            422, {"error": "bad_value", "message": "a screen's name is letters and digits, up to forty"}
        )
    return name


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    devices: DevicesSeen
    screen_keys: ScreenKeys
    screens: EnrolledScreens
    screens_rule: tuple[dict[str, bool], float] | None
    settings: SettingStore


def add_screens(app: FastAPI) -> None:
    """`/screens/enroll`, `/screens`, `/screens/{screen_id}/revoke`, `/screens/rule`, `/screens/tls` and
    `/screens/me`."""
    hub: Needs = app.state

    @app.post("/screens/enroll", responses=gives(ScreenEnrolled))
    def enroll_screen(body: EnrollIn, grant: Annotated[Grant, Depends(a_manager)]) -> dict[str, Any]:
        """A key for this screen, in return for a manager's session (the PIN was typed on this screen). The
        answer carries the `token` the screen sends with every call from now on (`x-pos-screen`), the
        `screen_id` it names and when it `expires`. A live screen of the same name is this one enrolled
        again: its old key is taken back. 503 `read_only` on a standby hub."""
        name = _name_of(body.device)
        screens: EnrolledScreens = hub.screens
        keys: ScreenKeys = hub.screen_keys
        screen_id = new_screen_id()
        try:
            row = screens.enroll(screen_id, name, grant.name)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        token, made = keys.issue(screen_id, name)
        log.info("screen %s enrolled as %s by %s", screen_id, name, grant.name)
        tls = getattr(hub, "tls", None)
        return {**row.listed(), "token": token, "expires": made.expires, "kept": keys.kept, "tls": tls}

    @app.get("/screens", dependencies=[Depends(a_manager)], responses=gives(ScreensNow))
    def read_screens() -> dict[str, Any]:
        """The screens that were enrolled, the live ones first, each with `this` where it is the screen
        asking; `unenrolled`, the names the hub hears from without a key; `enrolled_only`, the rule; and
        `kept`, whether the hub keeps its keys past a restart (a laptop does not)."""
        screens: EnrolledScreens = hub.screens
        keys: ScreenKeys = hub.screen_keys
        settings: SettingStore = hub.settings
        mine = screen_of()
        rows = screens.all()
        live = {row.name.casefold() for row in rows if row.live}
        devices: DevicesSeen = hub.devices
        heard = [seen for seen in devices.listed() if seen["device"].casefold() not in live]
        rule = settings.get("screens")
        return {
            "enrolled_only": rule["enrolled_only"],
            "encrypted_only": rule["encrypted_only"],
            "tls": getattr(hub, "tls", None) is not None,
            "kept": keys.kept,
            "screens": [{**row.listed(), "this": mine is not None and mine.screen_id == row.screen_id} for row in rows],
            "unenrolled": heard,
        }

    @app.post("/screens/{screen_id}/revoke", responses=gives(ScreenRow))
    def revoke_screen(screen_id: str, grant: Annotated[Grant, Depends(a_manager)]) -> dict[str, Any]:
        """Takes a screen's key back: that screen is turned away from its next call on, rule or no rule. 404
        `unknown_screen` for an id that is on no line; 409 `this_screen` for the screen asking (enroll it
        again instead); 503 `read_only` on a standby hub. One already revoked is left as it was."""
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}", screen_id):
            raise HTTPException(404, {"error": "unknown_screen"})
        mine = screen_of()
        if mine is not None and mine.screen_id == screen_id:
            raise HTTPException(
                409, {"error": "this_screen", "message": "To replace this screen's key, enroll it again."}
            )
        screens: EnrolledScreens = hub.screens
        try:
            row: Enrolled | None = screens.revoke(screen_id, grant.name)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        if row is None:
            raise HTTPException(404, {"error": "unknown_screen"})
        log.info("screen %s (%s) revoked by %s", screen_id, row.name, grant.name)
        return row.listed()

    @app.get("/screens/rule", dependencies=[Depends(a_manager)], responses=gives(ScreensRuleKept))
    def read_rule() -> dict[str, Any]:
        """The rules: `enrolled_only`, whether a call from a screen without a key is turned away, and
        `encrypted_only`, whether a screen's call in plain http is."""
        settings: SettingStore = hub.settings
        return settings.get("screens")

    @app.put("/screens/rule", responses=gives(ScreensRuleKept))
    def write_rule(request: Request, body: RuleIn, grant: Annotated[Grant, Depends(a_manager)]) -> dict[str, Any]:
        """A manager turns a rule on or off; what the body leaves out stays as it is. `enrolled_only` on only
        from a screen that is enrolled itself, or from the terminal (409 `this_screen_first` otherwise);
        `encrypted_only` on only over https, or from the terminal (409 `encrypted_first`), and only on a hub
        that serves https (409 `no_tls`): the screen that turns a rule on is not the first turned away by it.
        Off from anywhere a manager's session reaches."""
        settings: SettingStore = hub.settings
        mine = screen_of()
        if body.enrolled_only and mine is None:
            raise HTTPException(
                409, {"error": "this_screen_first", "message": "Enroll this screen before turning the rule on."}
            )
        if body.encrypted_only:
            if getattr(hub, "tls", None) is None:
                raise HTTPException(
                    409, {"error": "no_tls", "message": "This hub serves no https: it has no certificate."}
                )
            if not encrypted(request.scope) and not (mine is not None and mine.terminal):
                raise HTTPException(
                    409,
                    {
                        "error": "encrypted_first",
                        "message": "This screen reaches the hub in plain http: update its app before turning this on.",
                    },
                )
        said = {name: value for name, value in body.model_dump().items() if value is not None}
        for name, value in said.items():
            log.info("screens: %s %s by %s", name, "on" if value else "off", grant.name)
        saved = write_setting(app, "screens", {**settings.get("screens"), **said}, clean_screens)
        hub.screens_rule = (  # in force here at once
            {"enrolled_only": bool(saved["enrolled_only"]), "encrypted_only": bool(saved["encrypted_only"])},
            time.monotonic(),
        )
        return saved

    @app.get("/screens/tls", responses=gives(TlsNow))
    def read_tls() -> dict[str, Any]:
        """The location's authority, which a screen trusts from then on, its `fingerprint`, the https `port`,
        the `names` the hub's certificate is good for and when it `expires` (docs/tls.md). 404 `no_tls` from a
        hub that serves plain http alone."""
        tls: dict[str, Any] | None = getattr(hub, "tls", None)
        if tls is None:
            raise HTTPException(404, {"error": "no_tls", "message": "This hub serves no https."})
        return tls

    @app.get("/screens/me", responses=gives(ScreenStanding))
    def read_me(request: Request) -> dict[str, Any]:
        """What the hub makes of this screen's key: `enrolled`, and the `screen_id`, `name` and `expires` of
        a good one, with `listed`, whether this hub has the screen on its list (where it does not, the key is
        taken on its days alone and not made again here); `key`, what was sent (`ok`, `none`, `unknown`,
        `revoked` or `expired`); the rules; `tls`, what `GET /screens/tls` answers (null from a hub that
        serves no https); and `encrypted`, whether this call came over https. Answered to every screen,
        enrolled or not, so a screen can say why it is turned away."""
        settings: SettingStore = hub.settings
        screens: EnrolledScreens = hub.screens
        standing, grant = _state.get()
        rule = settings.get("screens")
        answer: dict[str, Any] = {
            "enrolled": grant is not None and not grant.terminal,
            "key": standing,
            "enrolled_only": rule["enrolled_only"],
            "encrypted_only": rule["encrypted_only"],
            "tls": getattr(hub, "tls", None),
            "encrypted": encrypted(request.scope),
        }
        if grant is not None:
            listed = not grant.terminal and screens.standing(grant.screen_id) == "live"
            answer.update(
                {"screen_id": grant.screen_id, "name": grant.name, "expires": grant.expires, "listed": listed}
            )
        return answer
