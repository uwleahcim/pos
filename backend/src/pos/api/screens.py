"""Which screens the hub takes calls from: each screen's own key (`pos.identity.screens`, docs/screens.md).

`ScreenGate` meets every call. A call that carries a good key (`x-pos-screen`) is a known screen's, and the
list is told it was heard from. A call whose key was taken back is turned away (401 `screen_revoked`),
whatever else it carries. A call without a key, or with one the hub did not sign, is turned away too (401
`not_enrolled`) once the location's rule says so (`screens.enrolled_only`), and is let through as before
until then, so a location enrolls its screens one by one with the hub running as it always has.

The answer that turns a screen away carries `x-pos-enroll`: `revoked`, `none` or `unknown`. The app reads the
header, not the body: it forgets a key that is `revoked` or `unknown`, and says on its sign-in screen that it
is not enrolled.

What the gate never turns away, rule or no rule: `/health` (the hub's own checks and `hubctl` ask it),
`POST /admin/session` and `POST /screens/enroll` (how a screen without a key gets one: a manager's PIN, typed
on that screen), `GET /screens/me` (what the hub makes of this screen's key), GloriaFood's pushes
(`/online/push`) and Twilio's calls (`/twilio/...`), which come from the door with keys of their own, and
`OPTIONS`, which a browser sends before it sends anything. A manager's session alone opens none of the rest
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
- `GET /screens/me`: what the hub makes of this screen's key, and the rule. Anybody's.
"""

from __future__ import annotations

import logging
import re
import time
from contextvars import ContextVar
from typing import Any

from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool
from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Receive, Scope, Send

from ..devices import DevicesSeen
from ..identity.screens import NAME, Enrolled, EnrolledScreens, ScreenGrant, ScreenKeys, new_screen_id
from ..settings import SettingStore, clean_screens
from ..sync.pgstore import ReadOnlyError
from .auth import manager_from
from .settings import write_setting

log = logging.getLogger(__name__)

SCREEN = "x-pos-screen"
"""The header a screen's key is sent in."""
ENROLL = "x-pos-enroll"
"""The header on the answer that turns a screen away for want of a key: `revoked`, `none` or `unknown`."""

OPEN = frozenset({"/health", "/admin/session", "/screens/enroll", "/screens/me", "/online/push"})
OPEN_UNDER = ("/twilio/",)

_state: ContextVar[tuple[str, ScreenGrant | None]] = ContextVar("pos_screen", default=("none", None))
"""What the call being answered carried: `ok` and the grant, else `none`, `unknown` or `revoked` and None."""

_warned: dict[str, float] = {}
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


class ScreenGate:
    """Reads the call's key before anything else does (see the module). Plain ASGI, so the endpoint, in its
    own thread or not, runs inside the context this sets."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        state = scope["app"].state
        keys: ScreenKeys = state.screen_keys
        screens: EnrolledScreens = state.screens
        sent = next((raw.decode("latin-1") for name, raw in scope.get("headers") or () if name == SCREEN.encode()), "")
        token = sent.strip()
        grant = keys.read(token) if token else None
        if grant is not None:
            if not grant.terminal and screens.revoked(grant.screen_id):
                standing: tuple[str, ScreenGrant | None] = ("revoked", None)
            else:
                standing = ("ok", grant)
                if not grant.terminal:
                    screens.heard(grant.screen_id)
        else:
            standing = ("unknown" if token else "none", None)
        if standing[0] != "ok" and not _open(scope):
            if standing[0] == "revoked" or await _enrolled_only(state):
                await _turned_away(standing[0])(scope, receive, send)
                return
            if standing[0] == "unknown":
                _warn(scope)
        mark = _state.set(standing)
        try:
            await self.app(scope, receive, send)
        finally:
            _state.reset(mark)


async def _enrolled_only(state: Any) -> bool:
    """The rule as it stands, read off the loop and remembered for `RULE_FRESH` seconds (`state.screens_rule`)."""
    now = time.monotonic()
    kept: tuple[bool, float] | None = getattr(state, "screens_rule", None)
    if kept is not None and 0 <= now - kept[1] < RULE_FRESH:
        return kept[0]
    settings: SettingStore | None = getattr(state, "settings", None)
    if settings is None:
        return False
    rule = await run_in_threadpool(settings.get, "screens")
    value = bool(rule.get("enrolled_only"))
    state.screens_rule = (value, time.monotonic())
    return value


def _turned_away(why: str) -> JSONResponse:
    if why == "revoked":
        detail = {
            "error": "screen_revoked",
            "message": "This screen's key was taken back. A manager enrolls it again (Settings, This screen).",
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
    enrolled_only: bool


def _name_of(said: str) -> str:
    name = said.strip()
    if not NAME.fullmatch(name):
        raise HTTPException(
            422, {"error": "bad_value", "message": "a screen's name is letters and digits, up to forty"}
        )
    return name


def add_screens(app: FastAPI) -> None:
    """`/screens/enroll`, `/screens`, `/screens/{screen_id}/revoke`, `/screens/rule` and `/screens/me`."""

    @app.post("/screens/enroll")
    def enroll_screen(body: EnrollIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A key for this screen, in return for a manager's session (the PIN was typed on this screen). The
        answer carries the `token` the screen sends with every call from now on (`x-pos-screen`), the
        `screen_id` it names and when it `expires`. A live screen of the same name is this one enrolled
        again: its old key is taken back. 503 `read_only` on a standby hub."""
        grant = manager_from(app.state.tokens, authorization)
        name = _name_of(body.device)
        screens: EnrolledScreens = app.state.screens
        keys: ScreenKeys = app.state.screen_keys
        screen_id = new_screen_id()
        try:
            row = screens.enroll(screen_id, name, grant.name)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        token, made = keys.issue(screen_id, name)
        log.info("screen %s enrolled as %s by %s", screen_id, name, grant.name)
        return {**row.listed(), "token": token, "expires": made.expires, "kept": keys.kept}

    @app.get("/screens")
    def read_screens(authorization: str | None = Header(None)) -> dict[str, Any]:
        """The screens that were enrolled, the live ones first, each with `this` where it is the screen
        asking; `unenrolled`, the names the hub hears from without a key; `enrolled_only`, the rule; and
        `kept`, whether the hub keeps its keys past a restart (a laptop does not)."""
        manager_from(app.state.tokens, authorization)
        screens: EnrolledScreens = app.state.screens
        keys: ScreenKeys = app.state.screen_keys
        settings: SettingStore = app.state.settings
        mine = screen_of()
        rows = screens.all()
        live = {row.name.casefold() for row in rows if row.live}
        devices: DevicesSeen = app.state.devices
        heard = [seen for seen in devices.listed() if seen["device"].casefold() not in live]
        return {
            "enrolled_only": settings.get("screens")["enrolled_only"],
            "kept": keys.kept,
            "screens": [{**row.listed(), "this": mine is not None and mine.screen_id == row.screen_id} for row in rows],
            "unenrolled": heard,
        }

    @app.post("/screens/{screen_id}/revoke")
    def revoke_screen(screen_id: str, authorization: str | None = Header(None)) -> dict[str, Any]:
        """Takes a screen's key back: that screen is turned away from its next call on, rule or no rule. 404
        `unknown_screen` for an id that is on no line; 409 `this_screen` for the screen asking (enroll it
        again instead); 503 `read_only` on a standby hub. One already revoked is left as it was."""
        grant = manager_from(app.state.tokens, authorization)
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}", screen_id):
            raise HTTPException(404, {"error": "unknown_screen"})
        mine = screen_of()
        if mine is not None and mine.screen_id == screen_id:
            raise HTTPException(
                409, {"error": "this_screen", "message": "To replace this screen's key, enroll it again."}
            )
        screens: EnrolledScreens = app.state.screens
        try:
            row: Enrolled | None = screens.revoke(screen_id, grant.name)
        except ReadOnlyError as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        if row is None:
            raise HTTPException(404, {"error": "unknown_screen"})
        log.info("screen %s (%s) revoked by %s", screen_id, row.name, grant.name)
        return row.listed()

    @app.get("/screens/rule")
    def read_rule(authorization: str | None = Header(None)) -> dict[str, Any]:
        """The rule: `enrolled_only`, whether a call from a screen without a key is turned away."""
        manager_from(app.state.tokens, authorization)
        settings: SettingStore = app.state.settings
        return settings.get("screens")

    @app.put("/screens/rule")
    def write_rule(body: RuleIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager turns the rule on or off. On only from a screen that is enrolled itself, or from the
        terminal (409 `this_screen_first` otherwise): the screen that turns it on is not the first turned
        away by it. Off from anywhere a manager's session reaches."""
        grant = manager_from(app.state.tokens, authorization)
        if body.enrolled_only and screen_of() is None:
            raise HTTPException(
                409, {"error": "this_screen_first", "message": "Enroll this screen before turning the rule on."}
            )
        log.info("screens: enrolled_only %s by %s", "on" if body.enrolled_only else "off", grant.name)
        saved = write_setting(app, "screens", body.model_dump(), clean_screens)
        app.state.screens_rule = (bool(saved["enrolled_only"]), time.monotonic())  # in force here at once
        return saved

    @app.get("/screens/me")
    def read_me() -> dict[str, Any]:
        """What the hub makes of this screen's key: `enrolled`, and the `screen_id`, `name` and `expires` of
        a good one; `key`, what was sent (`ok`, `none`, `unknown` or `revoked`); and the rule. Answered to
        every screen, enrolled or not, so a screen can say why it is turned away."""
        settings: SettingStore = app.state.settings
        standing, grant = _state.get()
        answer: dict[str, Any] = {
            "enrolled": grant is not None and not grant.terminal,
            "key": standing,
            "enrolled_only": settings.get("screens")["enrolled_only"],
        }
        if grant is not None:
            answer.update({"screen_id": grant.screen_id, "name": grant.name, "expires": grant.expires})
        return answer
