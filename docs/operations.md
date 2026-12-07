# What an operation carries, written down

An order is the replay of its operations (ADR 3). There are 17 kinds (`pos.sync.oplog.KINDS`), and each
carries what it says in `data`: a new dish its line, its choices and its price; a payment its amount and
how it was paid. An operation is kept for good, in the log for as long as the restaurant keeps its history
and in a terminal's outbox for as long as no hub answers, and it is written in two programs that are
installed apart: the app, and the hub for what it fills in on the way.

What each kind carries was written in comments beside `KINDS`, and read by hand wherever the log is
replayed: nothing would have said that one side had spelled a key another way. So each kind now says what
it carries, as each answer does ([What the hub answers, written down](answers.md)).

## What there is

- **A type for each kind**, in `backend/src/pos/api/operations.py`: a `TypedDict` for its `data`, and
  `DECLARED` names the type of every kind. A key is there or not; the few the replay cannot do without are
  `Required` (a dish's `line_id` and `item`, a payment's `payment_id`). One that may be `null` says
  `| None`. What every kind may carry (`by`, `by_id`, `offline`) is `Said`; what a manager approved is
  `Approved`. An order's fields are the same type the answers use (`OrderFields`), and so are a dish's
  choices (`DishRequest`) and its price (`Priced`): what a screen writes and what it is answered cannot
  drift apart.
- **As the log holds it.** A type describes the operation after the hub has done its part: it prices the
  dish from its menu, numbers a to-go order, fills in the name of a void's reason and the rule of a charge,
  and swaps a manager's `approval` for who approved (`approved_by`). `approval` is declared because a
  screen sends it. No stored operation carries one.
- **Nothing is checked while the hub runs.** `POST /orders/{id}/ops` refuses what its own rules refuse
  ([What the hub refuses to write into an order](order-log-integrity.md)); it does not read an operation
  against its type. See "What this does not do yet".
- **Every test holds it.** Both order logs, the one in memory and the one in PostgreSQL, read each
  operation they store in a test against the type of its kind (`backend/tests/operations.py`, on for every
  test from `tests/conftest.py`). It may carry no key the type does not name, at any depth, and each value
  is of the declared kind: no number where a string is declared, no `null` where none is allowed, no
  `approval`. The test that stored it fails at the line that stored it, whatever the test is about, and
  says which key. Where a route between the test and the log answers 500 instead, the test fails all the
  same. A run of the suite reads about 56,000 operations.
- **A test that stores what nobody writes says so**: `@pytest.mark.any_operation`. It is for the tests of
  what the replay makes of a log it cannot trust (a time that is no time, a dish that is a code and nothing
  else). Three tests carry it today.

`backend/tests/contract/test_operations.py` holds the arrangement itself: every kind declares; the fields
the replay keeps (`ORDER_FIELDS`, `LINE_FIELDS`) are the fields declared; with the keys it always has and
no other, every kind is one the replay reads; the reading finds a key too many, a value of another kind
and a stored `approval`, in both logs; and two tables with an evening behind them store every kind through
the hub, so no declaration is one that no test happens to read.

## Changing what a kind carries

A new key that an older reader can pass over: write it in the kind's type, and in the app where a screen
writes it. Until the type names it, the first test that stores it fails. No new version is needed.

A key renamed, a key whose meaning changes, a kind split in two: that is a new version of the operation
([Versions of an order's operations](op-versions.md)). The types describe the version the hub writes now.
A test that stores an older one is not read against them.

A new kind gets a type and its line in `DECLARED`, or `test_every_kind_declares_what_it_carries` fails.

## What this does not do yet

- **The app's side.** The app writes its operations by hand (`apps/pos_app/lib/`), and nothing holds them to
  these types yet. The answers have that (`apps/pos_app/test/answers.json` and `answers_test.dart`), and
  the operations get the same next.
- **The hub takes what does not fit.** Found while writing this (2026-12-07): the replay reads most of what
  it finds loosely, but not all. A new dish, a changed one or a void with no `line_id` is answered 500 by
  the hub, and the app's outbox asks a 500 again for as long as it takes, with everything rung in on that
  screen since waiting behind it. On the hub that keeps its log in memory the operation is stored first,
  and the order, the list of orders and the floor then answer 500 as well. A value of another kind (guests
  `"two"`, a list for a table) is stored by both and answered back as it came, which is not what the
  answers declare. The app in this repository sends none of these; a build that did would not be stopped
  by the hub.
