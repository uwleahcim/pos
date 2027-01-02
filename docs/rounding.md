# Rounding to the cent

A check holds amounts that are worked out: 15% off, an 18% gratuity, a 6.25% tax. Such an amount can fall
between two cents. 6.25% of $10.00 is $0.625, and the bill has to say 62 cents or 63. The location picks
the rule that decides, one rule for every such amount on a check.

Since 9 December 2026. Hub and app. The location starts on **Half away from zero**, which is how every
check was rounded until now, so nothing changes until a manager picks another rule.

## The seven rules

Five of them go to the nearest cent and differ only where an amount is exactly half way between two cents.
The other two never look for the nearest cent.

| Rule | What it does | 2.345 | 2.355 | 2.341 | 2.349 | -2.345 |
| --- | --- | --- | --- | --- | --- | --- |
| **Half up** | Nearest cent. Half a cent goes to the higher cent. | 2.35 | 2.36 | 2.34 | 2.35 | -2.34 |
| **Half down** | Nearest cent. Half a cent goes to the lower cent. | 2.34 | 2.35 | 2.34 | 2.35 | -2.35 |
| **Half away from zero** | Nearest cent. Half a cent goes to the cent further from zero. | 2.35 | 2.36 | 2.34 | 2.35 | -2.35 |
| **Half toward zero** | Nearest cent. Half a cent goes to the cent nearer to zero. | 2.34 | 2.35 | 2.34 | 2.35 | -2.34 |
| **Half even** | Nearest cent. Half a cent goes to the cent that ends in an even digit. | 2.34 | 2.36 | 2.34 | 2.35 | -2.34 |
| **Ceiling** | Always the next cent up, however little is past the cent. | 2.35 | 2.36 | 2.35 | 2.35 | -2.34 |
| **Floor** | Always the next cent down, however much is past the cent. | 2.34 | 2.35 | 2.34 | 2.34 | -2.35 |

- **Above zero, Half up and Half away from zero come to the same cent**, and so do Half down and Half
  toward zero. They part only below zero: -2.345 is -2.34 with a half going up, and -2.35 with a half going
  away from zero. Nothing worked out on a check is below zero, so on a check each pair is one rule under
  two names. Both names are offered because both are in use, and so that the box for trying an amount
  answers for a negative one too.
- **Half even** is also called banker's rounding. Over many checks it goes up as often as down, where the
  other half rules lean one way.
- **Ceiling and Floor move every amount that is not a whole cent**, not only the halves. 6.25% of $10.10
  is $0.63125: every half rule and Floor say 63 cents, Ceiling says 64. 7% of $9.99 is $0.6993: every half
  rule and Ceiling say 70 cents, Floor says 69. Ceiling always favours the house on a tax or a charge and
  the guest on a discount; Floor is the other way round.

## Where a manager sets it

Orders screen › **Location** (manager PIN) › **Rounding to the cent**, under Kitchen, voids & food cost, on
the card with the voids. The row names the rule in force and what it makes of half a cent: "Half away from
zero: 2.345 is 2.35, 2.355 is 2.36". The search of Location settings finds it by "round", "half",
"ceiling", "floor", "penny" and "bankers".

A tap opens the rules, one row each:

- its name, and one line on what it does;
- **the examples**: what it makes of 2.345, 2.355, 2.341, 2.349 and -2.345, the amounts of the table above.
  They are chosen so that every rule differs from every other on at least one of them;
- the rule every check went by until now is marked "(as it has been until now)".

**Try an amount of your own** is the box at the top. Type an amount with as many places as you like
(`12.345`), or a percentage of an amount (`6.25% of 10.00`, or shorter, `18% 12.25`). A dollar sign and the
commas of thousands are passed over. The dialog reads back what it understood ("6.25% of 10.00 is 0.625")
and every rule's row then says, in large figures at its end, which cent that becomes. What is no amount is
said so under the box, and nothing is shown. Trying an amount saves nothing.

Pick a rule and **Save**. Save is grey until a rule other than the one in force is picked. What the hub
does not take is said in the dialog in the hub's words, with the rule still picked.

**The sales tax is rounded by this rule too.** A state may say how its tax is rounded; the dialog says so.
Ask your accountant before changing it.

## What is rounded by the rule

Every amount on a check that is worked out to a part of a cent:

- **a percentage off**, on a dish or on the whole check, and a reward that takes one of a dish off;
- **a percentage charged**: a gratuity, a service charge, any charge of the location's list that is a
  percent;
- **the sales tax**, each tax by itself (the state's part and the town's part are two amounts), on the sum
  of what it falls on, or dish by dish where the location's tax profile rounds that way. Dish by dish under
  Ceiling adds up to a cent a dish;
- **the tips a bill suggests**: on the guest display and in the tip guide of a printed bill, which go by
  the rule of the check they are for and so say the same amounts. A tip that rounds the total up to the
  next $1, $5 or $10 is whole cents already and is not rounded;
- **a dish's price times how many**, which only matters for a price written finer than a cent, and the menu
  editor takes none. The same figure in the voids report and in the report of dishes taken off.

A price is not rounded by it, nor a discount or a charge typed as dollars and cents: those are whole cents
already, and a whole cent is left alone by every rule.

## A check keeps the rule it was opened under

The rule belongs to the check, not to the moment the check is read.

- **An order is opened under the rule the location has then.** The hub writes it into the order as it
  takes the order in, and every later reading of the check rounds by it: the order screen, the bill, the
  guest display, the pay screen, the reports.
- **Changing the rule changes no check that is open.** A guest who was shown $41.67 pays $41.67. The
  snackbar after Save says it: "Orders opened from now on round half even".
- **A closed check adds up to what it did on its day.** Last month's sales report reads the same after the
  rule is changed.
- **A check from before 9 December 2026 carries no rule** and is rounded Half away from zero, as it was
  when it was rung in.
- **An online order** is opened under the rule in force when the hub puts it in.
- **Dishes moved to another table's check** are rounded by that check's rule from then on. Splitting a
  check makes no new order (`split.md`), so every part of a split check goes by the one rule.

## What keeps its own way

These are shared out or rounded for a reason of their own, and the rule does not touch them:

- **Sharing a discount on the whole check out over its dishes.** Each dish's share is the nearest cent,
  and the odd cents go on the largest dish, so the shares add up to the discount exactly. Under Ceiling
  every share would lean up and the shares would come to more than the discount. The discount itself is
  rounded by the rule; only its sharing out is not.
- **Splitting a check** (`split.md`). The parts add up to the whole, the odd cents to the first parts, one
  each. No cent is made or lost.
- **Points** (`points.md`). Points earned are rounded down to whole points, and what points take off is
  rounded down to the cent, as that page says.
- **Raising the menu's prices** (`prices-page.md`) has its own choice of how to round a price, to the cent,
  to 25 cents or to the dollar.
- **The price a food cost aims at** (`food-cost-aim.md`) is rounded up, so that the price it says does
  meet the aim.
- **Averages in the reports** (a check's average, a guest's) are figures to read, not money charged.
- **An online order's own amounts** are what the guest was charged online, with the row named Rounding
  where the two sides differ by a cent (`online-orders.md`).
- **The sample papers of the layout editor** have no check behind them and round Half away from zero.

## Good to know

- **A screen works a check out by itself before the hub answers** (`offline-totals.md`), by the same rule:
  the check says which rule it goes by, and the screen follows it. So the total does not move by a cent
  when the hub's answer comes.
- **A new check opened with no hub** is worked out by the rule the screen last read. If a manager changed
  the rule on another screen while this one was cut off, the hub opens the order under the new rule when it
  hears of it, and the screen then shows the hub's figures, which may be a cent apart from its own.
- **Every screen follows without being told.** A screen reads the rule when it opens the menu and when it
  opens Location settings, and each check it reads says its own.
- **A hub that is not updated** has no choice: the row under Location says the hub is older and opens
  nothing, and every check is rounded as before. **An app that is not rebuilt** shows no row; its own
  estimate of a check rounds Half away from zero until the hub answers with the check's real figures.
- **The location's second hub** has the rule as the first hub wrote it, as it has every setting. While it
  follows the first it saves none: 503 `read_only`.

## Not built

- A rule for one kind of amount and another for the next (tax by one rule, discounts by another).
- Rounding the total of a cash payment to five cents, for a country without a one-cent coin.
- A rule by kind of order, by menu or by day.
- Changing the rule of a check that is already open.

## For developers

- **The rules**: `backend/src/pos/money.py`. `ROUNDINGS` (the seven names, in the order a screen lists
  them: `half_up`, `half_down`, `half_away_from_zero`, `half_toward_zero`, `half_even`, `ceiling`,
  `floor`), `STANDARD` (`half_away_from_zero`), `cents(value, rule=STANDARD)`, `rule_of(said)` (the rule a
  word names, the standard one for anything else). Python's `ROUND_HALF_UP` is a half going away from zero,
  which is why the standard rule has that name; `half_up` and `half_down` pick their side by the sign.
- **The setting**: `cent_rounding`, `{"rule": ...}` (`clean_cent_rounding` in `pos.money`).
  `GET /settings/cent_rounding` (no token) answers `{rule, rules, standard}`;
  `PUT /settings/cent_rounding` (manager token) takes `{rule}` and answers the same; 422 `bad_value` with
  the reason for a word that names no rule.
- **The check's rule**: `backend/src/pos/orders/cent_rule.py`. `rule_ops` writes the rule of the moment
  into the first `create` of an order that has no field yet, as order field `cent_rule` (`ORDER_FIELDS`),
  and drops what a screen writes under that name in a `create` or a `set_field`. `POST /orders/{id}/ops`
  calls it once the batch is sorted, before any rule reckons a check. `rule_on(fields)` reads it back.
  `pos.online.place.ops_for` takes the rule for an online order's `create`.
- **Where it is used**: `check_for` (`backend/src/pos/orders/check.py`) reads `rule_on(state.fields)` once
  and hands it to every `cents`, and to `TaxProfile.compute(..., cent_rule)`
  (`backend/src/pos/tax/model.py`); `_spread` stays at the nearest cent. The check's answer says
  `cent_rule`. `tips_of` (`backend/src/pos/guest_display.py`) and the tip guide
  (`backend/src/pos/printing/layouts/render.py`, by the bill's `cent_rule`) go by it;
  `backend/src/pos/orders/voids.py` and `taken_off.py` too.
- **App**: `lib/money.dart` (`CentRule`, with the hub's names as `id`; `CentRule.of`; `Dec.centsBy`;
  `cents`, `percentOf` and `divided` take a rule); `Check.centRule` in `lib/menu.dart`; `TaxTable.taxOn` in
  `lib/check_tax.dart`; `estimateCheck` in `lib/local_order.dart`; `lib/cent_rounding.dart` (`CentRounding`, the
  names and the lines, `centExamples`, `triedAmount`); `CentRoundingDialog`
  (`lib/screens/cent_rounding_dialog.dart`);
  `PosApi.centRounding` and `saveCentRounding` (`lib/api/orders.dart`), which keep the last answer under
  `cent_rounding` in the read cache for `savedTaxesFor`.
- **Held together**: `backend/tests/contract/golden.json` has every rule's answer for the amounts in
  `rounded`, percentages in `percent_by`, shares in `shared_by`, and whole checks opened under each rule
  (`estimate`); `apps/pos_app/test/golden_contract_test.dart` holds the app to them.
- **Tests**: `backend/tests/orders/test_cent_rule.py`, `apps/pos_app/test/cent_rounding_test.dart`.
