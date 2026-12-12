"""Migration 10: what was changed in new prices while they waited for their day (docs/prices-ahead.md,
"Changing what waits").

New prices kept for a day (migration 9, `prices_ahead`) could be taken back before the day and nothing else:
to put one price right, the whole set was taken back and every price put in again. A set that waits can now
be changed: one of its prices, a price taken out of it, or the day it all starts (`MenuStore.ahead_change`).

One column on `prices_ahead`, `changes`: a list with an entry for each time the set was changed, oldest
first. An entry says when (`at`) and who (`by`, as the menu's log names who saved), and what was another
afterwards: `day` (`{was, now}`, two days as "2027-01-01") where the day was moved, and `prices` (a list of
`{kind, id, was, now}`: the size or the option, the price that waited before and the one that waits since,
`now` empty for a price that was taken out of the set). `starts_on` and `prices` of the row are the set as
it stands after its last change; what it was before is here. A row is still never deleted.

Every set there is when this is applied has an empty list: nobody changed it. No row is rewritten.

A hub of the version before neither reads nor writes the column: what it keeps gets the empty list by
itself. A database the step has not reached (a standby whose primary has not been updated yet) has no such
column, and the menu's store then reads that nothing was changed (`pos.menu.store._kept`).

The statement looks first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
-- What was changed in a set while it waited, oldest first (2026-12, docs/prices-ahead.md).
ALTER TABLE prices_ahead ADD COLUMN IF NOT EXISTS changes JSONB NOT NULL DEFAULT '[]'::jsonb;
"""
