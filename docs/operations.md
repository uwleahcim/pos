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
- **Two shapes, which differ in little.** `DECLARED` is an operation as the log holds it, after the hub has
  done its part: it prices the dish from its menu, numbers a to-go order, fills in the name of a void's
  reason and the rule of a charge. `SENT` is the operation as a screen sends it. It is the same but for
  three things a screen says in its own words and the hub writes down in the hub's:

  | A screen sends | The log holds |
  | --- | --- |
  | `approval`, the token a manager's PIN gave it | `approved_by`, who that was |
  | `delivery_fee` as the band it picked or the amount it typed (`FeePicked`) | the fee as it is charged here (`DeliveryFee`) |
  | `tax_exempt` as for whom and under which certificate (`ExemptAsked`) | that, with who marked it, when, and the manager behind it (`OrderTaxExempt`) |

  No stored operation carries a screen's word for any of the three.
- **Nothing is checked while the hub runs.** `POST /orders/{id}/ops` refuses what its own rules refuse
  ([What the hub refuses to write into an order](order-log-integrity.md)); it does not read an operation
  against its type. See "What this does not do yet".
- **Every test holds it.** Both order logs, the one in memory and the one in PostgreSQL, read each
  operation they store in a test against the type of its kind (`backend/tests/operations.py`, on for every
  test from `tests/conftest.py`). It may carry no key the type does not name, at any depth, and each value
  is of the declared kind: no number where a string is declared, no `null` where none is allowed, none
  of a screen's own words. The test that stored it fails at the line that stored it, whatever the test is about, and
  says which key. Where a route between the test and the log answers 500 instead, the test fails all the
  same. A run of the suite reads about 56,000 operations.
- **A test that stores what nobody writes says so**: `@pytest.mark.any_operation`. It is for the tests of
  what the replay makes of a log it cannot trust (a time that is no time, a dish that is a code and nothing
  else).

`backend/tests/contract/test_operations.py` holds the arrangement itself: every kind declares; the fields
the replay keeps (`ORDER_FIELDS`, `LINE_FIELDS`) are the fields declared; with the keys it always has and
no other, every kind is one the replay reads; what a screen sends is what the log holds but for the three
things above; the reading finds a key too many, a value of another kind and a screen's own word that was
stored, in both logs; and two tables with an evening behind them store every kind through
the hub, so no declaration is one that no test happens to read.

## Changing what a kind carries

A new key that an older reader can pass over: write it in the kind's type, and in the app where a screen
writes it. Until the type names it, the first test that stores it fails. No new version is needed.

A key renamed, a key whose meaning changes, a kind split in two: that is a new version of the operation
([Versions of an order's operations](op-versions.md)). The types describe the version the hub writes now.
A test that stores an older one is not read against them.

A new kind gets a type and its line in `DECLARED`, or `test_every_kind_declares_what_it_carries` fails.

## The app's side

The app writes its operations by hand, where a screen is tapped (`apps/pos_app/lib/`), and a test holds
them to the declarations.

- **`apps/pos_app/test/operations.json`** is the declarations as the hub's tests write them out: for each
  kind the name of its type, and every type it is made of. The hub's tests write it
  (`POS_ROUTES_WRITE=1 pytest tests/contract`) and fail when it is out of date. So a declared kind that
  changes changes a file in the app, and the app's tests run.
- **The app's pretend hub reads every operation it is sent** against that file
  (`apps/pos_app/test/operations.dart`, called from `test/hub.dart`, which nearly every screen test talks
  to, and from the stand-in of the discount tests). No key the kind does not declare, every key it always has, no value of another kind. The test that
  sent it fails when it ends, whatever it is about, and says which key. The pretend hub answers as a hub
  does meanwhile, so the test runs as it would have.
- **A test that sends what no screen writes says so**: `anyOperation()`.
- `apps/pos_app/test/operations_test.dart` holds the reading itself.

What this catches before a tablet does: a key spelled another way on the app's side, a count sent as a
string, a new key a screen starts to write that the hub has never heard of.

The file is the operations as a screen sends them (`SENT`). The keys that are the hub's own to fill in
(`priced`, `approved_by`, `reason_name`) are declared there too, since the log holds them; the app sends
none of them that matter, and the hub drops a price a screen names.

Run over all of the app's tests when this was written, the reading found the app's operations fit, with
two exceptions that were the declaration's fault and not the app's: the delivery fee and the tax exemption
above, which had been declared only as the log holds them.

Sixteen of the seventeen kinds are sent by the app's tests and read this way. The seventeenth,
`void_order`, no screen of the app writes: the app only reads it. A few tests of the outbox itself talk to
a stand-in of their own and write their operations by hand (`capture_only_test.dart`,
`failback_test.dart`): those are not read.

## What this does not do yet


- **The hub takes what does not fit.** Found while writing this (2026-12-07): the replay reads most of what
  it finds loosely, but not all. A new dish, a changed one or a void with no `line_id` is answered 500 by
  the hub, and the app's outbox asks a 500 again for as long as it takes, with everything rung in on that
  screen since waiting behind it. On the hub that keeps its log in memory the operation is stored first,
  and the order, the list of orders and the floor then answer 500 as well. A value of another kind (guests
  `"two"`, a list for a table) is stored by both and answered back as it came, which is not what the
  answers declare. The app in this repository sends none of these; a build that did would not be stopped
  by the hub.
