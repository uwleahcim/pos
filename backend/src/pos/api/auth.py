"""Who is calling a back-office endpoint: the session token from `/admin/session`, and what its holder may do.

A session is a token with no `scope`. An approval (`POST /approvals`) is signed with the same key and names
the same person, but it is for one thing on one order (`scope`, say "void:o1"): it was typed at somebody
else's terminal, so it is never taken as that person's sign-in.
"""

from __future__ import annotations

from typing import Any

from fastapi import HTTPException, Request

from ..identity.powers import SETTINGS, holds
from ..identity.tokens import Grant, Tokens

MANAGERS = frozenset({"manager", "owner"})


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
