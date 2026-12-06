"""Who is calling: the back office's session, a screen's sign-in, and what their holder may do.

Three kinds of token are signed with the hub's key, and none is taken for another:

- A **session** (`POST /admin/session`) has no `scope` and lasts an hour. It opens the back office, for what
  its holder's role holds (`manager_from`, `holder_from`).
- An **approval** (`POST /approvals`) is for one thing on one order (`scope`, say "void:o1"): it was typed
  at somebody else's terminal, so it is never taken as that person's sign-in.
- A **sign-in** (`POST /signin`, `/signin/face`, the time clock) has the scope `staff` and lasts a shift. It
  says who is at the screen and opens nothing: the screen sends it with every call, and a call made in a
  person's name is that person's (`acting`), whatever id or name the call itself carries.

Screens built before the sign-in token send only the id. A hub refuses those calls (401 `signed_out`)
unless it was told to let them through while the screens are being rebuilt: `POS_UNSIGNED_SCREENS=1` in the
hub's own file, which is the hub as it was before, where anybody on the network acts under any id
(docs/security.md, "Who is acting").
"""

from __future__ import annotations

import logging
import os
import time
from collections.abc import Callable
from contextvars import ContextVar
from typing import Any

from fastapi import Header, HTTPException, Request
from starlette.types import ASGIApp, Receive, Scope, Send

from ..identity.powers import SETTINGS, holds
from ..identity.staff import SignIn, Staff
from ..identity.tokens import Grant, Tokens

log = logging.getLogger(__name__)

MANAGERS = frozenset({"manager", "owner"})

STAFF_SCOPE = "staff"
"""The scope of the token a sign-in gives a screen: it says who is at the screen and opens nothing else."""
STAFF_TTL = 16 * 60 * 60
"""How long a sign-in's token holds: a long shift. The screen asks for the PIN again after it."""


def address_of(request: Request) -> str | None:
    """Where a call came from, as the hub's own socket saw it: what wrong PINs are counted against besides
    the device's name, which the caller picks (`pos.identity.lockout`). Never a header: anybody writes
    `X-Forwarded-For`, and the server takes it only from a proxy on the hub itself."""
    return request.client.host if request.client is not None else None


def manager_from(tokens: Tokens, authorization: str | None) -> Grant:
    """The manager behind a `Bearer` token, or 401 (no valid token) / 403 (not a manager). This is the check
    of everything no setting hands out: the location's settings, the printers, the staff's tags and faces."""
    grant = _grant(tokens, authorization)
    if grant.role not in MANAGERS:
        raise HTTPException(403, {"error": "not_allowed", "role": grant.role, "power": SETTINGS})
    return grant


def a_manager(request: Request, authorization: str | None = Header(None)) -> Grant:
    """What a route depends on (`Depends(a_manager)`) so a manager is asked for before anything else of the
    call is looked at: what a route depends on comes before its body is checked, so a call with no session
    is 401 `sign_in` and nothing of what it carries is read thing by thing or answered line by line
    (docs/security.md, "How much the hub takes"). `manager_from`, for the route to call itself, is for
    where the body says who may (`pos.api.waste`, `strike_waste`)."""
    return manager_from(request.app.state.tokens, authorization)


def holder(power: str) -> Callable[..., Grant]:
    """What a route depends on so whoever holds `power` is asked for before its body is looked at
    (`holder_from`): `Depends(holder("reports"))`."""

    def of_power(request: Request, authorization: str | None = Header(None)) -> Grant:
        return holder_from(request.app.state, authorization, power)

    return of_power


def holder_of(powers: tuple[str, ...]) -> Callable[..., Grant]:
    """What a route depends on so whoever holds one of `powers` is asked for before its body is looked at
    (`holder_of_any`): `Depends(holder_of(("menu", "reports")))`."""

    def of_powers(request: Request, authorization: str | None = Header(None)) -> Grant:
        return holder_of_any(request.app.state, authorization, powers)

    return of_powers


def somebody(request: Request) -> None:
    """What a call made in a person's name depends on (`Depends(somebody)`) so a screen nobody is signed in
    on is turned away (401 `signed_out`) before the body is looked at. Who the person is, the route still
    asks (`acting`, `acting_name`, `signed_in`); a hub told to let older screens through lets the call
    through to that (`unsigned_screens`)."""
    if signed_in(request.app.state) is None and not unsigned_screens():
        raise signed_out()


def powers_of(state: Any) -> dict[str, Any] | None:
    """The location's table of who may do what, as it stands now (None on an app built without settings:
    the standard table)."""
    settings = getattr(state, "settings", None)
    return settings.get("powers") if settings is not None else None


def holder_from(state: Any, authorization: str | None, power: str) -> Grant:
    """The person behind a `Bearer` token when their role holds `power` at this location now, or 401 (no
    valid token) / 403 (the role does not hold it). `state` is the app's (`app.state`): its tokens and its
    settings. The table is read on every call, so a power taken from a role is gone from the sessions
    already open."""
    grant = _grant(state.tokens, authorization)
    if not holds(powers_of(state), grant.role, power):
        raise HTTPException(403, {"error": "not_allowed", "role": grant.role, "power": power})
    return grant


def holder_of_any(state: Any, authorization: str | None, powers: tuple[str, ...]) -> Grant:
    """The person behind a `Bearer` token when their role holds one of `powers` at this location now, or 401
    (no valid token) / 403 (the role holds none of them): for what is read by more than one part of the back
    office, each behind a power of its own."""
    grant = _grant(state.tokens, authorization)
    table = powers_of(state)
    if not any(holds(table, grant.role, power) for power in powers):
        raise HTTPException(403, {"error": "not_allowed", "role": grant.role, "power": powers[0]})
    return grant


def session_of(tokens: Tokens, authorization: str | None) -> Grant | None:
    """Who signed in, from a `Bearer` token: None for no token, a forged or an expired one, and for an
    approval, which is good for the one thing it names and opens nothing else."""
    token = (authorization or "").removeprefix("Bearer ").strip()
    grant = tokens.verify(token) if token else None
    return grant if grant is not None and grant.scope is None else None


def _grant(tokens: Tokens, authorization: str | None) -> Grant:
    grant = session_of(tokens, authorization)
    if grant is None:
        raise HTTPException(401, {"error": "sign_in", "message": "sign in with a manager PIN"})
    return grant


# --- who is at the screen -----------------------------------------------------------------------------------

SIGNED_OUT = "x-pos-signed-out"
"""The header on the answer that turns a call away for want of a sign-in: a screen locks itself on it
without reading the answer, and knows which sign-in it had sent."""

_sent: ContextVar[str | None] = ContextVar("pos_authorization", default=None)
"""The `Authorization` header of the call being answered (`Caller`)."""

_warned: dict[str, float] = {}
WARN_EVERY = 3600.0


class Caller:
    """Keeps a call's `Authorization` header for as long as the call is answered, where `acting` reads it:
    the calls made in a person's name are many, and none has to pass the header along. Plain ASGI, so the
    endpoint (in its own thread or not) runs inside the context this sets."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        sent = next(
            (raw.decode("latin-1") for name, raw in scope.get("headers") or () if name == b"authorization"), None
        )
        mark = _sent.set(sent)
        try:
            await self.app(scope, receive, send)
        finally:
            _sent.reset(mark)


def sign_in_token(tokens: Tokens, found: SignIn) -> dict[str, Any]:
    """What a sign-in adds to its answer: the `token` the screen sends with every call from now on, and when
    it `expires`."""
    token, grant = tokens.issue(found.staff_id, found.name, found.role, STAFF_TTL, scope=STAFF_SCOPE)
    return {"token": token, "expires": grant.expires}


def unsigned_screens() -> bool:
    """Whether this hub lets a screen act under an id it only says (`POS_UNSIGNED_SCREENS=1`): for the days
    between updating the hub and rebuilding the last screen, and never left on."""
    return os.environ.get("POS_UNSIGNED_SCREENS", "").strip().lower() in ("1", "true", "yes", "on")


def signed_out() -> HTTPException:
    words = "Sign in again. If this screen keeps saying so, its app is older than the hub: rebuild it."
    return HTTPException(401, {"error": "signed_out", "message": words}, headers={SIGNED_OUT: "1"})


def signed_in(state: Any) -> Staff | None:
    """Who the call's token says is at the screen, as the staff list has them now: None for a call that
    carries no token. 401 `signed_out` for a token that is forged, expired, an approval's, or of somebody no
    longer on the staff in that role. The back office's session counts: one PIN was typed for it too."""
    sent = _sent.get()
    token = (sent or "").removeprefix("Bearer ").strip()
    if not token:
        return None
    grant = state.tokens.verify(token)
    if grant is None or grant.scope not in (None, STAFF_SCOPE):
        raise signed_out()
    person = state.staff.get(grant.staff_id)
    if person is None:
        raise signed_out()
    return person


def acting(state: Any, said: str | None = None) -> Staff:
    """Who a call made in a person's name is made by: whoever signed in at the screen (`signed_in`). `said`
    is the id the call itself carries, which decides nothing on a hub that asks for the sign-in: 401
    `signed_out` without one. On a hub told to let older screens through it is taken as it was (404
    `unknown_staff` for an id nobody has), and said in the log once an hour for each id."""
    person = signed_in(state)
    if person is not None:
        return person
    if not unsigned_screens():
        raise signed_out()
    person = state.staff.get(said) if said else None
    if person is None:
        raise HTTPException(404, {"error": "unknown_staff", "message": "Nobody here has this id."})
    _warn(person.staff_id)
    return person


def acting_name(state: Any, said: str | None = None) -> str | None:
    """The name a call made in a person's name is written down under: of whoever signed in (`signed_in`).
    `said` is the name the call carries, kept only on a hub told to let older screens through."""
    person = signed_in(state)
    if person is not None:
        return person.name
    if not unsigned_screens():
        raise signed_out()
    _warn(said or "nobody")
    return said


def _warn(who: str) -> None:
    now = time.monotonic()
    if now - _warned.get(who, -WARN_EVERY) < WARN_EVERY:
        return
    if len(_warned) > 500:
        _warned.clear()
    _warned[who] = now
    log.warning(
        "a screen acted as %s with no sign-in (POS_UNSIGNED_SCREENS=1): rebuild its app, then take that line out",
        who[:40],
    )
