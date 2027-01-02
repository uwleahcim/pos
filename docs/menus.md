# Menus: Food, Drinks, Lunch

The order screen shows one tab per menu open right now: **Food** and **Drinks** all day, **Lunch** at lunch
(Monday to Saturday, 11 to 3, until other hours are typed: "A menu's hours" below). A tab shows that menu's categories; tapping a category opens its dishes
below the tiles, the same on every screen. A menu with a single category has no tile to tap: its dishes show
straight away where the tiles would be, so the Lunch tab opens on the specials themselves (a single category
with sub-categories shows those as the tiles). Switching tabs closes whatever was open on the other menu. The
search finds a dish on every menu open, whichever tab shows, so a soda typed on the Food tab is found at
the bar too. With one menu open there are no tabs.

A category's tile is as wide as a dish's and shorter (72 high), in a grid that holds categories alone; a
grid that holds dishes as well has every tile at a dish's height (`how-much-fits.md`).

## The menus and the search on one line

The tabs and the search share one line over the categories, on every screen, so that neither takes a line of its own
from the dishes. It is 56 high with its room over and under it, and taller with large type.

- **The tabs come first**, each as wide as its name. Where they are more than the line holds, as five menus are on a
  phone, they slide sideways, and the one on screen is kept in view.
- **The search has what is left.** It says "Number or name" where that has room, "Search" where only that has, and on a
  small phone nothing: its sign says it too. It is never narrower than a finger needs (48).
- **Tapped, it takes the whole line** where what is typed would have no room beside the tabs, and gives it back. What is
  looked for is read from its first letter that way, with letters of any size. Its cross clears the words, and with the
  next press gives the line back; so do Escape, and the keyboard's Done with nothing typed. Words that stay in it keep
  the line, so what was looked for stands over what was found while several of those dishes are rung in.
- **Where there is room for both**, on an iPad and a Mac, nothing moves: the search stands beside the tabs all the time,
  and another menu can be picked while words are typed in it.
- **With a category open** the search fades and the tabs stay.

Until 2027-01-01 the search had what the tabs left it and no more. On a phone that was "Number or …", and seven letters
of what was typed; with large type its box was shorter than a letter, and with a fifth menu open it was gone, and the
last menu with it.

For developers: `_topLine` in `apps/pos_app/lib/screens/menu/search.dart` works the line out, once for a width, a size
of type and the menus that are open; how wide the tabs are comes from the group of buttons itself
(`ExpressiveButtonGroup.wide`). `apps/pos_app/test/menu_top_row_test.dart` has it with the letters of a real device, on
two phones, a small one, and two tablets, and as the window widens and the letters grow.

## The search

What is typed in the search field is taken word by word, and the best match comes first: `beef broccoli`
lists **Beef with Broccoli** first, then the other beef dishes, then the other broccoli dishes. Down or
Enter in the field lands on the best match.

- **Any order, no filler.** `broccoli beef` finds the same dish; `with`, `and`, `&`, `in`, `of`, `the`,
  `a`, `an`, `or`, `on`, `w`, `n` are not looked for (`sweet sour chicken`, `sex beach`).
- **One or several.** `egg rolls` finds Egg Roll, `dumpling` finds Dumplings, `general tso` finds General
  Tso's.
- **Still typing.** The start of a word already finds it: `chick broc` is Chicken with Broccoli.
- **Slips of the keyboard.** A word that is in no dish name at all is taken for the closest words:
  `brocoli`, `chiken`, `lo mien`, `szechwan`. One letter wrong, missing, too many or swapped (two in a word
  of eight letters or more); the first letter has to be right, and the word at least four letters long. A
  word the menu does have is never taken for another: `beef` does not find the beer.
- **Accents and apostrophes** need not be typed: `patron`, `pina colada`, `titos`.
- **One word or two.** `lomein`, `maitai` and `tsingtao` find Lo Mein, Mai Tai and Tsing Tao; `won ton` finds
  Wonton.
- **The Chinese name** on the button finds the dish, and so does **the kitchen's label**, the abbreviation
  the original POS printed (`shmp cashew`, `chkn`). Its marks are not words: the single letters (`r`) and
  what stands before a colon (`sa:`, `LUN:`).
- **A number** typed whole (`A15`, `802`) puts that dish first.

The order of what is found:

1. the dish whose number was typed;
2. the dishes with every word typed, then the dishes with at least half of them as whole words (so
   `general tso tofu` still finds the General Tso's dishes, and `lo mein` lists the chow mein after the lo
   mein but not the lobster);
3. a name on the button before the kitchen's label;
4. a whole word before the start of a word, that before letters inside a word (`berry` in Strawberry), that
   before a slip of the keyboard;
5. the word typed first before the word typed after it (the beef dishes before the broccoli dishes);
6. the shortest name: the one with the least beside what was typed;
7. the menu's own order, so a lunch special stays ahead of the same dish at dinner.

Whatever the plain text match of before found is still found (`f with b` still finds Beef with Broccoli),
only after the better matches. Categories are not searched: `vodka` finds no bottle, because no bottle is
named vodka.

Where nothing is found the place under the field says so ("No dish on the menu is called that."); until 2026-12-28 it
was blank, and looked like a menu that had not come. With the field emptied the categories are back where they were
scrolled to (`nothing-shifts.md`).

The search runs in the app, over the menu it already holds (`apps/pos_app/lib/menu_search.dart`): it needs
no hub, and the dishes are prepared once when the menu is read, so a key pressed costs far less than a
frame (about a third of a millisecond for the restaurant's 535 dishes in the test runner; not measured on
the tablets). The hub sends each dish's kitchen label with the menu
(`kitchen_name`) for it; with an older hub the search does without. The hub's own `GET /menu/search` (the
menu engine's `search`) is a different, simpler lookup that no screen uses.

This is the Menu Engine Design's model as written (`menu-engine-design.md`, "Menus"): a menu is a
presentation, with its own sections and entries, of the one catalog. "When two menus are active at once,
the POS shows both as tabs." The drinks are not a flag on dishes or categories: they are a menu.

## What is on which menu

| Menu | Code | Sells | Open |
| --- | --- | --- | --- |
| Food | `dinner` | Every category of the kitchen's menu, Desserts (from the original POS), plus **Beverages** (tea, soda, juice) and Gift Certificates | Always |
| Lunch | `lunch` | Lunch Specials | Mon to Sat, 11 AM to 3 PM |
| Drinks | `drinks` | Mixed Drinks (the cocktails), **Beverages**, Domestic Beer, Foreign Beer, White Wine, Red Wine, Sparkling Wine, Sake & Plum Wine, and the shelves from `bar.json`: Whiskey, Vodka, Gin, Rum, Tequila, Cognac & Brandy, Liqueurs & Cordials, Aperitifs & Vermouth | Always |

Beverages is on both menus: one category, two sections (`dinner/beverages`, `drinks/beverages`), and two
entries per dish with the same number. A soda ordered from either tab is the same dish on the check.

The menu code `dinner` stays what it was when there was one menu, so every stored section and entry id
keeps working; only its name changed, to Food. Tabs come in priority order, highest first: Lunch (10),
Food (0), Drinks (-10).

The hours in this table are the ones a hub starts with. The menu editor changes them.

## Where a drink prints

Printing never looks at the menu. A dish prints at its **station**, inherited from its category
(`stations.json`, editable per category and per dish in the menu editor), and the printer set for that
station under Location settings › Printers takes that station's lines; the first printer takes every station
that has no printer of its own (`docs/printing.md`; `backend/src/pos/printing/service.py`). Every category
on the Drinks menu cooks at the `bar` station, except Beverages, at `soda`. So with a printer for `bar` and
one for the kitchen stations, the cocktails, beer, wine and spirits print at the bar and nothing else does;
the soft drinks go to the first printer until a printer is set for `soda` (the Printers screen suggests it).
A test keeps it so: everything on the Drinks menu resolves to `bar` or `soda`, never to a wok.

## The data

- `backend/src/pos/menu/data/menus.json` names the menus the order screen tabs, with each one's names,
  priority, hours and the export's categories it sells. A category under two menus is on both; a category
  under none is on the default menu (Food). The bar's shelves name their menu in `bar.json` (`"menu":
  "drinks"`); a bar category marked `existing` (the cocktails into Mixed Drinks, a beer into Foreign Beer)
  joins the export's category on every menu that category is on.
- `gloriafood.py` builds one section per (menu, category) and one entry per (menu, dish); `bar.py` adds
  the shelves to the Drinks menu; `legacy.py` adds what the restaurant's original POS knew and the export
  did not (`legacy_pos.json`: Chinese names and kitchen labels, stations, 89 dishes and the four open ones, the dining room's
  prices, the original POS's modifier groups, `docs/original-pos.md`). A dish added to an export category
  goes on every menu that category is on, so a fountain soda is on Food and Drinks like the export's cans.
- A hub seeds its database from these files once. From then on the database is the menu and the editor
  changes it (`pos-menu-storage`, `menu_admin.py`).

## A running hub

After `hubctl update`, a hub that was seeded before the drinks had their own menu still sells everything
from the one menu. `hubctl menu import` lists what the files would change, `hubctl menu import --apply`
does it (`pos.menu.seed`):

- a category whose section the files now put on another menu **moves** there with every dish in it, the
  editor's own additions included, keeping the editor's name and colour for the section
  (`section drinks/mixed_drinks moved from dinner/mixed_drinks with 26 entries`);
- a category the files put on a second menu as well gets its section there and its dishes mirrored
  (`section drinks/beverages added beside dinner/beverages`);
- a menu still called "Menu" is renamed Food; one the editor renamed keeps its name;
- a stored dish, category or section takes the names it lacks (the Chinese name from the original POS, and
  for a dish whose ticket has no name yet its two ticket names, `docs/kitchen-names.md`) and a dish that inherits its station takes the one the original POS printed at; a name or
  station set in the editor stays (`docs/original-pos.md`);
- then, as before, whatever the files have and the database lacks is added, and a price moves only while
  it is still the online export's.

Every terminal picks the change up within seconds, like any save from the editor.

## In the menu editor

A category's page has **On the menus**: a chip per menu, filled where the category is. Tapping an empty
chip puts the category on that menu with every dish in it (each dish brings the number and the sizes it has
on its other menu); tapping a filled one takes it off, dishes included. The dishes stay in the catalog and
on their other menus; a dish on no menu at all cannot be ordered until it is put back on one. A single
dish still goes on or off a menu from its own page ("Put on a menu", "Take off this menu").

### A menu's hours

**The menus and their hours** stands ahead of the dishes in the menu editor's list, with the hours of each
menu under its name ("Lunch: Mon to Sat, 11 AM to 3 PM. Food and Drinks: always."). Its page has a card for
each menu, in the order of the tabs:

- **Always** or **At set hours**. A menu that never had hours starts at 11 AM to 3 PM, every day, to change
  from there. Back at **At set hours** after Always, a menu has the hours it was saved with again.
- **The days**, one button each, lit where the menu is open, and two buttons for the times, **From 11 AM**
  and **Until 3 PM**, which open the clock. A device set to 24-Hour Time says 11:00 and 15:00, here and under the
  menu's name. Midnight picked as the end is the end of that day.
- **Add other hours**, for a day that has different ones: Monday to Friday 11 to 3 and Saturday 12 to 4. The
  bin takes one of several away. The last one goes with **Always**. New hours start on the days that have none
  yet, or on every day where each has some (lunch and a late night).
- **A line under them says what they do**: "On the order screen Mon to Sat, 11 AM to 3 PM." In red it says
  that they open nothing (no day is picked, or they start and end at the same time), or that they end before
  they start. Such hours are not an evening and the night after it: the menu is open on each day picked from
  midnight to the one time and again from the other time to midnight. The line has the room of its longest
  words from the start, so nothing under it moves while days are tapped.

Nothing changes before **Save**. After it, every terminal has the new hours within seconds. When an hour
comes, a terminal shows or drops the tab within five minutes, as it reads the menu again at least that often.
A dish on the check stays there at the price it was rung at when its menu closes.

Outside its hours a menu's tab is gone. A dish that is on another menu too is rung from there, at its price
there; a dish that is on no other menu cannot be rung until its own opens again. So hours on **Food** close
the kitchen's menu on every terminal: the page lets you, as the bar may be open later than the kitchen.

The hours are for the order screen. The website's menu has its own and is not touched, and an order from it
comes in at any hour. A hub's update and `hubctl menu import` leave the hours typed here as they are.

Not here: hours that run past midnight into the next day as one evening, a menu for a day of the year (a
first and a last day given to a menu on the hub are said on the page and kept), a new menu, and a menu's
name.

### A price of its own on a menu

A dish on two menus can have two prices: General Tso's at $24.95 on Food and $18.95 on Lunch. On the dish's
page, **On the menu** has a row for each menu the dish is on, and under every one but its usual menu a box
for each size sold there: **Price on Lunch**, or with several sizes **Pint on Lunch**, **Quart on Lunch**.

- **Empty is the usual price**, and the empty box says it in grey: "$24.95 as usual". It follows the size's
  price when that changes; a price typed here stays until you change it.
- **It rings from that menu's tab alone.** At lunchtime the same dish picked from the Food tab is rung at its
  usual price, so take care which tab it is picked from. The search lists a dish whose prices differ once
  for each menu, each with its price.
- **A dish's usual menu** is the first of its tabs that is always open (Food, for a dish on Food and Lunch),
  and it has no such box: the price there is the size's own, further up the page. A dish on one menu alone
  (the lunch specials) has none either.
- **Put on a menu** puts a dish on Lunch, and its box is there at once.
- What is no price is said in the box ("Not a price") and is not kept.
- **A new price that waits for its day** says so under the box: "$10.45 waits for Fri, Jan 1, 2027".

**Once a menu has a price of its own, it moves with the others** (since 28 December 2026). It has a box on **All
the prices on one page**, under the size it is a price of ("On Lunch"), a raise or a lowering of all prices
takes it along unless you say not to, or takes Lunch's alone, it can wait for a day, and **Prices that changed**
lists it and puts it back (`prices-page.md`, `prices-ahead.md`, `price-changes.md`). Here is where the first
one is typed, and where one is emptied so that the menu charges the usual price again.

### For developers

The hub went by both before there were boxes for them. A menu's hours are `Menu.schedule["weekly"]`, a list of
`{"days": [1..7], "from": "11:00", "to": "15:00"}` read by `defs.menu_open`, which holds the time of day
against the days named and knows no night after; days left out are all seven, and an empty list is none. The end
of the day is sent as `23:59:59.999999`: "00:00" is the day's start, and `00:00` to `00:00` opens nothing. The
price is a key of `Entry.price_overrides`, by size; emptied, the key goes. The app reads and writes both in
`apps/pos_app/lib/menu_hours.dart`, and the two sides hold the same cases: `test/menu_hours_test.dart` and
`backend/tests/menu/test_hours_typed.py`.

What the editor is answered is written down as types (`backend/src/pos/api/answers/menu_editor.py`): the
whole menu by kind, a type for each kind of definition, and what a save came to (`answers.md`). Every
number of the menu is answered as words in plain digits, whatever way it was sent: a measure sent as
`1E+1` is kept as a number and answered `10`.
