"""Migration 3: what the hub kept in its own memory and lost with every restart, and what the hub that
takes over never had (audit of 2026-11-29, workstream 7, item 1).

Three stores get a table each:

- `print_job`: the print jobs (`pos.printing.jobs.PgJobStore`), as `PrintJob` has them. A paper that waits
  for its printer, one that is being written, a future order's ticket and the ids of the ones that printed
  are there after a restart and on the other hub.
- `event_photo`: what is known of each event photo (`pos.identity.photos.PgPhotoStore`). The picture itself
  is a file in the hub's photos folder, named by `file`; the database has no picture in it.
- `order_number`: the last order number given on each day of service (`pos.orders.numbers.PgOrderNumbers`).

Moments are seconds on the wall clock, as a `double precision` (`created`, `lease_until`, `kept_at`): what
`time.time()` says, since they are compared by more than one program and after a restart. `seq` is the order
the rows came in, whatever the clock said then.

Every statement looks first (`IF NOT EXISTS`). A step runs once on a hub; a test that makes room for its
store drops `schema_migrations` with its own tables, and the steps then run again on a database that still
has these.
"""

SQL = """
CREATE TABLE IF NOT EXISTS print_job (
    job_id            TEXT PRIMARY KEY,
    seq               BIGINT GENERATED ALWAYS AS IDENTITY,
    printer           TEXT NOT NULL,
    data              BYTEA NOT NULL,
    created           DOUBLE PRECISION NOT NULL,
    status            TEXT NOT NULL DEFAULT 'queued',
    attempts          INTEGER NOT NULL DEFAULT 0,
    leased_to         TEXT,
    lease_until       DOUBLE PRECISION NOT NULL DEFAULT 0,
    lease_id          TEXT NOT NULL DEFAULT '',
    done_by           TEXT,
    done_at           DOUBLE PRECISION,
    last_error        TEXT,
    not_before        DOUBLE PRECISION NOT NULL DEFAULT 0,
    fallback_printers TEXT[] NOT NULL DEFAULT '{}',
    fallback_data     BYTEA[] NOT NULL DEFAULT '{}',
    failures          INTEGER NOT NULL DEFAULT 0,
    moved             INTEGER NOT NULL DEFAULT 0,
    size              INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS print_job_waiting ON print_job (seq) WHERE status <> 'done';
CREATE INDEX IF NOT EXISTS print_job_done ON print_job (done_at, seq) WHERE status = 'done';

CREATE TABLE IF NOT EXISTS event_photo (
    photo_id TEXT PRIMARY KEY,
    seq      BIGINT GENERATED ALWAYS AS IDENTITY,
    device   TEXT NOT NULL,
    op_id    TEXT,
    event    TEXT NOT NULL,
    staff_id TEXT,
    taken_at DOUBLE PRECISION NOT NULL,
    kept_at  DOUBLE PRECISION NOT NULL,
    size     INTEGER NOT NULL,
    file     TEXT NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS event_photo_seq ON event_photo (seq);
CREATE UNIQUE INDEX IF NOT EXISTS event_photo_file ON event_photo (file);
CREATE INDEX IF NOT EXISTS event_photo_op ON event_photo (op_id, seq) WHERE op_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS event_photo_kept ON event_photo (kept_at);

CREATE TABLE IF NOT EXISTS order_number (
    service_day DATE PRIMARY KEY,
    last_no     INTEGER NOT NULL
);
"""
