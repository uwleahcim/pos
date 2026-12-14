"""Migration 11: prices kept for a stretch of days (docs/prices-ahead.md, "Prices that end by themselves").

New prices kept for a day (migration 9, `prices_ahead`) stayed for good once they started: the prices of one
night, New Year's Eve, took a second visit after it, to put the old ones back by hand. A set may now be kept
with a last day. It starts as every set does, and in that moment the hub keeps a second set by itself: the
prices the menu had just before, for the day after the last (`MenuStore.ahead_start`). That second set is a
row like any other, which waits, is listed, can be changed and taken back, and starts on its day.

Three columns on `prices_ahead`, each empty on every row there is and on every set kept as before:

- `ends_on`: the last day the set's prices are to ring, where it was kept with one.
- `back_of`: on a set of prices that come back, the set whose prices it ends (`prices_ahead.id`).
- `back_from`: on such a set, the day the prices it ends were kept for, so that a list and a paper can say
  which prices end without reading the other row.

Nothing points at another table, and no row is rewritten: a set that waits when this is applied has no last
day, as it had none before. A row is still never deleted.

A hub of the version before neither reads nor writes the columns: what it keeps has no last day. It would
also start a set kept with one without keeping what comes back, so both hubs of a location are updated
before a last day is used (as for every update: docs/hub-operations.md). A database the step has not reached
(a standby whose primary has not been updated yet) has no such columns, and the menu's store then reads that
no set has a last day (`pos.menu.store._kept`).

The statement looks first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
-- Prices for a stretch of days: the last day, and for the prices that come back what they end
-- (2026-12, docs/prices-ahead.md).
ALTER TABLE prices_ahead ADD COLUMN IF NOT EXISTS ends_on DATE;
ALTER TABLE prices_ahead ADD COLUMN IF NOT EXISTS back_of BIGINT;
ALTER TABLE prices_ahead ADD COLUMN IF NOT EXISTS back_from DATE;
"""
