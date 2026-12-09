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
(docs/security.md, "Who is acting"). The line holds a week from the first start that saw it (`unsigned_screens`,
`UNSIGNED_DAYS`): a change-over, not a way of life. After that the hub refuses those calls as if the line
were not there, and says so in its log once an hour.
"""

from __future__ import annotations

import logging
import os
import time
from collections.abc import Callable
from contextvars import ContextVar
from pathlib import Path
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Header, HTTPException, Request
from starlette.types import ASGIApp, Receive, Scope, Send

from ..identity.powers import SETTINGS, holds
from ..identity.staff import Directory, SignIn, Staff
from ..identity.tokens import Grant, Tokens
from ..keys import VAULT_FILE

if TYPE_CHECKING:
    from ..settings import SettingStore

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


class Allowing(Protocol):
    """What it takes of the hub (`app.state`) to say who may do what: its settings, where the location's
    table of powers is kept. A module that hands its hub to `powers_of` and reads no setting of its own
    says so by building its needs on this one; one that reads settings lists them already."""

    settings: SettingStore


class Admitting(Allowing, Protocol):
    """What it takes of the hub to let in whoever holds a power and nobody else (`holder_from`,
    `holder_of_any`): its tokens, and the table of who may do what."""

    tokens: Tokens


def powers_of(state: Allowing) -> dict[str, Any] | None:
    """The location's table of who may do what, as it stands now (None on an app built without settings:
    the standard table)."""
    settings = getattr(state, "settings", None)
    return settings.get("powers") if settings is not None else None


def holder_from(state: Admitting, authorization: str | None, power: str) -> Grant:
    """The person behind a `Bearer` token when their role holds `power` at this location now, or 401 (no
    valid token) / 403 (the role does not hold it). `state` is the app's (`app.state`): its tokens and its
    settings. The table is read on every call, so a power taken from a role is gone from the sessions
    already open."""
    grant = _grant(state.tokens, authorization)
    if not holds(powers_of(state), grant.role, power):
        raise HTTPException(403, {"error": "not_allowed", "role": grant.role, "power": power})
    return grant


def holder_of_any(state: Admitting, authorization: str | None, powers: tuple[str, ...]) -> Grant:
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


UNSIGNED_DAYS = 7
"""How long `POS_UNSIGNED_SCREENS=1` holds, from the first start of the hub that saw the line: the days between
updating the hub and rebuilding the last screen. A line left in by mistake runs out by itself."""
UNSIGNED_SINCE = "unsigned-since"
"""The file beside the hub's own key (`pos.keys.VAULT_FILE`, a volume no backup holds) that remembers when the
line was first seen, as seconds since the epoch, so a restart does not start the week again. Taken away when
the hub starts without the line: the next change-over has its own week."""
_unsigned: dict[str, float] = {}
"""What the switch read last: `since` (when the line was first seen) and `read` (when the file was looked
at), so the file is read once a minute and not for every call. Empty until the first call."""
UNSIGNED_REREAD = 60.0
_clock = time.time
"""The hub's clock, as the switch reads it (a test sets it)."""


def unsigned_screens(now: float | None = None) -> bool:
    """Whether this hub lets a screen act under an id it only says (`POS_UNSIGNED_SCREENS=1`): for the days
    between updating the hub and rebuilding the last screen, and never left on. Not after `UNSIGNED_DAYS`
    from the first start that saw the line, whatever the line says: the hub then refuses those calls as a
    hub without the line does, and says so in its log once an hour, so the line is taken out."""
    on = os.environ.get("POS_UNSIGNED_SCREENS", "").strip().lower() in ("1", "true", "yes", "on")
    now = _clock() if now is None else now
    if not on:
        if "since" in _unsigned or not _unsigned.get("off_seen"):
            _unsigned.clear()
            _unsigned["off_seen"] = 1.0
            _forget_unsigned_since()
        return False
    since = _unsigned_since(now)
    if now - since < UNSIGNED_DAYS * 86400:
        return True
    _warn_ran_out(int((now - since) // 86400))
    return False


def _unsigned_since_file() -> Path:
    return Path((os.environ.get("POS_KEYS_FILE") or "").strip() or VAULT_FILE).parent / UNSIGNED_SINCE


def _unsigned_since(now: float) -> float:
    """When the line was first seen: read from the file once a minute, written there the first time, and the
    time of this call where there is no folder to write in (a laptop, the tests: the process's own start)."""
    if "since" in _unsigned and now - _unsigned.get("read", 0.0) < UNSIGNED_REREAD:
        return _unsigned["since"]
    path = _unsigned_since_file()
    since: float | None = None
    try:
        since = float(path.read_text().strip())
    except (OSError, ValueError):
        since = None
    if since is None or since > now:
        since = _unsigned.get("since", now)
        try:
            path.write_text(f"{since:.0f}\n")
        except OSError:
            pass  # nowhere to remember it: this process's own start is when
    _unsigned.update(since=since, read=now)
    return since


def _forget_unsigned_since() -> None:
    try:
        _unsigned_since_file().unlink()
    except OSError:
        pass


def _warn_ran_out(days: int) -> None:
    now = time.monotonic()
    if now - _warned.get("ran-out", -WARN_EVERY) < WARN_EVERY:
        return
    _warned["ran-out"] = now
    log.warning(
        "POS_UNSIGNED_SCREENS=1 has been in the hub's file for %d days and no longer holds (it holds %d): "
        "screens with no sign-in are refused as without it; take the line out and run hubctl update",
        days,
        UNSIGNED_DAYS,
    )


def signed_out() -> HTTPException:
    words = "Sign in again. If this screen keeps saying so, its app is older than the hub: rebuild it."
    return HTTPException(401, {"error": "signed_out", "message": words}, headers={SIGNED_OUT: "1"})


class Signing(Protocol):
    """What it takes of the hub (`app.state`) to say who is at a screen: its tokens and its staff. The routes
    that ask (`signed_in`, `acting`, `acting_name`) say so by building their own needs on this one."""

    tokens: Tokens
    staff: Directory


def signed_in(state: Signing) -> Staff | None:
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


def acting(state: Signing, said: str | None = None) -> Staff:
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


def acting_name(state: Signing, said: str | None = None) -> str | None:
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
