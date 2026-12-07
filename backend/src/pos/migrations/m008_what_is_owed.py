"""Migration 8: what the hub still owes for a batch of the order log (docs/after-a-step.md).

A step of an order is stored first and followed after: its tickets are made, its customer is texted. Until
now nothing said that the second half was still to come, so a call that failed after the log had the batch,
or a hub that stopped there, left a dish that counts as sent and was never printed.

One table, `ops_owed`, with a row for each batch that something is owed for, written in the transaction
that stores the batch (`PgOpStore.append`) and taken away when it is done (`PgOpStore.settled`). On a hub
that works it is empty but for the moment between the two.

- `batch`: the id of the first operation of the batch that was new.
- `op_ids`, `orders`: the operations that were new, in the order they were stored, and the orders they are of.
- `parts`: what is owed, in the hub's words for it (`pos.api.owed`).
- `at_ms`, `tried_ms`: when the batch was stored and when it was last taken up again, in milliseconds on the
  wall clock, as the log's own stamps are; `tries` counts how often.

A hub of the version before neither reads nor writes the table. A database the step has not reached (a
standby whose primary has not been updated yet, promoted) has none, and the store then writes nothing down
(`PgOpStore._has_owed`).

The statement looks first (`IF NOT EXISTS`), as every step does (docs/migrations.md).
"""

SQL = """
CREATE TABLE IF NOT EXISTS ops_owed (
    batch     TEXT PRIMARY KEY,
    op_ids    JSONB NOT NULL,
    orders    JSONB NOT NULL,
    parts     JSONB NOT NULL,
    at_ms     BIGINT NOT NULL,
    tries     INTEGER NOT NULL DEFAULT 0,
    tried_ms  BIGINT
);
"""
