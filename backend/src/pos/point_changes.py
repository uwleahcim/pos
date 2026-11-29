"""Points given or taken by hand: the one thing about points that is kept (docs/points.md, "By hand").

A guest's points are read off their checks (`pos.orders.points`), so nothing is stored for them. A manager
who gives a guest points for a complaint, or takes away points that went to the wrong number, says something
no check says. Each such change is written down here: whose points (the phone number, as everywhere), how
many (more than nothing given, less than nothing taken), why, who made it and when.

A change is never altered and never taken out. One made by mistake is put right by the opposite change, with
its own reason, so the list says both. Whoever may read the guest list reads the changes there: under the
guest, and all of them together.

It is on the hub only. Nothing here reads or moves an order, a check, a sale or a report: a change moves a
count of points and nothing else.
"""

from __future__ import annotations

import os
import re
import threading
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date
from typing import Any

from . import localtime
from .orders.points import HAND_MOST, HAND_REASON_MAX

ID = re.compile(r"^[A-Za-z0-9_-]{8,80}$")
"""What a change may be known by: the screen that sends it names it, so one sent twice is kept once."""
LISTED_MOST = 2000
"""The most changes one reading of the list hands out, the newest first: years of a busy location's."""


class Refused(ValueError):
    """A change that cannot be made as it was asked, with the sentence for whoever asked."""


class ReadOnlyError(RuntimeError):
    """This database is a standby: changes are written on the primary."""


@dataclass(frozen=True, slots=True)
class PointChange:
    """One change by hand to one guest's points."""

    change_id: str
    phone: str  # digits
    points: int  # more than nothing: given; less: taken
    reason: str
    by: str  # the name of the manager whose PIN made it
    by_id: str
    at_ms: int

    @property
    def day(self) -> date:
        """The day of service it was made on: points given count from it, points taken come off on it."""
        return localtime.service_day_of(self.at_ms)

    def as_json(self) -> dict[str, Any]:
        return {
            "id": self.change_id,
            "phone": self.phone,
            "points": self.points,
            "reason": self.reason,
            "by": self.by,
            "at_ms": self.at_ms,
            "day": self.day.isoformat(),
        }


def clean_reason(value: object) -> str:
    """The reason on one line. Raises `Refused` for none, or one longer than a line of the list."""
    reason = " ".join(str(value or "").split())
    if not reason:
        raise Refused("Say why: every change to a guest's points is kept with its reason.")
    if len(reason) > HAND_REASON_MAX:
        raise Refused(f"The reason is {HAND_REASON_MAX} letters at most.")
    return reason


def clean_points(value: object) -> int:
    """How many points a change gives (more than nothing) or takes (less). Raises `Refused` for nothing, for
    anything that is no whole number, and for more than one change moves."""
    if isinstance(value, bool) or not isinstance(value, int) or value == 0:
        raise Refused("Say how many points: a whole number, and not 0.")
    if abs(value) > HAND_MOST:
        raise Refused(f"One change gives or takes {HAND_MOST:,} points at most.")
    return value


class PointChanges:
    """Every change by hand. In memory: tests and a laptop. Every hub and the cloud use `PgPointChanges`."""

    def __init__(self) -> None:
        self._changes: list[PointChange] = []  # in the order they were made
        self._lock = threading.Lock()

    def put(self, change: PointChange) -> bool:
        """Writes a change down. False, and nothing written, when one by that id is there already: a screen
        that sent it twice (it heard no answer the first time) changed the points once."""
        with self._lock:
            if any(old.change_id == change.change_id for old in self._changes):
                return False
            self._changes.append(change)
            return True

    def get(self, change_id: str) -> PointChange | None:
        with self._lock:
            return next((old for old in self._changes if old.change_id == change_id), None)

    def of_phone(self, phone: str) -> list[PointChange]:
        """Every change to this number's points, the first first."""
        with self._lock:
            return [change for change in self._changes if change.phone == phone]

    def since(self, at_ms: int) -> list[PointChange]:
        """Every change made at or after `at_ms`, the first first."""
        with self._lock:
            return [change for change in self._changes if change.at_ms >= at_ms]


SCHEMA = """
CREATE TABLE IF NOT EXISTS point_change (
    seq       BIGSERIAL PRIMARY KEY,
    change_id TEXT NOT NULL UNIQUE,
    phone     TEXT NOT NULL,
    points    INTEGER NOT NULL,
    reason    TEXT NOT NULL,
    by_name   TEXT NOT NULL DEFAULT '',
    by_id     TEXT NOT NULL DEFAULT '',
    at_ms     BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS point_change_phone ON point_change (phone);
CREATE INDEX IF NOT EXISTS point_change_at ON point_change (at_ms);
"""

_COLUMNS = "change_id, phone, points, reason, by_name, by_id, at_ms"


def _kept(row: Sequence[Any]) -> PointChange:
    change_id, phone, points, reason, by, by_id, at_ms = row
    return PointChange(str(change_id), str(phone), int(points), str(reason), str(by), str(by_id), int(at_ms))


class PgPointChanges(PointChanges):
    """The same calls, in PostgreSQL, so the changes are there after a restart and on the hub that takes over."""

    def __init__(self, dsn: str, *, pool_size: int = 2) -> None:
        super().__init__()
        from psycopg.rows import tuple_row
        from psycopg_pool import ConnectionPool

        self._pool = ConnectionPool(dsn, min_size=1, max_size=pool_size, open=True, kwargs={"row_factory": tuple_row})
        with self._pool.connection() as conn:
            row = conn.execute("SELECT pg_is_in_recovery()").fetchone()
            if row is not None and not row[0]:
                conn.execute(SCHEMA)

    def close(self) -> None:
        self._pool.close()

    def _read(self, where: str, args: Sequence[Any]) -> list[PointChange]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    f"SELECT {_COLUMNS} FROM point_change WHERE {where} ORDER BY at_ms, seq", args
                ).fetchall()
        except errors.UndefinedTable:
            return []  # a standby whose primary has not been updated yet: nobody changed any points
        return [_kept(row) for row in rows]

    def put(self, change: PointChange) -> bool:
        from psycopg import errors

        def run() -> bool:
            with self._pool.connection() as conn:
                done = conn.execute(
                    f"INSERT INTO point_change ({_COLUMNS}) VALUES (%s, %s, %s, %s, %s, %s, %s) "
                    "ON CONFLICT (change_id) DO NOTHING",
                    (
                        change.change_id,
                        change.phone,
                        change.points,
                        change.reason,
                        change.by,
                        change.by_id,
                        change.at_ms,
                    ),
                )
                return done.rowcount > 0

        try:
            try:
                return run()
            except errors.UndefinedTable:
                # a hub that took over from one that ran before changes by hand were kept
                with self._pool.connection() as conn:
                    conn.execute(SCHEMA)
                return run()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err

    def get(self, change_id: str) -> PointChange | None:
        found = self._read("change_id = %s", (change_id,))
        return found[0] if found else None

    def of_phone(self, phone: str) -> list[PointChange]:
        return self._read("phone = %s", (phone,))

    def since(self, at_ms: int) -> list[PointChange]:
        return self._read("at_ms >= %s", (at_ms,))


def default_point_changes() -> PointChanges:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    return PgPointChanges(dsn) if dsn else PointChanges()
