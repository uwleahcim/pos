# New prices that start on a day

You type the new prices today and say the day they start. Until that day everything rings at the price it
has now. On that day the POS puts the new prices on the menu by itself, before the first order of the day,
with nobody touching it that morning.

Since 11 December 2026 (the Toast comparison). It follows "All the prices on one page" and "Every price
raised by a percent" (`prices-page.md`) and "The prices that changed" (`price-changes.md`). **The hub and
the app: update the hub first (it brings migration 9, one new table), then rebuild the apps.** Since 12
December 2026 what waits can be changed before its day ("Changing what waits" below): the hub again first
(migration 10, one new column), then the apps. Since 13 December 2026 a price that waits says so beside its
box on the page of every price ("What waits, beside each box" below): the apps only.

**Nothing starts that you did not keep for that day**, what waits is listed with its day and can be changed
or taken back before it, and what is rung already keeps its price. **Nothing is sent anywhere**: the POS does not
change the menu on your website or a printed menu, and it tells no other company a price.

## Keeping new prices for a day

1. A manager opens the **menu editor** › **All the prices on one page**.
2. **The new prices go into their boxes** as they would to be saved today: typed one by one, or with
   "Raise prices by a percent". Do **not** press Save.
3. **Start on a day**, the button under the note at the top of the page, between "Raise prices by a
   percent" and "Prices that changed" (on a phone the three stand one under the other). The screen it opens
   says at its top how many new prices stand in the boxes: "New price for 2 sizes and 1 option".
4. **Pick the day**: a calendar opens, on tomorrow. The days it offers run from tomorrow to a year from
   today (before 4 in the morning "today" is still the day of last night's service). The button then
   says the day, "Fri, Jan 1, 2027".
5. **Keep for that day.** The screen says "3 new prices wait for Friday, January 1, 2027. Until then
   everything rings as it does now.", and the prices are in the list under it.

Once they are kept, **the boxes of the page go back to the prices the menu has today**, so that a Save
afterwards does not put on the menu today what was meant for the day. Anything else typed in the editor
and not saved (a name, a cost, a new dish) stays as it is, to be saved as always.

## What waits, and taking it back

The same screen lists **what waits for its day**, the soonest day first. A line says the day and under it
who kept the prices, when, and how many go up and down: "Starts Friday, January 1, 2027", "Kept today by
Mike · 10 prices go up, 1 goes down". A tap opens a set to every price in it, in the order of your menu,
with **the price the menu has now and the price from that day**: "Chicken Wings, 6 pieces" and "$9.95 to
$10.50". The options follow the dishes, by their group.

- **Take back** takes the whole set back after asking once: it never starts, and the menu keeps the prices
  it has. A set that has started cannot be taken back; a price it brought is changed like any price, in
  its box, with Save.
- **A price in it, or its day, can be changed** while it waits: "Changing what waits", below.
- **Print** prints the set where the bills print (or at the printer this screen keeps for its bills),
  headed **PRICES TO START** with the day: to read from while the website's menu and the printed one are
  made ready for that day. The print log lists it as a "Price list".
- **The mark on "Start on a day"** on the page of every price is the number of sets that wait.
- **Read again**, at the top right, reads the list again. A set kept, changed, taken back or started at
  another terminal while the list is up moves nothing: the button gets a dot at once, and the list is the
  new one once you press it. (With two hubs, a terminal on the other hub gets its dot with the next change
  of the menu, or reads the new list when Read again is pressed.)

## What waits, beside each box

You open the page of every price to change the wings, and the page tells you that the wings already have a
new price waiting for January: you do not have to open the list to find out.

- **A price that waits says so beside its box**, with the amount and the day: "$10.95 waits for Fri, Jan 1,
  2027" (the year is said of a day of another year). On a desk it stands right of the box, over the line of
  what the price leaves; on a phone under the size and its price. What an option adds says it the same way.
- **A heading says how many of its prices wait**, under its count: "2 wait for a day". The page opens with
  its categories closed, so this is where you see which to open.
- **The box still holds the price the menu has today**, and you can type another and Save it. It rings
  from then on, and **on the day the price that waits replaces it**: that is what the line is there to
  tell you. To change the price that waits, or to take it out, press "Start on a day" ("Changing what
  waits", below).
- **A row with no price that waits is as it was**, and so is a heading with none under it.
- **The page says what waited when the menu was read**: as the editor opened, after Reload and after a
  Save, and what you did on "Start on a day" once you are back from it. A price kept, changed or taken back
  **at another terminal** while the page is open is not said until then; nothing on the page moves by
  itself, as the menu in the editor does not. Reload reads both again.
- The page only says it. **It changes no price and nothing that waits.**
- A hub older than 12 December 2026 lists what waits without naming each price: its sets are counted on
  the button, and no line stands beside a box until the hub is updated.

## What waits, where a price is typed

You open the wings to fix their price, on their own page or from Dishes sold, and the box you type in
tells you that $10.95 already waits for January.

- **On a dish's own page** in the menu editor, a size whose price waits says so at its price box, in the
  same words as the page of every price: "$10.95 waits for Fri, Jan 1, 2027". On a desk it stands close
  under the price box, over what the size costs to make; on a phone it has its place in the row of the
  size, right after the price and before "On sale".
- **On an option group's page**, an option of which a new amount waits says it in its own row, right after
  what it adds and what it costs you, before "Default".
- **In the price box of Dishes sold** (the Price button of a dish), a size whose price waits says it under
  its name and price, over the line of what the price leaves.
- **A size or an option nothing waits for is as it was**, and so is a dish or a group with none.
- **The box still holds the price the menu has today.** What you type and save rings from then on, and on
  the day the price that waits replaces it. To change the price that waits or take it out, go to "Start on
  a day" on the page of every price.
- **The editor says what waited when the menu was read**: as it opened, after Reload and after a Save, and
  what you did on "Start on a day". A price kept or taken back at another terminal meanwhile is said after
  Reload. Nothing comes or goes while you type.
- **Dishes sold asks the hub when you press Price**, after the manager's PIN where it asks for one, and
  opens the box once the hub has said what waits. The line is in the box from the start, and nothing moves
  when the menu is read. Where the hub does not answer, the box comes a moment later (two seconds at the
  most) and says nothing of what waits; a price can be typed and saved all the same.
- **The box of what a dish costs** (the Cost button) says nothing of it: no price is typed there.
- These pages only say it. **They change no price and nothing that waits.**
- A hub older than 12 December 2026 names no price in its list: no line, until the hub is updated.

## Changing what waits

You look the January raise over a week before it starts and one price is off. You fix that one, and the
rest keeps waiting.

- **One price.** In an open set every price is a row with a small pencil. Press it: a box says what the
  menu has now ("The menu has $9.95 now. From Friday, January 1, 2027:") and holds the price that waits.
  Type the new one and press **Change**. The list then says "$9.95 to $12.50", and a line at the bottom
  says "Chicken Wings, 6 pieces: $12.50 from Friday, January 1, 2027."
- **A price taken out.** **Take out**, in the same box, drops that one price from the set: it stays as the
  menu has it, and the rest starts on the day. A price typed back to what the menu has now is taken out
  the same way, because there is nothing left to change that day.
- **The day.** **Change the day**, between Print and Take back, opens the calendar on the day the set
  has. Pick another (tomorrow at the earliest, a year at the most) and every price of the set waits for
  that day. The list is in the order of the days again.
- **Who changed it** stands on the set's small line from then on, after who kept it: "Kept Dec 11 by Mike ·
  Changed today by Holly · 10 prices go up, 1 goes down". The paper says both too, and once the prices have
  started, "Prices that changed" says "Kept for this day by Mike on Dec 11, changed by Holly on Dec 20".
  The hub keeps every change with who made it and when, not only the last.
- **A set keeps one price at the least.** The only price of a set cannot be taken out (the box says so):
  take the set back.
- **No price is added to a set.** A new price for a dish that is not in it is kept as a set of its own
  for the same day, from the page of every price.
- **A set that has started is not changed.** Its prices are on the menu: one of them is changed in its
  box, with Save. If its day came while the box was open, the screen says so and reads the list again.
- **Nothing is put on the menu by a change**, and nothing is sent anywhere. Until the day everything rings
  as it does now.
- While the box is open nothing in it moves as you type: the line under the price is there from the start,
  and says "Not a price" of what is none, with the frame in red and Change off.
- If the hub does not answer, the screen says whether the change may have been made all the same, and
  reads the list again. The hour of the manager's PIN running out asks for the PIN once and makes the same
  change. A hub older than this says "This hub cannot change prices that wait yet. Update the hub."
- Two people changing the same set at two terminals: the last change stands, and the dot on Read again
  tells the other.

## On the day

- **A day starts when its service does, at 4:00 in the morning.** A check rung at 1:30 AM on New Year's
  night is still the day before and rings at the old prices.
- The hub puts the set's prices on the menu as **one save**, and the terminals take the new menu as they
  take every save. **What is rung already keeps its price**: an open check is not repriced.
- **"Prices that changed"** lists that save like any other, and says whose it was: "Kept for this day by
  Mike on Dec 11". It can be printed from there too, as "PRICES CHANGED".
- **A hub that was off that morning** starts the prices when it is back on. With two hubs, the one in
  charge starts them, once.
- A dish, a size or an option **deleted before the day** is passed over, and the rest of the set starts.
  A price the menu has already by then (it was typed and saved in the meantime) changes nothing.

## Good to know

- **A size or an option waits for one new price at a time.** Keeping a second new price for one that
  waits already is refused, and the screen says which and for what day: take the first set back, then
  keep the new prices. (A second raise would be reckoned from today's price, not from the one that waits.)
- **A price saved today for something that waits** is allowed: it rings from now on, and on the day the
  kept price replaces it. The list always shows the price the menu has now beside the one that waits.
- **The day must be after today.** Prices for today are saved with Save. A day more than a year off is
  refused.
- **A kept price is the amount you saw**, to the cent, not a percent to work out on the day.
- **Only prices are kept**: what a size sells for and what an option adds. A name, a cost or a new dish is
  saved as always.
- **If the menu was saved at another terminal** since you opened the editor, the keep is refused and
  nothing is kept: go back, reload the menu and type the prices again.
- **The hour of the manager's PIN** running out while you keep asks for the PIN once and keeps the same
  prices.
- If the hub does not answer, the screen says whether the prices may have been kept all the same, and
  reads the list again so that they are not kept twice blindly.
- A hub older than this has the button, and the screen says "This hub cannot keep prices for a day yet.
  Update the hub."

## Not built

- **A filter** that lists only the prices that wait, and **a warning at Save** for a price typed over one
  that waits. The line at the box says it.
- **What waits on an ordering screen, a bill or the website.** Only the places where a manager types a
  price say it.
- **Changing what waits from a dish's own page or from Dishes sold.** It is changed on "Start on a day".
- **Adding a price to a set that waits.** Keep it as a second set for the same day.
- **Undoing a change** with one press. Change it back by hand; the hub keeps what it was.
- **The list of every change to a set** on a screen. The set says the last one; the hub's table has all.
- **A set that ends**: prices for a week that go back by themselves (a holiday menu). Two sets do it, where
  no size is in both at once.
- **Prices by the clock** (lunch prices) and **a menu's own prices** kept for a day.
- **Anything but prices** kept for a day: a new dish, a name, what is sold out.
- **Telling anyone**: no e-mail or text on the day, and nothing to the website. The paper is yours to print.

## For developers

- **Name in code: prices ahead.** Rules with no database in `backend/src/pos/menu/ahead.py`: `day_asked`
  (after today's service day, within `MOST_DAYS`), `asked` (each price checked against the menu; one the
  menu has already is dropped; none left is `nothing_new`), `free_of` (one new price at a time:
  `already_waits`), `applied` (a copy of the menu with a set's prices on it; what is gone is passed over),
  `listed` (the sets as a screen and a paper say them, named and ordered as the menu is now, `was` = the
  menu's price now). `InMemory` keeps the sets of a hub with no database.
- **Migration 9**, `m009_prices_ahead.py`: the table `prices_ahead` (`id`, `starts_on`, `saved_at`,
  `saved_by`, `prices` as JSON `[{kind, id, price, names}]`, `started_at`, `started_save`, `back_at`,
  `back_by`) and a partial index of the sets that wait. A set is never deleted: taken back and started are
  marks on its row.
- **Migration 10**, `m010_prices_ahead_changes.py`: the column `changes` on `prices_ahead`, JSON, `[]` for
  a set nobody changed, else one entry a change, oldest first: `{at, by, day: {was, now}, prices: [{kind,
  id, was, now}]}`, each part only where it is another, `now` null for a price taken out. The code reads it
  with `row.get("changes")`: a standby the step has not reached lists its sets as unchanged.
- **The rule of a change** is `ahead.changed(kept, defs, today, day=, prices=)`: the day by `day_asked`; a
  price only for what the set has one for (`bad_price`), a price of none or the menu's own takes it out,
  one price must stay (`nothing_new`), a new price for what is gone from the menu is refused (it can be
  taken out). It answers the day, the prices and the entry to keep, or no entry where nothing is another:
  then nothing is written and the call answers as done. `MenuStore.ahead_change(set_id, by, change)` runs
  it with the set's row locked, as the start of a set holds it: a set is changed or started, never both
  (the menu's own lock is not taken, so a change does not wait for a save of the menu).
  `ahead_changed()` gives the last change of each set that started, by its save, for "Prices that
  changed".
- **The store** (`MenuStore`, `backend/src/pos/menu/store.py`): `ahead_keep`, `ahead_waiting`, `ahead_due`,
  `ahead_start`, `ahead_back`, `ahead_starts`. `ahead_start` starts **one** set in one transaction under
  the menu's lock: it reads the menu, applies the set, writes it as `_save` writes a save (so the audit
  log has its rows, in the name of whoever kept the set), and marks the row with the save it made.
- **The start** is `MenuService._start_ahead`, called from `refresh` (the feed's loop calls it at most
  every 2 seconds): once the service day (`localtime.service_day_of`) is a set's day or later. A standby
  writes nothing. A set that cannot be put on the menu (`ahead.CannotStart`) is logged and tried again a
  minute later; the menu is sold from as it stands. `take_ahead_back` starts what is due first, so a set
  cannot be taken back at dawn of its day.
- **The calls** (`backend/src/pos/api/prices_ahead.py`, power `menu`): `GET /admin/menu/prices-ahead`
  answers `PricesAhead` (`{waiting}`); `POST` `{day, prices, revision}` answers 201 `PricesKeptAhead`
  (`{kept, waiting}`), 422 `bad_day`, `bad_price`, `nothing_new`, 409 `already_waits`, and 409 where
  `revision` is stale; `DELETE /admin/menu/prices-ahead/{id}` answers `PricesTakenBack`, 404
  `no_such_set`, 409 `started`; `POST /admin/menu/prices-ahead/print {id, printer}` answers 202
  `PricesAheadPrinted`, 409 `no_printer`, 404 `no_such_set`; `PUT /admin/menu/prices-ahead/{id}` `{day,
  prices: [{kind, id, price}]}` (each part may be left out, `price` null takes one out) answers
  `PricesAheadChanged` (`{changed, waiting}`), 422 `bad_day`, `bad_price`, `nothing_new`, 404
  `no_such_set`, 409 `started`: no word that was not there. A set is `{id, day, saved_at, by, changed_at,
  changed_by, up, down, sizes, options}`, its lines shaped as a save's in "Prices that changed" with an
  `id` each, the size or the option as the menu engine names it.
- **"Prices that changed"**: `price_changes.saves(..., ahead=, changed=)` gives each save `ahead`, when the
  set it started was kept, or null, and `ahead_changed`, `ahead_changed_by` where that set was changed
  while it waited. The paper is `pos.printing.prices.ahead_paper`.
- **The app**: `lib/prices_ahead.dart` reads the answer and has the words of days (`startDayWords`,
  `startDayShort`, `firstStartDay`, `lastStartDay`: a device's day starts at 4 AM too). The calls are
  `PosApi.pricesAhead`, `keepPricesAhead` (sent once), `changePricesAhead` (sent once: of a change the hub
  took and did not answer, the screen says it may have been made, never that it was not), `takePricesBack`,
  `printPricesAhead` (`lib/api/menu.dart`). The screen is `lib/screens/prices_ahead_screen.dart`; a price
  is a row to press only where the hub named it (`PriceOfSize.id`), and the box of a price is `_PriceBox`. The page
  (`lib/screens/menu_prices.dart`) gives it the new prices of its boxes (`pricesToKeep`), puts the boxes
  back once they are kept (`pricesPutBack`) and counts the sets for the mark; the editor hands the page
  its session as an `AheadDoor` (`menu_editor/view.dart`).
- **What waits, beside each box** is the app's alone; the hub's list is what it was. The editor reads the
  list with the menu (`_readAhead` in `menu_editor/loading.dart`, beside `_readAim`) and holds it
  (`_ahead`); `PricesPage.waiting` is that list, and `PricesAheadScreen.onWaiting` hands the list back each
  time the hub said it, which the editor keeps (`PricesPage.onWaiting`). The page asks the hub for nothing
  itself. `waitingByName` (`lib/prices_ahead.dart`) gives the amount and the day by the id the list names,
  which is the menu's own id of the size or the option; the first listed where one is named twice (the hub
  refuses a second, `already_waits`). `waitsWords` and `waitCountWords` are the words. A row says them
  through `CostRow.waits` and a heading through `SizesPageState.headUnder` / `groupUnder`
  (`lib/screens/menu_costs.dart`): the page of every cost says neither.
- **What waits, where a price is typed** is the app's alone too. The editor hands its two pages what it
  holds (`_detail` in `menu_editor/detail.dart`: `ItemEditor.waits` is `waitingByName(_ahead).sizes`,
  `GroupEditor.waits` its `.options`), and each draws `waitsLine` (`menu_editor/leaves.dart`) keyed
  `<size id>/waits` or `<option id>/waits`: under the price box where the dish's page is 520 across or
  more, else a child of the size's `Wrap` after the price box; in an option's `Wrap` after its cost box.
  Neither page asks the hub. Dishes sold has no list to hand: `price()` in `lib/screens/aim_from_sold.dart`
  asks for it (`_waiting`, null where the hub refuses or does not answer) through `_behindPin(first:)`,
  which runs it with the session of the hour, after the PIN and before `showDialog`, each time the box is
  put up. `DishPriceDialog.waiting` is that list; the box says a size's words through the hooks `waits` and
  `waitsToCome` of `DishSizesBoxState` (`lib/screens/dish_sizes_box.dart`): `waitsToCome`
  (`waitingOfDish`, the sizes the list names by `<dish>:`) gives the rows drawn while the menu is read the
  same line, so the box has its height before the menu is there. `DishCostDialog` overrides neither.
- **Nothing shifts** (`nothing-shifts.md`): the box at the top keeps the room of both of its wordings,
  the day's button is as wide whatever day it says, the mark is a `Badge` over the button's icon, and news
  from the feed is a dot on Read again: the hub tells `prices_ahead` when a set is kept, changed or taken
  back (`hub.feed.changed`, in the calls; the menu did not change, so `menu` is not told and no screen reads
  the menu again), and `menu` when one starts. The box of a price has the line under it from the start
  (`helperText: ' '`, "Under a box"), and while the hub is asked for a change a wheel turns where the pencil
  or the button's sign was. The first change to a
  set adds "Changed today by ..." to its small line, which on a narrow phone can take a row more: that is
  the answer to a press, as a row taken out is. The line beside a box is there when the page is drawn or
  not at all: the editor has the list before it shows the menu, so no room is kept for it in the rows that
  have none, and it changes only with a press (Reload, Save, what was done on "Start on a day"). The
  editor follows no feed for it. A dish's own page and an option group's page are drawn from that same
  list, so their lines are there with the page too. The box of Dishes sold has no list when it is pressed,
  and a line that came with the hub's answer would push the box's rows down: so the list is asked for
  BEFORE the box is put up, and the box is drawn with it. The cost of that is the box coming later where
  the hub is slow, never anything moving in it.

## What is tested

`backend/tests/menu/test_prices_ahead.py`: the rules (the day, each price against the menu, one new price
at a time, what a start does to a copy of the menu, the list as the menu names things now).
`backend/tests/menu/test_prices_ahead_api.py`: the four calls, who may ask, each refusal with its word, that
an order rings the old price before the day and the new one from 4:00 AM of it, that what is rung keeps
its price, a hub that was off, each set on its own day, a size gone by the day, nothing started twice, a
start that fails and is tried again, a set taken back and one that started already, a standby, the paper
row by row, and against PostgreSQL: a set started as a save of the menu, two sets as two saves, two hubs
that look at once, a standby, a menu table that refuses, and "Prices that changed" saying when the prices
were kept. `backend/tests/migrations/test_m009_prices_ahead.py`: migration 9 on a hub at the step before,
a second time, on one from before the migrations, on a database that has the table and no record of the
step, a menu the step has not reached, and a database that takes no writes. The contract tests hold the
four answers and the five new words.
Changing what waits: `test_prices_ahead.py` has the rule (each price against the set, taken out, the
menu's own price, the last price, what is gone from the menu, the day, a change that changes nothing) and
`test_prices_ahead_api.py` the call (who may ask, each refusal, a set that started or was taken back, a
standby, the list and the paper saying who changed it, the day's order, two changes one after the other,
and against PostgreSQL every change kept on the row and "Prices that changed" saying who changed it last).
`backend/tests/migrations/test_m010_prices_ahead_changes.py`: migration 10 as migration 9 is tested, and a
set kept before the step read as unchanged. `apps/pos_app/test/prices_ahead_change_test.dart`: what is
read of a changed set; the row and its pencil; the box (what it says, what is sent, Take out, the menu's
own price, what is no price, Enter, Cancel, the only price of a set); each answer of the hub (a refusal,
a set that started or is gone, an older hub, no answer, an answer that never comes, the PIN asked once);
nothing moving while the hub is asked; Change the day; small phones, large type and the keyboard up; a
set changed at another terminal as a mark; and the line of "Prices that changed".
`apps/pos_app/test/prices_waiting_test.dart`: what is read of the list for a box (each name, a size and an
option called alike, a price the hub did not name, one named twice) and the words; the line beside a box
on a desk and on phones up to the largest type, whole and where it stands; a row and a heading with
nothing that waits exactly as they were; the heading's line and that it takes none of the name's room;
nothing moving while a price is typed; nothing read by itself when another terminal keeps a price; the
list read once with the menu, before the menu is shown, and never by the page; an older hub, a hub that
does not answer and one that names no price; Reload and Save reading again; and the page saying what was
kept, changed or taken back on "Start on a day".
`apps/pos_app/test/prices_waiting_pages_test.dart`: the sizes of one dish the list names; on a dish's own
page the line of the size that waits and of no other, where it stands on a desk (close under the price
box, the switch on the line of the boxes) and on phones (after the price box, before the switch), whole
up to the largest type, a dish with nothing waiting exactly as it was, nothing moving while a price is
typed, nothing read by itself, Reload and Save, the page from its first frame on a phone, a set taken back
on "Start on a day", an older hub, one that names no price and one that does not answer; on an option
group's page the line in the option's own row after what it adds and costs and before Default, the rows
under it lower by what its row grew and a group with none exactly as it was; in the price box of Dishes
sold the line over what the price leaves, the list asked for at the press before the box and before the
menu, the box standing as it stood once the menu is read (two sizes, one size, phones, large type), behind
the PIN with the session it bought, the box that comes again, every hub that says nothing leaving the box
as it was with a price still saved, and the cost box saying and asking nothing.
`apps/pos_app/test/prices_ahead_test.dart`: the answer read; the words of days; which boxes hold a new
price and how they are put back; the screen (what waits, opening a set, nothing waiting, an older hub, a
hub that does not answer, the hour over); Keep (what is sent, the day's limits, what the hub refuses, a
stale menu, an answer that never comes, the PIN asked once); Take back and Print; nothing moving while the
hub is asked; small phones and large type; a set kept at another terminal as a mark; the button and its
mark on the page of every price; and the line of "Prices that changed".
