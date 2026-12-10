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
  other. It names the screen's id and name, and runs two weeks (`SCREEN_TTL`): a screen is enrolled once,
  and its key is made again as it is used, by the hub that has the list (`ScreenGate`, below). A `terminal`
  key is short and names no screen: what `hubctl` runs with (`pos.identity.screenctl`).
- `EnrolledScreens` is the list: who enrolled which screen when, when it was last heard from, and whether its
  key was taken back. `PgEnrolledScreens` keeps it in PostgreSQL, so both hubs of a location have it.

**The rule** (`screens` in the settings, `enrolled_only`) says whether a call without a good key is turned
away (`pos.api.screens.ScreenGate`). Off to start: a location enrolls its screens one by one while the hub
runs as before, and turns the rule on when the list is complete. A revoked key is turned away either way:
that is what revoking is for.

**Where the list is, the list says; where it is not, the key's days say.** The cloud's database is its own,
and a hub restored from a backup made before a screen was enrolled has no line for it: there a key is taken
on its signature alone, until it runs out, since the hub knows nothing against it. A hub that has the
screen's line goes by the line, run out or not: a live screen's key is made again on the way through, in its
last week (`RENEW_FROM`) or once it has run out, and the answer carries the new one (`pos.api.screens`,
`x-pos-screen-renewed`); a revoked screen's never is. So a revoked screen is kept out of the location's hubs
at once, and out of the cloud within two weeks, instead of the years a key once ran; and a screen that was
switched off for a month is let back in by its own hub without a manager. A stolen key is a stolen screen,
and is revoked.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import os
import secrets
import threading
import time
from collections.abc import Callable, Mapping
from dataclasses import dataclass, replace
from typing import Any

from psycopg import errors

from .. import db
from ..devices import DEVICE
from ..keys import derived, signing_key
from ..sync.pgstore import ReadOnlyError

log = logging.getLogger(__name__)

SCREEN_TTL = 14 * 24 * 3600
"""How long a screen's key holds: two weeks. Where the list is, the key is made again as the screen is used
(`ScreenGate`), so a screen is still enrolled once; where it is not (the cloud), a key that was taken back
is good for this long at most."""
RENEW_FROM = 7 * 24 * 3600
"""A key with less than this left is made again on its next call through a hub that has the list. A week:
a screen that is off for the weekend, or for a week's holiday, comes back with a key that still holds."""
TERMINAL_TTL = 10 * 60
"""How long the terminal's key holds: long enough for one `hubctl` command."""
NAME = DEVICE
"""A screen's name is the device name the app sends everywhere else: the one pattern, not a copy of it."""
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

    def read(self, token: str, *, run_out: bool = False) -> ScreenGrant | None:
        """What a key says, or None for one that is forged, malformed or run out. With `run_out`, a key that
        has run out reads too (`ran_out` tells): the gate goes by the list where it has one, and makes the
        key again. Whether the screen is still enrolled is the list's to say (`EnrolledScreens.standing`)."""
        body, _, signature = token.partition(".")
        if not body or not signature or not hmac.compare_digest(signature, self._sign(body)):
            return None
        try:
            grant = ScreenGrant(**json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4))))
        except (ValueError, TypeError):
            return None
        if not isinstance(grant.expires, int | float) or (self.ran_out(grant) and not run_out):
            return None
        return grant

    def left(self, grant: ScreenGrant) -> float:
        """The seconds a key still has; none or less once it has run out."""
        return grant.expires - self._clock()

    def ran_out(self, grant: ScreenGrant) -> bool:
        return self.left(grant) <= 0

    def due(self, grant: ScreenGrant) -> bool:
        """Whether a screen's key is to be made again, where the list has the screen live: it has less than a
        week left (`RENEW_FROM`), has run out, or has more than two weeks left (made before keys ran out in
        two weeks, so a screen rebuilt with the app that keeps the new key gets one on its first call)."""
        left = self.left(grant)
        return left < RENEW_FROM or left > SCREEN_TTL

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

    def standing(self, screen_id: str) -> str | None:
        """What the list says of a key naming this screen: `live`, `revoked` (its key was taken back: the
        call is turned away), or None for a screen the list does not know, which it knows nothing against
        (see the module: the list may not be here)."""
        with self._lock:
            row = self._rows.get(screen_id)
        return None if row is None else ("live" if row.live else "revoked")

    def revoked(self, screen_id: str) -> bool:
        """Whether a key naming this screen is to be turned away: `standing` says `revoked`."""
        return self.standing(screen_id) == "revoked"

    def heard(self, screen_id: str) -> None:
        """The screen called: when it was last heard from, for the list."""
        now = int(self._clock() * 1000)
        with self._lock:
            row = self._rows.get(screen_id)
            if row is not None:
                self._rows[screen_id] = replace(row, seen_ms=now)

    def at_hand(self, screen_id: str) -> bool:
        """Whether `standing` and `heard` for this screen are answered from memory just now, with nothing to
        ask of the database: the gate then reads a call's key on the server's loop, and on a thread otherwise
        (`pos.api.screens.ScreenGate`). Always, for the list in memory."""
        return True


REFRESH_SECONDS = 5.0
"""How long a hub goes on the list it read last (each screen's id, live or revoked): a revoke on the other
hub holds here within this."""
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
        self._standing: dict[str, str] = {}
        self._standing_at: float | None = None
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

    def standing(self, screen_id: str) -> str | None:
        now = self._ticking()
        with self._lock:
            fresh = self._standing_at is not None and 0 <= now - self._standing_at < self._refresh
            if fresh:
                return self._standing.get(screen_id)
        try:
            with self._pool.connection() as conn:
                rows = conn.execute("SELECT screen_id, revoked_ms IS NULL FROM enrolled_screen").fetchall()
        except errors.UndefinedTable:  # a standby whose hub in charge is older than the screens
            return None
        found = {r[0]: "live" if r[1] else "revoked" for r in rows}
        with self._lock:
            self._standing, self._standing_at = found, now
        return found.get(screen_id)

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

    def at_hand(self, screen_id: str) -> bool:
        """Whether the list read last is fresh and this screen's `seen_ms` is not due to be written: else
        `standing` or `heard` asks the database, and is to be called off the server's loop."""
        now = self._ticking()
        with self._lock:
            fresh = self._standing_at is not None and 0 <= now - self._standing_at < self._refresh
            last = self._heard_at.get(screen_id)
        heard = last is not None and 0 <= now - last < HEARD_EVERY
        return fresh and heard

    def _forget(self) -> None:
        with self._lock:
            self._standing_at = None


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


# --- its setting, as a manager may set it -------------------------------------------------------------------------

DEFAULT_SCREENS: dict[str, Any] = {"enrolled_only": False, "encrypted_only": False}
"""The `screens` setting to start with. Off until every screen is enrolled: a hub that turns it on turns away every
screen without a key of its own (docs/screens.md). A revoked key is turned away either way."""


def clean_screens(data: Mapping[str, Any]) -> dict[str, Any]:
    """The screens' rules as the app may set them, checked: `enrolled_only`, whether a call from a screen
    without a key of its own is turned away (`pos.api.screens`), and `encrypted_only`, whether a screen's
    call in plain http is (docs/tls.md). Either left out is off. Raises ValueError on a bad value."""
    cleaned: dict[str, Any] = {}
    for name in ("enrolled_only", "encrypted_only"):
        value = data.get(name, DEFAULT_SCREENS[name])
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        cleaned[name] = value
    return cleaned
