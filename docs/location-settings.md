# Location settings

What a manager changes for the whole restaurant, from any terminal, and every terminal follows. The
settings are data on the hub, never code: a `setting` row per set in PostgreSQL (replicated to the standby
hub like the orders and the menu; the cloud copy comes with the cloud slice), served to every terminal
and edited only with a manager's session token.

## How a setting is saved

Every setting is saved the same way, here and on the screens and dialogs this screen opens: **nothing
takes effect as it is changed.**

- **On the screen itself** (the courses, the seat numbers, the time clock, what the tickets say, the desk
  phones, face sign-in, the hands-free switching, auto-confirm, the links in texts): flip a switch, type a name or pick from a list, and a bar
  comes up at the bottom of the screen with **Save** on it. The bar says what is waiting ("Not saved: courses, time
  clock") and stays at the bottom however the screen is scrolled, above the keyboard too. Scrolled all the
  way down it rests at the end of the screen; scrolled back up it follows. One **Save** keeps everything
  that waits. Put a thing back as it was and it waits no longer; with nothing waiting the bar goes.
- **A row with an arrow** opens a dialog or a screen of its own. A dialog has **Cancel** and **Save** at
  its foot, always in view. A screen (Printers, Who may do what) has the same bar as this one.
- **What the hub refuses** is said in the bar, above Save, with the name of what it is about ("Courses:
  Every course needs a name."). That part keeps waiting; the others are saved.
- **Leaving with something waiting asks first**: Keep editing, or Discard changes.
- What is not a setting does what it says at once: a test print, enrolling a face, forgetting a tag.

A device's own **Settings** (the gear) work the same way: the bar with Save comes up with the first change.

## How the page opens

The page asks the hub for 43 things: every row says what is set, and each setting is a call of its own, so
that one the hub fails on is one row that says so and not a page that does not open.

- **It is there in one go, and nothing on it moves.** The courses, the quote times and the desk phones are
  asked for first: they say whether a hub is there at all (where they do not come, the page says so once,
  with Try again, and asks for nothing more). Then everything else is asked for, six at a time, and the page
  is drawn when all of it has come: a tenth of a second on the restaurant's own network. It waits one second
  at the most: what has not come by then says "Asking the hub…" in its row, and is filled in where it stands.
  Until 27 December 2026 the page was drawn after the third answer and asked for the others one after the
  other: it stood there with 26 rows that said "The hub has not answered (an older hub: update it)", and as
  the answers came its rows moved 17 times, one of them by three screens of a phone.
- **A setting that was not given shows no switch and no arrow.** Nobody knows how it stands, and nothing can be
  set there. Its row says why instead: "The delivery fee could not be read. The hub is not answering.", or
  "This hub is older than the delivery fee: update it (sudo hubctl update)", which is said only of a hub that
  answers that it has no such thing. What stands there as several switches (Shipday, what tickets say, the
  links in texts, the time clock) is one such row; on a hub from before it there is none, but for the time clock.
- **A row that needs another setting does not call it missing where it only was not read.** Live traffic needs a
  delivery fee with prices: until 28 December 2026 its row said "On, but not used yet. The delivery fee is off
  or has no prices" while the fee's own row, above it, said that the fee could not be read. The bill's row said
  "no heading yet" in the same way, and its box asked for a heading, where the restaurant's details, which head
  the bill, only could not be read.
- **Nor does a box leave out what only was not read.** The order of the map services stands in the boxes of the
  delivery fee and of live traffic. Where it was not given they say so in its place: "The order of the map
  services could not be read. The hub is not answering. Open this box again to see it." It is asked for again
  as the box is left. It does not come in while the box is open: what is typed there would move.
- **It is asked for again.** By itself, where the answer was lost: two seconds later, and at once when the hub
  answers again after an outage. By hand, with the button at the end of its row (**Try again**), where the hub
  refused it or something went wrong there. What had been read before stands while it is asked again, and goes
  only when a hub says that it has no such thing.
- **Whoever was handed the reports and no settings** has six calls made for them, not 43.

### For whoever adds a row

What a row says is a name in `_Ask` (`screens/location_settings/asking.dart`): the words a sentence about it
begins with, and what a hub without it is older than, where those words do not say it. How it is read and what
its answer is kept as is one line of `_ask` (`loading.dart`), which the analyzer asks for. The row is built with
`_row`, which takes the value and what to say of it; a switch that has no value yet is `_without`. Nothing says by
itself that a hub is older. The row is said whole, however many lines that takes, so it says no more than one needs to
know whether to open it: who may do what names three changes and how many more there are, not all twelve. And it does
not say its own name over again.

`test/location_opens_test.dart` opens the page on a hub that takes 10 milliseconds for an answer and fails when
a row comes, goes or moves after the page stood there, when a call is made twice or more than six are on their
way, and when a row whose answer was lost does not say why: its table of rows wants a line for a new one.

## Where

Orders screen › **Location** (the manager PIN again, like the menu editor). The settings are a manager's
and an owner's, always. The reports, the guest list, the waste log, the notes, the log and the hours can be
handed to other roles under **Who may do what** (see `roles.md`); whoever was handed one finds Location in
the menu, and behind their own PIN only the rows they may open. The screen holds:

- **Sold out and running low**, first, because it is what a manager looks at during service: how many
  dishes and choices are sold out and how many have a number left, and the list of them: what is out with when
  it is back, then the fewest left first (see `eighty-six.md`). Not a setting: they are put on it from the order
  screen.
- **Today**, under it, for during service: the night as it stands on one screen, beside the same day last
  week at this time (see `today.md`). It is under **More** on the orders screen as well. Not a setting either.
- **The day**, under that, for when service is over: what is still open, the day's sales, the money taken and
  what came off the checks, for any day, with a print (see `day-report.md`). Not a setting either.
- **Sales**, under that: any days, from one to 92, with every figure beside the same days whole weeks
  earlier (see `sales-report.md`). Not a setting either.
- **Dishes sold**, under that: every dish of the same days, best to worst or worst first, with its sizes
  and its options (see `dishes-sold.md`). Not a setting either.
- **Suggestions taken**, under that: the dishes added from "Goes with" on the order screen in the same
  days, by person and under the dish each went with (see `goes-with.md`). Not a setting either.
- **Guests**, under that: every customer who ordered with a phone number in the last 12 months, with their
  visits, what they spent and their favourite dishes, and the regulars, the guests who stopped coming and
  the new ones each a list (see `guest-list.md`). Not a setting either.
- **Contests**, on the card under those: the contests for the staff, each with its whole board, and where
  a manager sets one up: the most sales, or the most of a dish or a category, over some days (see
  `contests.md`). Not a setting either.
- **Notes for the shift**, under it: what everybody sees once after signing in (the specials, what is
  out), who has seen each note, and the notes that came down (see `shift-notes.md`). Not a setting either.
- **Manager's log**, under that: what happened in a shift, by subject, for the next manager (see
  `shift-notes.md`).
- **Who may do what**: which roles besides the managers and the owners may approve a void, a discount or a
  tax-exempt check, read the reports and the rest: fourteen powers, each with a button per role (see
  `roles.md`).
- **Keys and connections**, on the same card: the hub's keys for the services outside the restaurant (the
  map service, Google Maps, GloriaFood, Apple's push key), typed here where they used to be put on the hub
  in its terminal. A manager's and an owner's only, never handed to another role (see `hub-keys.md`).
- **Auto-confirm PINs**, on the same card, under Staff and PINs: on or off (on to start). Whether a PIN is
  taken the moment its fourth digit is typed, or waits for OK (see "Auto-confirm PINs" below).
- **Screens**, on the same card: every iPad and Mac the hub takes calls from, each enrolled once with a key
  of its own; a lost screen's key is taken back here, and the switch "Enrolled screens only" turns away any
  screen without a key once they are all enrolled (see `screens.md`). A manager's and an owner's only.
- **Preview links in texts** and **Maps in texts**, on the same card, under Keys and connections: each on
  or off (both on to start). Whether the hub looks up what a link in a customer's text leads to, and
  whether a place a customer shares is drawn on a small map (see `text-inbox.md`, "Links in a text"). A
  hub older than link previews shows neither.
- **Course the dishes**: on or off.
- **The courses**, when on: as many as the kitchen serves, in the order it serves them. Rename, add,
  remove, drag to reorder; the star marks the course a new dish goes to.
- **Guests and seats**, on the same card, under the courses: on or off (on to start, as every table was
  counted and had seats before a location could say; see "Guests and seats" below).
- **Quote times**: the minutes per channel, which channels may pay at pickup, how long before its time a
  catering order's ticket prints, the time buttons of a to-go order (15 min, 30 min, 1 h to start), and
  how many more minutes an order of so many dishes takes (see `counter-mode.md`). Tonight's rush is not here: it is the flame on
  the orders screen, because it is set in the middle of service.
- **To-go question**, on the same card: whether a to-go order is asked what goes in the bag before it is
  sent (on to start), the question's words and the things it offers, eight at most (see
  `to-go-question.md`).
- **Shipday moves the check**, on the same card: on or off (on to start). Whether a delivery picked up or
  delivered in Shipday takes its check Out or closes it by itself (see `shipday.md`, "Shipday moves the
  check"). A hub from before it shows no such switch.
- **Ready tells Shipday**, under it: on or off (on to start). Whether a delivery's check marked Ready on the
  POS tells Shipday it is ready for pickup by itself; off, Shipday is told only by the button on the delivery's
  card (see `shipday.md`, "Saying it is ready for pickup"). The two are saved as one part, "Shipday", and
  only the one that was turned is sent. A hub from before it shows the first switch alone.
- **Shipday pickup**, under them: the restaurant's name and the address Shipday's drivers pick up at, for a
  delivery sent to Shipday from the POS (see `shipday.md`, "Sending a POS delivery to Shipday"). The row
  says what Shipday would be told; left empty, the hub's own name for the restaurant and the delivery fee's
  address stand in. A tap opens a dialog that saves by itself, like the delivery fee's. A hub from before
  sending shows no such row.
- **Kitchen notes**, on the same card: the one-tap notes a dish's sheet offers over its note ("Rush",
  "Split for 2"), twelve at most (see `kitchen-notes.md`).
- **Food cost to aim for**: the percent of its price a dish may cost you to make, one whole number from 1
  to 99 for the whole location, none to start. The menu editor's page of every cost and Dishes sold then
  mark what is over it and say the price that would meet it (see `food-cost-aim.md`). A tap opens a small
  box that saves by itself. A hub from before it shows the row saying so, and it opens nothing.
- **Food cost for each category**: a percent of its own for a category that is not like the rest (the
  bar, the sushi). A tap opens a page with a box for every category of the menu; an empty box goes by the
  category above it, else by the location's number. It saves with the bar at the bottom of that page (see
  `food-cost-aim.md`, "A category's own"). A hub that keeps the one number alone shows the row saying so.
- **Floor plan**: the floor the map shows, drawn in the app: tables moved, sized and turned, new ones
  ready-made, rooms added, named and taken off (see `floor-editor.md`).
- **Table timers**: the countdown ring on each table of the floor map, on or off, and the minutes each thing
  a table can be waiting on is given (see "Table timers" below).
- **Kitchen screens**: the minutes a ticket has been in the kitchen when a station's screen turns it amber,
  and red, and whether the kitchen's last mark on a to-go order marks it Ready, off to start (see
  `kitchen-screens.md`).
- **Guest display**: whether the screens turned to the guests suggest a tip under the total (off to start),
  up to six percentages, whether they are percentages of the check before tax or of the total, the dollar
  amounts a small check suggests instead, and whether guests tap a suggestion to put it on the check, with
  a "No tip" button or without; for every display, or for one display its own (see `guest-display.md`).
  Which device is a guest display is set on that device, in its own Settings.
- **Voids**: whether voiding a dish the kitchen already has takes a manager's PIN, and the reasons to pick
  from; the reasons for closing a check nobody paid, which always takes a manager's PIN; under it, the **Voids and comps report**, which also lists the dishes taken off a check before they
  were sent (see `voids.md`).
- **Rounding to the cent**: which cent an amount becomes when it falls between two (a percentage off, a
  percentage charged, the sales tax, the tips a bill suggests): one of seven rules, each shown on examples
  and on an amount you type. Orders opened afterwards go by it (see `rounding.md`).
- **Time clock**: whether the location uses it (off to start), whether a break counts as time worked, and
  the day the pay week starts on; under them **Hours**: who is on the clock, what each person worked, and
  a manager's corrections (see `time-clock.md`).
- **Printers**: its own screen: each printer with the station it prints for, its address and language, its
  fallbacks in order, a test print; the stations the menu prints at with no printer yet, to add with a tap;
  finding the printers on the network; the station a to-go order prints whole at (see `printing.md`).
  At its top, **Print log**: every paper the hub printed in the last 14 days, how it went, the paper itself
  on the screen (one at a tap, or every one with **Expand all**), and **Reprint**; read by printer, by kind
  of print (kitchen, bar, bills, reprints, the rest) or by a search of the papers, which marks the words it
  found on them (see `printing.md`, "The print log").
  On the same card, two switches for what the tickets of one send say about each other: **Number the
  tickets of one send** ("Ticket 2 of 3") and **Name the other stations on each ticket** ("Also at: Wok 2,
  Sushi Bar"). A third switch, **Print PAID or NOT PAID on to-go orders**, is for the takeout station's
  ticket, and a fourth, **Tell the kitchen when a table moves**, for the MOVED slip (see `moves.md`). A
  fifth, **Print a pack sheet with a catering order**, is for the sheet that comes with a catering
  order's first tickets, every dish with a box to tick (see `catering.md`). All
  on to start; once a flip is saved the next ticket prints by it. The row **Screens that skip a
  station** says which stations a screen prints no ticket at (the bar's own screen and the bar printer;
  none to start; see `ticket-skips.md`).
  **Restaurant details**, on the same card, is a page of its own: the restaurant's name, address, phone
  and fax numbers, email address, website and hours, which head the bill and which a layout can print
  piece by piece (see `restaurant-details.md`).
- **Desk phones**: which screen each desk phone is linked to, so a call taken on the phone opens the
  caller's order on that screen (see `desk-phones.md`); the card says how the hub stands with the PBX.
- **Sign in by face**: the location's switch (off to start), how the hub stands with its face models (and,
  with the switch off, that no screen looks until it is on), and the staff by name with each one's
  enrollment: Enroll (this screen's camera), Enroll again, the bin to forget a face, the tag button to give
  the person a tag held to this screen's reader (or typed), the crossed-out one to forget it (see
  `face-signin.md`).
- **Hands-free**: **Switch to whoever steps up** (on to start: a face the camera knows or a tag held to the
  reader makes the screen that person's at once; an open order stays open and each dish added from then on
  is theirs), and how long the
  camera may go without seeing the signed-in person before the screen signs them out (never, 30 seconds, 1,
  2, 5 or 10 minutes; a minute to start), once it has recognised them.

**Save**, in the bar at the bottom of the screen, sends the courses to the hub, which checks them (a name
on every course, no name twice, at least one course while coursing is on) and keeps them. Every terminal
reads the setting when it opens an order, so a change reaches the floor on the next check anyone opens.

## Finding a setting

The screen is long and half of its settings are inside the pages and dialogs its rows open, so it has a
search. The **magnifier** at the top right opens it (**⌘F** on a Mac, **Ctrl+F** on another keyboard): the
title becomes a box with the keyboard in it, and what is typed lists what it finds, as it is typed, in the
place of the screen. The cross, **Escape** or Back closes it and the screen is as it was.

- **What is searched**: the name of every row of the screen, and of every setting inside a row's page or
  dialog ("Charge sales tax on the fee" in Delivery fee, each power of Who may do what, each key of Keys and
  connections, the fallback of a printer). Also the words people say for a setting that its name does not
  have: "receipt" finds The bill, "employees" and "password" find Staff and PINs, "payroll" finds the hours
  and the pay week, "86" finds Sold out and running low. Not searched: what a setting is set to (a person's
  name, a void reason, a printer's address), and a device's own Settings (the gear).
- **How it reads what is typed**: capitals do not matter, nor the order of the words, nor small words
  ("the fee for a delivery" is "fee delivery"). Every word typed must be found. A start of a word is
  enough ("deliv"); "togo", "to go" and "to-go" are the same; "taxes" finds "tax". When nothing is found as
  typed, one typing mistake in a word is forgiven ("recipt", "delviery"). Nothing found says so, with what
  to try.
- **The order**: the best match first. A name that is what was typed comes before one that only has it in
  it, a row before a setting inside one, and of two as good the one that is higher on the screen.
- **What a result shows**: the name with the part that was typed in bold, the icon of its row, and under it
  what the row is for, or "In Delivery fee" for a setting inside that row. An arrow where a tap opens
  something.
- **A tap on a result** (Enter takes the first):
  - a setting **on the screen itself** (Guests and seats, the time clock, the ticket switches): the search
    closes, the screen scrolls to the setting and it is **lit** for a moment, a ring in the theme's colour
    that fades. The keyboard's focus goes to it.
  - a row that **opens a page or a dialog**: it opens, over the results. A setting inside it: the page
    opens scrolled to that setting, lit there. Closed again, the results are still there for the next one.
  - a row that cannot open, because the hub is older than it or its answer was lost, is shown where it stands,
    where it says why. So is a switch the hub has not given: its name finds the row that stands there instead.
- **Who finds what**: only the rows that are on the screen for whoever opened it. Someone who was handed
  the reports and no settings finds the reports and nothing else.
- **What waits to be saved** waits through a search: the bar with Save stays where it is, the search open
  or not, and Back closes the search before it asks about leaving.

### For whoever adds a row or a setting

The search reads one list, `locationSettings` in `apps/pos_app/lib/setting_search.dart`, in the order of
the screen. A line is a row (its key on the screen and its name), a setting inside a row's page or dialog
(the row's key, its name, and a `Spot`: the key the setting's widget already has, or the words that head
it), or a setting that shows under another on the screen (`under`). `also` holds the other words for it.
`standsIn` marks the row that stands there while the hub has not given the switches it is for ("How the page
opens"): its `also` has the words of their names.
Nothing else is written down: whether a row is there for this person and this hub, its icon, and what a tap
on it does are read from the screen as it is built (the list builds all its rows for that), and a result
opens a page by the row's own tap. A page opened that way is wrapped in `Spotlight`
(`screens/spotlight.dart`), which finds the spot, scrolls to it and lights it; the page knows nothing of it.
A function that opens a page takes `final lit = _lit;` as its first line and shows `lit(page)`.

The screen is in parts (`apps/pos_app/README.md`, "The seven biggest screens"). A row is a line of `build` in
`screens/location_settings/view.dart`; the function that opens its page goes into the file of its card in
the same folder (`to_go.dart`, `rules.dart`, `staff.dart`, `reports.dart`, ...), and a setting that waits
for the screen's own Save gets its line in `waiting.dart` and in `_save` (`saving.dart`). Nothing goes into
the State in `location_settings_screen.dart` (`test/screens_shape_test.dart`).

What the row shows, and what it says where it was not given, is told under "For whoever adds a row" above.
`test/location_asked_test.dart` holds it too: no row has a sentence of its own for that.

Two tests keep the list and the screen together (`test/location_search_test.dart`): every row of the screen
with a key must be in the list, and every line of the list must open and land on its setting on a
phone-sized screen. A new row without a line fails the first; a line whose key or heading has changed fails
the second.

## Coursing on the order screen

With coursing **on**, the bar above the menu offers the seats and the courses by name, the star's course
chosen for a new dish; the check groups its lines by course in kitchen order with each course's state
(held, fired, N to fire); **Fire** lists each held course by name, then "everything"; the kitchen ticket
says `Course: Appetizers` as the manager named it.

**Where the menu names a course for its dishes, each dish goes to its own** (`own-course.md`): the row of
courses then starts with **Auto**, lit as the check opens, and no course is picked until somebody taps one.
The star's course is where a dish goes that the menu gives none. Until a manager names a course in the menu
editor there is no Auto, and everything here is as described.

**A course is picked by its heading on the check too** (Mike, 2026-11-30: "Clicking on the banner for the
bag or course or seat selects the respective seat"). Tap **Entrees** on the check and the next dishes go
to the entrees, the same as tapping the **Entrees** chip on the bar. The heading that is picked is filled
in the colour of the picked chip, with a bar down its left edge, so the check says where the next dish
lands; on a phone, where the chips are on the Menu tab, the Check tab says it by itself. A tap on the
heading that is picked already changes nothing. Nothing is sent to the hub: a course picked is this
screen's own, as with the chip.

- On a table's check, for the courses the location serves now. A course taken off the list and **No
  course** show their dishes but are not picked: they have no chip either.
- Not on a to-go order or a bar tab, which have no courses (see "Only a table's check is coursed" below; a
  to-go order's bags are picked the same way, see `bags.md`), not on a closed check, and not while a dish
  is in hand, when a heading is where the dish is carried.
- **Seats have no heading on the check**: a dish says its seat under its quantity, and a seat is picked
  with its chip on the bar as before (asked, Mike picked "Bags and courses only").
- With the keyboard, a heading takes the focus like any button, and Enter picks it.

With coursing **off**, the bar shows the seats alone, a dish goes to the kitchen with no course, the check
is one group ("Items"), and **Fire** sends everything (and stays on the check, or leaves it). The button
counts the dishes still to send.

A course taken off the list keeps its id on the lines that already carry it: they show under that id on the
check and on the ticket, and still fire. Turning coursing off keeps the courses for when it comes back.

### Only a table's check is coursed

Mike, 2026-12-01: "no coursing for to go orders and tab orders. Only for dinning in". A to-go order leaves
whole, for its bag, and a bar tab is a round of drinks at a time: neither has a first course and a second.
So, whatever the switch above says:

- **A to-go order and a bar tab offer no course anywhere.** No course chips over the menu, one heading on
  the check ("Items", as with coursing off; a to-go order that leaves in bags keeps its bags), and nothing
  to drag a dish under. A dish rung in there carries no course.
- **A fire there sends everything that was not sent.** A tab's **Fire** button counts the dishes still to
  send and offers "Fire everything" (and "... and leave"), never a course by name. A to-go order is sent
  whole as before (**Send**, **Pay & send**). Changing a dish the kitchen has, or how many of it, sends the
  rest again with a fire of everything.
- **A dish kept back on hold still stays back** (`hold.md`): holding one dish by hand is not coursing, and a
  tab keeps it.
- **No kitchen ticket and no kitchen screen says a course for them.** The `Course:` line prints for a
  table alone.
- **A tab that sits down is its table's check**, and coursed from then on: the chips and the headings come
  with the table. What was rung in at the bar carries no course and stands under **No course**, from where
  it can be dragged under one.

**The hub decides** (`pos.orders.coursed`), in two places, and both are needed:

- *What is written.* Before a batch is stored (`POST /orders/{id}/ops`), an `add_line` or a `set_line` for
  a check that is not coursed loses its `course`, and a `fire` there is for everything (`*`), whatever the
  screen said. So a screen that was not rebuilt yet, which still shows the courses on a tab, cannot put a
  dish under one or fire one. The two go together: a screen changes how many of a sent dish with "void it,
  add the rest, fire its course", and a dish that lost its course would never go with a fire that still
  named one.
- *What is read.* A to-go order or a tab that was open when this came has dishes that carry a course in
  the log. Nothing is rewritten (the log only grows): the ticket and the kitchen screen leave the course
  out for such a check, and the order screen lists it as one group. The check's history still says what was
  rung in under which course at the time.

A check is coursed when it is eaten in and is no bar tab (`is_coursed`: `order_type` is `dine_in`, and it
has a table or was never a tab). The app's `Order.isCoursed` is the same rule for a screen, which has to
know before the hub answers; the list of checks hands the order screen the check as it knows it
(`OrderScreen.known`), so a tab never shows the course chips for the moment its read is on its way. No
setting turns this on or off, and no migration came with it.

The same checks, and no other, have seats: see "Only a table's check has seats" below.

## Guests and seats

**Guests and seats** is the other half of how a table's order is taken, and its own switch: a location may
course without seats, seat without courses, do both or neither. It is on to start. (It was first called
"Seat numbers" and kept the party's size in view when off. The owner, 2026-11-28: "any option relating to
guest number/seats should be invisible. Basically with seats/guests off, opening does not ask for number
of guests. In the order there is no display of number of guest either.")

With it **on**, a table's check counts its guests (as many as the table has seats when a server opens it,
`order-details.md`; a host says how many), and the bar above the menu offers **Table** and a chip
for each seat, with **−** and **+** to take the last seat away or add one; the seats are the party's size.
Each dish on the check says its seat, or "table"; a dish, or all of a seat's, goes to another seat with
**Seat** at the foot of the check (`moves.md`, "Moving dishes to another seat"); an allergy is the table's or
a seat's; a check can be split **By seat**; the kitchen ticket marks a seat's dish `[s2]`. The last seat is
taken away with **−** once nothing is on it.

With it **off**, for a house that counts no guests and rings every dish in for the table:

- **Opening a table asks nothing about its guests.** A tap on a free table is its check, at once, for
  whoever taps it; a table tapped by mistake is put right as a table seated by mistake always was, with
  **Close** on its empty check. A host or a manager, who says whose table it is, is asked that and nothing
  else. A party off the waitlist, a reservation and a bar tab sit down the same way: the table tapped is
  theirs, with the server asked for where a host seats them. A party that joins a table that is seated is
  asked whether it joins, and is not added to a count.
- **The check counts no guests**: no number is sent with it. So nothing that reads the number has one: the
  floor map says how long the table has sat and not "4p", a server's tables are counted as tables and not
  in guests, the sales per guest leave the check out, a charge that goes by the size of the party does not
  apply to it, and an even split starts at two.
- **The order shows no seats and no count of the guests**, and has no control for either. The bar is
  **Allergy**, **Guest** (a guest's phone number: it is not the count) and the courses, on one line on
  every screen. A dish goes to the kitchen with no seat, and says none on the check (the quantity stands
  alone in its box) or on its ticket.
- **An allergy is the whole table's**: the box does not ask whose it is.
- **Split** offers Evenly and One check, and dishes are still moved between checks by hand; By seat is left
  out.

The waitlist and the reservation book still take the size of a party: that is how a table is picked for
it. It is not carried onto the check.

Nothing already on a check is lost by the switch. A dish that was rung in on a seat keeps it: the check
still says "seat 2" under it, its ticket still says `[s2]`, and By seat is still offered for that check. An
allergy noted for a seat stays in the red strip and can still be changed and taken off. A check that was
counted before the switch keeps its number: its order no longer shows it, and the floor map and the
reports go on reading it until the check is closed. The hub refuses nothing for the setting, so a screen
that has an order open while a manager flips the switch finishes that order the way it started; the next
table it opens follows. Turning the switch back on brings everything back as it was; a check opened while
it was off counts no guests until a seat is added to it.

Not touched by the switch: a to-go order and a bar tab that has not sat down (neither has seats or a
count, whatever the switch says: see below), the waitlist and the reservation book. Nothing changes on the
hub: the setting is the one it kept as `seats`, so a hub that knew "Seat numbers" serves this as it is.

### Only a table's check has seats

Mike, 2026-12-01, the evening he said it of the courses: "This also applies to seats (i.e. no seats for to
go and bar tab)". A to-go order leaves in bags, and a bar tab is a name at the bar with no chair that is
anybody's until the party sits down. So, whatever the switch above says:

- **A to-go order and a bar tab offer no seat anywhere.** No seat chips over the menu (a tab's bar starts
  with **Seat at a table**, a to-go order's is **Allergy**, its bags and how it leaves), and a dish rung in
  there is on no seat.
- **No dish of theirs says a seat.** How many stands alone in its box on the check: no "table" under it,
  and no "seat 2" for a tab's dish that carries one from before. A to-go dish that is in a bag says its
  bag, as it did (`bags.md`: where a table has seats a to-go order has bags, and they stay).
- **Neither is split By seat.** A tab's **Split** offers Evenly and One check, says "The tab" where a
  table's says "The table", and never tells anyone to ring dishes in on seats. A to-go order in bags keeps
  **By bag** (`split.md`).
- **An allergy is the whole order's or the whole tab's**, as it was: the box does not ask whose it is.
- **No kitchen ticket and no kitchen screen says a seat for a tab.** The `[s2]` mark prints for a table
  alone; a to-go dish says its bag.
- **A tab that sits down has its table's seats** from then on. What was rung in at the bar is the table's
  ("table" under how many) until somebody puts it on a seat.

**The hub decides** (`pos.orders.seated`), as it does for the courses:

- *What is written.* Before a batch is stored, an `add_line` or a `set_line` for a bar tab loses its
  `seat`, whatever the screen said. A to-go order's is kept: it is the dish's bag.
- *What is read.* A tab whose dish carries a seat all the same (from before this) is not rewritten: the
  ticket and the kitchen screen leave the seat out for a tab (`says_seat`, `has_seats`), and the order
  screen and the split screen say none. An allergy told for a seat is never left out, on any check.

The app's `Order.hasSeats` is the same rule for a screen (it is `Order.isCoursed`: one question, the kind
of check). On the order screen `_bySeat` is the location's switch **and** a table's check, and it is what
everything that has to do with a seat asks. The list hands the order screen the check as it knows it
(`OrderScreen.known`), so a table's seats are there from the first frame, and a tab or a to-go order never
shows any (`nothing-shifts.md`, "How a screen opens"). No setting turns this on or off, and no migration came
with it.

## Auto-confirm PINs

The owner, 2026-11-28: "Anytime a pin is required, enable Auto-confirm unlock like on iPhones", and then:
"Make it a toggle option". The switch stands under **Staff and PINs**, is on to start, waits for Save like
the rest of the screen, and is the location's: every screen follows it, the moment it is saved where the
hub's word of a change reaches the screen, and at the latest the next time the screen asks for a PIN.

A PIN is always four digits (`staff.md`), so the fourth digit is the last.

With it **on**, a PIN is taken the moment its fourth digit is typed, with nothing more to press:

- **The sign-in pad** (and the locked screen, which is the same pad): the fourth digit signs in. So it did
  before the switch.
- **The time clock**, on the pad and from inside the POS: the fourth digit opens the person's card.
- **A manager's approval on a check** (a void of a sent dish, a discount or a comp that asks for one, a
  tax-exempt check, a check closed with money owed): the fourth digit approves.
- **A PIN for the back office** (Location, the menu editor, Today, the reports, the rush, the notes for
  the shift, the contests, a guest's tags, the recorded calls): the fourth digit opens it.

The boxes that ask for a PIN take digits only then, four at most, and have no button beside **Cancel**.
Enter sends nothing there while fewer than four digits stand: half a PIN is not a wrong PIN.

With it **off**, a PIN waits to be confirmed: the pad has an **OK** button under its keys, lit once four
digits stand, and each box has its button back (**Approve**, **Open**, ...); Enter on a keyboard does the
same, on the pad too (`staff.md`, "A keyboard at the sign-in pad"). That is for a house that wants a slip of the finger taken back before it counts: five wrong PINs on
one device lock its pad for a minute.

Either way **a wrong PIN empties what was typed**, says why ("Wrong PIN", "Only a manager can approve
this"), and the next try is typed at once: on the pad the dots empty and shake, in a box the keyboard
stays in the box, also after its button was tapped.

What is not a PIN typed to be let in is left as it was: the PIN a manager gives somebody under Staff and
PINs is saved with that page's own button, on or off.

A badge reader types a tag's id and Enter into whatever box has the keyboard, far faster than fingers. In
a box that asks for a PIN none of that is sent, on or off: a badge held to the reader while a manager is
asked for a PIN is not a wrong PIN. (Before the switch, its Enter sent the id as one.)

With no hub answering, a screen stands the way it last read the switch; one that never read it, and one
on a hub older than the switch, sends a PIN on its fourth digit, as the pad always did. The hub checks a
PIN the same either way: the switch changes only when a screen sends it.

A PIN in the hub's own file (`POS_STAFF`) that is not four digits never worked on the sign-in pad. With
the switch on it does not work in the boxes either; with it off it does, as before. Give that person a PIN
of four digits (Staff and PINs, or `sudo hubctl staff pin`).

## Table timers

Every busy table on the floor map wears a countdown on its edge: a ring that starts whole and unwinds as the
table waits, like the dial of a kitchen timer going back to zero. What is left runs clockwise from twelve
o'clock (the top of the table on the screen, however the table is turned), and its far end draws back
counter-clockwise until nothing is left. It is the table's own colour while there is time, turns amber when
it is running out, and when time is up it stands whole again in red and flashes. An amber or red table carries a
badge with a mark for what it is waiting on and the minutes left ("7m") or over ("+2m"). The number inside
the table is still the minutes since it was sat. Beside the count of open tables, a pill counts the tables
out of time (red) and running out (amber) on the whole floor, whichever room is shown; a tap lists them in
words ("A7 · Course held · Held 18 min · 7 min left") and a tap on one opens the table.

What a table waits on is read by the hub from the check's own history, so every screen shows the same:

| The table is | Counted from | Amber | Red |
| --- | --- | --- | --- |
| Seated, nothing ordered (a seat) | the check being opened | 5 min | 10 min |
| Dishes not sent (an arrow) | the first dish on the check nobody sent | 5 min | 10 min |
| Course held (a pause) | the course before it going to the kitchen | 15 min | 25 min |
| Everything sent (a bell) | the last dish sent | 25 min | never |

- "Dishes not sent" is the forgotten Fire: nothing has gone to the kitchen at all, or a dish was added to a
  course that had already gone. It shows before a held course, since it wants a hand sooner.
- A dish kept back on hold while the rest was fired (`hold.md`) is a dish not sent from that fire on, and
  counts from it: until then nobody had forgotten it.
- A held course counts from when the course before it (in the kitchen's order of courses) went, not from
  when it was put on the check, so dessert entered with the starters starts counting when the mains go. A
  drink sent in between does not start it over. A course ordered later than that counts from when it was
  ordered.
- Everything sent only nudges: the hub does not hear when food reaches the table, so this is how long the
  table has been left to itself. It turns amber as a reminder to look in, and never red.

A manager sets the minutes under Location › **Table timers**: two numbers per row, amber and red, 0 for
never (both 0 and that row is not timed), and one switch for the rings altogether. Red must come after
amber. Every floor map follows the moment it is saved.

The times are measured on the hub's clock: a terminal reads the time off the hub's answers and, when its own
clock is more than two seconds away, corrects by the difference, so two screens draw the same ring. A check
taken while no hub answers is timed by the terminal from its own operations until a hub has it.

## Arranging the check

Every line has a place on the check: the order it was added, until someone moves it. Hold a dish by its
name and drag it to another place, or under another course's header. Every course the location serves has
a header on the check (dimmed while nothing is under it), so a dish can go into a course that is still
empty. The kitchen ticket, the check on every terminal and the receipt list the lines in that order.

**Nothing is carried above the top heading** (Mike, 2026-11-30: "don't allow dragging anything above the
top banner (i.e. the top most banner should not shift down)"). Every dish is under a heading, so the dish
in hand stops under the first one however far up the finger goes, and that heading never moves down to
make room over itself. Let go there, the dish lands at the top of that first course (or bag). The same on
a to-go order listed by bag.

- Within its course, a line just moves, sent to the kitchen or not: the kitchen is not told.
- Into another course, a line takes the new course with it. Before the kitchen has it, it goes when that
  course fires (into a course already fired, it waits there as "1 to fire", like any dish added late). Once
  the kitchen has it, it moves just the same and stays sent: nothing is voided or sent again, and it is not
  on the ticket of the course it joins (Mike, 2026-11-02). The course a sent dish shows under is the check's
  business; the kitchen keeps it on the ticket it went out on.
- To move several at once, hold one and, with another finger, tap the others: each tap folds a dish out of
  the list and stacks it behind the one in hand like a fanned deck of cards, showing all but its top edge,
  so the dish and its quantity can still be read and the stack stays shorter than the rows (a tap on the
  showing part of a card puts that dish back). The rows open room for the stack where it would land and
  move out of its way as it passes them, and once let go the stack comes down onto that room and spreads
  into full rows, the rows around it moving apart to fit them; the dishes take their places in the order
  stacked: the one held, then the others as they were tapped. This takes a second finger, so it is for the
  phones and the iPads; on the Mac, dishes move one at a time.
- While a dish is in hand, two places show at the foot of the check: **Comp** and **Void**, with the number
  in hand when there is more than one ("Comp 3", "Void 3"). Letting go over one of them moves nothing: it
  comps or voids every dish in hand with one reason and one manager PIN (`discounts.md` and `voids.md`,
  "Several dishes at once"). The place under the finger lights up, the check stops scrolling while the
  finger is on one, and letting go anywhere else is a move as before. Void reads **Take off** when the
  kitchen has seen none of the dishes in hand.
- Three more places stand beside them: **Move**, which takes the dishes to another table's check
  (`moves.md`), **Seat**, which puts them on another seat of this table (`moves.md`, "Moving dishes to
  another seat"), and **Hold**, which keeps the dishes the kitchen was not sent back from the next fire,
  even the fire of their own course (`hold.md`). Where the five share a narrow check, each says its word
  under its icon.

## On the wire

What each setting answers is written down as types (`backend/src/pos/api/answers/settings.py`, and with its
part for a setting of one part of the restaurant), and every test that reads one holds it to them
(`answers.md`). A setting's `GET` and its `PUT` name the same answer: a key added to what is kept is named
there first, or the test that reads it fails.

- `GET /settings/coursing`: `{"enabled": true, "default": "1", "courses": [{"id": "drinks", "name":
  "Drinks"}, {"id": "1", "name": "Appetizers"}, ...]}`. The defaults are the standard four (drinks,
  appetizers, entrees, dessert), a new dish going to the appetizers.
- `PUT /settings/coursing` with the manager Bearer token (`POST /admin/session`): the same shape. A course
  without an `id` is new and gets one from its name (`Soup & Salad` becomes `soup-salad`, numbered when
  taken); the app names its own new courses the same way. Ids are letters, digits, `-` and `_` (never
  `*`, which a `fire` uses for every course); names are at most 40 characters. A bad body is 422 with
  `message` saying why; a standby hub is 503 `read_only`.
- `GET /floor` carries `courses`: the list while coursing is on, empty while it is off.
- `GET /settings/seats` and `PUT /settings/seats` (the manager Bearer token): `{"enabled": true}`, whether
  a table's dishes are rung in on seats. A `PUT` has to say `enabled`; a bad body is 422, a standby hub 503
  `read_only`. The terminal reads it beside the coursing as it opens an order, keeps the last answer for
  when no hub answers, and takes a hub that has no such setting (404) as one whose tables have seats. An
  order line's `seat` is never refused for the setting.
- `GET /settings/pin_entry` and `PUT /settings/pin_entry` (the manager Bearer token): `{"auto_confirm":
  true}`, whether a screen sends a PIN on its last digit. The `GET` takes no token: the sign-in pad reads
  it with nobody signed in. A `PUT` has to say `auto_confirm`; a bad body is 422, a standby hub 503
  `read_only`. A terminal keeps the last answer for when no hub answers, and takes a hub that has no such
  setting (404) as one that says true.
- `GET /settings/text_previews` and `PUT /settings/text_previews` (the manager Bearer token):
  `{"links": true, "maps": true}`, whether the hub looks at the links in a text and whether it draws a
  place's small map. The `GET` takes no token. A `PUT` has to say both; a bad body is 422, a standby hub 503
  `read_only`. A hub that has no such setting (404) looks at nothing, and the screen shows no switch.
- `GET /settings/table_timers` and `PUT /settings/table_timers` (the manager Bearer token): `{"enabled":
  true, "stages": {"sat": {"warn": 5, "late": 10}, "unsent": {"warn": 5, "late": 10}, "held": {"warn": 15,
  "late": 25}, "fired": {"warn": 25, "late": 0}}}`, whole minutes, 0 for never, at most 1440, `late` after
  `warn`; a stage left out keeps its default. `GET /floor` carries the same as `timers`, and each open
  check there carries `timer`: `{"stage": "held", "since_ms": 1800000000003}`, the stage it waits on and
  the wall-clock ms it began (from the stamps in the order log). Nothing in the floor's answer moves with
  the clock, so it is still answered `304` until an order or a setting changes; the terminal runs the
  countdown.
- `GET /settings/floor_plan`, `PUT /settings/floor_plan` and `DELETE /settings/floor_plan` (the manager
  Bearer token for the last two): the floor as the floor editor reads and saves it; details in
  `floor-editor.md`.
- `GET /settings/kitchen_screens` and `PUT /settings/kitchen_screens` (the manager Bearer token): `{"warn":
  10, "late": 20, "marks_ready": false}`, the minutes after which a ticket on a station's screen turns
  amber and red, and whether the kitchen marks to-go orders Ready; details in `kitchen-screens.md`.
- `GET /settings/guest_display` and `PUT /settings/guest_display` (the manager Bearer token): `{"tips":
  false, "tip_percents": [18, 20, 25], "tip_base": "before_tax", "tip_tap": false, "no_tip": false,
  "small_under": "10.00", "small_amounts": ["1.00", "2.00", "3.00"], "devices": {}}`: whether the guest
  displays suggest a tip, the percentages (one to six, whole, 1 to 100), what they are of (`before_tax` or
  `after_tax`), whether guests tap one and get a "No tip" button, under what a check suggests the dollar
  amounts instead ("0.00": never), and each display's own set of the same seven by its name; details in
  `guest-display.md`.
- An order line's `course` and a `fire`'s `course` are ids; the hub never refuses a line for its course,
  so a terminal with an older list can still send what it took.
- `GET /settings/quotes`, `PUT /settings/quotes` and `PUT /settings/rush`: see "On the wire" in
  `counter-mode.md`.
- `GET /settings/desk_phones` and `PUT /settings/desk_phones` (the manager Bearer token): `{"links":
  [{"extension": "200", "device": "tab1"}]}`, each extension once; details in `desk-phones.md`.
- `GET /settings/faces` and `PUT /settings/faces` (the manager Bearer token): `{"enabled": false}`; the
  enrollment calls are in `face-signin.md`.
- `GET /settings/presence` and `PUT /settings/presence` (the manager Bearer token): `{"switch": true,
  "away_seconds": 60}`, the seconds 0 (never) to 3600; the tag calls are in `face-signin.md`.
- `GET /settings/time_clock` and `PUT /settings/time_clock` (the manager Bearer token): `{"enabled":
  false, "breaks_paid": false, "week_starts": "mon"}`, the week's first day `mon` or `sun`; a key left out
  of a `PUT` keeps what it was. The clock's own calls are in `time-clock.md`.
- A line carries `rank`, its place on the check: `GET /orders/{id}` lists the lines in rank order and each
  carries its `rank`. An `add_line` without one goes after everything on the check; a drag is a `set_line`
  with `rank` (and `course` when the course changes, `null` taking the course off), halfway between the
  lines it lands between (several dropped together take ranks spread evenly between them). A rank that is
  not a number is ignored. Moving a sent line, within its course or to another, does not mark it modified
  and does not touch when it was fired: it stays as it went out. A line not yet sent is marked a late
  addition while it sits under a course that has already fired, wherever it came from.
