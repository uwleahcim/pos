# What a screen works out by itself, and how it is kept the same as the hub

The hub owns every rule: what a dish costs, what a discount takes off, what tax falls on what. A screen
still has to show a number before the hub has answered, and with no hub at all (the red cloud): the total
of a check with a dish just rung in ("Total", and "updating" under it), the price on a choice's button, whether a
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
- **A big party's gratuity and a delivery's fee are in a screen's own total** (since 27 December 2026).
  Before, a screen that reached no hub had only the charges a hub had already put on: a check opened in an
  outage, or a party that grew to six in one, was told a total without the 18%, a delivery taken in one was
  told a total without its fee, and each was short by that much once the hub was back.

## For developers

### Money in the app: `lib/money.dart`

- An amount is whole cents, an `int`. Anything written with more places (a tax rate, what a word on a
  choice multiplies by, what points are worth) is a `Dec`: the digits exactly as written, until the one
  place it is rounded, which is the place the hub rounds it. **No amount goes through a `double`**:
  `double.parse("1.15") * 100` is 114.99999999999999.
- `cents(text)` reads what the hub wrote (0 for no number, as the hub's `read`); `typedCents(text)` reads
  what a person typed and is null for what the hub's `money()` refuses (no number, finer than cents, below
  nothing, over a million dollars); `money(cents)` writes it back; `percentOf(cents, rate)` is a rate of an
  amount; `divided(a, b, times: n)` shares cents out in proportion (`a × n / b`, the product worked out
  past what an `int` holds); `Dec.cents` and `Dec.centsDown` round to the cent, a half going away from zero
  or what is past the cent dropped (what points take off), and `Dec.floor` drops what is past the point
  (points earned).
- **Which cent an amount between two cents becomes is the location's choice** (`rounding.md`): `CentRule`
  has the hub's seven rules, and `cents`, `percentOf`, `divided` and `Dec.centsBy` take one. Where none is
  named they round a half away from zero, as every check did before there was a choice
  (`CentRule.standard`, the hub's `STANDARD`).
- `lib/local_order.dart` exports it. The four older ways of reading money (`cents` there, `choiceCents` and
  `typedPrice` in `lib/menu.dart`, `_cents` and `pointsCents` in `lib/points.dart`, `DiscountRule.problem`
  in `lib/pricing.dart`) all go through it now, and so do the pay dialog and the item sheet's total.
- The sample sentences of the points settings ("A guest who spends $100.00 earns 115 points ... 0.35%
  back", "a $20.00 check earns 34 points") are worked out the same way: `pointsEarned` and `backPercent` in
  `lib/points.dart`, on the rates as written. Through a `double`, 1.15 points a dollar said 114.
- Left as they were, because they only compare or show a figure and charge nothing: the reports
  (`day_report`, `sales_reports`, `dishes_report`, `guests_report`, `today`), the sample sentences of the
  guest-display settings, and the delivery-fee settings form, whose amounts the hub checks.

### The check a screen estimates: `estimateCheck` in `lib/local_order.dart`

It follows `check_for` (`backend/src/pos/orders/check.py`) step by step, rounding to the cent by the rule
the check was opened under (`Check.centRule`, the hub's `cent_rule`; `rounding.md`). A check opened with no
hub goes by the rule this screen last read (`PosApi.centRounding`, kept with the saved taxes):

1. Each line is `unit price × quantity` to the cent. A line the hub has not priced takes the price and the
   **tax class** the screen knew when it was rung in (`LocalLine.taxClass`, from the menu's `tax_class`),
   and `prepared_food` where it knew none. A dish with choices says its class in its detail
   (`/menu/items/<code>`); a dish rung in with one tap never reads its detail, so every tile of `/menu`
   says `tax_class` too (`MenuEntry.taxClass`: the dish's own, else its category's, else food). What the screen
   knew is kept beside the step that adds the dish (`outbox.md`, "What a dish costs"), so a check that is left
   and opened again before a hub answers comes to the same. A dish of a past order that **Same again** puts on
   has the price the hub said with it. More of a
   dish the kitchen already has is a new line priced like the old one: by the hub's word where it has
   priced that line, else by what the screen knew (`knownOf`).
2. Discounts, sorted as the hub sorts them: on a line, on the check, points last. Percent, amount and comp
   as `_discount_amount` does them, never more than what is left. A reward is at most one of the dish. One
   on the check is shared out over the lines in proportion, each share to the nearest cent whatever the
   check's rule, the odd cents on the largest (`_spread`), and one with `not_on` only over the lines whose
   class is not in it.
3. Charges on the discounted subtotal: first the ones of the check's **`charge_table`** that are for a party
   like the one on the screen, then whatever else somebody put on, then what bringing the order to the customer
   costs (`_deliveryFee`), by the order as it stands on the screen (`delivery.md`, "The delivery fee").
4. Tax from the check's **`tax_table`**: each rate on the lines and charges of the classes it falls on,
   summed then rounded, or rounded line by line where the location rounds that way. An exempt check keeps
   its lines at 0.00 and says what was not charged.

So that a screen can do step 4, the hub's check gained three things and its menu one (all additions; an
older app ignores them):

- `tax_table: {rounding, rates: [{component, name, jurisdiction, rate_pct}], classes: {class: [codes]}}`,
  the rates in force for this check's kind of order on its day, and which fall on each class (`default`
  for a class not listed). `TaxProfile.table` in `backend/src/pos/tax/model.py`. The app keeps it with the
  saved taxes, so a check opened with no hub is taxed by class too: the last one read, and the last one of
  each kind of order (`by_type` in the saved `taxes`; `PosApi.savedTaxesFor(order.orderType)`), because
  the table of a takeout check need not be the table of a dine-in one.
- `tax_class` on each charge that is taxed (null on one that is not).
- `not_on` on a discount that leaves classes out.
- `tax_class` on every entry of `/menu` (`MenuService._section`).

And so that it can do step 3, the answer of an open check says since 27 December 2026:

- `charge_table: [{charge_id, name, kind, value, gratuity, taxed, tax_class, min_party, stands}]`, the charges
  the location puts on a check of this kind by itself, whether or not they are on this one, and where each
  stands (`discounts.md`, "A big party's gratuity"). `estimateCheck` works `stands` out again from the guests on
  the screen: how many the check says it has, and how many of them somebody counted (`_counted`, the hub's
  `pos.orders.party`). A charge that was taken off stays off. The app keeps the table by kind of order beside
  the tax table, without `stands`, so a check opened with no hub has its gratuity; a closed check's answer has
  no table and takes none away.

A delivery's fee needs nothing new of the hub. A screen says which price was picked and the hub writes what it
costs, so the device's own copy of the list (`/settings/delivery_fee`, kept on its disk) says it until then:
`withLocalOps(fees:)` lays `DeliveryFees.priced` over a pick made on this device. The hub is sent the pick
alone, as ever.

The discount sheet, the comp menus and the split view are all given this estimate, not the hub's last
check as it came: a dish the screen just took off is not offered, and a discount that was on it holds
nothing back.

An app on a hub from before this has no table and falls back to what it did: every rate on everything,
points and charges as the hub last said. The rate is still read whole.

### The worked examples: `backend/tests/contract/golden.json`

One file, written by the hub's own code and read by both sides:

- `backend/tests/contract/test_golden.py` builds every example from the hub's functions (`pos.money`,
  the menu engine's choice price, `pos.orders.split`, `pos.orders.more`, `pos.orders.delivery_fee`, the pricing
  rules and the stacking check, `check_for`) and fails if the file is not exactly what the code gives now.
- `apps/pos_app/test/golden_contract_test.dart` reads the same file and holds `cents`, `typedCents`,
  `percentOf`, `pointsCents`, `choiceCents`, `equalParts`, `placedOn`, `DiscountRule.problem`,
  `DeliveryFees.priced`, `PricingRules.stackingProblem` and `estimateCheck` to it, and `withLocalOps` where
  a screen says how many there are to be of a dish the kitchen already has (`more`; `voids.md`). `localPrice` is
  held to it for a dish with its choices (`dishes`) and for one of which something ran out since the sheet was
  opened (`ran_out`; `eighty-six.md`): the price, and every line under it in the hub's words and in its order. Each
  of the seven rules of rounding has its own examples there: amounts (`rounded`), percentages (`percent_by`),
  shares (`shared_by`) and whole checks opened under it.

**When a rule of the hub changes**, its own test goes red until the file is written again:

```
cd backend && POS_GOLDEN_WRITE=1 .venv/bin/python -m pytest -q tests/contract
```

Commit the new `golden.json`. CI then runs the app's tests as well (a change under
`backend/tests/contract/` counts as a change to the app), and they stay red until the app follows. A new
rule the app mirrors gets a new example in `build()` of `test_golden.py`, never a number typed into the
file by hand.

### The sample papers: `backend/tests/contract/golden_layouts.json`

The editor of the paper layouts is the other place where the app has a copy of something the hub owns. The
hub lays out every paper, and the editor asks it for a sample under the draft
(`POST /print/layouts/preview`). So that a switch redraws the paper at once, the app first draws the same
sample itself (`buildInstantPreview` in `lib/print_layouts/preview.dart`): a second copy of the hub's sample
papers (`pos.printing.layouts.samples`) and of its layout renderer (`pos.printing.layouts.render`). Where
the two differ, the paper a manager is looking at changes when the hub's answer comes.

They are held together the same way as the sums:

- `backend/tests/contract/test_golden_layouts.py` lays out 69 sample papers with the hub's own code and
  fails if the file is not exactly what the code gives now. The layouts turn every field of every paper
  on, turn every switch of every field, name the dishes of a ticket and of a pack sheet in English alone
  and in Chinese alone, put their two names the English first and one above the other, change every size,
  side and style, add one of everything a manager can add, and put each ready-made profile on the narrow
  roll; each is laid out under every kind of order the editor offers a sample of.
- `apps/pos_app/test/golden_layouts_test.dart` reads the same file and holds `buildInstantPreview` to it,
  step for step, as the paper view draws a step.

After a change to a sample or to the renderer, write the file again with the same command as above, read
the difference, and bring `preview.dart` after it.

Three things are left out, and the hub's test says why at its top: the dots of a 2D barcode (the app draws
a stand-in until the hub's come); a logo with no picture (the hub prints nothing, the app says where it
will stand); and a profile nobody changed, which the hub prints by the renderer from before the layouts,
so there the two are held to say the same words in the same order and no more.

Three fields set themselves off from what is above them when they stand by themselves: a rule over the
delivery banner of a bill, and a line fed before "Packed by" and "Checked by" on a pack sheet. Inside a
row or a box they do not, since the row or the box sets them off, and the line to sign on is thirty long
or what the paper, the cell or the box leaves of a line once the words are on it (twenty on the narrow
roll, twelve in half a row). The builder says which it is (`Builder.inside`, `Builder.chars`), four of the
sample papers show it, and the app's preview reckons the width of a cell and of a box as the hub does
(`_box_inner_dots` in `render.py`, `boxInnerDots` in `preview.dart`). Until 9 December 2026 the renderer
asked its builder both things under names no builder had, so the hub drew the three as anywhere else and
its line to sign on ran 41 letters over a paper 32 wide.

### Stacking: `PricingRules.stackingProblem` in `lib/pricing.dart`

The hub's rule (`_discount_problems` in `pos/orders/adjustments.py`, called from `api/ops.py`): the
discounts a new one meets are the ones on the same dish and the ones on the whole check, or every one of
them when the new one goes on the whole check; points are not among them. It is refused when it meets any
and either does not stack itself, or one it meets is of a reason still on the list that does not. The
discount sheet and the comp menu both ask this one function.

### Places on the check: `lib/check_order.dart`

A line's place is its `rank`, a number; a line dragged between two others takes a rank between theirs.
That room is halved every time and a number runs out of halves after some fifty drops in one place; two
screens that each add a dish after the same last one also leave two lines at one rank. From there a line
used to land wherever its id sorted.

- `noRoom(before, after)`: `after` is less than `1e-9` past `before` (at it, or before it).
- `dropOf` then gives the lines in hand `before + 1`, `before + 2` and so on, and lists in `Drop.shifted`
  the lines that stay and move down to make that room: from the one below the gap on, in the check's own
  order whatever course or bag each is under, one apart, until a line already stands that far down.
- **A voided line never moves** (the hub changes nothing on a void), so it is a wall, and nothing is ranked
  past it or it would jump up the check. Where one stands further down, the lines in hand and the lines
  making room are spread evenly between the line above and the void. Where the void is right under the
  room, the room is made the other way: the lines above move up (to lower ranks), as far as a void above
  them allows. Only with voids too close on both sides to fit anything between does the old one-apart
  rule apply.
- `dropOps` (`lib/line_ops.dart`) is what the order screen sends for a drop: the lines in hand, then a
  `set_line` with the rank alone for each line that made room.

Tests: `apps/pos_app/test/move_lines_test.dart` (the group "where lines land when the two around the room
leave none between them", with a dish dragged into one gap eighty times), `money_test.dart`,
`estimate_classes_test.dart`, `discount_test.dart`, `comp_test.dart`, `capture_only_test.dart`,
`local_order_test.dart`; `backend/tests/orders/test_tax_table.py`.
