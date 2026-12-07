# One test, both stores

Most of what the hub keeps is kept by a store that is written twice. `WaitStore` holds the waitlist in
memory, for a laptop and for the tests; `PgWaitStore` holds it in PostgreSQL, for every hub that serves a
restaurant. There are 29 such pairs. Nothing in the language holds the two halves of a pair to the same
behaviour: the PostgreSQL one overrides the calls of the one in memory, each in its own words.

Until December 2026 almost every test ran on the half in memory, and each store had one test, sometimes
two, on PostgreSQL. So the half the restaurant runs on was the half the tests said least about. A sort
that PostgreSQL does another way, a clock one half reads and the other does not, a value that comes back
as another type: none of it would have failed a test.

Every one of the 29 now has its tests run on both halves.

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
- **A hub that makes the store itself.** Many tests build their hub through helpers that hand it no store,
  and the hub makes its own (`pos.api.app.default_guest_tags`). The module names what the hub makes it
  with, and the two halves:
  `both.versions("guest_tag", hubs={"default_guest_tags": (GuestTags, PgGuestTags)})`. Every hub a test
  of the module builds then keeps its tags in the half the test is about, whichever helper built it.
  Nothing changes for a hub built outside such a test, so a helper other modules borrow is left as it is.
- **A test that goes on to another restaurant** says `both.another_hub()` first. Two stores made in one
  test are two restaurants in memory and one in PostgreSQL, where they are two holds on the same tables.
- **A helper that other modules borrow** says `both.store(..., lent=True)`. The tests of bags borrow the
  hub of the held tickets' tests, and are not about the held tickets: for them the helper makes the store
  in memory, as it always did. Anywhere else, `both.store` outside a test of both versions fails.
- **A store that takes more than the database's address** is made by two small functions:
  `both.store(lambda: PushDevices(clock=clock), lambda dsn: PgPushDevices(dsn, clock=clock))`.
- **A store the hub hands something to.** The hub hands the order numbers its order log
  (`default_numbers(store)`). What it hands over goes to whichever half is made, after the database's
  address: `hubs={"default_numbers": (OrderNumbers, PgOrderNumbers)}`.
- **A store that keeps files beside its rows** is given `both.folder()`, a folder of the test's own. The
  photos' pictures are files: `both.store(PhotoStore, lambda dsn: PgPhotoStore(dsn, both.folder()))`.
- **A store that asks whether its table was made just now** says `both.versions(..., made_now=True)`. The
  held tickets do: a hub that finds no table of them takes on the orders sent ahead before it kept any
  (`PgHeldTickets.fresh`). For such a module the tables are dropped between tests and not only emptied,
  so each test begins as a hub with nothing kept does.

Without `POS_TEST_DATABASE_URL` the PostgreSQL half is skipped, as every test that needs the database is.
CI sets it, so there every one of them runs.

## Which stores are held this way

`backend/tests/test_both_versions.py` holds the rule. It reads the hub for every class named `Pg…` and the
tests for every store made through `both.store` or named in `hubs=`, and fails for a store whose tests do
not run on both.

| | Stores |
|---|---|
| On both, through `tests/both.py` | the waitlist, the waste log, the reservation book, shift notes and the manager's log, the push devices, the time clock, the staff list, staff tags, staff preferences; a customer's note, the customers from before, a guest's tags, what was typed about a guest, points changed by hand, who sat on which check; the texts; the print log, the held tickets, the settings, the keys, the enrolled screens, the faces, the call recordings, the count of what the map services were asked; the print jobs, the order numbers, the photos |
| On both, by a fixture of their own from before | the order log (`tests/test_orders_index.py`, `tests/test_owed.py`), the online orders' inbox |

There was a list of the stores still to do in that file. It began at 18 names, got shorter with each batch
and is gone. A new store with a PostgreSQL half fails the test until its tests run on both; there is no
list to put it on.

The same file holds one more rule. In a module of both versions a store is not made by its class, only
through `both.store`: a test that wrote `WaitStore()` would run twice on memory and be counted as a test
of PostgreSQL. A test marked `@both.only` makes what it likes.

## What it has found

**The push devices** (the first nine stores). `PgPushDevices` took a clock, as `PushDevices` does, and
never read it. When a screen was last seen was the database's own time, whatever clock the store was
given. It reads the clock now, and the two say the same to the millisecond.

**The texts** (the next seven). The two halves disagreed about keeping something under a name a second
time: in memory the second took the place of the first, in PostgreSQL the first stood, and a test of the
PostgreSQL half said so. The hub counts on the second taking the first's place: a link to a place that was
first looked at with the maps off is kept again, with its map, once the maps are on. On PostgreSQL that
second keeping did nothing. So on every hub, each time a screen read such a link the hub asked
OpenStreetMap for the six tiles of its map again, for as long as the text was kept. `PgTextStore` replaces
now, as the one in memory does. A test that reads a link through the hub found it, and no test of the
store alone would have: that is why the tests of a store's module run on both, and not only the few that
call the store directly.

**The next eight** (the print log, the held tickets, the settings, the keys, the enrolled screens, the
faces, the call recordings, the map services' count). No difference between the halves. One test of the
keys took a key away by reaching into the dictionary of the store in memory, which the PostgreSQL half
has and never fills; it takes the key away through the store now (`drop`), as the hub does.

**The last three** (the print jobs, the order numbers, the photos). No difference between the halves in
what their tests ask. Most of the work was in the tests of the print jobs. In memory a job is one object
from first to last, and a test that held it saw it change in its hands when a relay claimed it or a line
printed it. From PostgreSQL a job is read from its row, and the one the test holds stays as it was. The
tests look at a job through its store now (`store.get`), which is right for both and is what the hub does.

Three things are different on purpose, and their tests stay on one half:

- **How many photos are kept.** In memory the oldest goes as the next arrives. The hub takes the old ones
  away on a thread beside the arrival, once a minute at the most, so no screen waits for it. Each half has
  its own test of that (`tests/failover/test_photos.py` for the hub's).
- **A standby asked for an order number.** In memory it counts and the order is refused a moment later;
  the hub's half refuses the number itself. `tests/orders/test_number_standby.py` and
  `tests/failover/test_order_numbers.py`.
- **What only a database has**: a hub that starts again, two programs on one database, a standby. Those
  are the tests of `tests/failover/`, on PostgreSQL alone.

The other twenty-five pairs agree in everything their tests ask.

**Tests that took two hubs for two restaurants.** A handful of tests build a second hub to compare with
("a hub where nothing was typed") and found the first hub's rows in it on PostgreSQL. That was the test
and not the store, and is what `both.another_hub()` is for.

Before the second batch the whole suite was run once with every store a hub makes itself in PostgreSQL
and every table emptied between tests. Of some 6,090 tests 21 failed: 20 for reasons of the test (two
hubs on one database, a test of what a hub does without a database) and one for the texts above.

## What it costs

A test on both halves is run twice. The second run costs what the first did, which is mostly the hub it
builds, and 10 to 25 ms more for emptying the tables and taking a hold on the database. The first nine
stores added 144 tests and about 35 seconds of one processor to a run. The next seven added 264 tests and
about a minute and a half, most of it the guests' tests, which each build a year of orders. The eight
after that added 229 tests and about half a minute, and the last three 57 tests and about ten seconds. It
is spread over the eight parts CI runs side by side.
