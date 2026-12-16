"""Migration 12: a name for prices kept for a day (docs/prices-ahead.md, "A name for a holiday's prices").

Prices kept for a stretch of days were known by their days alone: "Ran Thursday, December 31 to Friday,
January 1". Whoever keeps them may now say what they are, "New Year's Eve", and every list says it beside the
days: what waits, the prices that come back, the stretches that ended and are kept again, the paper, and
"Prices that changed".

One column on `prices_ahead`, empty on every row there is and on every set kept with no name:

- `name`: what the manager called the set, in their own words, forty letters at the most
  (`pos.menu.ahead.name_asked`).

A name is a label. It changes no price and no day, nothing reads it to decide anything, and it is given or
changed at any time, also once the prices have started or ended (`MenuStore.ahead_name`). The prices that
come back after a stretch carry the name of the stretch they end, on their own row, so that a list and a
paper can say it without reading the other row.

A hub of the version before neither reads nor writes the column: what it keeps has no name. A database the
step has not reached (a standby whose primary has not been updated yet) has no such column, and the menu's
store then reads that no set has a name (`pos.menu.store._kept`); a set with no name is written by the
statement it always was, which names no such column.

The statement looks first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
-- A name for prices kept for a day, as whoever keeps them calls them (2026-12, docs/prices-ahead.md).
ALTER TABLE prices_ahead ADD COLUMN IF NOT EXISTS name TEXT;
"""
