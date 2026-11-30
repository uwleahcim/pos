"""Short-lived staff tokens for back-office calls such as the menu editor.

A manager signs in once with a PIN and gets a token; each later call carries it instead of the PIN, so a
PIN is checked once rather than on every save. A token is signed, not stored. The key it is signed with is
made from the hub's secret for this alone (`pos.keys.signing_key`; docs/security.md, "Keys"): from
`POS_SECRET` where the hub has one, so every hub of the location and the cloud accept it, and from the
hub's own file otherwise, so a restart signs nobody out. With neither (a laptop, the tests) each process
makes its own key and a restart asks for the PIN again.

Two kinds are made. A session (`POST /admin/session`) has no `scope` and lasts an hour. An approval
(`POST /approvals`) has one, "<purpose>:<order>", and lasts ten minutes. Neither is ever taken for the
other: a session approves nothing (the ops ask for the scope), and an approval is no sign-in
(`pos.api.auth.session_of`).

A token names its holder's role as it was when the PIN was typed. `still` is the hub's word on whether
that holds now: a hub hands it the check against its staff, so the token of somebody who was taken off the
staff, or given another role, is good for nothing from that moment and not for the rest of its hour. (A hub
counts a manager's role and an owner's as one there: the two may do the same.)
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import time
from collections.abc import Callable, Mapping
from dataclasses import dataclass

from ..keys import derived, signing_key

TTL_SECONDS = 60 * 60


@dataclass(frozen=True)
class Grant:
    staff_id: str
    name: str
    role: str
    expires: float
    scope: str | None = None  # what the token is good for, e.g. "adjust:o1" for a discount on one order


class Tokens:
    def __init__(
        self,
        secret: str | None = None,
        *,
        clock: Callable[[], float] = time.time,
        still: Callable[[Grant], bool] | None = None,
        environ: Mapping[str, str] | None = None,
    ) -> None:
        # A secret is never the key itself: the key is made from it for this one purpose (`pos.keys.derived`).
        key = derived(secret.encode(), "tokens") if secret else signing_key(environ)
        self.kept = key is not None
        """Whether a restart of the hub still takes today's tokens: False where the hub has no secret and
        nowhere to keep one (a laptop, the tests)."""
        self._key = key if key is not None else secrets.token_bytes(32)
        self._clock = clock
        self.still = still
        """Whether a grant's holder is still who the grant says: None where nobody was asked (the tests)."""

    def issue(
        self, staff_id: str, name: str, role: str, ttl: float = TTL_SECONDS, *, scope: str | None = None
    ) -> tuple[str, Grant]:
        grant = Grant(staff_id, name, role, self._clock() + ttl, scope)
        body = _b64(json.dumps(grant.__dict__, separators=(",", ":")).encode())
        return f"{body}.{self._sign(body)}", grant

    def verify(self, token: str) -> Grant | None:
        """The grant a token carries, or None if it is forged, malformed or expired, or its holder is no
        longer on the staff in that role (`still`)."""
        body, _, signature = token.partition(".")
        if not signature or not hmac.compare_digest(signature, self._sign(body)):
            return None
        try:
            grant = Grant(**json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4))))
        except (ValueError, TypeError):
            return None
        if grant.expires <= self._clock():
            return None
        if self.still is not None and not self.still(grant):
            return None
        return grant

    def _sign(self, body: str) -> str:
        return _b64(hmac.new(self._key, body.encode(), hashlib.sha256).digest())


def _b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")
