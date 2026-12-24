"""The rows of `prices_ahead` (docs/prices-ahead.md): new prices kept for a day, as the menu's store reads
and writes them. A row read into what the rules reckon with (`pos.menu.ahead.Kept`), every set that waits,
and the set a stretch of days leaves behind as it starts: the prices that come back after its last day.

`pos.menu.store.MenuStore` runs these inside its own transactions; nothing here opens one or takes a lock.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from datetime import date, timedelta
from typing import Any

from psycopg.types.json import Jsonb

from .ahead import Kept

WAITS = "started_at IS NULL AND back_at IS NULL"
"""A set of prices kept ahead waits while it has neither started nor been taken back."""


def kept(row: Mapping[str, Any]) -> Kept:
    # (a database the column of the changes has not reached, a standby of an older primary: none was made;
    # and one the columns of a stretch of days have not reached: no set has a last day there; nor a name
    # on one the column of the names has not reached)
    changes = tuple(row.get("changes") or ())
    return Kept(
        int(row["id"]),
        row["starts_on"],
        row["saved_at"],
        row["saved_by"],
        tuple(row["prices"]),
        changes,
        last=row.get("ends_on"),
        back_from=row.get("back_from"),
        name=row.get("name") or None,
    )


def keep_end(conn: Any, one: Kept, back: Sequence[Mapping[str, Any]], began: date) -> None:
    """Keeps the end of a stretch of days that starts in this transaction: the prices the menu had for what
    the start changes (`back`), as a set of its own for the day after the stretch's last, in the name of
    whoever kept the stretch and as of when they kept it, saying what it ends (`back_of`) and the day that
    began (`back_from`: `began`). Nothing for a set with no last day, and where the start changes nothing."""
    if one.last is None or not back:
        return
    ends = (one.last + timedelta(days=1), one.saved_at, one.saved_by, Jsonb(list(back)), one.id, began)
    if one.name is None:
        conn.execute(
            "INSERT INTO prices_ahead (starts_on, saved_at, saved_by, prices, back_of, back_from)"
            " VALUES (%s, %s, %s, %s, %s, %s)",
            ends,
        )
    else:  # (the prices that come back are called what the prices they end are called)
        conn.execute(
            "INSERT INTO prices_ahead (starts_on, saved_at, saved_by, prices, back_of, back_from, name)"
            " VALUES (%s, %s, %s, %s, %s, %s, %s)",
            (*ends, one.name),
        )


def waiting(conn: Any) -> list[Kept]:
    rows = conn.execute(f"SELECT * FROM prices_ahead WHERE {WAITS} ORDER BY starts_on, id").fetchall()  # noqa: S608
    return [kept(row) for row in rows]
