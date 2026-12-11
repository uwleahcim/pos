# New prices that start on a day

You type the new prices today and say the day they start. Until that day everything rings at the price it
has now. On that day the POS puts the new prices on the menu by itself, before the first order of the day,
with nobody touching it that morning.

Since 11 December 2026 (the Toast comparison). It follows "All the prices on one page" and "Every price
raised by a percent" (`prices-page.md`) and "The prices that changed" (`price-changes.md`). **The hub and
the app: update the hub first (it brings migration 9, one new table), then rebuild the apps.**

**Nothing starts that you did not keep for that day**, what waits is listed with its day and can be taken
back before it, and what is rung already keeps its price. **Nothing is sent anywhere**: the POS does not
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
- **Print** prints the set where the bills print (or at the printer this screen keeps for its bills),
  headed **PRICES TO START** with the day: to read from while the website's menu and the printed one are
  made ready for that day. The print log lists it as a "Price list".
- **The mark on "Start on a day"** on the page of every price is the number of sets that wait.
- **Read again**, at the top right, reads the list again. A set kept, taken back or started at another
  terminal while the list is up moves nothing: the button gets a dot, and the list is the new one once
  you press it.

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

- **Words beside a price's box** on the page saying that a new price waits for it. The list behind "Start
  on a day" says it.
- **Changing a set**: its day, or one price in it. Take it back and keep it again.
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
  `PricesAheadPrinted`, 409 `no_printer`, 404 `no_such_set`. A set is `{id, day, saved_at, by, up, down,
  sizes, options}`, its lines shaped as a save's in "Prices that changed".
- **"Prices that changed"**: `price_changes.saves(..., ahead=)` gives each save `ahead`, when the set it
  started was kept, or null. The paper is `pos.printing.prices.ahead_paper`.
- **The app**: `lib/prices_ahead.dart` reads the answer and has the words of days (`startDayWords`,
  `startDayShort`, `firstStartDay`, `lastStartDay`: a device's day starts at 4 AM too). The calls are
  `PosApi.pricesAhead`, `keepPricesAhead` (sent once), `takePricesBack`, `printPricesAhead`
  (`lib/api/menu.dart`). The screen is `lib/screens/prices_ahead_screen.dart`. The page
  (`lib/screens/menu_prices.dart`) gives it the new prices of its boxes (`pricesToKeep`), puts the boxes
  back once they are kept (`pricesPutBack`) and counts the sets for the mark; the editor hands the page
  its session as an `AheadDoor` (`menu_editor/view.dart`).
- **Nothing shifts** (`nothing-shifts.md`): the box at the top keeps the room of both of its wordings,
  the day's button is as wide whatever day it says, the mark is a `Badge` over the button's icon, and news
  from the feed is a dot on Read again.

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
`apps/pos_app/test/prices_ahead_test.dart`: the answer read; the words of days; which boxes hold a new
price and how they are put back; the screen (what waits, opening a set, nothing waiting, an older hub, a
hub that does not answer, the hour over); Keep (what is sent, the day's limits, what the hub refuses, a
stale menu, an answer that never comes, the PIN asked once); Take back and Print; nothing moving while the
hub is asked; small phones and large type; a set kept at another terminal as a mark; the button and its
mark on the page of every price; and the line of "Prices that changed".
