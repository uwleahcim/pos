"""Each screen's own key: which iPads and Macs the hub takes calls from (docs/screens.md).

Until now a hub took a call from anything on the restaurant's network. A sign-in says who is at the screen,
and the firewall says which networks reach the hub, but a laptop on the guest Wi-Fi that found the address
was as good as a terminal. Now a manager **enrolls** each screen once (Settings, This screen, Enroll: a PIN
is typed on the screen itself), and the screen is handed a key of its own, which it sends with every call
(`x-pos-screen`). A manager sees the list (Location, Screens), and takes a screen's key back from there
(`revoke`): a lost iPad is a line on the list, and it is turned away at the next call.

Two parts:

- `ScreenKeys` signs and reads the keys. A key is a token like the staff's (`pos.identity.tokens`), signed
  with a key of its own made from the hub's secret (`pos.keys.signing_key`, purpose `screens`), so every hub
  of the location and the cloud take the same keys, and neither of the two kinds of token passes for the
  other. It names the screen's id and name, and runs for years (`SCREEN_TTL`): a screen is enrolled once.
  A `terminal` key is short and names no screen: what `hubctl` runs with (`pos.identity.screenctl`).
- `EnrolledScreens` is the list: who enrolled which screen when, when it was last heard from, and whether its
  key was taken back. `PgEnrolledScreens` keeps it in PostgreSQL, so both hubs of a location have it.

**The rule** (`screens` in the settings, `enrolled_only`) says whether a call without a good key is turned
away (`pos.api.screens.ScreenGate`). Off to start: a location enrolls its screens one by one while the hub
runs as before, and turns the rule on when the list is complete. A revoked key is turned away either way:
that is what revoking is for.

**Where the list is not** (the cloud, whose database is its own; a hub restored from a backup made before a
screen was enrolled) a key is taken on its signature alone: the hub knows nothing against it. So a revoked
screen is kept out of the location's hubs at once, and out of the cloud when its key runs out. The key's
years are the price of a screen that is enrolled once; a stolen key is a stolen screen, and is revoked.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import os
import re
import secrets
import threading
import time
from collections.abc import Callable, Mapping
from dataclasses import dataclass, replace
from typing import Any

from psycopg import errors

from .. import db
from ..keys import derived, signing_key
from ..sync.pgstore import ReadOnlyError

log = logging.getLogger(__name__)

SCREEN_TTL = 3 * 365 * 24 * 3600
"""How long a screen's key holds: three years. A screen is enrolled once; the key is taken back by hand."""
TERMINAL_TTL = 10 * 60
"""How long the terminal's key holds: long enough for one `hubctl` command."""
NAME = re.compile(r"^[A-Za-z0-9]{1,40}$")
"""A screen's name: the device name the app sends everywhere else (`pos.settings.DEVICE`)."""
TERMINAL = "terminal"
"""The id of the terminal's key, which is no screen's."""


@dataclass(frozen=True)
class ScreenGrant:
    """What a screen's key says: which screen, by its id and the name it was enrolled under, until when."""

    screen_id: str
    name: str
    expires: float
    terminal: bool = False


class ScreenKeys:
    """Signs the screens' keys and reads them. `secret` is for the tests; a hub takes its own from its
    environment (`pos.keys.signing_key`), and with none (a laptop) makes one that lasts the process."""

    def __init__(
        self,
        secret: str | None = None,
        *,
        clock: Callable[[], float] = time.time,
        environ: Mapping[str, str] | None = None,
    ) -> None:
        key = derived(secret.encode(), "screens") if secret else signing_key(environ, "screens")
        self.kept = key is not None
        """Whether a restart of the hub still takes the keys it handed out: False where the hub has no secret
        and nowhere to keep one (a laptop, the tests). A screen enrolled on such a hub is enrolled until the
        restart."""
        self._key = key if key is not None else secrets.token_bytes(32)
        self._clock = clock

    def issue(
        self, screen_id: str, name: str, *, ttl: float = SCREEN_TTL, terminal: bool = False
    ) -> tuple[str, ScreenGrant]:
        grant = ScreenGrant(screen_id, name, self._clock() + ttl, terminal)
        body = _b64(json.dumps(grant.__dict__, separators=(",", ":")).encode())
        return f"{body}.{self._sign(body)}", grant

    def terminal(self) -> str:
        """The key `hubctl` sends: short, and no screen's."""
        token, _ = self.issue(TERMINAL, "hubctl", ttl=TERMINAL_TTL, terminal=True)
        return token

    def read(self, token: str) -> ScreenGrant | None:
        """What a key says, or None for one that is forged, malformed or run out. Whether the screen is still
        enrolled is the list's to say (`EnrolledScreens.revoked`)."""
        body, _, signature = token.partition(".")
        if not body or not signature or not hmac.compare_digest(signature, self._sign(body)):
            return None
        try:
            grant = ScreenGrant(**json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4))))
        except (ValueError, TypeError):
            return None
        if not isinstance(grant.expires, int | float) or grant.expires <= self._clock():
            return None
        return grant

    def _sign(self, body: str) -> str:
        return _b64(hmac.new(self._key, body.encode(), hashlib.sha256).digest())


def _b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def new_screen_id() -> str:
    """An id for a screen that is enrolled: short, and not the name, so a screen enrolled again is another
    line on the list and the old key is the old key."""
    return "s" + secrets.token_hex(5)


@dataclass(frozen=True)
class Enrolled:
    """One line of the list."""

    screen_id: str
    name: str
    enrolled_by: str
    enrolled_ms: int
    revoked_ms: int | None = None
    revoked_by: str = ""
    seen_ms: int | None = None

    @property
    def live(self) -> bool:
        return self.revoked_ms is None

    def listed(self) -> dict[str, Any]:
        return {
            "screen_id": self.screen_id,
            "name": self.name,
            "enrolled_by": self.enrolled_by,
            "enrolled_ms": self.enrolled_ms,
            "revoked_ms": self.revoked_ms,
            "revoked_by": self.revoked_by,
            "seen_ms": self.seen_ms,
        }


class EnrolledScreens:
    """In memory: tests and a laptop. Every hub and the cloud use `PgEnrolledScreens`."""

    def __init__(self, *, clock: Callable[[], float] = time.time) -> None:
        self._clock = clock
        self._lock = threading.Lock()
        self._rows: dict[str, Enrolled] = {}

    def enroll(self, screen_id: str, name: str, by: str) -> Enrolled:
        """Puts a screen on the list. Another live screen of the same name is the same screen enrolled again
        (the app was put on it afresh): its key is taken back in the same breath, by the same hand."""
        now = int(self._clock() * 1000)
        with self._lock:
            for old in list(self._rows.values()):
                if old.live and old.name.casefold() == name.casefold():
                    self._rows[old.screen_id] = replace(old, revoked_ms=now, revoked_by=by)
            row = Enrolled(screen_id, name, by, now)
            self._rows[screen_id] = row
        return row

    def revoke(self, screen_id: str, by: str) -> Enrolled | None:
        """Takes a screen's key back: it is turned away from its next call on. None for a screen that is not
        on the list; one already revoked is left as it was."""
        now = int(self._clock() * 1000)
        with self._lock:
            row = self._rows.get(screen_id)
            if row is None:
                return None
            if row.live:
                row = replace(row, revoked_ms=now, revoked_by=by)
                self._rows[screen_id] = row
            return row

    def get(self, screen_id: str) -> Enrolled | None:
        with self._lock:
            return self._rows.get(screen_id)

    def all(self) -> list[Enrolled]:
        """Every line, the live ones first, each kind by name."""
        with self._lock:
            rows = list(self._rows.values())
        return sorted(rows, key=lambda r: (not r.live, r.name.casefold(), r.enrolled_ms))

    def revoked(self, screen_id: str) -> bool:
        """Whether a key naming this screen is to be turned away: the screen is on the list and its key was
        taken back. A screen the list does not know is not (see the module: the list may not be here)."""
        with self._lock:
            row = self._rows.get(screen_id)
        return row is not None and not row.live

    def heard(self, screen_id: str) -> None:
        """The screen called: when it was last heard from, for the list."""
        now = int(self._clock() * 1000)
        with self._lock:
            row = self._rows.get(screen_id)
            if row is not None:
                self._rows[screen_id] = replace(row, seen_ms=now)


REFRESH_SECONDS = 5.0
"""How long a hub goes on the revoked ids it read last: a revoke on the other hub holds here within this."""
HEARD_EVERY = 60.0
"""How often at most a screen's `seen_ms` is written: every call would be a write for every screen."""


class PgEnrolledScreens(EnrolledScreens):
    """The same list in PostgreSQL, so both hubs (one the other's replica) have it."""

    def __init__(
        self,
        dsn: str,
        *,
        clock: Callable[[], float] = time.time,
        ticking: Callable[[], float] = time.monotonic,
        refresh: float = REFRESH_SECONDS,
    ) -> None:
        super().__init__(clock=clock)
        self._pool = db.pool(dsn)
        self._ticking = ticking
        self._refresh = refresh
        self._revoked: set[str] = set()
        self._revoked_at: float | None = None
        self._heard_at: dict[str, float] = {}

    def close(self) -> None:
        self._pool.close()

    def enroll(self, screen_id: str, name: str, by: str) -> Enrolled:
        now = int(self._clock() * 1000)
        try:
            with self._pool.connection() as conn:
                conn.execute(
                    "UPDATE enrolled_screen SET revoked_ms = %s, revoked_by = %s"
                    " WHERE revoked_ms IS NULL AND lower(name) = lower(%s)",
                    (now, by, name),
                )
                conn.execute(
                    "INSERT INTO enrolled_screen (screen_id, name, enrolled_by, enrolled_ms) VALUES (%s, %s, %s, %s)",
                    (screen_id, name, by, now),
                )
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err
        self._forget()
        return Enrolled(screen_id, name, by, now)

    def revoke(self, screen_id: str, by: str) -> Enrolled | None:
        now = int(self._clock() * 1000)
        try:
            with self._pool.connection() as conn:
                conn.execute(
                    "UPDATE enrolled_screen SET revoked_ms = %s, revoked_by = %s"
                    " WHERE screen_id = %s AND revoked_ms IS NULL",
                    (now, by, screen_id),
                )
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err
        self._forget()
        return self.get(screen_id)

    def get(self, screen_id: str) -> Enrolled | None:
        with self._pool.connection() as conn:
            row = conn.execute(f"{_SELECT} WHERE screen_id = %s", (screen_id,)).fetchone()
        return _row(row) if row else None

    def all(self) -> list[Enrolled]:
        with self._pool.connection() as conn:
            rows = conn.execute(_SELECT).fetchall()
        return sorted((_row(r) for r in rows), key=lambda r: (not r.live, r.name.casefold(), r.enrolled_ms))

    def revoked(self, screen_id: str) -> bool:
        now = self._ticking()
        with self._lock:
            fresh = self._revoked_at is not None and 0 <= now - self._revoked_at < self._refresh
            if fresh:
                return screen_id in self._revoked
        try:
            with self._pool.connection() as conn:
                rows = conn.execute("SELECT screen_id FROM enrolled_screen WHERE revoked_ms IS NOT NULL").fetchall()
        except errors.UndefinedTable:  # a standby whose hub in charge is older than the screens
            return False
        found = {r[0] for r in rows}
        with self._lock:
            self._revoked, self._revoked_at = found, now
        return screen_id in found

    def heard(self, screen_id: str) -> None:
        now = self._ticking()
        with self._lock:
            last = self._heard_at.get(screen_id)
            if last is not None and 0 <= now - last < HEARD_EVERY:
                return
            if len(self._heard_at) > 1000:
                self._heard_at.clear()
            self._heard_at[screen_id] = now
        try:
            with self._pool.connection() as conn:
                conn.execute(
                    "UPDATE enrolled_screen SET seen_ms = %s WHERE screen_id = %s",
                    (int(self._clock() * 1000), screen_id),
                )
        except (errors.ReadOnlySqlTransaction, errors.UndefinedTable):
            pass  # the standby learns it from the primary

    def _forget(self) -> None:
        with self._lock:
            self._revoked_at = None


_SELECT = "SELECT screen_id, name, enrolled_by, enrolled_ms, revoked_ms, revoked_by, seen_ms FROM enrolled_screen"


def _row(r: tuple[Any, ...]) -> Enrolled:
    return Enrolled(
        r[0],
        r[1],
        r[2],
        int(r[3]),
        int(r[4]) if r[4] is not None else None,
        r[5] or "",
        int(r[6]) if r[6] is not None else None,
    )


def default_enrolled_screens() -> EnrolledScreens:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise."""
    dsn = os.environ.get("DATABASE_URL")
    return PgEnrolledScreens(dsn) if dsn else EnrolledScreens()
