# Versions of an order's operations

An order is the replay of its operations (ADR 3), and an operation can wait a long time before a hub reads
it: in a terminal's outbox while the internet and both hubs are away, in the log for as long as the
restaurant keeps its history. The code that reads it will have changed in between. So each operation says
which shape its `data` has.

## What there is

- **`v` on every operation.** A whole number from 1. `pos.sync.oplog.OP_VERSION` is the version this build
  writes and the newest it reads; today it is 1. An operation that says nothing is of version 1: every
  operation written before 2026-12-06 is, and so is one from an app older than that.
- **The app says it.** `opVersion` in `apps/pos_app/lib/outbox.dart` is the version the app writes, and the
  outbox puts it on every operation as it stamps it. An operation keeps the version it was stamped with
  however long it waits; one that an older app left waiting says none and goes out as it is.
- **On the wire**: `v` beside `kind` and `data` in `POST /orders/{id}/ops` (it may be left out) and in what
  `GET /ops` writes out.
- **In the log**: the column `ops.v` (migration 7), 1 where nothing else is said. The in-memory store keeps
  it on the `Op`.
- **The log is never rewritten.** An operation stays as its screen wrote it. An older one is read through
  `pos.sync.oplog.UPGRADES` each time it is replayed: under each version, a function that makes of an
  operation of that version the same operation one version on.
- **A hub takes nothing newer than it reads.** `POST /orders/{id}/ops` answers **409 `newer_op`** (with the
  operation's id, its `v`, and what the hub `reads`) and stores none of the batch. The app holds what a 409
  refuses and asks again, less and less often; it sets aside for good only what a 400 or 422 names
  (`apps/pos_app/lib/outbox.dart`). So a screen that was updated before its hub keeps everything rung in on
  it, says why it waits, and is taken once the hub is updated. The stores refuse the same on their own
  (`NewerOpError`), for the hub's own writers.

So the order of an update is **hubs first, then the apps**, as it already is for a new kind of operation
(422 `unknown_kind`).

## Changing the shape of an operation

Adding a field to `data` that an older reader can ignore needs no new version: a reader skips what it does
not know. A new version is for a change an older reader would get wrong: a field renamed, a field whose
meaning changed, a kind split in two.

1. Raise `OP_VERSION` in `pos/sync/oplog.py` by one.
2. Add the function for the version before to `UPGRADES` (`UPGRADES[1]` makes a version-2 operation of a
   version-1 one). It gets an `Op` and returns one; it changes `data`, never the id, the stamp or the order.
   `tests/test_op_versions.py` fails while a version has no upgrade.
3. Write the kinds and what they carry as they are in the new version: the kind's type in
   `pos/api/operations.py` ([What an operation carries, written down](operations.md)), and its words
   beside `KINDS`.
4. Release the hubs. Only then raise `opVersion` in the app (`lib/outbox.dart`), write the new shape there,
   and release it. `tests/test_op_versions.py` fails for an app that says a version its hub does not read.

A version is never taken out of `UPGRADES`: an outbox from last year is read through all of them in turn.

## Two hubs, one of them updated

- A hub of the build before reads and writes a log that has `ops.v`: it names the columns it knows, and what
  it writes is of version 1 by the column's default.
- A standby that was updated before its primary reads a log without the column. `PgOpStore` asks whether
  the column is there, reads every operation as version 1 where it is not (which is what they are), and
  looks again every 30 seconds.
