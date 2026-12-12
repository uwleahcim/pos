"""Migration 9: the new prices that wait for a day (docs/prices-ahead.md).

Until now a price was the menu's from the moment it was saved. The owner can now save new prices and say
the day they start: until that day everything rings at the price the menu has, and on it the hub puts the
new ones on the menu by itself, as a save of its own.

One table, `prices_ahead`, with a row for each time new prices were kept for a day (`MenuStore.ahead_keep`):

- `starts_on`: the day they start, a day of the restaurant's own calendar. The hub starts them once that
  day's service has begun (`pos.localtime.NIGHT_ENDS` that morning), or at its next look after that.
- `saved_at`, `saved_by`: when they were kept and who kept them, as the menu's log names who saved.
- `prices`: what was kept, a list of `{kind, id, price, names}`: a size (`kind` "size", `id` as the menu
  engine names a size, "WINGS:6pc") or an option ("option", "addons:shrimp"), its new price as dollars and
  cents ("10.95"), and the names it had when it was kept.
- `started_at`, `started_save`: when the hub put them on the menu, and the menu's revision that save left
  (the number "the prices that changed" names the save by); both empty while they wait. `started_save` stays
  empty where the start changed nothing (every one of them gone from the menu, or at that price already).
- `back_at`, `back_by`: when they were taken back before their day and by whom; empty otherwise. A row is
  never deleted: what was kept and taken back stays written down.

A row waits while `started_at` and `back_at` are both empty; the index is of those, by their day.

A hub of the version before neither reads nor writes the table. A database the step has not reached (a
standby whose primary has not been updated yet) has none, and the menu's store then reads that nothing
waits (`MenuStore.ahead_waiting`).

The statements look first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
CREATE TABLE IF NOT EXISTS prices_ahead (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    starts_on     DATE NOT NULL,
    saved_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    saved_by      TEXT,
    prices        JSONB NOT NULL,
    started_at    TIMESTAMPTZ,
    started_save  BIGINT,
    back_at       TIMESTAMPTZ,
    back_by       TEXT
);
CREATE INDEX IF NOT EXISTS prices_ahead_waiting ON prices_ahead (starts_on, id)
    WHERE started_at IS NULL AND back_at IS NULL;
"""
