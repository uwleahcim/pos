# Backend

One Python service that runs unchanged on a location hub and in the cloud. It holds the order log and its
sync (`pos/sync`), the menu engine (`pos/menu`, built from `docs/menu-engine-design.md`), checks, reports
and taxes (`pos/orders`, `pos/tax`), printing (`pos/printing`), online orders (`pos/online`) and the calls
the screens use (`pos/api`). `docs/module-map.md` says which part may import which.

```
src/pos/sync/hlc.py       hybrid logical clock: a timestamp that orders events across devices with drifting clocks
src/pos/sync/oplog.py     operations, replay into an order state, merge rules, the op store with pull cursors
src/pos/sync/simulate.py  terminals and a hub syncing over a lossy channel; converges when the cables are back
src/pos/api/app.py        FastAPI: puts the hub together (stores, what runs beside it, middleware) and defines no call
src/pos/api/*.py          the calls, a module for each part of the restaurant: `ops.py` appends to the log and pulls
                          from it, `orders.py` reads an order; tests/contract/routes.txt lists every call
tests/                    worked examples, Hypothesis property tests, the simulation as a test
```

Merge rules proven by the tests:

- An order is the replay of its operations in clock order; merging two copies is the union of their operations.
- Duplicates and arrival order never change the result.
- Order fields are last-writer-wins by clock; a void always wins over a concurrent edit; a voided order stays void.
- A line changed after its course was fired is flagged, so the kitchen gets a modify ticket.
- An operation stamped more than five minutes in the future is rejected: the device must resync its clock.
  One stamped no later than the newest the log holds is not in the future, wherever the hub's clock stands.

The screens do not ask whether something changed; the hub tells them (ADR 7, `pos/api/feed.py`). A screen
holds `GET /live` open, a stream of server-sent events, and gets a line naming the orders that changed, or
`menu` or `settings`, the moment they do, and a heartbeat every second otherwise. It then reads what changed
with the calls below. What to keep in mind when changing the API:

- The feed tells orders from the log itself (`store.arrivals`), so anything appended is told whoever
  appended it. Anything else a screen shows that can change needs its own word: `feed.changed("menu")` is
  wired to `MenuService.on_change` (a save, a save made on another hub, the 86 board), `feed.changed("settings")`
  to the settings writes. A new kind of thing the screens show needs the same, or they see it only at
  their safety poll, half a minute later.
- The stream says that something changed, never what it is now. There is one way to read an order.
- A screen that has no feed (an older build, a feed that dropped) polls as before, so every read below
  still has to be cheap when asked every two seconds.
- `GET /health` counts the screens attached (`screens`). The server ends the streams itself when it is
  told to stop (`end_on_stop`); without that it would wait on them until it is killed.

Reads that the screens repeat (the open orders, the floor, an open check: when told, and every two seconds
from a terminal without the feed) must cost the same on the hub's thousandth day as on its first:

- The store keeps an index of its orders (`orders` in PostgreSQL, written in the same transaction as the
  operations): status, when opened, when last changed, and how far the order's history goes. A read picks
  its orders with `store.index(...)` and gets them with `store.views(...)`, which replays an order only when
  it changed since it was last read. Never loop over `store.order_ids()` calling `store.state()`: that
  replays every order ever taken, and took eight seconds after a month of service.
- The replays are remembered in `pos/sync/views.py`: every open order, up to a ceiling by memory, and the
  2,048 others read last (`docs/hub-reliability.md`, "Memory"). A read of more orders that are not open
  than that replays the rest at every asking.
- What `view` and `views` return is shared between requests: read it, never change it. `store.state()` is
  the caller's own copy.
- Every JSON answer to a GET carries an `ETag`, and a client that sends it back gets `304` with no body while
  the answer is the same (`pos/api/conditional.py`). `GET /orders?hours=24&brief=true` is what a list on a
  screen asks for: the open orders and the day's, without each line's choices and price.

The calls the hub answers live in `pos/api`, a module for each part of the restaurant (`orders.py`, `floor.py`,
`printing.py` and the rest), each with its request models, its helpers and one function that puts its routes
on the hub (`add_orders(app)`). `pos/api/app.py` puts the hub together (`create_app`: the stores, what runs
beside the API, the middleware, a line for each module) and defines no call. What to keep in mind:

- A new call goes into the module of its part, inside that module's `add_...(app)`; a new part gets a module
  and a line in `create_app`. `tests/test_assembly.py` fails for a call defined in `app.py`.
- `tests/contract/routes.txt` lists every call: method, path, status, the function that answers, and a mark of
  what it takes and gives. A call that is new, gone, renamed or shaped differently changes a line there, and
  the test says which: `POS_ROUTES_WRITE=1 pytest tests/contract/test_routes.py` writes the list again. Read
  the difference before it is committed: the app is built against these calls, and installed apart from the hub.
- Which part may import which is written down (`docs/module-map.md`; the contracts under `[tool.importlinter]`
  in `pyproject.toml`) and held by `tests/test_module_map.py`: the menu knows of no order, nothing but the
  server imports `pos.api`. `.venv/bin/lint-imports` says the same on its own. A new module at the root of
  `pos` is put in one of the groups there ("The modules at the root"): the same test fails until it is.
- A call says what it answers with `responses=gives(...)` and a `TypedDict` in `pos/api/answers/`
  (`docs/answers.md`). Nothing is checked while the hub runs; every answer a test is handed is read against
  its route's declaration (`tests/answers.py`), so a key that is new, gone or of another kind fails the test
  that asked. Every call declares, and a new one that does not fails
  `test_every_call_says_what_it_answers` (`tests/contract/test_answers.py`). The six that answer no JSON (the
  live stream, a photo, the menu's workbook, a recording, two pictures of a text) are named there, with what
  each answers.
- `tests/contract/test_app_fixtures.py` holds the answers the app's tests are written against
  (`apps/pos_app/test/fixtures/*.json`: a check, the floor, the menu, two dishes) to what the hub answers
  today: a field renamed in one of those answers fails there, and says which.
- A module of routes says at its top what it reads of the hub: a `Needs` (a `typing.Protocol`, a line for each
  thing) and `hub: Needs = app.state` in its `add_...(app)`; its routes read `hub.store`, never `app.state`
  (`pos/api/notes.py` shows it). `tests/test_route_needs.py` holds each list to the code, in every module
  of `pos.api`. A new module declares its `Needs` from the start.
- A file is at most 1,500 lines and the hub catches everything (`except Exception`) in no more places than it
  did: `tests/test_code_health.py` names the files that were longer on 2026-12-06, each with a ceiling
  that is never raised, and holds the count of broad handlers. Both lists only get shorter.
- The hub asks its routes in the order they were added and takes the first that fits, so a word
  (`/orders/ahead`) is added before the `{part}` that would take it for an id (`/orders/{order_id}`).

The tables in PostgreSQL are made by numbered migrations (`pos/migrations`, `docs/migrations.md`), applied by
the hub as it starts and written down in `schema_migrations`. What to keep in mind:

- A store carries no `CREATE TABLE` and no `ALTER TABLE`. A new table or column is a new file in
  `pos/migrations/` and a new line in `MIGRATIONS`; a migration that is out is never edited, and it only adds.
- A store gets its tables by taking its hold on the database (`pos.db.pool`), whether the whole hub starts or
  a test makes that one store.
- A test that drops a table drops `schema_migrations` with it, so that the store it makes next brings the
  table back. Every step then runs again on a database whose other tables are as they were, so a step says
  `IF NOT EXISTS` (migration 2, `m002_what_an_option_costs.py`, is the pattern for a new column).
- `python -m pos.migrations` (with `DATABASE_URL` set) lists the steps and which a database has; `up`
  applies what is missing.
