# One test, both stores

Most of what the hub keeps is kept by a store that is written twice. `WaitStore` holds the waitlist in
memory, for a laptop and for the tests; `PgWaitStore` holds it in PostgreSQL, for every hub that serves a
restaurant. There are 29 such pairs. Nothing in the language holds the two halves of a pair to the same
behaviour: the PostgreSQL one overrides the calls of the one in memory, each in its own words.

Until December 2026 almost every test ran on the half in memory, and each store had one test, sometimes
two, on PostgreSQL. So the half the restaurant runs on was the half the tests said least about. A sort
that PostgreSQL does another way, a clock one half reads and the other does not, a value that comes back
as another type: none of it would have failed a test.

## How a test runs on both

`backend/tests/both.py` runs each test of a module twice, once on each half. The module says which tables
its PostgreSQL store keeps, and makes its store through `both.store`:

```python
from . import both

kept_in = both.versions("waitlist_party")


def list_at(now, store=None):
    wall = Wall(now)
    return Waitlist(store if store is not None else both.store(WaitStore, PgWaitStore), now_ms=wall), wall
```

Every test of the module is then collected as two, `[memory]` and `[postgres]`. On PostgreSQL the tables
are empty when the test begins and the stores it made are closed when it ends.

- **A test about one half only** says so, and runs once: `@both.only("postgres")` for what is still there
  after a restart, where a second store on the same database stands for the hub that started again.
- **A module where only some tests are about the store** says `both.versions(..., every=False)`. The tests
  that ask for `kept_in` run on both and the others once.
- **A test that goes on to another restaurant** says `both.another_hub()` first. Two stores made in one
  test are two restaurants in memory and one in PostgreSQL, where they are two holds on the same tables.
- **A store that takes more than the database's address** is made by two small functions:
  `both.store(lambda: PushDevices(clock=clock), lambda dsn: PgPushDevices(dsn, clock=clock))`.

Without `POS_TEST_DATABASE_URL` the PostgreSQL half is skipped, as every test that needs the database is.
CI sets it, so there every one of them runs.

## Which stores are held this way

`backend/tests/test_both_versions.py` keeps the list. It reads the hub for every class named `Pg…` and the
tests for every store made through `both.store`, and fails for a store that is in neither place.

| | Stores |
|---|---|
| On both, through `tests/both.py` | the waitlist, the waste log, the reservation book, shift notes and the manager's log, the push devices, the time clock, the staff list, staff tags, staff preferences |
| On both, by a fixture of their own from before | the order log (`tests/test_orders_index.py`, `tests/test_owed.py`), the online orders' inbox |
| Still on memory, with a test or two on PostgreSQL | the 18 named in `STILL_MEMORY_ONLY` |

The list of the ones still to do gets shorter and never longer. Moving a store's tests onto `both.py`
fails the test until its name is taken off the list and `MOST_STILL` is lowered by one. A new store with
a PostgreSQL half is not on the list, so it fails the test until its tests run on both.

The same file holds one more rule. In a module of both versions a store is not made by its class, only
through `both.store`: a test that wrote `WaitStore()` would run twice on memory and be counted as a test
of PostgreSQL. A test marked `@both.only` makes what it likes.

## What the first nine found

Eight of the nine pairs agreed in everything their tests ask. One did not: `PgPushDevices` took a clock,
as `PushDevices` does, and never read it. When a screen was last seen was the database's own time,
whatever clock the store was given. It reads the clock now, and the two say the same to the millisecond.

Two tests of the staff list made a second list for "another hub" and found the first hub's people in
it on PostgreSQL. That was the test and not the store, and is what `both.another_hub()` is for.

## What it costs

A test on both halves is run twice. The second run costs what the first did, which is mostly the hub it
builds, and about 12 ms more for emptying the tables and taking a hold on the database. The nine stores
add 144 tests and about 35 seconds of one processor to a run, spread over the eight parts CI runs side by
side.
