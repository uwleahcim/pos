"""Migration 7: each operation of the order log says which shape it is of (docs/op-versions.md).

One column, `ops.v`: the version of the shape of an operation's `data` (`pos.sync.oplog.OP_VERSION`). Every
operation written before this step is of version 1, and so is one from a screen that says nothing, so the
column is 1 where nothing else is said. PostgreSQL keeps such a default beside the table and rewrites no
row, so the step is as quick on a log of years as on an empty one.

A hub of the version before goes on reading and writing this log: it names the columns it knows, and what
it writes is of version 1. A standby whose primary has not taken this step yet has no such column; the
store reads its log as version 1 throughout (`PgOpStore._has_versions`), which is what it is.

The statement looks first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
ALTER TABLE ops ADD COLUMN IF NOT EXISTS v SMALLINT NOT NULL DEFAULT 1;
"""
