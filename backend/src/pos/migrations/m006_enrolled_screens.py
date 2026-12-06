"""Migration 6: the screens a manager enrolled, each with a key of its own (docs/screens.md).

One table, `enrolled_screen`: a row for each time a screen was enrolled (`pos.identity.screens`). `screen_id`
is the id its key names, made for that enrollment; `name` the device name the screen sends everywhere else;
`enrolled_by` the manager who typed the PIN and `enrolled_ms` when, by the wall clock. `revoked_ms` and
`revoked_by` say when the key was taken back and by whom, null and empty while it holds. `seen_ms` is when
the hub last heard from the screen with that key, written at most once a minute.

The key itself is not here: it is signed, not stored, like the staff's tokens.

The statement looks first (`IF NOT EXISTS`). A step runs once on a hub; a test that makes room for its store
drops `schema_migrations` with its own tables, and the steps then run again on a database that still has this
one.
"""

SQL = """
CREATE TABLE IF NOT EXISTS enrolled_screen (
    screen_id   TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    enrolled_by TEXT NOT NULL DEFAULT '',
    enrolled_ms BIGINT NOT NULL,
    revoked_ms  BIGINT,
    revoked_by  TEXT NOT NULL DEFAULT '',
    seen_ms     BIGINT
);
"""
