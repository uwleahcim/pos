# What the hub refuses to write into an order

An order is a log that is never edited, so the hub checks every operation a screen sends
(`POST /orders/{order_id}/ops`) before it is written. This page lists the checks that came out of the audit
of 2026-11-29 (`audit-2026-11-29.md`, workstream 1). The rules for voids are in `voids.md`, for dishes
changing checks in `moves.md`, for charges in `discounts.md`. Before any of them judges it, an operation is
read against what its kind declares: a value of another kind is left out, or refused where the operation
would mean something else without it ([At the door](operations.md#at-the-door)).

## Prices come from the hub

- A screen says which dish and which choices (`request`); the hub prices it from its menu and writes
  `priced`. Whatever a screen says of the price itself is dropped, on every new line.
- A new line with no `request` is refused (`invalid_line` / `no_request`, "A dish is rung in from the menu:
  this one names no choices."). Two kinds of line need none: a dish that came from another check keeps the
  price it was sold at there, and a dish that takes another's place on the same check (`replaces`) without
  choices of its own is that dish, at its price. That is how fewer of an online order's dish is rung when
  the menu has no such dish, and it is no wider than that: the dish it replaces is on the check, has a
  price and no choices of its own, is taken off by the same batch (`void_line`), and held at least as
  many. A dish rung from the menu is replaced with its choices, so the menu judges it again (86'd, the
  price now). Nothing is ever added this way.
- The hub's own dishes (an online order's, `pos.online.place`) are written straight into the log and are
  not asked.
- How many of a dish is a whole number from 1 to 999 (`MAX_QTY`), on a new line and on a changed one
  (`invalid_line` / `bad_qty`).

`backend/tests/orders/test_prices.py`. A test that wants tea at ten dollars with no menu behind it writes
the dish as the hub's own (`seed` and `own_dishes` in `backend/tests/conftest.py`).

## An amount is dollars and cents

`pos/money.py` reads every amount a screen or a file gives: a finite number with at most two places, no
more than a million, and not below zero unless the place it is read for takes one. `"Infinity"`, `"NaN"`, a
fraction of a cent and `true` are no amount. It is what reads:

- a payment and what was tendered (`invalid_payment` / `bad_value`);
- a discount's amount or percentage (`invalid_adjustment` / `bad_value`). The refusal says all a value
  has to be: "a percentage above 0 and up to 100, with at most two decimals, is needed", "an amount above
  zero, in dollars and cents, is needed". Before 2026-12-25 it said "between 0 and 100" of 33.3333%;
- the caps and charges of the location's list (`POS_PRICING`): a bad one stops the list loading;
- the menu's prices in the menu editor. The menu's measures (a factor, a weight, a yield) may have more
  places, but are finite all the same;
- the delivery fee, as before.

Reading a log that already holds a value nobody can read never fails: it counts as nothing, and a quantity
is brought back between none and 999. Every amount worked out on a check rounds to the cent by the rule the
check was opened under (`rounding.md`), which is a half going away from zero where it names none.

A stamp (`hlc`) that does not read as `wall_ms-counter-node` is refused with 422 `bad_stamp`.

`backend/tests/orders/test_money.py`.

## Nothing stays of a dish that did not come

A batch may ring a dish in and say more of it further down: how many, its seat, a hold, or take it off
again. That is what a screen sends when taps queue up behind each other, or after a gap in the Wi-Fi. Where
a rule refuses the dish (the menu does not sell it, none is left, it could not come over from another
check), what the same batch says of that dish is refused with it: `invalid_line` / `dish_refused`, "That
dish was not added to the check.", an entry of `refused` for each. The rest of the batch goes through.

Before 2026-12-25 those were stored. The check read right, because the replay passes over a change to a
dish it does not hold; but the log kept changes to a dish that never came, and a take-off left a dish with
no name in it. The screen is now told of each: where it said "Not added to Table A1: ..." for the dish
alone, it says how many steps were not added, and the status card lists the dish and the changes
(`outbox.md`).

Only a dish the batch itself rang in is meant. A dish the check already holds under that id is changed as
ever. So is a change that reaches the hub with no dish of its batch: it may be ahead of its dish, and
waits in the log for it (`voids.md`: a void always wins).

`backend/tests/orders/test_refused_dish.py`.

## A batch is read in the order of its stamps

The log reads operations by their stamps, never by the order they were sent in. So `POST /orders/{id}/ops`
sorts a batch by its stamps before any rule judges it (`append_ops`): what the rules see is what every
later reading of the log sees. A screen of ours stamps as it lists, so nothing changes for it; a batch
listed in another order gains nothing by it (`voids.md`, "What counts as a void";
`backend/tests/orders/test_void_ways_round.py` tries every order of one such batch).

## A day keeps what it said

- A check is taxed by the rates of its own day of service (`pos.orders.check.day_of`: the day it was
  opened, or the day it is promised for when that is later), whenever it is read. A rate that changes next
  month changes no earlier day's report. `check_for(..., on=)` still takes another day when one is asked.
- A closed check keeps the automatic charges it was closed with (`discounts.md`).
- A delivery is its own kind of order in the reports and for the points (`day-report.md`).

`backend/tests/orders/test_reports_hold.py`.
