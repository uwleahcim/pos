# A food cost to aim for

You say what share of its price a dish may cost you to make, like 30. Where a dish is over it, the page of
every cost, the dish's own page and Dishes sold say so, and say the price that would meet it. It is one
number for the whole restaurant, a manager types it, and it changes no price and no sale: it only marks.

Since 1 December 2026 (the Toast comparison). It builds on the costs typed in the menu editor
(`cost-per-dish.md`) and on Dishes sold (`dishes-sold.md`).

## Setting it

Orders screen › **Location** (manager PIN) › **Food cost to aim for**, the row with the percent sign. The
search at the top of Location finds it under "target", "margin", "markup" or "what to charge" as well.

- The row says what is set: "A dish may cost you 30% of its price", or "None set" until you type one.
- A tap opens a small box. Type a whole number from **1 to 99** and press **Save** (or Enter). The box
  takes two digits and nothing else.
- **Empty is none.** Clear the box and Save, and nothing is held against anything any more.
- A figure it does not take (0) is said in red on the line under the box, and nothing is saved.
- With no hub answering, the box says it is not saved, and stays open with what you typed.
- Only a manager or an owner sets it. Whoever may edit the menu or read the reports sees what it does.
- It is kept on the hub, so every device follows. A device reads it when it opens the menu editor or
  Dishes sold, and again with the round arrow there.

There is none to start with: until somebody types one, every screen is as it was.

## What "over" means

The **food cost** of a dish is what it costs you to make, as a share of what it sells for: a $2.00 cost on
a $4.95 price is 40.4%. A dish is **over** when that figure, as the screen shows it to a tenth, is above
the number you typed. A dish at exactly 30.0% is not over 30.

**The price that would meet it** is the lowest price, to the cent, at which the cost is within your
number: $2.00 at 30% is $6.67. It is rounded up, so the price it says does meet it. It is plain
arithmetic, not a price to charge: it knows nothing of what guests will pay or what the place down the
street asks.

## On the page of every cost

The menu editor › **All the costs on one page** (`cost-per-dish.md`).

- **A size over it** says so on its own line, after what it leaves, in amber:
  "Leaves $2.95 · food cost 40.4% · $6.67 would meet your 30%". A size within it reads as it always did.
- It answers **as you type**. Type a cost that takes a size over, and the price that would meet it is
  there before you leave the box. The room for it is kept from the start, so nothing on the page moves.
- **Each category** has a small flag at the end of its heading, with how many of its sizes are over. No
  flag means none. The place for the flag is there either way.
- **The line at the top** ends with the count for the whole menu: "Cost typed for 7 of 11 sizes · 3 over
  your 30%".
- The note under the search says what you aim for and where it is set.

A dish's own page in the menu editor says the same beside its cost.

Not held against it: a size with **no cost** typed (empty is not known, never free), a dish whose **price
is typed when it is rung** (there is no price to hold the cost against), and **options** (an option's
cost is counted with the dish it goes out on, in Dishes sold).

## In Dishes sold

Location › **Dishes sold** (`dishes-sold.md`). Here a dish is held by what it **really sold for and cost**
in the days you picked, with the options it went out with counted, and not by its menu price. So a dish
that is fine on the page of every cost can be over here: it went out with extra shrimp nobody was charged
enough for, or mostly in the size that costs most.

- At the top, beside the food cost of all the dishes: "food cost 32.6% (you aim for 30%)".
- A new button, **Over 30%** (it says your number), holds the list to the dishes that are over, or that
  have a size over. Tap it again for all the dishes. The line over the list says how many there are:
  "4 over your 30%".
- A dish that is over says, under its name, in amber: "food cost 40.4%, over your 30%: $6.67 each would
  meet it (sold at $4.95)". "Sold at" is what one of them sold for on average in those days, options in.
- It says so under **Push or fix**, under **After cost** (where the row already says the food cost, it is
  not said twice) and while **Over 30%** is on. The plain list by how many or by the money is left as it
  was: tap **Over 30%** to see them there.
- **A size** that is over says it under the dish, on the size's own line.

Not marked there: a dish that **sold none** in those days (nothing was sold to hold against anything), a
dish the **menu no longer shows** (there is no price to change), and a dish with **no cost**.

## Good to know

- **Nothing changes by itself.** No price moves, no dish is taken off, nothing is hidden. It is a mark and
  a sum. What to do with a dish that is over is the owner's call: a dish people come for may be worth
  keeping as it is.
- **No ordering screen is told.** Not the aim, not a cost: no server's screen, no ticket, no bill, no
  guest's display. The menu editor and the reports show it, each behind a PIN.
- **Every sale is in the figures**, over the aim or not. The button only chooses what the list shows.
- "Leaves" is not profit: wages, rent and the rest come out of it.
- One number fits a kitchen loosely. A bar often runs a lower food cost than the wok dishes, and sushi a
  higher one. Read the mark as "look here", not as a rule.
- Change the number and the marks follow the next time a screen is read. Nothing of the old number is
  kept: the reports hold today's number against any days you read.

## Not built

- A number for each category (the bar its own, the sushi its own). It is one for the whole location.
- The aim in Sales or on Today: the days there are not held against it.
- A price rounded to one you would print ($6.95 for $6.67).
- Options held against it by themselves.
- A dish that sold none, in Dishes sold: the page of every cost holds its menu price against the aim.
- A button on the page of every cost that lists only the sizes that are over.
- A price changed for you. It never will be without your say.

## For developers

- The setting: `food_cost` in `backend/src/pos/settings.py` (`{"aim_percent": int | None}`, default none;
  `clean_food_cost` takes a whole number from `AIM_LEAST` to `AIM_MOST`, 1 to 99, or null; `food_cost_aim`
  reads it). It is a `setting` row like the others: **no migration**.
- Wire: `GET /settings/food_cost` (a holder of `menu` or of `reports`: `holder_of_any` in
  `pos/api/auth.py`) and `PUT /settings/food_cost` (a manager). No ordering screen asks for it and nothing
  an ordering screen reads says it, as a cost is in no terminal's menu; the change feed says only that the
  settings changed.
- The arithmetic, once on each side and pinned to each other by `backend/tests/contract/golden.json`
  (section `aim`): `over_aim(cost, sales, aim)` and `aim_price(cost, aim)` in `pos/orders/sales.py`;
  `overAim`, `aimPrice` and `foodCostTenths` in `apps/pos_app/lib/money.dart`. Over is held to the food
  cost as shown, to a tenth; the price is rounded up to the cent.
- Dishes sold: `dishes_report(..., aim=)` in `pos/orders/dishes.py`. The report says `aim_percent`; a dish
  the menu shows, and each of its sizes, says `over_aim`, `aim_each` and `sold_each` where it is over
  (`_Sold.aimed`), and nothing where it is not. `aim_each` is never the cent the dish sold at. With no aim
  the hub answers what it always did. The hub does the sum; the app only says it.
- App: `lib/food_cost_aim.dart` (`FoodCostAim`, `aimTyped`, `meetsWords`, `longestMeetsWords`),
  `PosApi.foodCostAim` (null from a hub that has none) and `saveFoodCostAim`,
  `lib/screens/food_cost_aim_dialog.dart`, the row `food-cost-aim` of `location_settings_screen.dart` and
  its line in `locationSettings`. The menu editor reads the aim with the menu, before the page is drawn
  (`_readAim`), and hands it to `CostsPage` and `ItemEditor`; `meetsAimWords`, `longestLeavesWords` and
  `leavesLine` (`menu_editor.dart`), `CostCategory.over`, `costsLine`, `aimNote` and the flag's place in
  `_HeadRow` (`menu_costs.dart`). Dishes sold: `OverAim`, `overAimWords`, `DishSold.anyOver`,
  `DishesReport.aimPercent` (`lib/dishes_report.dart`), the chip `dishes-over-aim`, and `ReportLine`'s
  `marked` (`span_report.dart`). The amber is `markedInk` (`screens/theme.dart`).
- Nothing shifts (`nothing-shifts.md`): the line beside a cost box has the room of the longest thing it
  can say with an aim; the flag's place is laid out with or without a flag; the words under the box of the
  dialog stand on a line that is always there.
- On a hub from before it the app shows the row saying "an older hub: update it", which opens nothing, and
  no mark anywhere.
- Tests: `backend/tests/orders/test_food_cost_aim.py`, `apps/pos_app/test/food_cost_aim_test.dart`, and the
  `aim` section of the two contract tests.

## To install

1. On the hub: `sudo hubctl update`
2. Rebuild the app on every device.
3. Location › **Food cost to aim for**: type your number and Save.

The hub's database is not changed (`hubctl status` says the same `schema:` as before). An app rebuilt
before the hub is updated shows the row as "an older hub: update it", and nothing breaks.
