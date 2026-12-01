# What a screen works out by itself, and how it is kept the same as the hub

The hub owns every rule: what a dish costs, what a discount takes off, what tax falls on what. A screen
still has to show a number before the hub has answered, and with no hub at all (the red cloud): the total
of a check with a dish just rung in ("Total (updating)"), the price on a choice's button, whether a
discount may go on top of another, what points take off. Since 1 December 2026 (the audit of 29 November,
workstream 6) everything a screen works out this way is done the way the hub does it, to the cent, and one
file of worked examples holds the two together.

What changed for the person at the screen:

- **A drink is taxed as a drink, food as food.** Before, every tax rate on the check fell on everything a
  screen had just rung in, so a check with food and alcohol in a town with a tax on alcohol showed too much
  until the hub answered. A gift card rung in shows no tax.
- **A rate written to three places is read whole.** 6.875% of $100.00 is $6.88; a screen used to read the
  rate as 6.87%.
- **Discounts come off in the hub's order**: the ones on a dish, then the ones on the whole check, then a
  guest's points, and a discount that leaves alcohol out comes off the food alone.
- **The discount sheet refuses what the hub refuses.** A discount that cannot go on top of another says so
  and **Apply** stays off, where before it said so and let the hub refuse it. One that goes on a dish is
  only held back by a discount on that dish or on the whole check, not by one on another dish. A guest's
  points hold nothing back. The same rule greys out the reasons in the comp menu of a dish.
- **An amount typed is dollars and cents or it is not taken.** `12.505` is refused, on the discount sheet,
  for an open price and for cash on the pay screen; it is no longer rounded one way or the other.
- **A dish dragged into the same gap again and again always lands where it was let go.** See "Places on
  the check" below.

## For developers

### Money in the app: `lib/money.dart`

- An amount is whole cents, an `int`. Anything written with more places (a tax rate, what a word on a
  choice multiplies by, what points are worth) is a `Dec`: the digits exactly as written, until the one
  place it is rounded, which is the place the hub rounds it. **No amount goes through a `double`**:
  `double.parse("1.15") * 100` is 114.99999999999999.
- `cents(text)` reads what the hub wrote (0 for no number, as the hub's `read`); `typedCents(text)` reads
  what a person typed and is null for what the hub's `money()` refuses (no number, finer than cents, below
  nothing, over a million dollars); `money(cents)` writes it back; `percentOf(cents, rate)` is a rate of an
  amount, a half going up; `divided(a, b)` shares cents out in proportion; `Dec.cents` and `Dec.centsDown`
  round to the cent, a half going up or what is past the cent dropped (points).
- `lib/local_order.dart` exports it. The four older ways of reading money (`cents` there, `choiceCents` and
  `typedPrice` in `lib/menu.dart`, `_cents` and `pointsCents` in `lib/points.dart`, `DiscountRule.problem`
  in `lib/pricing.dart`) all go through it now, and so do the pay dialog and the item sheet's total.
- Left as they were, because they only compare or show a figure and charge nothing: the reports
  (`day_report`, `sales_report`, `dishes_report`, `guests_report`, `today`), the sample sentences of the
  points and guest-display settings, and the delivery-fee settings form, whose amounts the hub checks.

### The check a screen estimates: `estimateCheck` in `lib/local_order.dart`

It follows `check_for` (`backend/src/pos/orders/check.py`) step by step:

1. Each line is `unit price × quantity` to the cent. A line the hub has not priced takes the price and the
   **tax class** the screen knew when it was rung in (`LocalLine.taxClass`, from the menu's `tax_class`),
   and `prepared_food` where it knew none.
2. Discounts, sorted as the hub sorts them: on a line, on the check, points last. Percent, amount and comp
   as `_discount_amount` does them, never more than what is left. A reward is at most one of the dish. One
   on the check is shared out over the lines in proportion, the odd cents on the largest
   (`_spread`), and one with `not_on` only over the lines whose class is not in it.
3. Charges on the discounted subtotal.
4. Tax from the check's **`tax_table`**: each rate on the lines and charges of the classes it falls on,
   summed then rounded, or rounded line by line where the location rounds that way. An exempt check keeps
   its lines at 0.00 and says what was not charged.

So that a screen can do step 4, the hub's check gained three things (all additions; an older app ignores
them):

- `tax_table: {rounding, rates: [{component, name, jurisdiction, rate_pct}], classes: {class: [codes]}}`,
  the rates in force for this check's kind of order on its day, and which fall on each class (`default`
  for a class not listed). `TaxProfile.table` in `backend/src/pos/tax/model.py`. The app keeps the last one
  with the saved taxes, so a check opened with no hub is taxed by class too.
- `tax_class` on each charge that is taxed (null on one that is not).
- `not_on` on a discount that leaves classes out.

An app on a hub from before this has no table and falls back to what it did: every rate on everything,
points as the hub last said. The rate is still read whole.

### The worked examples: `backend/tests/contract/golden.json`

One file, written by the hub's own code and read by both sides:

- `backend/tests/contract/test_golden.py` builds every example from the hub's functions (`pos.money`,
  the menu engine's choice price, `pos.orders.split`, the pricing rules and the stacking check,
  `check_for`) and fails if the file is not exactly what the code gives now.
- `apps/pos_app/test/golden_contract_test.dart` reads the same file and holds `cents`, `typedCents`,
  `percentOf`, `pointsCents`, `choiceCents`, `equalParts`, `placedOn`, `DiscountRule.problem`,
  `PricingRules.stackingProblem` and `estimateCheck` to it.

**When a rule of the hub changes**, its own test goes red until the file is written again:

```
cd backend && POS_GOLDEN_WRITE=1 .venv/bin/python -m pytest -q tests/contract
```

Commit the new `golden.json`. CI then runs the app's tests as well (a change under
`backend/tests/contract/` counts as a change to the app), and they stay red until the app follows. A new
rule the app mirrors gets a new example in `build()` of `test_golden.py`, never a number typed into the
file by hand.

### Stacking: `PricingRules.stackingProblem` in `lib/pricing.dart`

The hub's rule (`_discount_problems` in `pos/orders/adjustments.py`, called from `api/app.py`): the
discounts a new one meets are the ones on the same dish and the ones on the whole check, or every one of
them when the new one goes on the whole check; points are not among them. It is refused when it meets any
and either does not stack itself, or one it meets is of a reason still on the list that does not. The
discount sheet and the comp menu both ask this one function.

### Places on the check: `lib/check_order.dart`

A line's place is its `rank`, a number; a line dragged between two others takes a rank between theirs.
That room is halved every time and a number runs out of halves after some fifty drops in one place; two
screens that each add a dish after the same last one also leave two lines at one rank. From there a line
used to land wherever its id sorted.

- `noRoom(before, after)`: the two are less than `1e-9` apart.
- `ranksBetween` then gives the lines in hand `before + 1`, `before + 2` and so on, and `dropOf` lists in
  `Drop.shifted` the lines that stay and move down to make that room: from the one below the gap on, in
  the check's own order whatever course or bag each is under, one apart, until a line already stands that
  far down. A voided line is left where it is (the hub changes nothing on a void).
- `dropOps` (`lib/line_ops.dart`) is what the order screen sends for a drop: the lines in hand, then a
  `set_line` with the rank alone for each line that made room.

Tests: `apps/pos_app/test/move_lines_test.dart` (the group "where lines land when the two around the room
leave none between them", with a dish dragged into one gap eighty times), `money_test.dart`,
`estimate_classes_test.dart`, `discount_test.dart`, `comp_test.dart`, `capture_only_test.dart`,
`local_order_test.dart`; `backend/tests/orders/test_tax_table.py`.
