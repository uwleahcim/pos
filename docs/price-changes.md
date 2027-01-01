# The prices that changed

After new prices are saved, one page lists each price that changed, what it was and what it is. You read
from it, or print it, while you change the menu on your website and your printed menu to say the same.

Since 11 December 2026 (the Toast comparison). It follows "Every price raised by a percent"
(`prices-page.md`): a raise changes hundreds of prices in one Save, and this is the list of them. **The hub
and the app: update the hub first, then rebuild the apps.** No migration: the hub reads the log it has
always kept of every save of the menu, so the saves made before this are listed too.

**Nothing is sent anywhere.** The POS does not change the menu on your website or a printed menu, and it
tells no other company a price. The list is for you to read or print.

Since 25 December 2026 a save's old prices can be **put back** from the list, at one press after a box
showed every one of them: "Put the old prices back", below. It is the one thing on this page that changes
the menu of the POS. That part needs the hub and the app of that day; no migration.

Since 28 December 2026 (the owner's pick) **the prices a menu has of its own** (Lunch's) are listed, printed
and put back with the others, under that menu's name: "On Lunch". The hub first, then the apps; no migration.
The log has always held them, so the saves made before that day list them too.

## Opening it

A manager: the **menu editor** › **All the prices on one page** › **Prices that changed**, the last of the
three buttons under the note at the top of the page, after "Raise or lower prices" and "Start on a
day". On a phone the three stand one under the other.

The list is of what was **saved**. A price typed on the page and not saved yet is not in it.

## The list

- **A save a line, the newest first.** A line says when it was saved and by whom, and how many prices it
  changed: "Today at 9:05 AM", "Saved by Mike · 12 prices went up, 1 went down". The last 20 saves that
  changed a price are listed. A save that changed no price (a new dish, a name, a station) is not one of
  them.
- **The newest save is open** when the page comes up. A tap on a save opens it to its prices, and another
  tap closes it. More than one may be open.
- **An open save lists every price it changed**, in the order of your menu: a category, then its dishes,
  each with the price before and after: "Chicken Wings, 6 pieces" and "$9.95 to $10.95". A dish with one
  size is named alone: "Egg Roll (2)". After the dishes come **the options**, by their group, with what
  each added before and adds now: "OPTIONS: ADD ONS", "Extra shrimp", "$3.00 to $3.50".
- **The prices a menu has of its own** (`menus.md`, "A price of its own on a menu") stand between the dishes
  and the options, under that menu's name: "ON LUNCH", "General Tso's Chicken, Pint", "$9.95 to $10.45". The
  dishes under it are in the order of your categories, and they are counted with the others in "12 prices went
  up". One you changed on the dish's own page is listed like one that a raise took along.
- **Names are the ones your menu has today.** A dish you renamed since is listed by its new name, in the
  category it is in now.
- **A dish or an option you deleted since** is still listed, after the rest, under "No longer on the menu"
  (for an option, "Options no longer on the menu"), by what the log has of it: the name its size had. A
  menu's own price of such a dish says the menu too: "Large, on Lunch".
- **Who saved** is the name of the person whose PIN the menu editor was opened with. A save that was made
  by reading the menu's files in on the hub (`hubctl menu import`) says "an import of the menu".
- **A save that was the start of prices kept for a day** (`prices-ahead.md`) says so in place of "Saved
  by": "Kept for this day by Mike on Dec 11", with the day the prices were kept. It is listed at the time
  the hub started them, 4:00 AM of their day. Where somebody changed those prices while they waited (one
  price, or the day), it says who did last and when: "Kept for this day by Mike on Dec 11, changed by
  Holly on Dec 20".
- **A save that put prices back after a stretch of days** (`prices-ahead.md`, "Prices that end by
  themselves") says which prices it ended: "Back after the prices that started on Dec 31: kept by Mike on
  Dec 11". It is listed at 4:00 AM of the day after their last day, and its lines read from the price of
  those days to the price that came back.
- **Read again**, the button at the top right, reads the list again. When prices are saved at another
  terminal while the list is up, **nothing in the list moves**: the button gets a dot, and the list is the
  new one once you press it.

## Printing it

- **Print**, the button at the top of an open save, prints that save: at the printer this screen keeps for
  its bills, else where your bills print. The page says where it is printing.
- The paper is headed with your restaurant's name and **PRICES CHANGED**, with the day the prices were
  saved. Under that it says when they were saved and by whom, how many prices went up and down, and when
  it was printed and by whom. Then a block for each category with a row for each price ("Chicken Wings,
  6 pieces" and "9.95 to 10.95"), a block for each menu whose own prices changed ("ON LUNCH"), and the options
  by their group.
- The **print log** lists it as a "Price list", under **Other**, and it can be printed again from
  there like any paper.
- With no printer set up the page says so and nothing is printed. If the hub does not answer, the page
  says whether the paper may have printed all the same, so that it is not printed twice blindly.

## Put the old prices back

A raise was saved by mistake, or prices were started a day too early: **Put prices back**, beside Print
under an open save, puts every price of that save back to what it was before it.

- **A box lists every price first.** Each line says the price the menu has and the price it goes back to:
  "Chicken Wings, 6 pieces" and "$10.95 to $9.95", under the same names as the list. Nothing is
  changed until you press **Put back** in that box. **Cancel**, or a tap beside the box, changes nothing.
- **A price goes back only where the menu still has what that save left.** A price somebody changed again
  since stays as it is, so nobody's later work is undone by the way. The box lists what stays under the
  prices that go back, each with why: "Changed again since", "Has its old price already", "No longer on the
  menu".
- **A menu's own prices go back with the rest**, under "ON LUNCH" in the box. One that was taken off since, so
  that Lunch charges the usual price again, stays off: "Has no price of its own there now".
- **What goes back is one save of yours.** It is listed at the top of the page like any save, "Saved by"
  whoever pressed, with each price from what it was to what it is again. It prints like any save. And it
  can be put back in its turn, which brings the raise back.
- **Exactly what the box showed goes back, or nothing.** If the menu was saved between the moment the list
  was read and your press, here or at another terminal, nothing is put back: the page says so and reads
  the list again, for you to look and press again.
- **What is rung already keeps its price.** An open check is not repriced, as with any save.
- **Holiday prices that are running are ended, not put back.** The save that started a stretch of days
  whose last day has not come says: "These prices end by themselves: the prices from before come back on
  Saturday, January 2." To have them back today, press **End now** under "Prices come back" on "Start on a
  day" (`prices-ahead.md`, "End holiday prices early"); that also writes down that the stretch is over.
  Once a stretch is over, its start can be put back like any save.
- **Save your changes first.** While the menu editor behind the page holds changes that are not saved,
  nothing is put back: the page says so. Putting prices back saves the menu at the hub, and what you had
  typed could not be saved after it.
- **The button is under every open save.** Where it has nothing to put back (every price was changed again
  since, or is back already) it says so when pressed. It does not come and go with what the menu has.
- **Your website's menu and your printed menu are not changed**, as with any save here. Print the new save
  to read from while you change them.

## Good to know

- **It lists what a size sells for, what a menu charges for it in place of that, and what an option adds.**
- **The first price a menu is given for a size is not listed**, and neither is one that is taken off again:
  that menu had no price of its own before the one, and has none after the other. The menu's History in the
  editor says both.
- A **size that is new** has no price before, so it is not listed as a change; neither is a size that was
  deleted. The menu's History in the editor says both.
- An **option that is free** is not listed, whatever number it keeps, and neither is an option in the save
  that changed how it is priced (it was free and now adds $1.00, or it added to the price and now sets
  it): the two numbers are not one price before and after. The menu's History says that too.
- A price saved twice in two saves is in both, each with what it was before that save.
- A save may be printed as long as it is among the last 100 that changed a price.
- The times are the hub's, said in the time of the screen you read them on.
- Reading the list and printing it change nothing in the menu. Only "Put prices back" does, after its box.

## Not built

- **One price of a save put back alone**, or all but one: the whole save goes back, where the menu still has
  its prices. One price is typed in its box on the page of every price, and saved.
- **Several saves put back at one press**, and **prices put back on a day you pick**: put them back one save
  at a time, newest first, or keep the old prices for a day on "Start on a day".
- **A save older than the last 100** that changed a price put back.
- **Anything but prices put back**: a dish that was deleted, a name, a station. The menu's History in the
  editor says what those were.
- **Sending the list**: by e-mail, to the website, or to a printer's file. It is read on the screen or
  printed on the receipt printer.
- **What a word costs** (Extra, Light) in the list.
- **The first price a menu is given for a size**, or one taken off again, listed with the usual price beside
  it. **One menu's prices alone** printed or put back.
- **New and deleted sizes** in the list, with the one price they have.
- **Several saves printed as one paper**, or the changes between two days added up ("from 9.95 on Monday to
  11.95 today" where two saves each raised it).
- **The list searched**, or one category of a save printed alone.
- **More than the last 20 saves** on the page.
- **A full page from an office printer** in place of the receipt paper.

## For developers

- **The hub decides everything.** `MenuStore.price_rows(saves)` (`backend/src/pos/menu/store.py`) reads the
  rows of `audit_log` whose price is another before and after (`item_variant.base_price`;
  `modifier_option.price` where the option's `price_mode` is `delta` or `absolute` and the same before and
  after; and each key of `menu_entry.price_overrides` that has an amount both before and after), for the
  newest `saves` moments of the log, each with the code its dish or group has now. Every row of one save has
  one `at`: a save is one transaction.
  `pos.menu.price_changes.saves(rows, defs)` makes the list: newest first, each
  save `{save, at, by, up, down, sizes[{category, dish, size, was, now}], options[{group, option, was,
  now}]}` in menu order, with the names the menu has now. `save` is the largest row number of the save and
  names it to whoever prints one. `size` is null for a dish with one size. `ahead` is when the prices were
  kept, for a save that was the start of prices kept for a day, else null; `ahead_changed` and
  `ahead_changed_by` are when and by whom those prices were last changed while they waited, else null;
  `ahead_back_from` is the day the prices it ended had started, for a save that put prices back after a
  stretch of days, else null. `MenuService.price_changes`
  answers nothing where the menu is kept in no database (the hub in memory, as the tests run it).
- **A menu's own prices** are the third `kind` of price beside `size` and `option`: `menu`, with the `id`
  "lunch:WINGS@WINGS:6pc", the dish's place on that menu (the entry) and the size (`own_key`). One row of the
  log can be several of them, as an entry holds the price of every size it has one for: the third part of
  `PRICES` in `pos/menu/price_rows.py`. `pos.menu.priced.Priced` reads what a menu has for each kind;
  `price_changes`, `put_back` and `ahead` ask it. In the answer they are further rows of `sizes`, after the
  sizes' own (and what is gone since after all of those), by menu in the order of the tabs, with "On Lunch"
  as their `category` and one key more, `menu` ("Lunch"). So an app from before that key shows them under the
  right heading and with the right prices; what it asks to have put back names them as sizes, which is not
  what the hub would put back, and the hub answers 409 `stale` and changes nothing. In the app the key is
  `PriceOfSize.menu`: `whole` says the menu where no heading does, and `at` names the line as the hub is
  asked for it.
- **The calls** (`backend/src/pos/api/price_changes.py`, power `menu`): `GET /admin/menu/price-changes?saves=20`
  (1 to 100) answers `PriceChanges`; `POST /admin/menu/price-changes/print {save, printer}` answers 202
  `PricePaperPrinted`, 409 `no_printer`, 404 `no_such_save`. Money is written as the hub writes money.
- **Putting prices back, on the hub.** The read answers `revision` (the menu's) beside `saves`, each save
  says `ends` (the day the prices from before come back, for the start of a stretch whose end still waits:
  `MenuStore.ahead_ends`, else null), and each line says `id` (what the menu engine calls the size or the
  option now, "WINGS:6pc"), `has` (the price the menu has) and `back` (the price it would go back to, its
  `was`, where `has` is its `now`; else null). All three are null for what is gone from the menu, for an
  option nobody is charged for any more, and for one priced another way than in that save: the rows say
  the option's `price_mode` after the save for that (`pos/menu/price_rows.py` holds the two queries).
  The rules are `pos.menu.put_back` and read no database: `stands`, `line`, `would` and `held`, which holds
  a press against what the screen showed. `POST /admin/menu/price-changes/{save}/back {revision, prices}`
  answers `PricesPutBack` (`put_back`, `prices`, and the read's `saves` and `revision` afterwards).
  `MenuService.put_back` finds the save among the last 100 and runs the rules inside
  `MenuStore.reprice`: one transaction that takes the menu's lock (7032), refuses another revision than
  the one sent (`StaleMenu`), reads the menu, asks the rules what to put on it, and writes it as a save of
  whoever asked. So what goes back is decided against the menu as it stands under the lock, never against
  what a screen read a minute before. Refused, with nothing written: 409 `stale` (another revision, or
  other prices than `prices`), 409 `ends_by_itself`, 422 `nothing_new`, 422 `bad_price`, 404
  `no_such_save`, 503 `read_only` on a standby. No migration: nothing new is kept.
- **Putting prices back, in the app.** `PriceSave.backs` is what the hub is told (every line with `back`),
  `PriceChanges.revision` is null from a hub older than this, `PosApi.putPricesBack` is sent once and
  answers `PutBack`. The box, its words and what each refusal is said as are
  `lib/screens/price_changes_back.dart`; the list in the box is built as it scrolls. The button stands
  beside Print in a `Wrap`, so on a small phone with large type one goes under the other.
  `PriceChangesScreen.unsaved` and `.onPutBack` are given by the editor (`menu_editor/view.dart`): nothing
  is put back over changes nobody saved, and the editor reads the menu again afterwards.
- **The paper** is `pos.printing.prices.price_paper`: a `DayPaper` (`pos/printing/day.py`) with a title and
  a sort of its own. `DayPaper` gained `title` (default "THE DAY") and `sort` (default `day`), and the
  print log's sorts gained `prices` ("Price list").
- **The app**: `lib/price_changes.dart` reads the answer (`PriceChanges`, `PriceSave`, `PriceOfSize`,
  `PriceOfOption`) and has the words the page and the paper share (`wentWords`, `saveDayWords`,
  `wasToNow`). The calls are `PosApi.priceChanges` and `PosApi.printPriceChanges` (`lib/api/menu.dart`; the
  print is sent once, like every print). The page is `lib/screens/price_changes_screen.dart`: one lazy
  list of lines (a save's heading, and under an open one its Print, the names and the prices), because a
  raise by a percent makes a save of every price of the menu. It listens to the hub's change feed for the
  menu and for the prices that wait (the day a stretch ends is theirs) and reads behind the list; where
  the hub lists something else, also of what would go back, it marks Read again and moves nothing
  (`nothing-shifts.md`).
- **`PricesPage.onList`** (`lib/screens/menu_prices.dart`) is the button; the editor gives it
  (`menu_editor/view.dart`) with the session it has. The page of every price has no session of its own.
- `PrintEntry.what` (`lib/print_log.dart`) names the sort `prices`.

## What is tested

`backend/tests/menu/test_price_changes.py`: what the list makes of the log's rows (the order of the menu, a
dish with one size, a dish and an option gone since, who saved, what went up and down, amounts to the cent,
two saves apart), and against PostgreSQL the rows a real save leaves, also for a dish deleted since, an
option that is free or priced another way since, and a save made through the location's other hub.
`backend/tests/menu/test_price_changes_api.py`: the two calls (newest first, how many saves, who may ask,
a hub with no log), the print where the bills print and at the printer asked for, what the paper says row
by row, the restaurant's name at its top, the print log's sort and name, no printer, a save that is not in
the list, and the calls against real saves in PostgreSQL. The contract tests hold the two answers and the word `no_such_save`.
`apps/pos_app/test/price_changes_test.dart`: the answer read; the words; the saves newest first with the
newest open; opening and closing; nothing saved yet; an older hub; a hub that does not answer; a session
whose hour is over; Print, its printer, what the hub refuses and an answer that never comes; that nothing
moves while a print is asked for; a save of six hundred prices built a screenful at a time; a small phone
with large type and a wide screen; a save made at another terminal as a mark on Read again; and the button
on the page of every price, beside the raise and under it on a phone.

Putting prices back: `backend/tests/menu/test_put_back.py` holds the rules on made-up rows (which lines go
back and which stay, to the cent; what is shown against what would go back; the start of a stretch; nothing
to put back), the call on a made-up log (who may press, each refusal and that it changes nothing, the
answer, a standby), and against PostgreSQL a raise put back as one save with every screen told, a price
changed again since, a menu saved since, a dish deleted since, an early start, the start of a stretch
before and after its end (ended early, and ended by itself on its day), a database that takes no writes,
and that the revision is held under the menu's lock.
`apps/pos_app/test/price_changes_back_test.dart`: the answer read; what the box lists and why a price
stays; the words; the button beside Print; that the box comes before anything is asked of the hub; what the
hub is told and that its answer is the list; each case where nothing is asked (unsaved changes, an older
hub, a stretch that ends by itself, nothing to put back); each refusal and whether the list is read again;
an answer that never comes; that nothing moves while it is asked; a raise of six hundred prices in the
box; a small phone with large type, where both boxes keep the phone's width, and a desk, where neither
runs the window's width; a menu saved at another terminal and the end of a stretch taken back there, each
as a mark on Read again, and this terminal's own press marking nothing; the button waiting while the list
is read; and the editor behind reading its menu again.

The prices a menu has of its own: `backend/tests/menu/test_own_prices.py` has what is a price of one and what
is none, one row of the log that is several prices, their block and their order, a dish and a menu that are
gone since, the first one and one taken off listed nowhere, the paper, and against PostgreSQL a raise of them
listed, put back, changed again since and taken off since. `apps/pos_app/test/own_prices_ahead_test.dart` has
them read, listed under their menu, put back under the kind the hub knows, and the line of one that has no
price there any more.
