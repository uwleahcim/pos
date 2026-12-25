# The database's migrations

Every table the hub keeps in PostgreSQL is made by a **migration**: a numbered step that is applied to a
database once and written down there. A hub that starts looks which steps its database has, applies the ones
it lacks, and goes on. Nothing is asked of the owner: `sudo hubctl update` brings a new version, and the hub
that starts on it brings its database along.

Until December 2026 each of the two dozen stores made its own tables every time the hub started (a
`CREATE TABLE IF NOT EXISTS`, and an `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` for every column it had gained
since its first hubs). That worked, and it could not say which shape a database was in, could not change a
column, and ran two dozen times at every start. All of it is migration 1 now.

## For the owner

- **Updating is as before**: `sudo hubctl update`. The update backs the database up first, as always.
- The first update that brings the migrations finds the hub's tables there already and keeps them as they
  are, with every row. It takes a moment longer than a start usually does, once.
- `hubctl status` has a line for it:

  ```
  schema: 4 (customers from before)
  ```

  the newest step the database has, by its number and its name (`schema: 3 (failover stores)` on a
  hub that has the update before that one). `schema: not known` means the database is down, or the hub has
  not started on it since the update (`hubctl logs api` says why).
- Should a step ever fail on a hub, nothing of it stays in the database, the hub does not start on the new
  version, and `hubctl update` goes back to the version before by itself, as it does for any version that
  does not come up. The hub runs on as it was.

## How it works

`backend/src/pos/migrations/` holds the steps (`m001_baseline.py`, and each later one in a file of its own)
and the list of them (`MIGRATIONS` in `__init__.py`). The table that says which are applied:

```sql
CREATE TABLE schema_migrations (
    version    INTEGER PRIMARY KEY,
    name       TEXT NOT NULL,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

`pos.migrations.migrate(pool or URL)` brings a database up to the newest step:

1. **One look.** It reads `schema_migrations`. A database that has every step is left alone: two small
   questions, no lock, nothing written. This is what happens at every start but the first after an update.
2. **One program at a time.** Steps are applied under an advisory lock of the session
   (`pg_advisory_lock(7030)`). A second program that comes meanwhile (another worker, a `hubctl` command)
   waits, then looks again under the lock, finds the steps written down and tries nothing (so a program
   that may only read is not refused a change nobody needs any more).
3. **Each step in its own transaction**, with its line in `schema_migrations` written in that same
   transaction: a step is in the database whole and written down, or not at all.
4. **A step that fails** is undone with its transaction and raises `migrations.Failed`, which names the
   step, also when the database says no only at the step's `COMMIT` (a rule that is checked as the
   transaction ends, `DEFERRABLE INITIALLY DEFERRED`, as the menu's tables have them). The steps before it
   stay. The hub does not start.
5. **The lock never outlasts the call.** It is the session's, so it would stay on a connection that goes
   back to the pool. Where it cannot be given back, or the program was stopped before it knew whether it
   had been given the lock, the connection is closed and the lock goes with it. Steps that are through
   count all the same: the database is not asked again after the lock.

It is called where a store takes its hold on the database (`pos.db.pool`), so it does not matter whether the
whole hub starts or one store is made by itself (a test, `python -m pos.identity.staffctl`): the tables are
there. A pool that is handed to `db.pool` instead of a URL is its owner's to prepare.

**A standby** (the second hub, following the first) takes no writes: its steps reach it from its primary, as
every row does. `migrate` applies nothing there and says so (`Outcome.skipped == "standby"`), the hub starts
and reads what is there. The same for a database that refuses writes without being a standby
(`"read_only"`). When a standby is promoted while its hub runs, the stores that write first ask `migrate`
again: the order log with the first order it writes, the online orders' inbox and the texts at their next
round, and the three stores of step 3 with the first write that finds their table missing (`PgJobStore`
with the first paper that is queued or that a relay asks for, `PgPhotoStore` with the first photo that
arrives, `PgOrderNumbers` with the first order number that is taken). Until then the hub reads the tables
as its primary left them.

**A store that asks `migrate` again listens to the answer.** Nothing is raised for a database that takes no
writes: the answer says so (`Outcome.current` is false). A write that found no table and asks for the
database to be brought up to date (`PgCheckGuests`, `PgGuestTags`, `PgPointChanges`, and step 3's
`PgJobStore`, `PgPhotoStore` and `PgOrderNumbers`) answers "this hub is the standby" (`ReadOnlyError`, 503)
when it was not, and does not try the write a second time. The inbox and
the texts remember that their tables are there only once `migrate` has said so, not because the database
is no standby. The order log, on a database that has every step and still refuses writes, starts and
leaves its index alone.

**A database from a newer build** (after `hubctl rollback`) has steps this build does not know. They are left
as they are, and the build runs: this is why a migration only ever adds (below).

## Where a database stands

- `hubctl status`: the line `schema:` (asked of the database itself, so it is there when the API is down).
- `GET /health` on a hub with a database: `"schema": 4`.
- In the API's container, every step with when it was applied (on the restaurant's clock):

  ```
  $ sudo docker compose --project-directory /opt/pos -f /opt/pos/src/infra/hub/docker-compose.yml \
      exec api python -m pos.migrations
  001 baseline: applied 2026-12-02 09:14 EST
  002 what an option costs: applied 2026-12-03 09:02 EST
  003 failover stores: applied 2026-12-03 09:02 EST
  004 customers from before: applied 2026-12-04 09:10 EST
  schema version 4; this build knows up to 4
  ```

  `python -m pos.migrations up` applies what is missing first, as a hub does when it starts.
- `hubctl psql`, then `SELECT * FROM schema_migrations;`.
- The hub's log (`hubctl logs api`) says `database schema: applied migration 003 failover stores in 0.03 s` when
  the hub applied one, and when one failed, which and why.

## Updates, going back, backups

- **`hubctl update`** makes its backup, builds, starts the hub. The hub applies what is missing as it
  starts. If a step fails the API does not come up, and the update goes back by itself (docs/hub-operations.md,
  "Updating"); the failed step left nothing behind, so the version before finds its database as it was.
- **`hubctl rollback`** leaves the database as it is. The version before runs on it, because no step takes
  away or changes what that version reads.
- **`hubctl restore`** of a backup from before the migrations: the hub that starts on it applies
  migration 1 to it, as on the first update. A backup made since holds `schema_migrations` like any table,
  and one from before a later step gets that step when the hub starts on it (a backup from before
  migration 3 comes back without print jobs, photos or the day's numbers in it, and the hub makes the three
  tables empty; the day's order numbers go on from the orders themselves).

## Migration 1, the baseline

`m001_baseline.py` is every store's statements as they stood, in the order they stood in. Every one of them
says `IF NOT EXISTS`, so it meets either kind of database and leaves both the same:

- **an empty one** (a new hub, a test): everything is made;
- **a hub's from before the migrations**, at whatever build it last ran: what is there is kept, what is
  missing is added.

It drops, renames and rewrites nothing. One statement changes rows: an index of the orders (`orders`) that
was made before the customer's number and the promised time were kept in it has every row marked as behind
the log, and the hub that starts next works them out again from the log (`PgOpStore._ensure_index`). The
stores did exactly this themselves before.

Where each table came from:

| What | Store | Tables |
| --- | --- | --- |
| The order log and its index | `pos.sync.pgstore` | `ops`, `orders` |
| The menu | `pos.menu.store` | `unit`, `allergen`, `station`, `category`, `item`, `item_variant`, `modifier_group`, `modifier_option`, `option_word`, `modifier_attachment`, `menu`, `menu_section`, `menu_entry`, `availability_state`, `ingredient`, `ingredient_allergen`, `item_allergen_override`, `recipe`, `recipe_component`, `audit_log` |
| Settings | `pos.settings` | `setting` |
| The hub's keys | `pos.keys` | `hub_key` |
| The staff | `pos.identity.staff_list` | `staff_member` |
| Face templates | `pos.identity.faces` | `staff_face` |
| Sign-in tags | `pos.identity.tags` | `staff_tag` |
| Staff preferences | `pos.identity.preferences` | `staff_preference` |
| The time clock | `pos.timeclock` | `clock_shift`, `clock_log` |
| Shift notes and the manager's log | `pos.notes` | `shift_note`, `shift_note_seen`, `manager_log` |
| Notes on a customer | `pos.customers` | `customer_note` |
| Guest tags | `pos.guest_tags` | `guest_tag` |
| The guests of a check | `pos.check_guests` | `check_guest` |
| Points changed by hand | `pos.point_changes` | `point_change` |
| Reservations | `pos.reservations` | `reservation` |
| The waitlist | `pos.waitlist` | `waitlist_party` |
| The waste log | `pos.waste` | `waste_entry` |
| Tickets that wait for their time | `pos.printing.held` | `held_ticket` |
| The print log | `pos.printing.log` | `print_log` |
| Devices that take pushes | `pos.push.devices` | `push_device` |
| Call recordings | `pos.phones.recordings` | `call_recording`, `call_recording_cursor` |
| Online orders as they arrived | `pos.online.inbox` | `online_order` |
| Texts | `pos.texts_pg` | `text_message`, `text_thread`, `text_picture` |
| How often each map service was asked | `pos.addresses` | `map_asked` |

Fifty tables, twenty-four stores. `backend/tests/migrations/before/hub_2026_12_01.sql` is the database as
the last build before the migrations made it, written out by PostgreSQL: the tests hold migration 1 to it,
table by table, column by column, constraint by constraint and index by index.

## The steps after it

| Step | What it adds | For |
| --- | --- | --- |
| 2, what an option costs | `modifier_option.cost`, money that may be empty; no row is rewritten | `cost-per-dish.md`, "What an option costs" |
| 3, failover stores | The tables `print_job`, `event_photo` and `order_number`, empty; no table that was there is touched | `hub-operations.md`, "What a restart keeps" and "Event photos"; below |
| 4, customers from before | The table `customer_before`, empty; no table that was there is touched | `customer-list.md` |
| 5, guest details by hand | The table `guest_detail`, empty; no table that was there is touched | `guest-list.md`, "A guest's name, e-mail and address" |
| 9, prices ahead | The table `prices_ahead`, empty, and an index of the sets that wait; no table that was there is touched | `prices-ahead.md` |
| 10, prices ahead changes | `prices_ahead.changes`, JSON that starts as `[]` on every set; no row is rewritten | `prices-ahead.md`, "Changing what waits" |
| 11, prices ahead last day | `prices_ahead.ends_on`, `back_of` and `back_from`, empty on every set; no row is rewritten | `prices-ahead.md`, "Prices that end by themselves" |
| 12, prices ahead name | `prices_ahead.name`, empty on every set; no row is rewritten | `prices-ahead.md`, "A name for a holiday's prices" |
| 13, newest text of a conversation | `text_thread.last_at_ms`, `last_seq` and `last_in_seq`, filled in for every conversation from its texts by the step itself; an index of the conversations by their newest text and one of the customer's texts of a conversation | `text-inbox.md`, "The newest text of a conversation"; below |
| 14, a dish's own course | `category.course` and `item.course`, text that may be empty; no row is rewritten | `own-course.md` |

### Step 3, the failover stores

`m003_failover_stores.py` (December 2026; audit of 2026-11-29, workstream 7, item 1) is three tables for
what the hub kept only in its own memory, lost with every restart, and what the hub that takes over never
had:

| What | Store | Table | Before |
| --- | --- | --- | --- |
| Print jobs: the papers that wait for a printer, are being written, wait for their time, and the ids of the ones that printed | `pos.printing.jobs.PgJobStore` | `print_job` | `JobStore`, in memory |
| Event photos: who, when, which order, and the name of the picture's file. The picture itself is a file in the hub's photos folder (docs/hub-operations.md, "Event photos") | `pos.identity.photos.PgPhotoStore` | `event_photo` | `PhotoStore`, the newest 2,000 in memory |
| The last order number given on each day of service | `pos.orders.numbers.PgOrderNumbers` | `order_number` | `OrderNumbers`, a counter in memory that looked through the day's orders at its first number |

Fifty-three tables, twenty-seven stores. The three in memory stay for the tests and for a hub without a
database; `default_jobs()`, `default_photos()` and `default_numbers(store)` pick (the photos need
`POS_PHOTOS_DIR` beside `DATABASE_URL`).

- **Moments are the wall clock's** (`double precision`, what `time.time()` says): a lease on a print job is
  read by the other hub and after a restart, where no program's own clock means anything.
- **`seq`** (print jobs, photos) is the order the rows came in, whatever the clock said. It is an identity
  column, and a backup that is put back carries its count with it.
- **Each of the three takes its writes as one statement or one transaction on its rows**, so two programs
  on one database (two workers, the hub and a `hubctl` command) cannot hand one paper to two printers or
  one number to two orders: the print job's row is locked for the moment it changes (`SELECT ... FOR
  UPDATE`), a claim is one conditional `UPDATE`, the day's number is one `INSERT ... ON CONFLICT ... DO
  UPDATE ... RETURNING`.
- **On a standby** all three read what is there and refuse a write with `ReadOnlyError` (the API answers
  503 `read_only`, and the app goes to the hub in charge). `PgJobStore.pending()` is empty there, so a
  standby hub writes to no printer: the papers are its primary's until it is promoted, and then they are
  its own, with nothing to hand over. A relay that asks a standby for work (`claim`) is refused in the same
  way whether or not a paper waits: "nothing for you" would keep it asking the standby. An order number
  that was refused has `PgOrderNumbers` look through the day's orders again before the next one it gives.
- **Every statement looks first** (`IF NOT EXISTS`), see the rule below.

### Step 13, the newest text of a conversation

`m013_newest_text_of_a_conversation.py` (December 2026; audit of 2026-12-24) is the first step after the
baseline that **writes rows**: it fills its three new columns in for every conversation there is, from the
texts, in the step's own transaction. Nothing else could: the list of conversations reads the columns from
the hub's first moment on the new version. What makes that safe:

- it is quick (0.4 s on 12,000 conversations and 48,000 texts, on a busy test machine), and a restaurant
  has a few thousand conversations after years;
- the statement passes over every row that is right already, so run again over its own work (the suite's
  tests do that, see "Tests") it writes nothing;
- the version before neither reads nor writes the columns, so going back needs nothing. What that version
  writes meanwhile leaves the columns behind, and the store puts them right when the newer hub starts
  again (`PgTextStore._true_up`): a column that is a sum of other rows needs somebody who does that.

It also adds an index to a table of the baseline (`text_message_inbound`): the tests' database "from
before" takes it away again by name (`SINCE_INDEXES` in `test_baseline.py`).

### Step 4, the customers from before

`m004_customers_from_before.py` (December 2026) is one table, `customer_before`: the customers the
restaurant had before this POS, a row a phone number, loaded from a sheet at the hub's terminal
(`customer-list.md`). Store: `pos.customers_before.PgCustomersBefore`. Fifty-four tables, twenty-eight
stores. The table is empty until `hubctl customers import ... --apply` is run; a hub that never loads a
list is as it was. The days are `date`s of the restaurant's calendar (a sheet says a day, not a moment),
and `loaded_ms` is the wall clock's, like every moment written since step 3.

### Step 5, a guest's details typed by hand

`m005_guest_details_by_hand.py` (December 2026) is one table, `guest_detail`: what a manager typed about a
guest in the guest list, a row for each thing (`name`, `email`, `address`) of a phone number, with who
typed it and when (`guest-list.md`, "A guest's name, e-mail and address"). Store:
`pos.guest_details.PgGuestDetails`. Fifty-five tables, twenty-nine stores. The table is empty until
somebody saves a guest's name, e-mail or address in the guest list; a hub where nobody does is as it was.
`updated_ms` is the clock the orders go by (`store.now_ms()`), since what was typed is weighed against
when an order was opened.

## Writing a migration

A store that needs a new table or column gets a new migration. Never a `CREATE TABLE` or an `ALTER TABLE`
of its own: `backend/tests/migrations/test_registry.py` fails the build for one anywhere outside
`pos/migrations/`.

1. **A new file**, `backend/src/pos/migrations/m015_what_it_does.py`, with the next number: the one after
   the last line of `MIGRATIONS` (15 as this is written, after `m014_own_course.py`). It says what it does
   as `SQL = """..."""`, or as `def change(conn): ...` when SQL alone cannot (the function is handed the
   connection inside the step's transaction and must not commit).
2. **A new line** at the end of `MIGRATIONS`: `Migration(15, "what it does", m015_what_it_does.SQL)`. The
   name is the file's, with spaces.
3. **Its line in `RELEASED`** (`test_registry.py`): run the tests once, and the failure prints it.
4. **A test** of it in `backend/tests/migrations/` (to copy: `test_m002_what_an_option_costs.py` for a
   column, `test_m003_failover_stores.py` for tables): on a database at the step before, with rows in the
   tables it touches (the `scratch` fixture gives an empty database of the test's own; `hub_before` one
   with a restaurant's rows, from before the migrations).
5. **A new store** takes its hold with `db.pool(dsn)` and gets its line in `STORES` of `test_stores.py`,
   which makes each store by itself on an empty database and on one it may only read.

The rules it must keep:

- **A migration that is out is never edited**, not even a comment in its SQL. A hub that applied it does not
  apply it again, so an edit reaches only the hubs installed afterwards, and the two kinds differ for good.
  What has to change is the next migration. (`RELEASED` holds each one to what it was.)
- **It only adds.** A new table, a new column that may be empty or has a default, a new index. The version
  before must run on the database of the version after: that is what `hubctl rollback` and the update's own
  way back rely on, and what lets a standby hub of the older version follow a primary of the newer. Taking
  a column away or changing what one means is two releases: stop using it in one, drop it in a later one,
  once no hub can go back past the first.
- **It looks first all the same** (`ADD COLUMN IF NOT EXISTS`, `CREATE TABLE IF NOT EXISTS`, `CREATE INDEX
  IF NOT EXISTS`). On a hub a later step runs once, on a database that is known to be at the step before
  it, and would not need to. But the suite's own tests make room by dropping a store's tables with
  `schema_migrations` (below), and then every step runs again on a database whose other tables are as
  they were: a step that does not look first fails there, on a column or a table it added the last time
  (`test_m002_what_an_option_costs.py` holds migration 2 to it, `test_m003_failover_stores.py`
  migration 3). Migration 1 looks first for another reason: it meets databases whose tables were made
  before there were migrations.
- **It is one transaction.** No `CREATE INDEX CONCURRENTLY`, no `COMMIT`. The hub's tables are small enough
  for an index to be made in the moment the hub starts; a step that would hold a busy table for long is a
  reason to think again.
- **It is quick.** `hubctl update` waits two minutes for the API. A step that has to rewrite many rows does
  it in batches after the start (as the index of the orders does), not inside the migration.
- **The code that reads a new column must stand its absence on a standby** whose primary has not been
  updated yet (it reads what its primary has). The stores do this today: an `UndefinedColumn` on a read is
  "nothing there yet".

## Tests

- A test that wants a store on empty tables drops the tables **and `schema_migrations`** in one statement
  (`DROP TABLE IF EXISTS waste_entry, schema_migrations`). The database then looks like one from before the
  migrations, and the store the test makes next brings back what is missing. With the steps still written
  down nothing would, and the test would find no table. (`test_registry.py` says so when one is forgotten.)
- `backend/tests/migrations/`: the runner with made-up steps (`test_runner.py`: a new database, a second
  run, two programs at once, a program stopped at the lock, a standby, a database that refuses writes, a step
  that fails, one that fails only at its `COMMIT`); migration 1 on an
  empty database, on a hub's from before the migrations and on one from an older build, with rows in nearly
  every table (`test_baseline.py`); each later step on a hub's at the step before, on one from before the
  migrations, a second time over its own work, and under the build before
  (`test_m002_what_an_option_costs.py`, `test_m003_failover_stores.py`);
  every store made by itself, on a database it may only read, and a write to a table that database lacks
  (`test_stores.py`); the rules above (`test_registry.py`).
- `backend/tests/failover/`: the three stores of migration 3 themselves (a restart, a second hub on the same
  database, many writers at once, what is kept and for how long, a standby).
- They need `POS_TEST_DATABASE_URL`, like every PostgreSQL test, and work in schemas of their own, so they
  leave the suite's tables alone. With `POS_TEST_STANDBY_URL` set to a streaming standby of that database,
  ten more tests run on the standby for real (a hub that starts on it, the writes it must refuse, and each
  of migration 3's three stores on it). CI has no standby.
- A test of migration 1 hands `migrate` that one step (`ONE` in `test_baseline.py`), so that it is still
  about migration 1 when there is a migration 2.
- The database "from before the migrations" that those tests work on (`hub_before`) is filled by today's
  hub, started as the build before. Today's stores write the columns that later steps added, so those
  are there while it is filled and taken away again before a test sees it: **a step that adds a column
  to a table a store writes adds it to `SINCE_COLUMNS` in `test_baseline.py`** (a table: `SINCE_TABLES`;
  an index on a table of the baseline: `SINCE_INDEXES`).
  The fixture fails with `UndefinedColumn` until it is there.
- On every pull request that touches the hub, CI's own hub (`infra/hub/ci/hub-check.sh`) starts the image on
  a database from before and checks that it came under the migrations.
